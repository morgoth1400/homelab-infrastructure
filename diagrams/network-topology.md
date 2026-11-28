# Network Topology

## Logical architecture

![Homelab architecture](architecture.png)

The Debian VM has a stable LAN address assigned through a DHCP reservation. Internal services use names under `home.arpa`. AdGuard Home handles DNS, Caddy provides HTTPS and reverse proxying, and Tailscale handles remote connectivity without requiring direct public exposure of each web application.

### Access paths

```mermaid
flowchart TD
    Local[LAN clients] -->|Local network| LAN[Home LAN]
    Remote[Remote clients] -->|Tailscale| TS[Tailscale on Debian]
    TS -->|Subnet routing| LAN
    LAN -->|DNS queries| DNS[AdGuard Home]
    TS -->|Tailnet DNS| DNS
    DNS -. Internal name resolution .-> Client[Service address]
    LAN -->|HTTPS| Proxy[Caddy]
    Proxy -->|Shared Docker network| Apps[Web applications]
```

The home LAN uses a private IPv4 subnet. For remote clients, Debian acts as a Tailscale subnet router and is configured as the tailnet's DNS server via its Tailscale address. Clients must trust the internal CA for HTTPS connections using internally issued certificates. See the [networking documentation](../docs/networking.md) for DNS rewrites, Caddy routes, TLS and remote access.

## Container networks

Docker networking separates publicly unnecessary application ports from the host-facing access layer.

| Network | Membership | Purpose |
|---|---|---|
| `proxy` | Caddy, Homepage, Immich server, Trilium, n8n, Vaultwarden, qBittorrent, Jellyfin, Uptime Kuma | Shared user-defined bridge for reverse-proxy access |
| `immich_default` | Immich server, machine learning, PostgreSQL, Valkey | Communication between Immich components |
| `n8n_default` | n8n, task runners, sandbox runner, sandbox API, SearXNG | Communication between n8n components |
| `host` | AdGuard Home | Direct access to the Debian host network |

The `proxy` network is external to the individual Compose projects, not necessarily exposed to the internet. Both Immich and n8n connect their application entry points to `proxy` as well as to their own project networks. Their supporting containers are not attached to `proxy`.

```mermaid
flowchart TD
    Host[Debian host] -->|Published HTTP and HTTPS ports| Caddy[Caddy]
    Host -->|Host network mode| DNS[AdGuard Home]
    Caddy --- Proxy[proxy bridge]
    Proxy --- Direct[Homepage, Jellyfin, Trilium, Vaultwarden, qBittorrent, Uptime Kuma]
    Proxy --- Immich[Immich server]
    Proxy --- N8N[n8n]
    Immich --- ImmichNet[immich_default]
    ImmichNet --- ImmichDeps[Machine learning, PostgreSQL, Valkey]
    N8N --- N8nNet[n8n_default]
    N8nNet --- N8nDeps[Runners, sandbox API, sandbox runner, SearXNG]
```

## Host-facing ports

| Service | Host-facing network access |
|---|---|
| Caddy | TCP 80 and 443 published on the host |
| AdGuard Home | Host network mode; listening interfaces and port configuration to be verified |
| qBittorrent | TCP and UDP 6881 published for peer traffic; web UI on the shared bridge |
| Other web applications | No published host ports observed; reverse-proxy access through `proxy` |

Published host ports do not establish that a service is reachable from the public internet. Router forwarding and host firewall rules have not yet been reviewed.

## Design rationale

- Keep web application entry points behind a single reverse proxy instead of publishing a separate host port for each service.
- Use a shared Docker network so independent Compose projects can communicate with the proxy.
- Keep supporting containers on their project-specific networks rather than joining them to the proxy network.
- Run the DNS service in host network mode to serve network clients directly.
- Use Tailscale subnet routing to make the same LAN-hosted services available remotely.
- Use internal DNS names and HTTPS rather than relying on application-specific IP addresses and ports.

Project-specific Docker networks are separate from the shared proxy network, but this alone does not establish complete security isolation or prevent outbound connections.

