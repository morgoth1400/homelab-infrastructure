# Immich

Immich is the homelab's self-hosted photo and video management service. The Compose project deploys the application and its supporting services together, while keeping the web entry point on the shared reverse-proxy network.

## Deployment configuration

| Component | Role | Network |
|---|---|---|
| `immich-server` | Main application (`immich_server`) | `default`, `proxy` |
| `immich-machine-learning` | Machine-learning processing | `default` |
| `redis` | Valkey data store | `default` |
| `database` | PostgreSQL with vector extensions | `default` |

The `IMMICH_VERSION` variable selects the application and machine-learning images (currently `v3.4.2`). Valkey and PostgreSQL use versioned images with pinned digests. All four services specify `restart: always`. The server declares startup dependencies on the database and Valkey, and health checks are retained for the application components and database; Valkey has an explicit ping check.

## Design decisions

- The main application is the only component connected to the external `proxy` network. Caddy routes `https://immich.home.arpa` to it; no web or database port is published by this Compose project.
- The default project network provides communication with the database, Valkey and machine-learning service without attaching those services to the shared proxy network.
- Media uploads and database state are stored separately on the host. PostgreSQL is initialized with data checksums and has a configured shared-memory size of 128 MB.
- A Docker-managed volume stores machine-learning models independently of the application container.

## Persistent storage

| Source | Destination | Purpose |
|---|---|---|
| `${UPLOAD_LOCATION}` | `/data` | Photo and video library; example: `/srv/media/immich` |
| `${DB_DATA_LOCATION}` | `/var/lib/postgresql/data` | PostgreSQL data; example: `/srv/appdata/immich/postgres` |
| `model-cache` | `/cache` | Machine-learning model cache |
| `/etc/localtime` | `/etc/localtime` (read-only) | Host timezone information |

## Environment configuration

Copy `.env.example` to `.env` for a new deployment and review the storage paths, image version, timezone, database name and credentials. Set a private database password before initializing a new database. When recovering an existing database, retain the corresponding existing credentials instead of assuming a new initialization password changes them.

Keep the real `.env` outside version control.

## Operations and recovery

From `/opt/stacks/immich/`, after preparing `.env`, the host directories and the external `proxy` network:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

Check that the web interface, database and supporting services are working. Back up the media library and a consistent PostgreSQL backup together with private deployment settings. The model cache can be treated separately from irreplaceable photographs and database state. Do not treat copying a live database directory as a verified recovery plan.

The native database backup runs daily at 02:00 and retains 14 dumps under `/srv/media/immich/backups/`. The subsequent full VM backup also captures the media library. See [Backup Strategy and Disaster Recovery](../../docs/disaster-recovery.md).
