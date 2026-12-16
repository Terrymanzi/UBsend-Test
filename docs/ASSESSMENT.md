# Assessment of the original submission, and what changed on `dev`

> **Read this first.** It is an honest review written to help you defend the work. The scores are *my reading* of
> the brief, not the company's marking. Where something was changed, the reason is given so you can explain it
> in the follow-up session. Where I am not certain, I say so.

## 1. Scorecard (original submission vs. the six required parts)

| # | Required part | Original submission | Rating | What was missing |
|---|---|---|---|---|
| 1 | Target architecture (+ assumptions, questions) | Clear diagram, sensible instincts (Azure, hub-spoke, AKS, managed data, Key Vault, monitoring) | **Partial** | Wrong DB engine for the brief, no WAF / L7 entry, no RPO/RTO or 5x numbers, no partner-SFTP story, no per-component "why not the alternative", only 2 questions asked |
| 2 | Environment setup + IaC (network, cluster) | Terraform chosen, a 3-module sketch | **Weak** | Code did not `validate` (typos), empty env files, no variables/outputs, no state backend, no hub/spoke/peering/firewall in code, **no explanation of the order** (accounts -> state -> identity -> network) |
| 3 | Kubernetes deployment (image, manifests, health, scaling) | Prose only ("probes, auto-scaling enabled") | **Missing** | No Dockerfile, no manifests, no probes, no HPA, no scaling numbers |
| 4 | Git workflow + CI/CD (validate, build once, test, approve, no long-lived creds) | Boxes in a diagram + 5 lines in README | **Weak** | No pipeline file; "review from ALL engineers" is unworkable; three long-lived branches fight "build once"; two CI products named; two registries break "same build to prod" |
| 5 | Secrets and security | Key Vault + "OpenID" in the diagram | **Weak** | No secret inventory; secrets fetched at **build time** (anti-pattern); no workload identity story; no rotation |
| 6 | Operations + go-live | - | **Missing** | No monitoring plan, backups, patching, migration plan or rollback criteria |
| - | Outside-help disclosure (required by the brief) | - | **Missing** | Must state AI use and for which parts |

The pattern: **good architectural taste, delivered at about 30 % of the scope** (likely a time-box issue: the brief
says "if you run out of time, write down what you would do next - that counts too"; a "next steps" section would
have earned credit). Everything below closes those gaps.

## 2. The findings that matter most (ranked)

### Critical - a reviewer will challenge these

| # | Finding | Why it matters | Fix applied |
|---|---|---|---|
| C1 | **PostgreSQL chosen; the source is SQL Server** | Switching engines means converting schema, T-SQL, stored procedures and the ORM - an application rewrite - plus a data conversion that cannot be done in a 1-hour window. It also contradicts "make a *migration*, not a rewrite" within 6 months. | **Azure SQL Database** (same engine, T-SQL unchanged), Entra-only, zone-redundant, failover group. Managed Instance named as the fallback if the compatibility assessment finds instance-level features. |
| C2 | **Customers enter through an "Azure Load Balancer"** (L4) | No TLS termination, no WAF, no filtering - the brief's own example is "web traffic entry *with filtering*". Partners were routed through the *same* LB. | **Application Gateway WAF_v2** for customers; **partners use a separate path** (firewall DNAT -> SFTP internal LB). |
| C3 | **No RPO/RTO design** | RPO 15 min / RTO 2 h are headline requirements. Nightly backups (today) give an RPO of up to 24 h. "Region and AZ redundancy" was claimed without mechanism. | Zone-redundant SQL (RPO 0 in-region) + PITR + failover group to West Europe (RPO ~5 s) + rebuild-from-IaC runbook; numbers in `operations-and-golive.md`. |
| C4 | **"Partners must not change anything" not addressed** | This is the hardest requirement. Anything that changes host name, user name, host key or port forces 40 companies to act. | OpenSSH in AKS keeps usernames/uids/keys **and host keys**; DNS repoint; managed Blob-SFTP rejected *because* it changes user names. Open question: partners that allow-list IPs. |
| C5 | **No go-live / rollback plan** | Entire required deliverable absent. | Runbook with timings, abort rule at T+40, last cheap rollback point, roll-forward rule after customer writes. |
| C6 | **App assumed to be Node + React** | The brief says Windows servers running **IIS**. A Node assumption looks like it was not read from the brief. | Assumption changed to ASP.NET Core in a Linux container, with the **Windows-container alternative** raised as question #1 for UBsend. |
| C7 | **Terraform did not validate** and env files were empty | `azurem_container_registry`, `azure_virtual_network`, `azurem_virtual_network.vnet`, `ask_subnet_prefix`; empty `dev`/`prod`; hard-coded `<subscription_ID>`; unused `azapi`; `prevent_deletion_if_contains_resources = false` (turns off a safety net). | Rewritten; all four stacks pass `terraform validate`. |

### Important - good answers exist, but you need them ready

| # | Finding | Fix |
|---|---|---|
| I1 | **No account separation** (everything implicitly in one subscription; test/dev/prod clusters in **one** spoke VNet and **one shared database**) | Three subscriptions; one spoke per environment; firewall denies spoke-to-spoke; database per environment. |
| I2 | **Three environments (dev/staging/prod)** when the brief asks for **test and production** | Two environments. Third cluster = double the cost for no requirement. "Dev" is a laptop / ephemeral namespace. |
| I3 | **Build-time secrets** ("images built using Key Vault key retrieval") | Secrets are runtime-only via workload identity; the image contains no secrets. |
| I4 | **Two registries** (test build / production publish) | One registry, promote the **digest**. |
| I5 | **Key Vault drawn inside the CI/CD box** | KV belongs to the environment; the *pod* reads it, not the pipeline. |
| I6 | **Bastion with nothing to bastion to** (AKS nodes are never SSH'd) | Kept as an optional module, off by default; admin via `az aks command invoke`. Honest: re-enable with a jump host. |
| I7 | **Two CI products named** (GitHub Actions *and* Azure Pipelines) | GitHub Actions only (code is on GitHub; native OIDC). |
| I8 | **"Reviews from all engineers"**, 3 long-lived branches, pipeline "on merge to main" yet deploying dev/staging | Trunk-based, 1 approval + CODEOWNERS, ruleset as code, environments instead of branches. |
| I9 | **No 5x scaling numbers** | Three layers (HPA, node autoscaler, pre-scale in October), explicit baseline and ceiling, **vCPU quota** called out. |
| I10 | **Monitoring listed but nothing alerts** | Synthetic availability test + 5 alerts in code; this is what stops "customers report outages first". |
| I11 | **No Part-2 ordering explanation** | `docs/environment-setup.md`. |

### Statements to correct before the interview (credibility risks)

These are small, but an interviewer who knows Azure/Kubernetes will notice:

* *"I will use kubectl **and kubelet** to manage kubernetes"* - **kubelet is the node agent**, not a management tool. Say: `kubectl` (plus `az aks command invoke` for a private cluster) and Terraform/GitOps.
* *"2 or 3 availability zones ... to meet the **data location** requirement"* - zones give **availability**; **residency** comes from the **region** (North Europe) and is enforced by **Azure Policy**. Don't conflate them.
* *"managed perks like data replication using region and availability zone redundancy"* - replication across regions is not automatic; it is an explicit feature (failover group / read replica / geo-backup).
* *"cut down uptime and deployment times"* (about Terraform) - unclear; say: repeatability, review before apply, drift detection, no console changes.
* Typos in the diagram/README (`Promethius`, `manaul`, `analyside`, `monolinth`, `STFP`): fix them; they read as carelessness.

## 3. What the new design does (one paragraph to memorise)

> Customers reach a **WAF** (Application Gateway) that forwards to an **internal ingress** of a **private,
> zone-redundant AKS** cluster; pods authenticate with **workload identity** to a **private, Entra-only Azure
> SQL** database and **Key Vault** - no passwords exist. Partners keep using the same SFTP host name, users and
> keys, served by OpenSSH pods behind the **hub firewall's DNAT**. A **hub-and-spoke** network gives one place to
> inspect egress and isolates **test** from **prod**, each in its **own subscription**, built from the **same
> Terraform module**. **GitHub Actions** builds one image, scans it, deploys the same **digest** to test and, after
> **approval**, to prod, using **OIDC** instead of stored credentials. Region-level resilience comes from a SQL
> **failover group** in West Europe; recovery is rehearsed, not assumed.

## 4. Change log (what is on this branch)

| Area | Before | After |
|---|---|---|
| `README.md` | Assumptions list | Structured against the six required parts, with tool-by-tool "why", assumptions, questions, go-live summary, AI disclosure |
| Terraform | 3 broken modules, 2 empty env files | `bootstrap/`, 12 modules, 3 stacks; **all validate**; formatted |
| Network | one VNet + one subnet | Hub (Firewall, VPN, optional Bastion) + spoke per env, NSGs, UDR, peering, private endpoints, EU-only policy |
| Cluster | single system pool, SystemAssigned, public | Private, 3 zones, system + autoscaled apps pools, Entra RBAC, local accounts off, workload identity, Cilium, managed upgrades |
| Data | PostgreSQL (assumed) | Azure SQL Database + failover group, PITR/LTR |
| Kubernetes | none | `app/Dockerfile`, Kustomize base + overlays, probes, HPA, PDB, topology spread, NetworkPolicies, SFTP + batch |
| CI/CD | diagram | 4 GitHub workflows, OIDC, build-once/promote-digest, approvals, auto-rollback, ruleset, CODEOWNERS, Dependabot |
| Secrets | none | inventory, runtime delivery, rotation runbook |
| Ops / go-live | none | monitoring + alerts, backup/RPO/RTO table, patching model, go-live runbook with rollback rules |
| Diagram | PNG only | `docs/architecture.mmd` (renders on GitHub) + `docs/architecture.drawio` |

### What was validated, and how

| Check | Tool | Result |
|---|---|---|
| Terraform syntax + provider schema | `terraform validate` (azurerm 4.x) on bootstrap + 3 stacks | **pass** |
| Terraform formatting | `terraform fmt -check` | pass |
| Kubernetes manifests (test + prod + cluster layer) | `kubectl kustomize` + kubeconform (K8s 1.31) | **valid**; the 3 CRD objects are skipped (no bundled schema) |
| Dockerfiles | hadolint | pass |
| Security misconfiguration | Trivy config | pass, with **2 documented exceptions** (sshd needs root; see `.trivyignore`) |
| GitHub workflows | actionlint | pass |
| Mermaid / drawio | structure check only | **not rendered** - open the drawio in diagrams.net and eyeball the layout |

## 5. What is still missing for production (honest list)

**Nothing here has been deployed.** `terraform validate` proves the code is well-formed against the provider's
schema; it does **not** prove it plans or applies cleanly, that firewall rules are complete, or that the
application runs. Treat the following as the true remaining work, highest risk first:

1. **Apply `bootstrap` + `test` in a real (free-credit) subscription** and fix what the cloud rejects. Specific things I am *least* sure of: `az aks command invoke` working with namespace-scoped RBAC Writer; the CSI `Premium_ZRS` NFS + private-endpoint class behind a UDR/firewall; completeness of the AKS egress allow-list for your region; the `NginxIngressController` CRD fields; `default_nginx_controller = "None"`; the managed-Prometheus rule association; SQL failover group while the secondary has no private endpoint.
2. **Load test to prove 5x** (k6/Azure Load Testing in `test`), then fix the pod/node numbers - they are reasoned assumptions, not measurements.
3. **SQL sizing and compatibility assessment** against the real database (`GP_Gen5_8` is a placeholder); choose DB vs Managed Instance.
4. **Compute DR**: a West-Europe spoke/AKS is *not* pre-built; the 2-hour RTO depends on a rehearsed rebuild (or a pilot-light cluster).
5. **Private registry**: ACR is public-with-Entra-auth today (needed so GitHub-hosted runners can push). Harden: private endpoint + self-hosted runners in the hub.
6. **Backups for the SFTP share** (Azure Backup vault + hourly policy) are designed, not coded.
7. **Observability depth**: Grafana, Prometheus alert rules, batch-missed alert, cert-expiry alert, pager webhook, SLO dashboard.
8. **Supply chain**: sign images (cosign/Notation) and enforce with an admission policy; pin Actions to commit SHAs.
9. **Cluster egress NetworkPolicies** are in place but coarse (HTTPS to any); tighten with FQDN policies; add Defender for Containers/SQL.
10. **Hub is shared by test and prod**: a bad hub change affects both. Option: a non-prod hub (costs a second firewall).
11. **Cost model**: Azure Firewall + VPN gateway + WAF + zone redundancy are the big fixed costs. Give UBsend a monthly estimate and levers (Firewall Basic for test, reservations, scale-to-zero WAF in test).
12. **Policy/PIM maturity**: management-group hierarchy, MCSB/CIS policy initiative, PIM for every privileged role, break-glass drills.
13. **Application contract**: the app must actually implement `/healthz/*`, stateless sessions, SIGTERM handling and managed-identity SQL auth (`app/README.md`).
14. **Tests for the IaC**: `tflint`, `checkov`, `terraform test` / Terratest in CI.
15. **Private Key Vault ergonomics**: secret writes need an in-VNet jump host (enable Bastion + a hardened VM) or a time-boxed firewall exception.

## 6. Likely follow-up questions - and a crisp answer to each

**Why hub-and-spoke for something this small?** Honest answer: it is the right *shape* even for a small
estate because it gives one choke point for egress, one place for the VPN to the old datacentre, and
network isolation between test and prod. The price is a fixed monthly cost (firewall, VPN gateway). For a much
smaller budget I would collapse to one VNet with NSGs + NAT gateway and keep the spoke module so I can grow into the hub.

**Why not Azure SQL Managed Instance / PostgreSQL / Cosmos?** Same engine as today -> migration not rewrite.
SQL Database is cheaper and simpler than MI; MI is the fallback if the assessment finds SQL Agent, cross-DB queries or CLR. PostgreSQL would be right for a *new* system, wrong for a 6-month lift.

**How does 5x work, and what breaks first?** HPA (seconds) -> node autoscaler (minutes) -> pre-scaled floor in October
(known peak). What breaks first is usually *quota* (vCPU) or the *database* (CPU); hence the quota request and the SQL CPU alert; scale SQL up before Nov 1.

**How do you meet RPO 15 min?** In region: zone-redundant SQL, synchronous, RPO 0. Cross-region: failover group, RPO ~5 s. Corruption: PITR to the minute. Nightly backups (today) could not.

**What if the whole region goes down?** SQL fails over; rebuild compute in West Europe from IaC; same digest from the geo-replicated registry; DNS flip; 60-90 min estimate, rehearsed yearly. Weak spot: not pre-built; pilot-light is the upgrade.

**Why GitHub Actions + OIDC; what exactly is trusted?** Entra trusts a federated credential whose subject is `repo:<org>/<repo>:environment:<env>`. A workflow can only get a token for an environment if it satisfies that environment's rules (e.g., reviewers). No secret exists. If an attacker steals the client id, nothing happens.

**Could a developer deploy straight to prod?** No: no direct push to `main`; prod deploy needs the environment approval; the deploy identity is only trusted from that environment; humans have no standing write access to prod.

**How do you stop secrets leaking into logs/images?** They are never inputs: the DB has none, Azure access is OIDC, app secrets are fetched by the pod at runtime into tmpfs files. gitleaks blocks commits; the image is built without secrets.

**How do partners not notice?** Same host name, port, user names, keys and **host keys**; DNS repoint (60 s TTL); old server kept as read-only mirror and caught up. Risk: partners who allow-list our IP - ask early, give notice.

**When do you roll back?** Free until DNS flip; hard abort at T+40; after customers write, roll forward. Old datacentre kept 2 weeks.

**What did you not get to, and what would you do next?** Section 5. Lead with: apply to a real subscription, load test, DB assessment, DR rehearsal.

**What do you trust least in your own design?** (Say it before they do.) The SFTP-on-NFS-through-firewall data path and the DNAT source-IP loss (the pod sees the firewall IP, not the partner IP - fine for allow-listing at the firewall, but audit logs need the firewall's logs). Plan: validate in `test` first.

**Where was AI used?** See README: the refactor on this branch was done with Claude Code (review, Terraform/K8s/pipeline/docs drafting, validation runs). You must be able to explain every choice - use this document and the "why" columns to rehearse.
