# n8n

n8n is the homelab's workflow automation platform. This Compose project includes external task runners, the sandbox service and SearXNG as an internal search integration.

## Deployment configuration

| Component | Role | Network |
|---|---|---|
| `sandbox-certs` | One-shot initialization of sandbox TLS material | `default` |
| `sandbox-api` | Sandbox service API | `default` |
| `sandbox-runner-1` | Sandbox execution service using Docker-in-Docker | `default` |
| `n8n` | Main workflow application | `default`, `proxy` |
| `runners` | External task runners | `default` |
| `searxng` | Internal search service | `default` |

`N8N_VERSION` selects the matching n8n and external runner images (currently `2.49.5`). `N8N_SANDBOX_VERSION` selects the matching sandbox images (currently `1.16.0`). SearXNG uses the `latest` image tag. The certificate initialization container is expected to complete rather than remain running. No explicit restart policy is declared in this Compose file.

## Design decisions

- Only the main n8n application joins the external `proxy` network. It is available at `https://n8n.home.arpa`; the supporting services do not publish ports to the host.
- The certificate initialization service creates TLS material in the `sandbox-tls` volume. The sandbox API waits for successful initialization, and the sandbox runner and n8n wait for the API health check.
- External task runners and the sandbox service run separately from the main application. The sandbox runner uses privileged Docker-in-Docker, so its elevated privileges are an important security consideration; access to this project should remain strictly controlled.
- SearXNG is available internally to n8n and enables HTML and JSON output through the included `searxng-settings.yml` configuration.
- The local environment configures n8n's HTTPS hostname, editor and webhook URLs, external runner mode and proxy-hop count. These settings must correspond to the actual reverse proxy and deployment.

## Persistent storage

| Source | Destination | Purpose |
|---|---|---|
| `n8n-data` | `/home/node/.n8n` | Application state and workflow data |
| `sandbox-tls` | `/tls` | Shared sandbox TLS material |
| `./searxng-settings.yml` | `/etc/searxng/settings.yml` (read-only) | SearXNG configuration |

The TLS volume is mounted read-only in the API and sandbox runner; the initialization service writes its contents. Additional image-managed volumes may exist and should be reviewed when planning backups.

## Environment configuration

The Compose project requires a local `.env` for image versions, application configuration, runner authentication, sandbox credentials and the SearXNG secret. The `.env.example` file lists the configured variable names and example settings without the private credential values.

For a new deployment, prepare the actual credentials and required key relationships before starting the project. For an existing installation, preserve its current `.env`; do not replace working credentials with placeholders. Keep that file and TLS private keys out of version control.

## Operations and recovery

From `/opt/stacks/n8n/`, after preparing `.env`, `searxng-settings.yml` and the external `proxy` network:

```bash
docker compose config -q
docker compose up -d
docker compose ps -a
```

Check the certificate initialization result, sandbox API health, runner connectivity and application access through Caddy. Back up the n8n application volume, its corresponding private configuration, credentials and relevant TLS state. Preserve any encryption key material needed to recover existing credentials, and verify restoration before relying on the backup.

The [application database backup](../../scripts/backup-app-databases.md) captures the SQLite database and instance configuration daily at 03:00, retaining 14 days of local backup archives. The full VM backup captures the remaining persistent state. See [Backup Strategy and Disaster Recovery](../../docs/disaster-recovery.md).
