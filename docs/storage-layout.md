# Persistent Storage Layout

Application deployment configuration and runtime data are stored separately. The following inventory is based on the observed mounts of running containers.

## Bind-mounted data

| Service | Host directory or file | Container destination |
|---|---|---|
| AdGuard Home | `/srv/appdata/adguardhome/conf` | `/opt/adguardhome/conf` |
| AdGuard Home | `/srv/appdata/adguardhome/work` | `/opt/adguardhome/work` |
| Caddy | `/srv/appdata/caddy/config` | `/config` |
| Caddy | `/srv/appdata/caddy/data` | `/data` |
| Caddy | `/opt/stacks/caddy/Caddyfile` | `/etc/caddy/Caddyfile` |
| Homepage | `/srv/appdata/homepage/config` | `/app/config` |
| Immich server | `/srv/media/immich` | `/data` |
| Immich PostgreSQL | `/srv/appdata/immich/postgres` | `/var/lib/postgresql/data` |
| Jellyfin | `/srv/appdata/jellyfin/config` | `/config` |
| Jellyfin | `/srv/appdata/jellyfin/cache` | `/cache` |
| Jellyfin | `/srv/media/movies` | `/media/movies` |
| Jellyfin | `/srv/media/series` | `/media/series` |
| qBittorrent | `/srv/appdata/qbittorrent/config` | `/config` |
| qBittorrent | `/srv/media` | `/media` |
| Trilium | `/srv/appdata/trilium` | `/home/node/trilium-data` |
| Vaultwarden | `/srv/appdata/vaultwarden` | `/data` |
| Uptime Kuma | `/srv/appdata/uptime-kuma` | `/app/data` |
| Uptime Kuma | Caddy public root CA certificate | `/app/caddy-root.crt` (read-only) |
| SearXNG | Project-specific configuration file | `/etc/searxng/settings.yml` |

Host timezone files are also mounted by selected services. Homepage mounts the Docker socket at `/var/run/docker.sock` with the read-only bind-mount flag. Its API access remains sensitive, as described in [Security and Access Control](security-and-access-control.md).

## Docker-managed volumes

| Volume | Purpose | Mounted by |
|---|---|---|
| `n8n_n8n-data` | n8n application state | n8n |
| `n8n_sandbox-tls` | Shared sandbox TLS material | Sandbox API and sandbox runner |
| `immich_model-cache` | Machine-learning model cache | Immich machine learning |
| Anonymous volume | Nested Docker runtime data | Sandbox runner |
| Anonymous volume | SearXNG configuration directory | SearXNG |
| Anonymous volume | SearXNG cache | SearXNG |

Other anonymous volumes were listed but were not observed in the mounts of running containers. They have not been classified and should not be deleted without further inspection.

## Recovery considerations

The Compose configuration alone is not sufficient to recover application state. Backup planning must account for the application data under `/srv/appdata`, media under `/srv/media`, relevant Docker-managed volumes, and configuration files (including secrets stored separately from the public repository). Databases require a consistent backup approach appropriate to the application.

The internal CA used by Caddy also represents important state: preserving its key material securely during recovery may avoid the need to re-establish trust on every client. The private key must not be committed to this repository.

The external backup HDD is mounted on Proxmox at `/mnt/backup-usb`; application database backups are also staged inside Debian, including the custom archives under `/srv/backups/application-db/`. The resulting three-level backup strategy and successful full-VM restoration test are documented in [Backup Strategy and Disaster Recovery](disaster-recovery.md).
