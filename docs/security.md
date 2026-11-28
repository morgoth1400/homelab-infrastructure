# Security and Access Control

The homelab is designed for private access. The main security objectives are to minimize direct internet exposure, protect privileged administration, keep application credentials private and limit the impact of a compromised service or client. This document distinguishes the implemented controls from improvements that have not yet been verified or deployed.

## Implemented controls

| Area | Current configuration |
|---|---|
| SSH on Proxmox and Debian | Direct root login disabled; administration through a separate administrative account |
| SSH authentication | Public-key authentication only; password authentication disabled |
| Proxmox management | Host firewall enabled, management-address allowlist and MFA |
| Remote network access | Tailscale subnet routing, without manually forwarding application or administration ports on the home router |
| Tailnet enrollment | Single-user tailnet, MFA on the authentication account and manual device approval |
| Web application access | Centralized reverse proxy on the shared Docker `proxy` network |
| HTTPS | Caddy internal CA; manually provisioned client trust |
| Container networking | Most application web ports are not individually published; Immich and n8n supporting services use their project networks |
| Application authentication | Individual application credentials; randomly generated passwords stored in Vaultwarden; Homepage is the dashboard-only exception |
| Repository secrets | Private `.env` files excluded; examples contain placeholders |

See [Networking](networking.md) for the DNS, TLS and remote-access design.

## SSH and host administration

Direct SSH access as root is disabled on both hosts, and password-based SSH authentication is not permitted. A separate administrative account is used for access with a public key. Privileged operations should be limited to the actions required for administration.

Private-key protection with a passphrase is a recommended improvement for this deployment. Maintain a recovery path through the local console before changing SSH settings. Remove obsolete authorized keys when devices are retired or lost. Verify the effective SSH policy after upgrades or configuration changes.

### Proxmox management access

The Proxmox firewall is explicitly enabled. In `/etc/pve/firewall/cluster.fw`, the automatically defined `local_network` alias is narrowed to the hypervisor's own address instead of the entire home subnet. The standard `management` IP set contains the addresses of designated administrative devices, including the administrator's Windows workstation and mobile device. This limits the intended management access to an explicit allowlist rather than trusting all LAN clients. Exact client addresses are intentionally omitted.

The standard management IP set applies to the host and is relevant to management services beyond the web interface. This design is appropriate to the current single-node environment; the alias and firewall policy would need to be reconsidered if additional cluster nodes were introduced. The Proxmox web interface also requires multifactor authentication.

The allowlist is an additional network-level control, not a substitute for authentication. Maintain stable administrative addressing, verify the effective access policy and retain a local console recovery path before changing firewall rules.

## Network exposure and remote access

Tailscale provides private remote access without requiring public port forwarding for the hosted applications. This substantially reduces exposure to unsolicited internet connections, but does not eliminate the attack surface. Authorized tailnet devices, LAN clients, application vulnerabilities and compromised administrative accounts remain relevant security boundaries.

The declared Docker mappings publish Caddy's HTTP/HTTPS ports and qBittorrent's peer-traffic port on the Debian host. AdGuard Home uses host networking. A published host port is not the same as a port forwarded through the router. UPnP is disabled on the router. IPv6 is not intentionally used for the deployment; its effective inbound exposure has not been independently verified.

### Tailscale access policy

The tailnet has a single user, MFA on the associated authentication account and manual device approval enabled. New devices require administrative approval before joining the private network. The default Tailscale access policy is retained for simplicity. Device approval controls enrollment, while network access rules control what approved devices can reach; these are separate security layers. A more restrictive access policy using Tailscale Grants remains a potential improvement if the deployment grows or separation between administrative and ordinary client devices becomes necessary.

### Debian host filtering

Debian does not currently have a separately configured host firewall policy. Docker and Tailscale maintain their own packet-filtering rules for container networking and overlay connectivity. They do not replace a comprehensive host-level firewall. A dedicated inbound policy, designed to preserve DNS, reverse-proxy access and subnet routing, remains a possible hardening improvement rather than an implemented control.

## Container security

Container separation and network segmentation help limit unnecessary connectivity, but they are not complete security isolation.

| Control or design decision | Security consideration |
|---|---|
| Shared `proxy` bridge | Avoids individual host mappings for most web applications; containers on the shared bridge still need to be treated as mutually reachable where services listen. |
| Immich and n8n project networks | Supporting services do not join the shared proxy network. |
| Jellyfin runtime user | An explicit non-root UID/GID is configured. |
| `no-new-privileges` | Configured for Jellyfin, qBittorrent and Vaultwarden. |
| Homepage Docker socket mount | Read-only mount syntax does not constitute a read-only Docker API authorization policy. Review whether a restricted Docker socket proxy can reduce the required permissions. |
| n8n sandbox runner | Privileged Docker-in-Docker is required by the current deployment design. Treat the runner as a highly trusted workload and review isolation appropriate to its privileges. |

Keep Docker daemon access limited to trusted administrators. Review the permissions of application data directories, container users, bind mounts and any elevated privileges.

## Application accounts and secrets

Applications use their own login mechanisms with individually generated random passwords stored in Vaultwarden. Homepage is the exception: it is an internal dashboard that lists services and links to their login pages, rather than providing authenticated access to the applications themselves. Its lack of a login makes restricting access to the private network important; the dashboard's access boundary does not replace each application's authentication.

The Vaultwarden Compose configuration currently allows account registration. Whether new registrations are still necessary should be reviewed separately. MFA remains recommended for sensitive application accounts where supported.

Keep private environment files, tokens, database credentials, TLS private keys and application exports out of the public repository. The example environment files document settings without private values. Review configuration files, Git history and screenshots before publication. Treat backups and any retained secrets as sensitive data.

## Update management

Operating-system and container updates are currently managed manually rather than through automatic upgrades. The decision prioritizes availability and avoids unexpected breaking changes in the homelab's services. Versioned image references support deliberate upgrades and predictable version selection. A formal automatic-update mechanism is not a current priority; security fixes should nevertheless be reviewed and applied deliberately when appropriate.

## Review items and future work

| Priority | Review item | Status |
|---|---|---|
| High | Verify inbound IPv4/IPv6 exposure and effective firewall enforcement. | UPnP disabled; IPv6 exposure not independently verified |
| High | Evaluate a dedicated Debian host firewall without disrupting Docker or Tailscale routing. | Future hardening review |
| High | Protect and routinely back up application data, administrative credentials and CA state; test restoration. | Automated three-level backups implemented; full VM restoration tested; additional isolated and encrypted copies remain a future improvement |
| High | Review the permissions and isolation required by the Homepage Docker integration and privileged n8n runner. | Future hardening review |
| Medium | Evaluate least-privilege Tailscale Grants and passphrase-protected SSH keys. | Future hardening review |
| Medium | Review application account registration, administrator access and MFA. | Individual application logins in place; further review pending |
| Medium | Review operating-system and container security updates. | Deliberate manual updates; automatic updates not planned at present |
| Medium | Review monitoring and logs for authentication failures, service health and configuration changes. | Availability and backup-health monitoring with Telegram implemented; dedicated security-event alerting remains a future improvement |

Changes to firewalls, routing, authentication and certificate trust should be validated from a trusted local session and applied with a recovery path. Docker manages its own forwarding and filtering rules, so host firewall settings alone should not be assumed to cover published container ports. No firewall, access-control or authentication configuration was changed as part of this documentation.

See [Backup Strategy and Disaster Recovery](disaster-recovery.md) for the implemented controls, verification results and remaining backup-storage risks.

See [Automation and Monitoring](monitoring.md) for private notification credentials, HTTPS certificate validation, and the monitoring system's shared failure domain.

## References

- [Tailscale access controls](https://tailscale.com/docs/features/access-control)
- [Tailscale grants](https://tailscale.com/docs/features/access-control/grants)
- [Tailscale device approval](https://tailscale.com/docs/features/access-control/device-management/device-approval)
- [Proxmox VE firewall documentation](https://github.com/proxmox/pve-docs/blob/master/pve-firewall.adoc)
- [Docker Engine security](https://docs.docker.com/engine/security/)
- [Docker packet filtering and firewalls](https://docs.docker.com/engine/network/packet-filtering-firewalls/)
