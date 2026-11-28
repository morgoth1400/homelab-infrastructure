# Jellyfin

Jellyfin provides media streaming from the homelab's shared movie and television libraries.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `jellyfin/jellyfin:12.4` |
| Container | `jellyfin` |
| Network | External `proxy` bridge |
| Access | `https://jellyfin.home.arpa` via Caddy |
| Restart policy | `unless-stopped` |
| Runtime user | `1000:1000` (UID:GID) |

## Design decisions

- The web interface is not directly published on the host. Caddy forwards requests to Jellyfin over the shared Docker network.
- Application configuration and cache are separated from the media library. The same host media hierarchy is also available to qBittorrent.
- The container runs with the configured non-root UID/GID and `no-new-privileges:true`. Host directory permissions must permit access by this identity.
- The service explicitly sets the `Europe/Madrid` timezone. No hardware device passthrough is declared in the Compose file.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/appdata/jellyfin/config` | `/config` | Application configuration and library metadata |
| `/srv/appdata/jellyfin/cache` | `/cache` | Application cache |
| `/srv/media/movies` | `/media/movies` | Movie library |
| `/srv/media/series` | `/media/series` | Television library |

## Deployment considerations

Ensure the media and application directories are available with suitable permissions, and connect the project to the existing `proxy` network. From `/opt/stacks/jellyfin/`:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

Verify web access and media playback. For recovery, preserve the configuration directory and the media files independently; cache contents are not a substitute for configuration or library backups.
