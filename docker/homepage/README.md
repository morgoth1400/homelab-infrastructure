# Homepage

Homepage provides a central dashboard for the homelab. Service metadata defined in the other Compose projects is available through Docker-based discovery.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `ghcr.io/gethomepage/homepage:v2.7.0` |
| Container | `homepage` |
| Network | External `proxy` bridge |
| Access | `https://homepage.home.arpa` via Caddy |
| Restart policy | `unless-stopped` |

## Design decisions

- The dashboard uses the shared `proxy` network rather than publishing a web port on the Debian host.
- `HOMEPAGE_ALLOWED_HOSTS` specifies the internal hostname used to access the dashboard through the reverse proxy.
- Other Compose projects supply dashboard metadata through `homepage.*` labels, including the group, name, icon, description and, where configured, the service URL.
- Keeping service discovery metadata in each Compose file avoids maintaining a separate manual list of application cards. Adding a new service requires defining its discovery labels alongside its deployment configuration.
- Homepage has no independent login in the current setup. It lists internal services and links to their separate authentication mechanisms; it is intended to be accessible only within the private network.
- The Docker socket is mounted with the `:ro` flag for discovery. Docker socket access remains sensitive and should be reviewed as part of the host's access-control design; the dashboard is intended for private access.

## Storage

| Source | Destination | Purpose |
|---|---|---|
| `/srv/appdata/homepage/config` | `/app/config` | Dashboard configuration and layout |
| `/var/run/docker.sock` | `/var/run/docker.sock` (read-only mount) | Docker integration |

The dashboard configuration is managed outside this repository. Back up the configuration directory to preserve the dashboard layout and settings, and keep any integration credentials private.

## Deployment considerations

Ensure the external `proxy` network and configuration directory exist. Place `compose.yaml` in `/opt/stacks/homepage/` and copy the included `docker.yaml` to `/srv/appdata/homepage/config/docker.yaml` to enable local Docker discovery, then run:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

Verify the dashboard opens through Caddy and that expected service entries are discovered. Restoring the Compose file alone does not restore the dashboard's custom configuration.
