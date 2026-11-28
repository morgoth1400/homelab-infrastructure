# Infrastructure Overview

This repository documents a self-hosted infrastructure designed around virtualization, declarative container deployment, internal DNS, reverse proxying, and private remote access.

## Host and virtual machine

| Component | Configuration |
|---|---|
| Host | GEEKOM A7 Max |
| CPU | AMD Ryzen 9 7940HS |
| Host memory | 16 GB |
| Physical storage | 1 TB NVMe SSD |
| Hypervisor | Proxmox VE 9.2 |
| Guest OS | Debian 13.7 (Trixie) |
| Guest CPU | 4 vCPUs (1 socket, 4 cores) |
| Guest memory | 8 GB |
| Guest virtual disk | 400 GB |
| VM disk storage | `local-lvm` (LVM-thin), VirtIO SCSI single |
| Guest network | VirtIO on bridge `vmbr0` |
| QEMU Guest Agent | Enabled and running |
| Docker Engine | 29.9.2 |
| Docker Compose | 5.6.1 |

A single Debian VM hosts the application environment. This keeps day-to-day service management separate from the hypervisor while limiting the number of guest operating systems to maintain. The trade-off is that the host and VM are single points of failure.

## Service inventory

| Compose project | Role | Running containers |
|---|---|---:|
| AdGuard Home | Internal DNS and filtering | 1 |
| Caddy | Reverse proxy and HTTPS | 1 |
| Homepage | Service dashboard | 1 |
| Immich | Photo management, machine learning, PostgreSQL and Valkey | 4 |
| Jellyfin | Media streaming | 1 |
| n8n | Workflow automation, task runners, sandbox components and SearXNG | 5 |
| qBittorrent | Download management | 1 |
| Trilium Notes | Knowledge management | 1 |
| Vaultwarden | Password management | 1 |
| Uptime Kuma | Service availability and backup monitoring | 1 |
| **Total** | **Ten Compose projects** | **17** |

Tailscale runs directly on the Debian VM, outside Docker, and provides subnet routing and remote DNS access.

Samba also runs natively on Debian and provides authenticated access to shared deployment configuration, media and personal files.

## Configuration and data layout

| Path | Purpose |
|---|---|
| `/opt/stacks/<service>/` | Intended location for Compose and deployment configuration |
| `/srv/appdata/<service>/` | Persistent application state stored as bind mounts |
| `/srv/media/` | Shared media, downloads and photo storage |
| Docker-managed volumes | Selected application data, sandbox certificates and caches |

The Compose projects are managed independently rather than through one monolithic Compose file. This enables service-specific configuration and lifecycle operations. The reference deployment uses `/opt/stacks`; when moving existing projects, verify their actual Compose metadata and any configuration mounts to preserve project identity and persistent volumes.

## Current limitations

- Daily automated VM, application database and Proxmox configuration backups are implemented. A full VM restoration has been tested successfully; application-specific and complete hypervisor restoration have not been recorded as tested.
- Backup storage is limited to an external HDD connected to the host; an offline or off-site copy is still a future improvement.
- Uptime Kuma monitors application availability and backup health with Telegram notifications, but shares the same physical host and VM failure domain.
- An end-to-end clean deployment on a second server has not been performed. The repository documents the observed configuration and individual implementation and recovery tests.

See [Network Topology](../diagrams/network-topology.md) for the network layout.

See [Deployment Guide](installation.md) for the clean installation procedure.

See [Docker Service Management](service-management.md) for routine operations and controlled updates.

See [Backup Strategy and Disaster Recovery](disaster-recovery.md) for backup schedules, retention, recovery procedures and validation results.

See [Automation and Monitoring](monitoring.md) for availability checks, notifications and automated backup-health monitoring.
