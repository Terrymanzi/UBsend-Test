# Part 5 - Secrets and security

**Design principle: the best secret is the one that does not exist.** Today passwords sit in config files on
VMs. The target removes most secrets entirely by using *identities*, and keeps the rest in Key Vault, delivered
to the running pod - never to the code, the image or the pipeline.

## Inventory of secrets

| # | Secret | Where it lives | Who can read it | How it reaches the app at runtime | Rotation |
|---|---|---|---|---|---|
| 1 | **Database login** | **Does not exist.** Azure SQL is *Entra-only*; the app connects as a managed identity | n/a | Pod gets a federated token -> Entra ID -> access token for SQL (`Authentication=Active Directory Default`) | Nothing to rotate. Tokens live ~1 h and renew themselves |
| 2 | **Pipeline -> Azure access** | **Does not exist.** GitHub OIDC federation | n/a - GitHub issues a per-job token; Entra trusts only `repo:<org>/<repo>:environment:<env>` | Job requests token at run time, valid minutes | Nothing to rotate |
| 3 | **Registry access** | Does not exist. No admin user. Nodes pull with their kubelet identity (`AcrPull`); the build identity has `AcrPush` | identities only | Azure RBAC | Nothing to rotate |
| 4 | **SFTP host private keys** (`ssh_host_*_key`) | Key Vault (`sftp-host-key-ed25519`, `-rsa`) | **Only** the SFTP workload identity (`Key Vault Secrets User`) | CSI driver mounts them read-only in memory (tmpfs) at `/etc/sftp/host-keys`; entrypoint copies with mode 0600 | **Deliberately not rotated routinely**: changing them makes every partner's client warn "host key changed". Rotate on suspected compromise, with advance notice to partners |
| 5 | **Partner SSH public keys / usernames** | Git (ConfigMap) | everyone - it is *public* key material | mounted as a file | Partner-driven, via a reviewed PR. **Partner passwords: none** - key-only. If a partner currently uses a password, that is a question for UBsend (see README) |
| 6 | **App secrets**: session-signing key, SMTP / third-party API credentials | Key Vault (`app-session-signing-key`, `app-smtp-credentials`) | **Only** the web workload identity | CSI mounts as files under `/mnt/secrets` (not env vars: env vars leak into crash dumps, `docker inspect`, child processes) | Versioned secret; CSI re-syncs every 2 min; app reads the file per use (or restarts via a reloader). Session key uses **two active keys** during rotation so sessions don't drop |
| 7 | **TLS certificate + private key** | Key Vault *certificate* | Application Gateway's managed identity | Gateway reads the **versionless** secret id, so renewals are picked up automatically | Auto-renewal via a Key Vault-integrated CA, alert at 30 days to expiry |
| 8 | **Terraform state** | Storage account, Entra-only, versioned, locked. State deliberately holds **no secret values** (Terraform never creates secrets) | only the stack's own pipeline identity (+ read-only PR plan) | n/a | n/a |
| 9 | **Azure Files (partner file store)** | No storage key used; private endpoint + NFS (network-based access) | pods in the SFTP namespace | NFS mount over the private network | n/a |
| 10 | **Human admin access** | Entra ID (MFA, Conditional Access); privileged roles via **PIM** (time-boxed); 2 break-glass accounts, credentials offline | named groups | n/a | PIM activation expires; break-glass tested twice a year |

Result: of ten "secret-shaped" things, **five need no secret at all**, and the rest live in one audited place.

## How the application proves who it is (workload identity)

```
1. Pod starts with ServiceAccount "ubsend-web" and label azure.workload.identity/use=true
2. AKS injects a projected token: short-lived JWT signed by the CLUSTER's OIDC issuer
   (sub = system:serviceaccount:ubsend-web:ubsend-web)
3. App/CSI driver sends it to Entra ID:  "I hold a token from issuer X for subject Y"
4. Entra ID checks the managed identity's FEDERATED CREDENTIAL:
       issuer  = this cluster's OIDC URL      (modules/app_identity)
       subject = exactly that namespace/serviceaccount
   -> match: returns an Azure access token for the identity;  no match: denied
5. Token is used against Key Vault / SQL. Azure RBAC decides what it may do.
```

Why this is strong: nothing is stored anywhere (a copied manifest or image contains no credential); a stolen
token expires in about an hour and only works for that issuer+subject; one identity per workload (web, batch, sftp)
so a compromised web pod cannot read SFTP host keys; and `Key Vault Secrets User` is *read-only*.

## Keeping secrets out of code, images and logs

| Where | Control |
|---|---|
| **Code / Git history** | gitleaks runs on every PR (blocks merge); `.gitignore` for `.env`, `*.key`, `*.pem`, `*.tfvars`; Terraform never creates secrets, so none appear in `.tf` or state |
| **Container images** | Secrets are **not** a build input (the original design fetched secrets during the build, which bakes them into layers/logs). Image holds code only; Trivy scans it; `.dockerignore` excludes `.env`/secrets; shell-less, non-root runtime |
| **Pipeline logs** | There are no secrets in the pipeline to print: identity is OIDC, config is non-secret variables. Defence in depth: workflows run with read-only default permissions; third-party actions are version-pinned and Dependabot-updated |
| **Runtime** | Files in tmpfs, not env vars; `readOnlyRootFilesystem`; apps log JSON and must never log connection strings (part of the platform contract in `app/README.md`) |
| **At rest / in transit** | TLS 1.2+ everywhere; SQL TDE (default); Key Vault purge-protected; private endpoints, no public data plane |
| **Detection** | Key Vault `AuditEvent` logs -> Log Analytics (who read which secret, when); alert on reads from unknown identities; Defender for Cloud recommended |

## Rotating a secret (runbook)

1. **Create a new version** in Key Vault (a secret officer, PIM-activated; or the integrated CA for certs). Old version stays valid.
2. **Distribution is automatic**: the CSI driver re-reads every 2 minutes. If the app caches the value, a rollout (`kubectl rollout restart`, or Reloader) picks it up. Because rollouts have `maxUnavailable: 0`, **no downtime**.
3. **Verify** via the readiness probe and a canary request; watch error rate.
4. **Disable the old version** after the overlap window (one session lifetime); delete after a retention period.
5. **If it was compromised**: skip the overlap, disable the old version immediately, review `AuditEvent` logs for the exposure window, rotate dependents.
6. Identities need **no** rotation. To revoke one: delete its federated credential (instant) or its role assignment.

## Security posture summary (defence in depth)

* **Edge:** WAF v2 (OWASP rules, bot rules, per-client rate limit), TLS 1.2+, DDoS basic; SFTP only through the firewall DNAT with a partner-IP allow-list (once known).
* **Network:** private AKS API, private endpoints for SQL/Key Vault, NSGs on every subnet, forced egress through the firewall with an FQDN allow-list, test <-> prod isolation, Cilium NetworkPolicies (default deny).
* **Identity:** Entra-only SQL, Azure-RBAC Kubernetes authorisation, local accounts disabled, OIDC everywhere, PIM, least-privilege role assignments (even the pipeline may only hand out `AcrPull`).
* **Workload:** Pod Security Admission `restricted` for the web namespace, non-root, read-only root filesystem, all capabilities dropped, seccomp, no service-account token mounted unless needed.
* **Supply chain:** one image built once, scanned, SBOM + provenance, deployed by digest, base images auto-updated.
* **Governance:** EU-only Azure Policy, delete locks on state, soft-delete + purge-protection on Key Vault, `prevent_destroy` on the database.
