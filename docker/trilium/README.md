# TriliumNext

TriliumNext is the homelab's knowledge-management and note-taking application.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `triliumnext/trilium:v0.107.0` |
| Service | `trilium` |
| Network | External `proxy` bridge |
| Access | `https://trilium.home.arpa` via Caddy |
| Restart policy | `unless-stopped` |

## Design decisions

- The web interface is available through Caddy over the shared `proxy` network. No application port is published directly on the host.
- The repository uses a versioned official image for a reproducible deployment.
- Application state is stored independently of the container image. Host timezone files are read-only mounts.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/appdata/trilium` | `/home/node/trilium-data` | Notes, database and application state |
| `/etc/timezone` | `/etc/timezone` (read-only) | Host timezone |
| `/etc/localtime` | `/etc/localtime` (read-only) | Host timezone information |

## Deployment considerations

Ensure the data directory and external `proxy` network are available. From `/opt/stacks/trilium/`:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

Verify the application is available through Caddy. Preserve a consistent backup of the notes and application state before changing images, and verify compatibility before reusing existing data with a different release.

Native daily and weekly database backup files are present in `/srv/appdata/trilium/backup/` and are included in the full VM backup. See [Backup Strategy and Disaster Recovery](../../docs/disaster-recovery.md).
