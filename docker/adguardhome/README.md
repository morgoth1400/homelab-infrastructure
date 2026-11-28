# AdGuard Home

AdGuard Home provides DNS resolution, filtering and local name resolution for the homelab, including the `home.arpa` namespace. Its management interface is reached through Caddy using `https://adguard.home.arpa`.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `adguard/adguardhome:v0.107.79` |
| Container | `adguardhome` |
| Network | `host` |
| Restart policy | `unless-stopped` |

## Design decisions

- **Host networking:** allows the DNS server to use the Debian VM's network directly, without an additional Docker bridge or individual port mappings. The actual listening interfaces and ports are configured in AdGuard Home.
- **Reverse proxy:** AdGuard Home is not a member of `proxy`, so Caddy forwards requests for its web interface to the Debian VM's LAN address on port 3000 instead of resolving a Docker container name. The homepage discovery label uses an HTTP URL, while Caddy is configured with `tls internal`.
- **Persistent bind mounts:** application configuration and working data survive container replacement and are kept outside the Compose directory.
- **Restart policy:** `unless-stopped` provides automatic container restart unless the service has been explicitly stopped.
- **Homepage integration:** service discovery metadata is supplied through Docker labels.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/appdata/adguardhome/conf` | `/opt/adguardhome/conf` | Application configuration |
| `/srv/appdata/adguardhome/work` | `/opt/adguardhome/work` | Application working data |

## Deployment considerations

Place `compose.yaml` in `/opt/stacks/adguardhome/` and ensure the persistent directories exist. Review the available host ports and existing DNS services before deployment.

From the Compose project directory:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

See [Networking](../../docs/networking.md) for the configured upstream resolver, local rewrites and client DNS distribution. The application-generated configuration is not included in the public repository; it may contain sensitive authentication and network settings.

## Recovery

Preserve both bind-mounted directories and restore them with appropriate ownership and permissions. Verify DNS resolution from local and remote clients and check the management interface after restoring the service. The Compose file does not itself recreate the existing DNS rewrite records or filtering configuration.

