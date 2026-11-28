# qBittorrent

qBittorrent manages downloads to the homelab's shared media storage. Its web interface is accessed through Caddy.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `lscr.io/linuxserver/qbittorrent:5.3.0_v2.1.2-ls486` |
| Container | `qbittorrent` |
| Network | External `proxy` bridge |
| Access | `https://qbittorrent.home.arpa` via Caddy |
| Published ports | TCP/UDP 6881 (peer traffic) |
| Restart policy | `unless-stopped` |
| Runtime identity | PUID 1000, PGID 1000 |

## Design decisions

- Only the peer-traffic port is published. The web interface is configured on container port 8080, which Caddy accesses over the shared `proxy` network without a direct host port mapping. Publishing a host port does not by itself establish internet reachability.
- The download client uses the shared `/srv/media` hierarchy, allowing media applications such as Jellyfin to access files from their own bind-mounted library directories.
- `PUID` and `PGID` define the application's file ownership configuration. The timezone is `Europe/Madrid`, and the container uses `no-new-privileges:true`.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/appdata/qbittorrent/config` | `/config` | Client settings and download state |
| `/srv/media` | `/media` | Download and media storage |

## Deployment considerations

Ensure permissions on the shared media directory and application data match the configured UID/GID, and that the external `proxy` network exists. From `/opt/stacks/qbittorrent/`:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

Verify the web interface and download path configuration. Back up the configuration directory and relevant media separately to preserve the client's settings and state.
