# Part 6 - Operations and go-live

## Monitoring: UBsend must hear about an outage before its customers do

| Question | Mechanism | Alert (-> action group -> on-call) |
|---|---|---|
| *Can a customer use the site right now?* (symptom) | **Availability test** hits `https://<host>/healthz/ready` every 5 min from 3 EU locations, through the real path (WAF -> ingress -> pod -> database) | Fails from 2 locations -> **Sev 0 page** |
| Is the web entry healthy? | App Gateway `UnhealthyHostCount`, 5xx rate, WAF blocks | unhealthy backends > 0 for 5 min -> Sev 1 |
| Is the app healthy? | Container Insights + managed Prometheus: restarts, readiness failures, HPA at max, request latency/error rate | pod crash-looping, HPA pinned at max -> Sev 2 |
| Is the cluster healthy? | Node NotReady, pending pods, autoscaler can't scale (quota) | NotReady nodes -> Sev 1 |
| Is the database healthy? | SQL CPU, storage %, deadlocks, failed connections | CPU > 80% for 15 min; storage > 85% -> Sev 2 |
| Did the nightly batch run? | CronJob success/failure + "last success older than 26 h" | missed/failed run -> Sev 2 (business impact: partner data not processed) |
| Is something about to expire/break? | Certificate expiry, Key Vault access anomalies, backup job failures | 30-day certificate warning |
| Is someone attacking? | Firewall threat-intel hits, WAF blocks, Key Vault `AuditEvent`s | spikes -> Sev 2 |

> **In code today** (`modules/alerts`, `modules/monitoring`): availability test + Sev-0 alert, App Gateway unhealthy backends, SQL CPU, SQL storage, AKS nodes NotReady, action group, Log Analytics, managed-Prometheus collection, diagnostics for Firewall/WAF/AKS/SQL/Key Vault. **Designed but not yet in code:** batch-missed alert, Prometheus alert rules, Grafana dashboards, certificate-expiry alert, Key Vault anomaly alert, pager webhook.

* **Logs/metrics** land in Log Analytics (90 days) and managed Prometheus; Firewall, WAF, AKS control-plane, SQL and
  Key Vault audit all send diagnostics there. Dashboards: Azure Workbooks/Managed Grafana (next step).
* **SLO** (assumption, to confirm): 99.9 % monthly availability of the web app, measured by the synthetic check; the
  error budget drives release pace. Alerts are on symptoms first, causes second, to avoid alert fatigue.
* **On-call:** action group emails + a paging webhook (PagerDuty/Opsgenie/Teams); every alert links a runbook.

## Backup and recovery (RPO <= 15 min, RTO <= 2 h)

| Data | Mechanism | Achieved RPO | Retention | Recovery |
|---|---|---|---|---|
| **SQL database** (the crown jewels) | Zone-redundant (synchronous across zones) + automatic log backups every ~5-10 min -> **point-in-time restore**; weekly full/12 h diff; **long-term retention** (4 wk / 12 mo / 5 y) | **0** for a zone failure; **<= ~10 min** for restore-to-point | PITR 35 days; LTR up to 5 years | Zone failure: automatic. Corruption/mistake: PITR to a new DB, swap/copy back. |
| **SQL - region loss** | **Auto-failover group** to West Europe (async geo-replication) | **~5 s** typical | continuous | Failover (automatic after 60 min grace, or manual in minutes); the app uses the group's listener name, so no config change |
| **Partner files** (Azure Files NFS) | Premium **ZRS** (zone failure safe) + Azure Backup share snapshots (hourly policy) | zone: 0; deletion/corruption: <= 1 h (partners can re-send within the window - to confirm) | 30 days | restore share snapshot |
| **Configuration / infrastructure** | Everything in Git + Terraform; state is versioned + soft-deleted | 0 | forever | re-apply |
| **Secrets / certs** | Key Vault soft-delete (90 d) + purge-protection | 0 | 90 days | recover deleted secret |
| **Cluster** | Stateless by design - rebuilt from IaC + manifests; nothing is backed up because nothing unique lives there | n/a | n/a | re-apply |

> **In code today:** SQL PITR/LTR/zone-redundancy/failover group, Key Vault soft-delete + purge protection, state versioning, ZRS Files via the storage class. **Not yet in code:** the Azure Backup vault + hourly policy for the Files share (design above, first item in the next-steps list).

**Proving it works:** a backup that was never restored is a hope. Quarterly restore drill (PITR into test, compare
row counts) and a yearly regional-failover game day, with timings recorded against the 2-hour RTO.

**Region-failure RTO, honestly:** decide (15 min) -> fail over SQL (~5 min) -> apply the prod stack in West Europe
from IaC (AKS ~15-25 min, rest in parallel) -> deploy the same digest (registry is geo-replicated) -> flip DNS
(low TTL). Estimated 60-90 min, inside 2 h **but only if rehearsed**; the compute side of the DR region is *not*
pre-built (cost). If the business wants a tighter margin, add a "pilot light" cluster in West Europe.

## Patching (the "no more RDP" operating model)

| Layer | How | Cadence |
|---|---|---|
| AKS control plane | `automatic_upgrade_channel = patch` inside a Sunday 01:00-05:00 UTC window; minor versions by PR (change `kubernetes_version`), test first | patches auto; minors ~quarterly |
| Node OS | `node_os_upgrade_channel = NodeImage`, same window, surge 33 %, PodDisruptionBudgets keep >= 2 web pods during drains | weekly |
| Container images | Dependabot bumps base images weekly -> normal pipeline (build, Trivy gate, test, approval) | weekly + on CVE |
| Managed services (SQL, WAF, Key Vault, Firewall) | Microsoft patches transparently | continuous |
| Terraform providers / GitHub Actions | Dependabot PRs, reviewed | weekly |
| Servers to patch by hand | **none** - no VMs, no RDP | - |

Every change, including emergency ones, is a reviewed PR that goes through test first.

---

# Go-live plan

*(Short version, <= half a page, is in the README. This is the runbook behind it.)*

**Goal:** move the SQL Server database (400 GB) and partner SFTP with <= 1 h downtime, at night, partners change nothing.

### Before the night (weeks, no downtime)

1. **Assess** the database (Data Migration Assistant / Azure SQL Migration extension): compatibility with Azure SQL Database. If it uses SQL Agent, cross-database queries or CLR -> choose SQL Managed Instance instead (same plan, different target).
2. **Connect** the old datacentre to the hub by site-to-site VPN.
3. **Database: continuous replication** - Azure Database Migration Service (online mode) does a full copy then streams changes from the old server. The old server is only *read* - it stays fully authoritative and untouched.
4. **SFTP: mirror** the partner file tree to Azure Files (`rsync`/`azcopy` on a schedule). Migrate **usernames, uids, SSH keys and the host keys** (`scripts/export-sftp-users.sh`) so partners see the identical server.
5. **Rehearse the entire cutover twice in `test`** with a restored production copy, timing every step. The runbook is the test's output.
6. **Lower DNS TTL to 60 s** a week ahead; agree the freeze window; tell partners the (unchanged) host name is staying and ask *whether they allow-list IPs* (the SFTP public IP will change).
7. Pre-flight check on the night before: replication lag ~0, alerts green, rollback tested, people on a call.

### Cutover night (budget 60 min; target ~40)

| T+ | Step | Rollback? |
|---|---|---|
| 0 | Announce; show maintenance page; stop old web servers and the SFTP service (partners' retries will wait) | free |
| 5 | Final SFTP delta sync; wait for DMS lag = 0; **stop replication; cut over** | free |
| 15 | **Validate data**: row counts + checksums on key tables, newest records present, DB compatibility level/collation OK | free |
| 20 | Grant managed identities; start app against the new DB (`test.`-style host-header smoke test via the WAF, *before* DNS) | free |
| 30 | Batch job dry run on a sample partner file; health checks green; **GO / NO-GO** | **last cheap rollback point** |
| 35 | **Flip DNS** (web + SFTP host name) -> new public IPs; remove maintenance page | still possible until first writes |
| 45 | Watch: error rate, SQL CPU, first partner connections, synthetic check | roll forward from here |
| 60 | Declare complete or **abort** | - |

### When do we go back to the old platform?

* **Before DNS flip (T+35): rollback is free.** Nothing was written to Azure that matters and the old DB was never modified. Restart old web + SFTP and cancel.
* **Hard abort rule:** if data validation is not clean, or the GO/NO-GO is not green, **by T+40, abort** - this guarantees the 60-min cap even if something takes an hour to debug.
* **After the flip, until the first customer write (~10-15 min):** still possible; revert DNS (60 s TTL).
* **After customers have written to Azure:** we **roll forward** (fix in Azure; restore with PITR if needed). Returning to the old DB would lose those writes, so it is only done for a catastrophic, unfixable failure with an explicit data-reconciliation plan.
* **Safety net:** the old datacentre stays up, read-only, for 2 weeks after go-live (the contract runs 6 months), then is decommissioned after sign-off.
* **SFTP specifics:** partners with stale DNS may deliver to the old server after the flip: keep it running (read-only mirror) and run a catch-up sync at T+30 min and T+24 h.
* **Hypercare:** 2 weeks of extra monitoring and a named engineer on call.
