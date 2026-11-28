# Caddy

Caddy is the central reverse proxy and HTTPS entry point for the homelab's web applications. It connects to the shared `proxy` Docker network, allowing it to reach application containers without publishing their individual web-interface ports on the Debian host.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `caddy:2.11.7` |
| Container | `caddy` |
| Network | External `proxy` bridge |
| Published ports | TCP 80 and 443 |
| Restart policy | `unless-stopped` |

## Design decisions

- **Centralized HTTP and HTTPS:** a single reverse proxy manages web traffic and TLS instead of configuring HTTPS separately for each application.
- **External Docker network:** the `proxy` bridge is managed independently of the Caddy Compose project and shared with application projects.
- **Declarative routing:** reverse-proxy rules are defined in a separately mounted `Caddyfile` rather than baked into the container image.
- **Persistent state:** `/data` and `/config` are retained across container replacements.
- **Restart policy and dashboard integration:** follow the same conventions as the other Compose projects.

## Routing and TLS

The included [Caddyfile](Caddyfile) declares the routes for all nine web applications. Each site uses `tls internal`, meaning Caddy issues certificates using its own internal certificate authority. Client devices and Uptime Kuma must trust the public root certificate to validate these HTTPS endpoints.

Most requests are routed to a container or service name on the shared `proxy` network, avoiding the need to publish each application's web port. AdGuard Home is the exception: because it uses host networking, its management interface is reached through the Debian VM's LAN address. That address must be adjusted if the deployment is moved to another host.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/opt/stacks/caddy/Caddyfile` | `/etc/caddy/Caddyfile` | Declarative routing configuration |
| `/srv/appdata/caddy/data` | `/data` | Persistent data, including TLS-related state |
| `/srv/appdata/caddy/config` | `/config` | Persistent configuration state |

The CA private key and other sensitive TLS material must remain outside the public repository. Securely preserving the relevant state is important for disaster recovery.

## Deployment considerations

The external `proxy` network and the included `Caddyfile` must exist before deploying this Compose project. Place both `compose.yaml` and `Caddyfile` in `/opt/stacks/caddy/`.

After preparing those prerequisites, run the following commands from `/opt/stacks/caddy/`:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

For an existing running container, validate and reload the mounted configuration after changing a route:

```bash
docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
```

The Compose file pins the Caddy image to a specific version. Preserve its data and configuration directories securely during backups, particularly the internal CA state, and verify DNS, HTTPS and application access after restoration.

See [Networking](../../docs/networking.md) for the end-to-end DNS, HTTPS and remote access architecture, including client trust provisioning.
