# app/

UBsend's application source is **not** part of this case (no access to UBsend code). This folder holds only
what the platform needs from the application team:

| File | Purpose |
|---|---|
| `Dockerfile` | Multi-stage, non-root, shell-less image for the web app. Expects source in `app/src/UBsend.Web/`. |
| `sftp/` | Image for the partner SFTP service (OpenSSH, key-only, chrooted). |

## The contract the application must meet (the "platform contract")

1. Listens on **HTTP :8080** (TLS is terminated at the WAF).
2. `GET /healthz/live`  - 200 if the process is alive. **Must not** check the database (a DB blip must not restart pods).
3. `GET /healthz/ready` - 200 only if the pod can serve traffic (including a cheap database check). 503 while starting or when a dependency is down.
4. Stateless: no local session state, no writing outside `/tmp`. Uploads go to Azure Files/Blob, sessions to the database/cache.
5. Reads configuration from environment variables (non-secret) and **files under `/mnt/secrets/`** (secrets). Never from the image.
6. Connects to SQL with **Entra ID (managed identity)** - `Authentication=Active Directory Default` - so there is no password.
7. Handles `SIGTERM`: stops accepting new requests and finishes in-flight ones within 30 s.
8. Logs to stdout/stderr as JSON; never logs secrets or connection strings.

## Build locally

```bash
docker build -t ubsend-web:dev -f app/Dockerfile app/
```
