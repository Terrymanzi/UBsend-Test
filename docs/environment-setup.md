# Part 2 - Environment setup and infrastructure as code

> Starting point: an empty Azure tenant. No subscriptions' worth of anything exists: no networks, no pipeline
> identities, no state storage.

## The order, and why that order

Every step exists because the next step cannot work without it. The rule behind the order:
**build the safety net first, then build things, and take humans out of the loop as early as possible.**

| # | Step | Done by | Why it is here |
|---|---|---|---|
| 0 | **Break-glass + baseline**: 2 emergency Entra accounts (offline credentials, MFA/Conditional-Access exempt but alert-on-use); an Entra group per role (`sql-admins`, `secret-officers`, `operators`). | Human (Owner) | If the pipeline or SSO breaks, there must still be a way in. Groups, not individuals, so access is granted by membership and reviewed in one place. |
| 1 | **Account separation**: one management group, **three subscriptions** - `platform` (hub, registry, state), `test`, `prod`. | Human | A subscription is Azure's strongest boundary for blast radius, RBAC, quota, budget and policy. A mistake or compromise in `test` cannot touch `prod` data. Separate billing also shows what each environment costs. |
| 2 | **Guard-rails**: Azure Policy *Allowed locations* = North Europe + West Europe (+ `global` for DNS). | `bootstrap/` | The "all data stays in the EU" requirement becomes **enforced**, not a promise: creating a resource in the US is rejected by Azure itself. It is applied before anything is built so it can never be violated. |
| 3 | **State storage**: storage account (GZRS, versioning, soft delete, **shared keys disabled**, delete lock), one container per stack. | `bootstrap/` (local state first) | Terraform needs somewhere to record what it built *before* it builds anything. Keys are disabled so only Entra identities can read state (state can contain sensitive values). One container per stack means the `test` pipeline cannot read or corrupt `prod` state. Then `terraform init -migrate-state` moves bootstrap's own state in. |
| 4 | **Pipeline identities**: user-assigned managed identities with **OIDC federation to GitHub** - one per stack for Terraform, one read-only for PR plans, one build identity (push images from `main` only), one deploy identity per environment. | `bootstrap/` | After this step **no human needs write access** to prod and **no secret exists** to steal. Each identity can only do its own job (e.g. the deploy identity can only deploy to its own cluster's two namespaces). The federated credential is bound to a GitHub *environment*, so only a job that passed that environment's approval rule can get a token. |
| 5 | **Hand-over**: remove standing Owner rights; humans use PIM (time-boxed activation). From here on, changes are PRs. | Human | This is what ends "changes are made by hand over remote desktop". |
| 6 | **Platform stack** (`environments/platform`): hub VNet, Azure Firewall, VPN gateway, container registry, platform logs. | Pipeline | Spokes need the hub to exist (firewall IP for their default route, VNet to peer with, registry to pull from). It also owns the cross-stack permissions (spokes may peer with the hub and assign *only* `AcrPull`). |
| 7 | **Test stack** (`environments/test`): spoke VNet, AKS, SQL, Key Vault, WAF, monitoring. | Pipeline | Built before prod so every mistake in the IaC, the manifests and later the go-live runbook is found where it is harmless. |
| 8 | **Prod stack** (`environments/prod`): same module, bigger numbers. | Pipeline, after **approval** | Same code, so prod is a proven recipe, not a first attempt. |
| 9 | **Cluster layer** (`k8s/cluster/`): namespaces, storage class, ingress controller. | Pipeline (infra identity) | Cluster-scoped objects need cluster-admin; the app deploy identity deliberately does not have it. |
| 10 | **Application pipeline** takes over (`app-ci-cd.yml`). | Pipeline | Everything it needs now exists. |

## Network design (hub and spoke)

```
                      platform subscription                  test subscription          prod subscription
 Internet ──────────────────────────────────────────         ───────────────────        ───────────────────
                      HUB 10.0.0.0/22                         SPOKE 10.20.0.0/16         SPOKE 10.30.0.0/16
 Partners ─SFTP:22─►  Azure Firewall  ◄──── peering ─────────► snet-aks   /23             snet-aks   /23
 (DNAT)               VPN gateway ◄── S2S VPN ── old DC       snet-appgw  /24 (WAF)      snet-appgw  /24 (WAF)
                      (Bastion, optional)                     snet-pe     /26            snet-pe     /26
 Customers ──HTTPS──────────────────────────────────────────► WAF (public)                WAF (public)
```

* **Why hub and spoke:** one place (the hub) to inspect/log all egress and the only inbound path that is not the
  web WAF (partner SFTP), one place to terminate the VPN to the old datacentre, and separate spokes so test and
  prod are *network-isolated* (the firewall explicitly denies spoke-to-spoke).
* **Why a spoke per environment** (the original design put three AKS clusters in one spoke and shared one
  database): environments must not be able to reach each other's data.
* **Egress control:** the AKS subnet's only default route is `0.0.0.0/0 -> firewall`. The firewall allows an
  FQDN list (AKS tag, registry, Entra ID, Azure Monitor) and nothing else. A compromised pod cannot phone home.
* **Private endpoints:** SQL and Key Vault have *no public endpoint*. DNS resolves their normal names to private IPs.
* **Address plan:** non-overlapping `/16`s, none overlapping the old datacentre (to confirm with UBsend) so the VPN
  and later any merger of networks never needs re-IPing.
* **Pods use an overlay network** (`10.x` space is not consumed by pods), so scaling 5x never exhausts the subnet.

## The Infrastructure as Code

Tool: **Terraform** (declarative, Azure provider is first-class, plan-before-apply review, large hiring pool).
Alternatives considered: *Bicep* (Azure-only, equally good, but locks the skill to one cloud); *Pulumi* (real
languages, but a second thing to learn/operate); portal/CLI scripts (not reviewable, not repeatable - the very
problem being solved).

```
bootstrap/                 run once, local state -> state storage, OIDC identities, EU policy
modules/
  hub/        spoke/       networks: firewall + VPN + rules | VNet, subnets, NSGs, UDR, peering
  aks/                     private cluster, zones, autoscaling pools, workload identity, RBAC
  sql/ keyvault/ acr/      data + secrets + registry (private, Entra-only, recoverable)
  appgw/ monitoring/ alerts/ app_identity/ private_endpoint/
  environment/             composes a whole environment: test and prod both call THIS
environments/
  platform/  test/  prod/  thin roots: backend, provider, sizing only
```

Conventions: one remote state per stack; providers pinned (`~> 4.0`); no secret values ever in `.tf`/tfvars;
`prevent_destroy` on the database; role assignments are least-privilege and scoped to the narrowest resource.

### Running it

```bash
# 0. validate everything offline (what CI does):  no Azure account needed
for d in bootstrap environments/platform environments/test environments/prod; do
  (cd $d && terraform init -backend=false && terraform validate)
done

# 1. bootstrap (human, once)
cd bootstrap
cp terraform.tfvars.example terraform.tfvars   # fill in 3 subscription ids, repo, unique storage name
az login && terraform init && terraform apply
terraform output github_variables               # -> GitHub repository/environment variables (IDs only)
#   uncomment the backend block in versions.tf, then:  terraform init -migrate-state

# 2-4. everything else is applied by the infra workflow on merge to main (platform -> test -> prod).
#      To do it by hand the first time:  terraform init -backend-config=backend.hcl && terraform apply
```

### Manual steps that cannot be IaC (and why)

1. **TLS certificate -> Key Vault** (first apply uses `web_entry_enabled = false`, then upload, then apply again). Done from inside the VNet because Key Vault is private.
2. **SQL users for the managed identities** - `scripts/sql-grant-managed-identities.sql` (data-plane operation).
3. **Secret values** (session key, SMTP, SFTP host keys) - set by a secret officer, never by Terraform, so they never enter state.
4. **GitHub**: create environments `test`, `production` (required reviewers), `infra-platform|test|prod`; paste the variables; import `.github/rulesets/main-protection.json`.
5. **VPN local gateway + connection** - needs the old datacentre's device details.
6. **vCPU quota** in North Europe: ceiling is 18 x `D4ds_v5` = 72 vCPU (+ system pool). Quota requests take days and are the classic reason a peak-season scale-out silently fails: request it in September.
