# Homelab Infrastructure

A self-hosted infrastructure built on **Proxmox VE, Debian and Docker Compose**, designed for private remote access, reproducible service deployment, automated backups and operational monitoring.

This project documents the design and day-to-day administration of a real home server, including the configuration files, automation scripts, technical decisions and recovery procedures used to operate it.

| Deployment | Networking | Disaster recovery | Observability |
|---|---|---|---|
| 10 Compose projects | Private HTTPS and VPN access | Three-level backup strategy | 13 configured monitors |
| One Debian VM on Proxmox | Internal DNS and centralized proxy | Full VM restoration tested | Telegram outage alert verified |

## Architecture

![Homelab infrastructure architecture](diagrams/architecture.png)

The physical host runs Proxmox VE, with one Debian VM dedicated to application services. Independent Compose projects use a shared reverse-proxy network; multi-container applications also have their own project networks for supporting components.

- **AdGuard Home** provides internal DNS resolution and filtering using a private `home.arpa` namespace, with client DNS settings distributed through DHCP.
- **Caddy** centralizes HTTPS and reverse proxying using an internal certificate authority. Most web applications do not publish individual host ports.
- **Tailscale** provides remote access through subnet routing and centralized DNS settings, without opening application or administration ports on the home router.
- **Samba** provides authenticated access to shared configuration and media directories.

## Key engineering decisions

| Area | Implementation and rationale |
|---|---|
| Virtualization | Proxmox VE with a Debian guest, VirtIO devices, LVM-thin storage and QEMU Guest Agent. |
| Declarative deployments | Separate, versioned Docker Compose projects; external shared network where cross-project communication is needed. |
| Data separation | Deployment files, persistent application state, media and Docker-managed volumes are kept distinct. |
| Access control | Key-only SSH, separate administrative accounts, Proxmox management allowlist and MFA, and Tailscale device approval. |
| Recovery | Application-level database backups, full VM archives and independent hypervisor configuration backups. |
| Automation | Bash and Python scripts scheduled using systemd timers, with retention, integrity checks and operational logs. |
| Monitoring | Uptime Kuma checks HTTP(S), DNS and TCP services; custom Push monitors report backup freshness, mount availability and disk capacity. |

## Technology stack

| Category | Technologies |
|---|---|
| Virtualization and OS | Proxmox VE, Debian, Linux, LVM-thin, QEMU/KVM |
| Containers and networking | Docker Engine, Docker Compose, bridge networks, bind mounts and named volumes |
| Infrastructure services | [AdGuard Home](docker/adguardhome/), [Caddy](docker/caddy/), Tailscale, Samba, [Homepage](docker/homepage/) |
| Applications | [Immich](docker/immich/), [Jellyfin](docker/jellyfin/), [qBittorrent](docker/qbittorrent/), [TriliumNext](docker/trilium/), [Vaultwarden](docker/vaultwarden/), [n8n](docker/n8n/) |
| Data and automation | PostgreSQL, SQLite, Valkey, Bash, Python, systemd |
| Monitoring | [Uptime Kuma](docker/uptime-kuma/), Telegram, Proxmox native metrics and journald |

## Operational validation

The project goes beyond configuring services: the following procedures were exercised in the running infrastructure.

| Procedure | Observed result |
|---|---|
| Full VM backup | 30.50 GB compressed archive created in 4 minutes and 48 seconds. |
| Disaster recovery test | Successfully restored the Debian VM into a separate test VM without replacing production. |
| Proxmox configuration backup | Consistent configuration snapshot generated and its SHA-256 checksum verified. |
| Application backups | Native Immich and TriliumNext backups, plus custom online SQLite backups for Vaultwarden and n8n. |
| Service outage detection | Uptime Kuma detected an n8n outage and delivered a Telegram alert. |
| Backup monitoring | All ten checks passed on Proxmox and Debian; both Push monitors received successful live reports. |

Backup generation and successful VM restoration are distinct from individual application restoration. The latter and full bare-metal hypervisor recovery remain additional validation tasks.

## Repository guide

| Section | Contents |
|---|---|
| [`diagrams/`](diagrams/) | Architecture diagram and [network topology](diagrams/network-topology.md). |
| [`docker/`](docker/) | Compose projects, configuration examples and service-specific READMEs. |
| [`scripts/`](scripts/) | Backup and healthcheck scripts, systemd units and installation instructions. |
| [Infrastructure overview](docs/infrastructure-overview.md) | Hardware, VM configuration, software inventory and design constraints. |
| [Deployment guide](docs/installation.md) | Recreate the infrastructure from a clean installation. |
| [Service management](docs/service-management.md) | Routine Compose operations, updates, networks and persistent storage. |
| [Networking](docs/networking.md) | DNS, DHCP, HTTPS, internal PKI and private remote access. |
| [Security and access control](docs/security-and-access-control.md) | Implemented controls, residual risks and hardening decisions. |
| [Storage layout](docs/storage-layout.md) | Persistent data, bind mounts and Docker-managed volumes. |
| [Backup and disaster recovery](docs/disaster-recovery.md) | Backup schedule, retention, restoration procedures and validation. |
| [Automation and monitoring](docs/monitoring.md) | Availability checks, Telegram notifications and backup-health monitoring. |

## Reproducing the deployment

Start with the [deployment guide](docs/installation.md), then use the individual service directories and their accompanying READMEs. The documented configuration is specific to this environment, so adapt the addressing, filesystem permissions and environment variables to the destination server.

The repository contains configuration and automation code, not production application data, private credentials, CA private keys, backup archives or notification tokens. Example environment files use placeholders and must be configured locally.

## Current scope and future work

This is a single-host homelab rather than a high-availability production platform. Its design prioritizes manageable complexity, private access and recovery from common failures. The external backup HDD and monitoring service still share important failure domains with the primary infrastructure.

Potential extensions include an encrypted offline or off-site backup, independent external monitoring, further least-privilege hardening and additional restoration exercises. **Ansible-based infrastructure provisioning** is a planned development, not part of the current implementation.
