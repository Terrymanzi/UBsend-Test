# Part 4 - Git workflow and CI/CD

## Git workflow: trunk-based, protected `main`

```
 feat/improve-search ─┐                              ┌─ squash-merge (signed, linear history)
 fix/timeout          ─┼─► Pull request ─► checks ─► review ─► main ─► build once ─► test ─► [approval] ─► prod
 chore/bump-base-img  ─┘     (small, short-lived)   (human)             (pipeline)
```

* **One long-lived branch: `main`.** Work happens on short-lived branches (`feat/`, `fix/`, `chore/`) that live
  hours or days, not weeks, and are deleted after merge.
* **Environments are not branches.** The original design used `dev`/`staging`/`main` branches. Long-lived
  environment branches drift apart, create merge conflicts, and break the one property that matters: *the thing
  tested is the thing shipped*. Here a single commit on `main` produces a single image digest that is promoted
  through `test` -> `production`.
* **Branch protection** (`.github/rulesets/main-protection.json`, import in *Settings -> Rules*):

  | Rule | Why |
  |---|---|
  | No direct push, no force-push, no deletion | Every change is reviewed and recoverable |
  | PR required, **1 approval + code-owner review** | Two sets of eyes; owners for sensitive paths (`CODEOWNERS`). "Everyone must approve" does not scale and trains rubber-stamping |
  | Dismiss stale approvals; last pusher cannot self-approve | An approved PR cannot be changed afterwards unnoticed |
  | Required checks: `validate`, `plan (platform/test/prod)`, branch up to date | Broken or unreviewed infra cannot merge |
  | Conversations resolved; linear history; signed commits | Clean audit trail, attributable changes |
  | No bypass actors | Admins follow the same rules (use an emergency procedure, not an exception) |

  *Solo or two-person team:* a single author cannot approve their own PR. Either add a second reviewer or set
  `required_approving_review_count` to 0 while keeping every automated check.
* **Hotfix:** same path, same pipeline, expedited review. There is no "skip the pipeline" route.
* **Rollback:** (1) the pipeline auto-runs `kubectl rollout undo` if the post-deploy smoke test fails;
  (2) otherwise revert the commit (a normal PR) or re-run the previous workflow run: it redeploys the previous digest.
* **Infrastructure follows the same path:** `infra.yml` shows the Terraform plan on the PR; prod apply is gated.

## Pipeline (GitHub Actions)

I chose GitHub Actions because the code already lives on GitHub (one fewer system, native OIDC federation,
environments with approvals). Azure Pipelines would work equally; the original submission listed both - pick one.

```
PR + main                          main only
┌──────────┐   ┌──────────────┐   ┌─────────────┐   ┌────────────┐   ┌──────────────────────┐
│ validate │──►│ build ONCE   │──►│ deploy test │──►│ APPROVAL   │──►│ deploy production    │
│          │   │ push, scan,  │   │ same digest │   │ (reviewers)│   │ SAME digest          │
└──────────┘   │ attest       │   │ + smoke test│   └────────────┘   │ + smoke, auto-rollback│
               └──────────────┘   └─────────────┘                    └──────────────────────┘
```

| Stage | What it does | Fails when |
|---|---|---|
| **validate** | secret scan (gitleaks), Dockerfile lint (hadolint), `kustomize build` + schema check (kubeconform) for both envs, misconfiguration scan (Trivy), unit tests | a secret is committed, a manifest is invalid, a HIGH/CRITICAL misconfiguration appears |
| **build once** | builds the image, pushes `registry/ubsend-web:<git-sha>`, records the **digest**, scans *that exact image* (Trivy), attaches SBOM + provenance | a fixable HIGH/CRITICAL vulnerability is in the image |
| **deploy test** | pins the digest in the Kustomize overlay, applies, waits for rollout (readiness probes), smoke-tests `/healthz/ready` through the WAF | rollout stalls or smoke test fails -> auto rollback |
| **approval** | GitHub *environment* `production` has required reviewers | until a human approves |
| **deploy prod** | identical to test, same digest, nothing rebuilt | same -> auto rollback |

**Build once, promote the digest.** Images are referenced by `@sha256:...`, never by a movable tag. Prod runs
byte-for-byte what passed in test. (The original design had two registries "test build" and "production publish":
that implies a second build or a copy, and a second build is a different artifact.)

### No long-lived cloud credentials

* Every Azure login is `azure/login` with **OIDC**: GitHub issues a signed, minutes-long token for *this exact job*;
  Entra ID verifies it against a **federated credential** (`repo:<org>/<repo>:environment:production`) and returns
  a short-lived Azure token. There is no client secret, certificate or key to store, leak or rotate.
* The values in GitHub (`AZURE_CLIENT_ID`, tenant, subscription) are **identifiers, not credentials**, and are
  stored as *variables*. Stealing them gains nothing: a token is only issued to a workflow that matches the trust rule.
* **Separate identities, minimal rights:** build can only push to the registry and only from `main`; deploy-test
  can only touch the test cluster; deploy-prod only the prod cluster *and only after approval*; PR plans are read-only.
* Workflow `permissions:` default to read-only; jobs request `id-token: write` only where needed;
  Dependabot keeps actions and base images patched (pin to commit SHAs as a hardening step).
* Nothing secret passes through the pipeline at all, so there is nothing to appear in logs. The app's secrets are
  fetched by the *running pod* directly from Key Vault (see `secrets-and-security.md`).
* The API server is private; the pipeline reaches it through `az aks command invoke` (authorised by Azure RBAC),
  so no network hole, no kubeconfig and no self-hosted runner is required to deploy.

### GitHub setup checklist

1. Import the ruleset; add `CODEOWNERS` handles.
2. Environments: `test`; `production` (**required reviewers**, deployment branch = `main`, optionally a wait timer);
   `infra-platform`, `infra-test`, `infra-prod` (prod: required reviewers).
3. Variables - repository: `ACR_LOGIN_SERVER`, `AZURE_TENANT_ID`, `AZURE_CLIENT_ID_BUILD`, `AZURE_CLIENT_ID_PLAN`,
   `AZURE_PLATFORM_SUBSCRIPTION_ID`, `AZURE_SUBSCRIPTION_IDS` (JSON), `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`,
   `TFVARS_PLATFORM|TEST|PROD`.
   Per environment: `AZURE_CLIENT_ID`, `AZURE_SUBSCRIPTION_ID`, `RESOURCE_GROUP`, `AKS_NAME`, `APP_HOSTNAME`.
