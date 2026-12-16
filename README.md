# UBsend - Azure migration: proposed platform (Terry Manzi)

Cloud Engineer case study. Plan UBsend's move from five VMs in one datacentre to a secure, resilient,
EU-only platform on **Microsoft Azure**, running the web app on **Kubernetes**, with **Terraform** as IaC.

| Part of the brief          | Where                                                                                                             |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| 1. Target architecture     | [this README](#1-target-architecture) · [diagram](#diagram)                                                       |
| 2. Environment setup + IaC | [docs/environment-setup.md](docs/environment-setup.md) · `bootstrap/`, `modules/`, `environments/`                |
| 3. Kubernetes deployment   | [app/](app/) · [k8s/](k8s/)                                                                                       |
| 4. Git workflow + CI/CD    | [docs/git-workflow.md](docs/git-workflow.md) · `.github/`                                                         |
| 5. Secrets and security    | [docs/secrets-and-security.md](docs/secrets-and-security.md)                                                      |
| 6. Operations + go-live    | [docs/operations-and-golive.md](docs/operations-and-golive.md) · [short version below](#6-operations-and-go-live) |

---

## 1. Target architecture

### Diagram

The original hand-drawn diagram is kept as [UBsend New Az Cloud Proposed Setup (Terry).png](<./UBsend%20Proposed%20Architecture%20Solution%20(Terry).png>).\_

### Description (the job first, then the product, then why not the alternative)

Customers reach the site through a filtering web entry; partners keep using SFTP exactly as today; both land in a
private Kubernetes cluster that talks to a private managed database. Two identical-shaped environments (test,
prod) hang off a shared hub network, each in its own Azure subscription.

| Job                                                                                         | Product                                                                               | Why this, and not the alternative                                                                                                                                                                                                                     |
| ------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Public web entry **with filtering** (TLS, attack blocking, rate limiting, autoscale for 5x) | **Application Gateway WAF_v2**                                                        | Azure Load Balancer is Layer 4: no TLS offload, no WAF. Front Door Premium is excellent (global, CDN) but private-link-to-AKS adds complexity for a single-region need - revisit for multi-region.                                                    |
| Partner file-exchange entry (**unchanged for partners**)                                    | **Azure Firewall DNAT -> OpenSSH pods**                                               | Keeps host name, port, usernames, SSH keys _and host keys_. Managed Blob-SFTP changes the user name format and host, so all ~40 partners would have to reconfigure. A SFTP VM re-creates today's patching/SPOF problem.                               |
| Inspect and **control all outbound traffic**; isolate test from prod                        | **Azure Firewall (Standard)** in the **hub**                                          | NSGs cannot filter by FQDN; NAT gateway does not filter at all; a third-party appliance adds an OS to patch.                                                                                                                                          |
| Private link to the **old datacentre** (needed for migration)                               | **VPN gateway** (site-to-site)                                                        | ExpressRoute has long lead times and cost; overkill for a 6-month migration.                                                                                                                                                                          |
| Run the web app in **containers on Kubernetes**, scale 5x                                   | **AKS** (private API, 3 zones, autoscaling pools)                                     | Brief requires Kubernetes. Container Apps is simpler but not Kubernetes; staying on VMs is the status quo.                                                                                                                                            |
| **Managed relational database** (400 GB, SQL Server today)                                  | **Azure SQL Database** (zone-redundant, failover group)                               | Same engine -> migration, not rewrite. PostgreSQL would need schema/T-SQL/ORM conversion (not feasible in 6 months/1 h downtime). SQL Managed Instance is the fallback if the app uses SQL Agent/cross-DB/CLR. SQL on a VM keeps the patching burden. |
| Partner **file storage** shared by SFTP and the nightly batch                               | **Azure Files NFS (Premium ZRS)**                                                     | Zone-redundant, shared (RWX) and POSIX-capable (chroot). Managed disks are single-attach; Blob NFS lacks the same file semantics.                                                                                                                     |
| **Secrets**                                                                                 | **Key Vault** (RBAC, private endpoint, purge-protected)                               | Kubernetes Secrets are only base64; HashiCorp Vault is another system to run and secure.                                                                                                                                                              |
| **Workload identity** (pods prove who they are)                                             | **Entra workload identity** (OIDC federation)                                         | Removes passwords entirely; the older pod-identity add-on is deprecated.                                                                                                                                                                              |
| Container **registry**                                                                      | **ACR Premium** (zone-redundant, geo-replicated)                                      | Private-link, geo-replication and Entra RBAC in the same tenant; Docker Hub/GHCR sit outside Azure. One registry, promote by **digest**.                                                                                                              |
| In-cluster routing                                                                          | **AKS app-routing NGINX** (managed), internal LB                                      | AGIC couples the gateway to the cluster; a service mesh is overkill for one app.                                                                                                                                                                      |
| **Infrastructure as code**                                                                  | **Terraform**                                                                         | Plan-before-apply review, first-class Azure support, portable skill. Bicep is equally valid but Azure-only; Pulumi adds a second runtime.                                                                                                             |
| **CI/CD**                                                                                   | **GitHub Actions**                                                                    | Code is on GitHub; native OIDC federation and environment approvals.                                                                                                                                                                                  |
| **Monitoring** (find outages before customers)                                              | **Azure Monitor** (Log Analytics, App Insights availability test, managed Prometheus) | Managed, already in Azure; self-hosted Prometheus/Grafana is more to operate; Datadog adds cost and data leaves Azure.                                                                                                                                |
| Deploy config per environment                                                               | **Kustomize** (base + overlays)                                                       | One app, two environments: overlays are enough; Helm's templating isn't needed.                                                                                                                                                                       |
| Account separation + EU guard-rail                                                          | **3 subscriptions** + **Azure Policy (allowed locations)**                            | A subscription is the strongest blast-radius boundary; policy _enforces_ EU-only rather than promising it.                                                                                                                                            |

**Requirement -> how it is met**

| Requirement                        | Design response                                                                                                                                                      |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| EU data only                       | Region North Europe (DR: West Europe) and an Azure Policy that _rejects_ non-EU regions                                                                              |
| Kubernetes, separate test and prod | AKS per environment, separate subscription + spoke VNet + database + Key Vault                                                                                       |
| 5x traffic Nov-Dec                 | HPA (seconds) -> node autoscaler (minutes) -> floor pre-raised in October (`k8s/components/peak-season`); WAF autoscale; quota requested early; load test to confirm |
| RPO <= 15 min / RTO <= 2 h         | Zone-redundant SQL (RPO 0) + PITR + failover group (RPO ~5 s); stateless cluster rebuilt from IaC; ZRS files; rehearsed runbook                                      |
| Partners change nothing            | Same host name/users/keys/host keys; DNS repoint; old server kept as read-only mirror                                                                                |
| <= 1 h go-live downtime, at night  | Continuous DB replication + file mirror beforehand; rehearsed cutover; abort at T+40                                                                                 |
| Nothing exists yet                 | Bootstrap layer creates accounts' guard-rails, state, pipeline identities first                                                                                      |

### Assumptions (everything I had to guess)

1. **App stack:** the IIS/Windows app is (or can be) **ASP.NET Core**, running in a Linux container. _If it is classic .NET Framework it needs Windows containers + a Windows node pool_ - the first question below.
2. **Traffic:** ~6 web pods at normal load (2 per zone) -> ~30 at 5x. A load test replaces this guess.
3. **Database:** compatible with Azure SQL Database (no SQL Agent / CLR / cross-DB); roughly 8 vCPU today, growth to ~500 GB.
4. **Partners:** ~40 connect with **SSH keys** from known IPs; the SFTP host name is a DNS name UBsend controls; partner files can be re-sent within an hour if lost.
5. **Batch:** the nightly job can run in a Linux container and authenticate to SQL with Entra ID; runs ~01:00 Europe/Amsterdam.
6. **DNS/TLS:** UBsend controls the customer-facing domain and can supply a certificate.
7. **Source code** is on GitHub; the team is small (2-5 engineers); someone can be on call.
8. **Contract** with the datacentre runs 6 more months; the old VMs remain available as a rollback target.
9. **Availability target** 99.9 % monthly (not specified in the brief).
10. **Budget** allows a firewall + VPN gateway + zone redundancy; if not, collapse the hub (see ASSESSMENT).
11. **Regions:** North Europe primary, West Europe (its EU pair) for DR.
12. **Tooling:** Terraform, GitHub, Azure CLI; engineers have Entra accounts with MFA.

### What I would ask UBsend before starting

1. Is the app **.NET Core or .NET Framework**? Any Windows-only dependencies (COM, GAC, registry, IIS modules, Windows auth)?
2. Which **SQL Server version/edition**, and does it use **SQL Agent jobs, linked servers, cross-DB queries, CLR, replication**? Real CPU/IO/peak sizes?
3. **Baseline traffic** (requests/s, concurrent users, last November's peak) and the slowest acceptable page?
4. What does **"lose at most 15 minutes"** cover - only the database, or also partner files in flight? What is the business cost of an hour of downtime?
5. Do partners authenticate with **keys or passwords**, do they **allow-list our IP**, and how many files/GB per night?
6. What does the **nightly batch** do exactly: duration, idempotent/restartable, what it needs to reach?
7. **Where is DNS** managed, what is the TTL, who issues certificates?
8. **Budget** and who approves cost; reservations acceptable?
9. **Who operates** it afterwards (on-call, skills, ITSM tool)? Existing identity provider/SSO?
10. **Old datacentre**: VPN-capable device, address ranges (overlap check), how long can it stay on after go-live?
11. Which **maintenance windows** and **blackout dates** apply?

---

## 2. Environment setup and infrastructure as code

Order of operations (and why): accounts -> guard-rails -> state storage -> pipeline identities -> hand-over ->
hub -> test -> prod -> cluster layer -> app pipeline. Full reasoning, network design and manual steps:
**[docs/environment-setup.md](docs/environment-setup.md)**.

```
bootstrap/        run once: state storage, OIDC identities, EU-only policy
modules/          hub, spoke, aks, sql, keyvault, acr, appgw, monitoring, alerts, ... and `environment`
environments/     platform (hub + registry), test, prod  - thin roots that call modules
```

`test` and `prod` call the **same `environment` module** with different sizes, so test is a faithful rehearsal of prod.

## 3. Kubernetes deployment

- **Image:** [app/Dockerfile](app/Dockerfile) - multi-stage, non-root, shell-less, no secrets. The platform
  contract the app must meet is in [app/README.md](app/README.md).
- **Manifests:** [k8s/base](k8s/base) + [k8s/overlays/{test,prod}](k8s/overlays) (Kustomize);
  cluster-scoped objects separated in [k8s/cluster](k8s/cluster); [SFTP + batch](k8s/sftp/sftp.yaml).
- **Health checks:** `startupProbe` (cold start), `readinessProbe` `/healthz/ready` (gates traffic, checks dependencies),
  `livenessProbe` `/healthz/live` (restarts a hung process; deliberately _not_ dependent on the database).
- **Scaling to 5x:** HPA on CPU 60 % (min 6, max 30 in prod) -> cluster autoscaler (apps pool 3-18 nodes across 3
  zones) -> `peak-season` component raises the floor to 12 in October; zone topology-spread + PodDisruptionBudget keep it
  available during node loss/upgrades; WAF autoscales too. Rolling updates use `maxUnavailable: 0`.
- **Hardening:** Pod Security `restricted`, read-only root filesystem, all capabilities dropped, seccomp, default-deny
  NetworkPolicies.

## 4. Git workflow and CI/CD

Trunk-based: short-lived branches -> PR -> protected `main` (1 approval + code owners, required checks, signed
commits, linear history). Pipeline: **validate -> build once -> deploy test -> approval -> deploy the same digest to
prod**, with auto-rollback. All Azure access uses **OIDC federation - no stored cloud credentials**.
Details, rules and setup checklist: **[docs/git-workflow.md](docs/git-workflow.md)**; workflows in [.github/workflows](.github/workflows).

## 5. Secrets and security

The best secret is the one that does not exist: **no database password** (Entra-only SQL + managed identity),
**no pipeline secret** (OIDC), no registry password. The rest (SFTP host keys, app secrets, TLS cert) live in Key
Vault and reach the pod as in-memory files via workload identity - never in code, images or logs. Full inventory
(where / who / how / rotation), the identity handshake and the rotation runbook:
**[docs/secrets-and-security.md](docs/secrets-and-security.md)**.

## 6. Operations and go-live

- **Monitor:** a synthetic availability test (customer's view) pages on failure; plus WAF/AKS/SQL/batch alerts, logs and
  Prometheus metrics. **Back up:** SQL PITR 35 d + long-term retention + failover group; ZRS Files + snapshots; everything
  else is code. **Patch:** AKS/node auto-upgrade in a Sunday window, weekly image rebuilds via Dependabot, PaaS by
  Microsoft; no VM is patched by hand. Details: [docs/operations-and-golive.md](docs/operations-and-golive.md).

**Go-live (half-page version).** _Weeks before:_ VPN to the old datacentre; Azure DMS replicates the SQL database
continuously (old server stays authoritative and untouched); SFTP tree mirrored to Azure Files with the _same_
users, keys and host keys; whole cutover rehearsed twice in test; DNS TTL lowered to 60 s; partners told the
hostname is unchanged.
_Night (budget 60 min):_ T+0 maintenance page, stop old web + SFTP -> T+5 final sync, DMS lag 0, cut over ->
T+15 validate counts/checksums -> T+20 start the app on the new DB and smoke-test through the WAF -> T+30 **go/no-go**
-> T+35 flip DNS (web + SFTP) -> T+45 watch -> T+60 declare done.
_Switch back when:_ anything fails **before DNS flip** (free - the old database was never modified); validation not
clean or go/no-go not green by **T+40** (hard abort, protects the 1-hour cap); a revert is still possible for ~15 min after
the flip. Once customers have written to Azure we **roll forward** (restore from PITR) rather than lose data. The old
datacentre stays up read-only for 2 weeks.

---

## How to check it (no Azure account needed)

```bash
# Terraform: syntax + provider schema, all four stacks
for d in bootstrap environments/platform environments/test environments/prod; do
  (cd "$d" && terraform init -backend=false -input=false && terraform validate)
done
terraform fmt -check -recursive .

# Kubernetes: render and schema-check both environments
kubectl kustomize k8s/overlays/prod | kubeconform -strict -ignore-missing-schemas -kubernetes-version 1.31.0 -summary -

# Dockerfiles / workflows / misconfigurations (Docker required)
docker run --rm -i hadolint/hadolint < app/Dockerfile
docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest
docker run --rm -v "$PWD:/repo" -w /repo aquasec/trivy:latest config --ignorefile .trivyignore --skip-dirs bootstrap,modules,environments .
```

## If I had more time

Apply to a free subscription and fix what Azure rejects; load-test to prove 5x; assess the real database (SQL DB vs
MI); pre-build or rehearse the West-Europe DR; Backup policy for the file share;
Grafana + Prometheus alert rules; image signing + admission policy; IaC tests (tflint/checkov/terraform test); cost model.
Full prioritised list: [docs/ASSESSMENT.md](docs/ASSESSMENT.md#5-what-is-still-missing-for-production-honest-list).

## Outside help (required disclosure)

- **This `dev` refactor:** produced with **AI assistance (Claude Code)** - reviewing the submission against the
  brief, drafting and validating the Terraform, Kubernetes manifests, Dockerfiles, GitHub workflows, documents and diagram.
  Tools were used to _check_ the output (terraform validate, kubeconform, hadolint, Trivy, actionlint); nothing was deployed.
