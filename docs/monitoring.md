# Automation and Monitoring

The infrastructure combines automated backup jobs, service availability monitoring, private Telegram notifications and custom backup-health checks. The monitoring design focuses on practical fault detection without introducing a separate metrics collection stack.

## 1. Monitoring architecture

Uptime Kuma is deployed as a Docker Compose project on Debian, attached to the existing `proxy` network and accessed through `https://uptime-kuma.home.arpa`. Caddy provides HTTPS using the internal CA. Uptime Kuma trusts the mounted public root certificate so that its HTTPS monitors continue to validate TLS certificates.

```mermaid
flowchart TD
    PVE[Proxmox backup healthcheck] -->|HTTPS Push| Kuma[Uptime Kuma]
    Debian[Debian backup healthcheck] -->|HTTPS Push| Kuma
    Kuma -->|HTTP and HTTPS| Apps[Internal web applications via Caddy]
    Kuma -->|DNS| DNS[AdGuard Home]
    Kuma -->|TCP| Samba[Samba]
    Kuma -->|Notifications| Telegram[Telegram]
```

The application is configured declaratively in [`docker/uptime-kuma/compose.yaml`](../docker/uptime-kuma/compose.yaml). Its monitor definitions and history are stored in the application data directory, while notification credentials and Push tokens remain private.

## 2. Service availability monitors

Eleven active service monitors cover the internal web applications, DNS and file-sharing connectivity. HTTP(S) monitors use the internal service URLs rather than targeting individual container ports, so they exercise the same DNS, reverse-proxy and TLS layers used by clients.

| Monitor | Type | Target |
|---|---|---|
| AdGuard Home | HTTP(S) | `https://adguard.home.arpa` |
| Homepage | HTTP(S) | `https://homepage.home.arpa` |
| Immich | HTTP(S) | `https://immich.home.arpa` |
| Jellyfin | HTTP(S) | `https://jellyfin.home.arpa` |
| Vaultwarden | HTTP(S) | `https://vaultwarden.home.arpa` |
| Trilium | HTTP(S) | `https://trilium.home.arpa` |
| n8n | HTTP(S) | `https://n8n.home.arpa` |
| qBittorrent | HTTP(S) | `https://qbittorrent.home.arpa` |
| Internal DNS | DNS (A record) | `jellyfin.home.arpa`, using the Debian AdGuard resolver |
| External DNS | DNS (A record) | `example.com`, using the Debian AdGuard resolver |
| Samba | TCP port | Debian host, port 445 |

Reference HTTP(S) monitor settings: a 60-second heartbeat interval, two retries, a 30-second retry interval and a 15-second request timeout. TLS validation remains enabled. The recommended notification channel is applied to each monitor. The DNS monitors exercise both internal-name resolution and external-name resolution through the configured DNS server.

A successful HTTP response does not guarantee that all authenticated application functions or its database are working. The TCP monitor establishes whether Samba accepts connections, not whether a login or file operation succeeds.

## 3. Notifications

Telegram provides outage notifications directly to the administrator. A dedicated bot was configured in Uptime Kuma and attached to the service monitors. Its credentials are retained in the private Uptime Kuma configuration, not the public repository.

The initial monitoring test detected n8n while it was offline and successfully delivered a Telegram notification; n8n subsequently returned to an available state in the dashboard. This confirms the service-failure detection and notification path. A separate missed-heartbeat notification test for backup monitoring is recommended as an additional validation exercise.

### Recreate the notification channel

1. Create a Telegram bot through BotFather and begin a conversation with it.
2. In Uptime Kuma, open **Settings > Notifications** and configure a Telegram notification using the bot token and chat ID.
3. Send a test notification, save the channel and associate it with the monitors above and the Push monitors below.

Do not publish the bot token or personal chat information.

## 4. Backup-health automation

A Python standard-library script checks backup freshness, mount availability and free capacity independently on Proxmox and Debian. Each host sends a report to a separate Uptime Kuma Push monitor through the internal HTTPS endpoint.

| Monitor | Execution host | Reporting interval | Expected heartbeat interval |
|---|---|---|---|
| Proxmox Backup Health | Proxmox VE | 10 minutes | 900 seconds |
| Application Backup Health | Debian VM | 10 minutes | 900 seconds |

Both monitors use the Telegram notification channel and zero additional retries. A failure is reported as `down` with a concise description; if no report arrives, the monitor can detect a missing heartbeat while Kuma is available.

### Proxmox profile

| Check | Required condition |
|---|---|
| External HDD | Mounted; optional explicit filesystem UUID verification |
| HDD free space | At least 100 GiB and 15% of filesystem capacity |
| Full Debian VM backup | Nonempty archive no older than 26 hours |
| Proxmox configuration backup | Nonempty archive with checksum manifest, no older than 26 hours |

### Debian profile

| Check | Required condition |
|---|---|
| Backup filesystem free space | At least 5 GiB and 10% of filesystem capacity |
| Immich | SQL dump no older than 26 hours |
| Trilium daily | Database backup no older than 26 hours |
| Trilium weekly | Database backup no older than nine days |
| Vaultwarden | Archive with checksum manifest no older than 26 hours |
| n8n | Archive with checksum manifest no older than 26 hours |

The healthcheck performs lightweight metadata checks. It does not repeatedly recalculate large archive checksums or stop applications. The custom backup jobs validate archive integrity when generating them; the healthcheck confirms that a recent, nonempty backup and its expected checksum manifest exist. It is not a substitute for periodic restore testing or checking the actual Proxmox backup task results.

The script is deployed with reusable systemd service and timer templates. The two instances use separate root-only environment files containing their respective Push URLs. The Proxmox host uses a copy of the public Caddy CA to validate the HTTPS request; Debian can use its system trust store. No secret URL or private key is included in this repository.

See [Automated Backup Monitoring](../scripts/backup-healthcheck.md) for the complete installation and configuration instructions, and [Backup Strategy and Disaster Recovery](disaster-recovery.md) for the backup schedules and retention policies.

## 5. Validation evidence

| Test | Result |
|---|---|
| Uptime Kuma service deployment | Web interface successfully accessible through Caddy |
| Service monitors | All eleven configured; n8n outage detected and later shown as available |
| Telegram notifications | Confirmed delivery of the n8n outage alert |
| Debian backup healthcheck | Six checks returned `OK` during a manual execution |
| Proxmox backup healthcheck | Four checks returned `OK` during a manual execution |
| Push monitor integration | Both monitors showed a successful status after the first live service execution |
| Automatic monitoring schedule | Ten-minute systemd timer configuration; verify subsequent scheduled executions in the journal |

The healthcheck implementation was also exercised against synthetic fixtures for recent and stale backups, missing checksum manifests, invalid timestamps, unmounted storage and capacity thresholds. Push success and failure payloads were tested without sending real notifications. Live success reports were subsequently verified on the deployed hosts.

## 6. Other automation and operational tooling

- Bash and Python are used for consistent database backups, archive validation, retention and backup-health checks.
- systemd timers schedule the custom jobs and journald retains the execution logs.
- Proxmox's native backup scheduler handles VM-level recovery points.
- n8n supports workflow automation. A separate portfolio project implements synchronization between Trilium and Google Calendar; the infrastructure repository focuses on the hosting and operational environment rather than embedding workflow definitions or their credentials.
- Proxmox's native monitoring views provide CPU, memory, storage and network metrics. A dedicated Prometheus/Grafana stack is not currently deployed.

## 7. Limitations and future improvements

- Uptime Kuma runs inside the monitored Debian VM on the same physical host. Total loss of the server, the VM, Kuma or its external connectivity can prevent Telegram alerts. An independent monitor would be needed to cover that shared failure domain.
- DNS and service checks occur from the local infrastructure, not from a remote Tailscale client. They do not independently verify external access.
- Backup monitoring checks freshness and capacity, not a complete application restoration. Check job outcomes and continue periodic recovery exercises.
- Security-event aggregation and dedicated log alerting are not implemented. The current monitoring scope is availability and backup health.

## References

- [Uptime Kuma](https://github.com/louislam/uptime-kuma)
- [Uptime Kuma environment variables](https://github.com/louislam/uptime-kuma/wiki/Environment-Variables)
- [Uptime Kuma Push API](https://github.com/louislam/uptime-kuma/wiki/API-Documentation)
