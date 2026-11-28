# Deployment Guide

This guide describes how to recreate the homelab on a clean Proxmox installation using the deployment files in this repository. It is a fresh deployment procedure, not a data restoration procedure. Existing disks, application databases, secrets and CA material must be preserved separately when recovering an existing installation.

## 1. Prepare the Proxmox host

Install Proxmox VE from the official ISO on the dedicated server. The reference host uses a 1 TB NVMe SSD and the default LVM-based storage layout:

| Storage | Backend | Purpose |
|---|---|---|
| `local` | Directory | ISO images and other file-based content |
| `local-lvm` | LVM-thin | Virtual machine disks |

Use the Proxmox installation guide for the ISO and initial host network configuration. Installing the hypervisor on a disk erases its existing data; confirm the target disk and preserve any required backups first.

The default Linux bridge, `vmbr0`, connects the Debian virtual machine to the physical LAN. Configure the host with an appropriate stable LAN address. Enable the Proxmox firewall, restrict management access to designated administrative devices and enable MFA as described in [Security](security-and-access-control.md). Confirm local console access before tightening firewall or SSH restrictions.

## 2. Create the Debian virtual machine

Upload an official Debian 13 (Trixie) netinst ISO to Proxmox and create a Linux VM using the following reference settings:

| Setting | Value |
|---|---|
| VM name | `debian` |
| CPU type | `host` |
| CPU topology | 1 socket, 4 cores |
| RAM | 8192 MB, ballooning disabled |
| Disk | 400 GB on `local-lvm` |
| SCSI controller | VirtIO SCSI single |
| Disk options | Discard, IO thread and SSD emulation enabled |
| Network device | VirtIO, bridge `vmbr0` |
| QEMU Guest Agent | Enabled in VM options |
| Start at boot | Enabled |

Boot the netinst image and install Debian without a graphical desktop. Use guided partitioning of the VM's virtual disk, with the standard single-filesystem layout for user data. Select the SSH server and standard system utilities as appropriate. After installation, detach the ISO and set the system disk as the boot device.

Create a router DHCP reservation for the VM's virtual network adapter so its LAN address remains stable. Do not change the router's advertised DNS server until AdGuard Home is running and tested.

## 3. Prepare the guest OS

Create a non-root administrative user and grant the required administrative permissions. The reference user has UID/GID `1000:1000`; use your own username and adapt the environment and service ownership if that identity differs.

Install the basic host packages from Debian's repositories:

```bash
sudo apt update
sudo apt install sudo openssh-server qemu-guest-agent samba ca-certificates curl
```

The guest agent must be enabled in Proxmox and running inside Debian. Check it with:

```bash
systemctl status qemu-guest-agent --no-pager
```

Configure SSH public-key authentication for the administrative account on each host. Once a new key-authenticated session has been tested, disable direct root login and password-based authentication in the effective SSH server configuration, including keyboard-interactive authentication where applicable. Validate configuration changes before reloading SSH, and keep a local console or existing administrative session available as a recovery path. See [Security](security-and-access-control.md).

## 4. Install Docker Engine and Docker Compose

Follow the official [Docker Engine installation instructions for Debian](https://docs.docker.com/engine/install/debian/) to register Docker's signed APT repository. Install Docker Engine, its CLI, containerd and Compose using the packages from that repository, rather than the Docker packages shipped by Debian:

```bash
sudo apt install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

Add the trusted administrative user to the Docker group if non-`sudo` Docker management is required, as in the reference deployment. Log out and back in for the group membership to take effect. Docker group membership confers highly privileged access to the host and must not be granted to untrusted users.

```bash
sudo usermod -aG docker "$(id -un)"
# Log out and back in before running the following commands.
docker --version
docker compose version
docker info
```

The repository uses the Compose plugin (`docker compose`), not the retired standalone `docker-compose` command. Install tested versions where available rather than assuming that newer releases are always compatible with the application stacks.

## 5. Prepare the directory layout

Run the following as the designated non-root administrative user. The reference layout uses group-inherited directories for deployment configuration and shared media, and a root-owned parent for application state.

```bash
ADMIN_USER=$(id -un)
ADMIN_GROUP=$(id -gn)

sudo install -d -m 2775 -o "$ADMIN_USER" -g "$ADMIN_GROUP" /opt/stacks /srv/media
sudo install -d -m 0755 -o root -g root /srv/appdata
```

| Directory | Reference ownership and mode |
|---|---|
| `/opt/stacks` | Administrative user and group, `2775` (setgid) |
| `/srv/appdata` | `root:root`, `0755` |
| `/srv/media` | Administrative user and group, `2775` (setgid) |

Prepare the shared media directories:

```bash
install -d -m 2775 /srv/media/downloads /srv/media/movies /srv/media/series
install -d -m 0755 /srv/media/immich
```

Copy the contents of the repository's `docker/` directory to `/opt/stacks/`, preserving the individual project directories and companion files. Ensure the deployment configuration is writable only by the trusted administrative account and group. The repository deliberately omits private `.env` files.

Prepare the bind-mounted application directories referenced by each Compose file before deployment. The reference `/srv/appdata` service directories are generally owned by root with mode `0700`, except Trilium's application directory, which is owned by the administrator. This does not imply that every nested directory has the same ownership: mounted data must be writable by the user actually running the respective application. In particular, Jellyfin and qBittorrent use UID/GID `1000:1000`. Follow the application-specific initialization requirements and do not recursively apply one permission or ownership setting to the entire data hierarchy.

## 6. Create the shared Docker network

Create the external bridge once, before starting the projects that declare it:

```bash
docker network create proxy
```

The `proxy` network is shared across independent Compose projects. Immich and n8n also create their own project networks automatically; AdGuard Home uses host networking. See [Network Topology](../diagrams/network-topology.md).

## 7. Stage project-specific configuration

| Project | Preparation |
|---|---|
| AdGuard Home | Prepare its configuration and work directories. Configure the DNS service and web interface during initial setup. |
| Caddy | Place `Caddyfile` next to `compose.yaml`; adjust the AdGuard upstream address to the actual Debian LAN address if necessary. |
| Homepage | Copy the included `docker.yaml` to `/srv/appdata/homepage/config/docker.yaml`. |
| Uptime Kuma | Prepare its data directory; ensure Caddy's public CA certificate exists before deploying the monitor. |
| Immich | Copy `.env.example` to `.env`; set a private database password and review upload/database paths. |
| n8n | Copy `.env.example` to `.env`; supply the private authentication and sandbox credentials, observing the required matching key relationships. Retain the included SearXNG configuration file. |
| Vaultwarden | Copy `.env.example` to `.env`; set a private administrative token. |
| Jellyfin and qBittorrent | Ensure media and relevant application directories have the correct ownership and permissions for the configured UID/GID. |
| TriliumNext | Use the versioned public image specified in the repository and prepare its data directory. |

Use private, randomly generated credentials. The `.env.example` files are templates, not working credentials and not replacements for an existing installation's secrets. Restrict actual environment files to the administrator. For n8n, follow the upstream installation guidance for the expected credential formats and matching values across sandbox components. Do not attempt a deployment with unmodified credential placeholders.

## 8. Deploy AdGuard Home and Caddy

Start AdGuard Home while the clients still have working external DNS:

```bash
cd /opt/stacks/adguardhome
docker compose config -q
docker compose up -d
docker compose ps
```

Use the initial setup interface and configure the host-facing DNS listener and the management interface on port 3000, as expected by the included Caddyfile. Check for host port conflicts before assigning listeners. Choose only the required listening interfaces for the LAN and Tailscale deployment. Configure the upstream resolver, filtering and local DNS rewrites described in [Networking](networking.md).

Configure the wildcard rewrite `*.home.arpa` to the Debian LAN address, and separate exact rewrites for `proxmox.home.arpa` and `pve.home.arpa` to the Proxmox LAN address. Test the answers explicitly against AdGuard Home, including an external domain, before configuring the router to advertise it as DNS through DHCP.

Start Caddy once its configuration and directories are ready:

```bash
cd /opt/stacks/caddy
docker compose config -q
docker compose up -d
docker compose ps
docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
```

The configured sites use Caddy's internal certificate authority. Export only the public root certificate from the instance, verify it through a trusted channel and install it into the appropriate Debian, Windows and Android trust stores. Never export or distribute the CA private key to client devices. Preserve Caddy's persistent state for future recovery.

## 9. Deploy application projects

Start each project individually from `/opt/stacks/<service>/`. The following sequence deploys the remaining services after the DNS and proxy layers are ready:

1. Vaultwarden
2. TriliumNext
3. Jellyfin and qBittorrent
4. Immich
5. n8n and its supporting containers
6. Homepage
7. Uptime Kuma

For each project, validate the Compose configuration, start it, and inspect its status and logs. For example:

```bash
cd /opt/stacks/jellyfin
docker compose config -q
docker compose up -d
docker compose ps
docker compose logs --tail=100
```

Refer to each project's README in the [`docker/`](../docker/) directory for its specific mounts, dependencies and environment settings. For n8n, the one-shot certificate initialization container should complete successfully; inspect the status of the sandbox API, runners and main application as well. For Immich, verify the database, Valkey and machine-learning components in addition to the main application.

Configure each application's initial administrator or user account with a unique password. Homepage discovers services from the Docker labels in their Compose definitions, so a new service can be registered alongside its deployment configuration without maintaining a second manual service list.

## 10. Configure Samba file sharing

Samba runs natively on Debian. It provides authenticated, writable file shares for the administrator's Windows and Android clients:

| Share | Host path | Purpose |
|---|---|---|
| `stacks` | `/opt/stacks` | Direct editing of Compose and deployment files |
| `media` | `/srv/media` | Media library and downloads |
| `home` | Administrative user's home directory | Personal files |

Create a Samba password for the existing administrative Linux account:

```bash
sudo smbpasswd -a "$(id -un)"
```

Configure the shares in `/etc/samba/smb.conf`. The following are illustrative definitions matching the documented share paths and access policy, rather than an export of the original configuration. Replace `ADMIN_USER` with the actual account name and adjust the home-directory path if necessary:

```ini
[stacks]
    path = /opt/stacks
    valid users = ADMIN_USER
    guest ok = no
    read only = no
    browseable = yes

[media]
    path = /srv/media
    valid users = ADMIN_USER
    guest ok = no
    read only = no
    browseable = yes

[home]
    path = /home/ADMIN_USER
    valid users = ADMIN_USER
    guest ok = no
    read only = no
    browseable = yes
```

Verify Samba's configuration with `testparm` before restarting `smbd`. The Unix filesystem permissions still apply regardless of the writable share configuration. Restrict access to the private network. In particular, write access to Compose files is administrative access to the deployment, and should not be granted to ordinary media clients. The shares are not intended to be publicly exposed.

```bash
sudo testparm
sudo systemctl restart smbd
sudo systemctl status smbd --no-pager
```

## 11. Configure Tailscale for private remote access

Install Tailscale on Debian using its official [Linux installation instructions](https://tailscale.com/docs/install/linux), authenticate it to the tailnet and approve the device as required.

Enable persistent IPv4 forwarding on the Debian subnet router (only the IPv4 LAN subnet is advertised in this deployment). For a fresh VM, the forwarding setting can be placed in a dedicated file:

```bash
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-tailscale.conf
sudo sysctl -p /etc/sysctl.d/99-tailscale.conf
```

After the node is authenticated, advertise the home LAN subnet:

```bash
sudo tailscale set --advertise-routes=192.168.1.0/24
```

Verify that forwarding is restricted to the intended traffic, taking Docker's and Tailscale's packet-filtering rules into account. Approve the advertised route in the Tailscale administration console and ensure remote clients accept it where required. No exit node is configured.

Enable MagicDNS and configure AdGuard Home (using Debian's assigned Tailscale address) as the global tailnet nameserver, with DNS override enabled. Use MFA and manual device approval. The private subnet and the account-specific network settings are described in [Networking](networking.md) and [Security](security-and-access-control.md).

## 12. Validate the deployment

| Check | Expected result |
|---|---|
| Proxmox storage (`pvesm status`) | `local` directory storage and `local-lvm` LVM-thin available |
| Debian VM | Boots automatically, guest agent is running and LAN address is stable |
| Docker projects (`docker compose ls`) | Expected projects running |
| Shared network (`docker network ls`) | `proxy` bridge and required Compose project networks present |
| DNS | Public domains resolve; the wildcard and exact Proxmox rewrites return the intended addresses |
| HTTPS | Application URLs open through Caddy with a trusted certificate on configured clients |
| Application authentication | Individual logins work; Homepage lists services without granting application access |
| Samba | Authorized administrator can read and write the configured shares |
| Remote access | From a separate internet connection, an approved Tailscale device can resolve and reach the internal services |
| Monitoring | Uptime Kuma service checks, Telegram notifications and both backup-health Push monitors function |

This guide is derived from the existing deployment configuration and official installation procedures. It has not yet been executed end-to-end against a second clean server. See the implemented [Backup Strategy and Disaster Recovery](disaster-recovery.md) for backup and restoration procedures, including the successful separate VM restoration test.

After the backup jobs and Uptime Kuma are available, follow [Automation and Monitoring](monitoring.md) to recreate the service monitors, private notification channel and backup-health timers on both hosts.

## References

- [Proxmox VE administration guide](https://pve.proxmox.com/pve-docs/pve-admin-guide.html)
- [Docker Engine for Debian](https://docs.docker.com/engine/install/debian/)
- [Homepage Docker integration](https://gethomepage.dev/configs/docker/)
- [Samba configuration reference](https://www.samba.org/samba/docs/current/man-html/smb.conf.5.html)
- [Tailscale Linux installation](https://tailscale.com/docs/install/linux)
- [Tailscale subnet routers](https://tailscale.com/docs/features/subnet-routers/how-to/setup)
