# DNS, Reverse Proxy, HTTPS and Remote Access

The homelab uses a common internal DNS namespace and HTTPS entry point for web applications. Clients on the home network and remote clients connected through Tailscale can use the same service URLs. DNS, routing and TLS are separate layers: DNS resolves a name, routing determines how traffic reaches the destination, and TLS establishes an encrypted connection to a trusted endpoint.

See the [network topology](../diagrams/network-topology.md) for the architecture diagram and Docker network membership.

## 1. Internal DNS — AdGuard Home

AdGuard Home runs in Docker using host networking on the Debian VM. It provides centralized DNS resolution, ad blocking and local DNS rewrites.

| Setting | Current configuration |
|---|---|
| Local network | `192.168.1.0/24` |
| Debian LAN address | Stable DHCP reservation |
| DNS namespace | `home.arpa` |
| Client DNS distribution | Router DHCP configuration |
| Upstream resolver | `https://dns10.quad9.net/dns-query` |
| Upstream transport | DNS over HTTPS (DoH) |
| Secondary DNS | No confirmed secondary resolver |

The router advertises the Debian VM's DNS server address through DHCP. This avoids manually configuring DNS on each LAN device and centralizes filtering and local name resolution. Clients must use the advertised resolver for these local mappings to work.

### DNS rewrites

| Names | Destination |
|---|---|
| `adguard.home.arpa`, `homepage.home.arpa`, `immich.home.arpa`, `jellyfin.home.arpa`, `qbittorrent.home.arpa`, `trilium.home.arpa`, `n8n.home.arpa`, `vaultwarden.home.arpa`, `uptime-kuma.home.arpa` | Debian VM LAN address |
| `proxmox.home.arpa`, `pve.home.arpa` | Proxmox host LAN address |

The application names are resolved using the wildcard rewrite `*.home.arpa`, rather than maintaining a separate entry for each application. Caddy determines the destination application from the requested hostname. The two exact Proxmox rewrites are exceptions: they resolve directly to the hypervisor, and are not defined as routes in the current Caddyfile.

### External DNS resolution

Queries not answered by local DNS settings or filtering rules are forwarded to the configured Quad9 DoH upstream. The current `dns10` endpoint is Quad9's non-threat-blocking service; AdGuard Home provides the local filtering layer. The encrypted upstream connection protects DNS traffic between AdGuard Home and Quad9, rather than automatically encrypting every DNS query between LAN clients and AdGuard Home.

The design keeps a single DNS policy and a single source of local service names. The trade-off is that loss of the Debian VM or AdGuard Home can interrupt both internal name resolution and external DNS resolution. An additional external upstream can improve upstream availability, but does not eliminate this local single point of failure.

## 2. Reverse proxy — Caddy

Caddy listens on the Debian host's published HTTP and HTTPS ports and shares the external `proxy` Docker network with the web application containers. Routes are defined declaratively in the [Caddyfile](../docker/caddy/Caddyfile).

The DNS rewrites direct clients to Debian; Caddy matches the requested hostname and forwards the request to the corresponding web application. Most upstreams use Compose service names or container names on the shared network. This avoids individually publishing the web interfaces on host ports.

AdGuard Home uses host networking and is not attached to `proxy`. Its web interface is therefore the exception to container-name-based routing: Caddy forwards requests to the VM's LAN address on the configured management port. That address is kept stable by the DHCP reservation and must be reviewed if the VM moves to a different network.

The qBittorrent peer-traffic port is published separately for its non-web traffic. Immich and n8n attach their main application containers to both the shared proxy network and their project-specific networks; their supporting services remain on the latter.

### LAN request flow

1. A client receives its DNS settings from router DHCP.
2. AdGuard Home resolves an application hostname under `home.arpa` to the Debian VM's LAN address.
3. The client establishes an HTTPS connection to Caddy and validates the server certificate.
4. Caddy forwards the request to the selected upstream according to its hostname-based route.

## 3. Internal PKI and HTTPS

Every site in the Caddyfile explicitly uses `tls internal`. Caddy operates an internal certificate authority (CA) and issues the certificates used by its application endpoints. The CA's public root certificate is distributed manually and installed in the relevant client trust stores.

| Client OS | Current trust provisioning |
|---|---|
| Debian | Manual root CA certificate installation |
| Windows | Manual root CA certificate installation |
| Android | Manual root CA certificate installation |

Certificate trust is necessary for clients to validate HTTPS without certificate warnings. Some applications use their own trust stores or do not accept user-installed CAs; Android application trust in particular can differ from browser trust. Such cases require application-specific verification rather than disabling TLS validation.

The public root certificate is the only CA material that needs to be distributed to clients. Its fingerprint should be verified through a trusted channel before installation. The CA private key must stay on the server or in a protected backup and must never be published or distributed to clients.

The Compose project persists Caddy's `/data` and `/config` directories using bind mounts. Preserving the CA state across container replacement or disaster recovery can avoid having to redistribute trust to every client. Client-side HTTPS terminates at Caddy; the application upstreams in the current Caddyfile use HTTP within the deployment network.

## 4. Private remote access — Tailscale

Tailscale runs natively on the Debian VM, rather than inside a container, and provides access to the home network from authenticated tailnet devices.

| Setting | Current configuration |
|---|---|
| Native Tailscale node | Debian VM |
| Advertised subnet | `192.168.1.0/24` |
| Main nameserver | AdGuard Home via Debian's Tailscale address |
| DNS override | Enabled to prioritize tailnet DNS settings |
| MagicDNS | Enabled |
| Exit node | Not configured |

The subnet router makes the home LAN reachable through Tailscale without requiring a Tailscale installation on every destination. Subnet routes must be approved, permitted by the tailnet access policy and accepted by clients where required. MagicDNS provides resolution for Tailscale device names; AdGuard Home handles the homelab's `home.arpa` records and external DNS queries. It is configured as a global tailnet nameserver, using Debian's Tailscale IP address rather than its LAN address. Exact addressing and account-specific tailnet information are not included here.

### Remote request flow

1. A remote client connects to Tailscale and uses the configured tailnet DNS settings.
2. AdGuard Home answers the application's internal DNS query with Debian's LAN address.
3. The client reaches the advertised LAN subnet through the Debian subnet router.
4. The client connects to the same HTTPS hostname and Caddy routes the request in the same way as for LAN clients.

No exit node is configured. Subnet routing enables access to the advertised private network, whereas an exit node would also route general internet-bound traffic through the selected Tailscale device. Ordinary internet traffic therefore continues to use the client's normal internet connection, although its DNS queries may use the configured tailnet resolver. This avoids routing general internet traffic through the home's connection when only access to local services is required.

## 5. Future improvements (not implemented)

- Evaluate Quad9's threat-blocking DoH endpoint (`https://dns.quad9.net/dns-query`) as an additional security layer, and evaluate a policy-compatible fallback upstream in AdGuard Home.
- Consider a second local DNS instance on an independent host with synchronized local DNS records and filtering policies. A public DNS server advertised directly as a secondary DHCP resolver could bypass local DNS rewrites and filtering.
- Use configuration management to distribute the verified public CA certificate and manage trust stores consistently on Debian and Windows. For Android, evaluate managed-device provisioning if the number of devices justifies it; manual installation remains appropriate for a small personal deployment.
- Periodically review DNS, CA and subnet-router availability using the recovery procedures in [Backup Strategy and Disaster Recovery](disaster-recovery.md).

## References

- [AdGuard Home configuration](https://github.com/AdguardTeam/AdGuardHome/wiki/Configuration)
- [Quad9 DNS services](https://docs.quad9.net/services/)
- [Caddy automatic HTTPS and local certificates](https://caddyserver.com/docs/automatic-https)
- [Tailscale DNS settings](https://tailscale.com/docs/reference/dns-in-tailscale)
- [Tailscale subnet routers](https://tailscale.com/docs/features/subnet-routers)
- [Tailscale exit nodes](https://tailscale.com/kb/1103/exit-nodes/)
- [Android network security configuration](https://developer.android.com/privacy-and-security/security-config)
