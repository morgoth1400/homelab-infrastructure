# Docker Service Management

Each application is operated as an independent Compose project. This enables service-specific lifecycle operations and updates without recreating every application on the Debian VM.

## 1. Project layout

The intended deployment location is `/opt/stacks/<service>/`. Each service directory contains its own Compose definition and, where required, companion configuration files and a private `.env` file. The public reference configuration is stored in [`docker/`](../docker/).

Always run project commands from the correct Compose project directory. The following examples use Jellyfin:

```bash
cd /opt/stacks/jellyfin
docker compose config -q
docker compose ps
docker compose logs --tail=100
```

`docker compose config -q` validates the Compose model without printing the resolved configuration and potentially disclosing secrets. The global `docker compose ls` command lists projects, their status and their configuration locations. Verify those locations and project identities before migrating older deployments.

## 2. Lifecycle operations

| Operation | Command |
|---|---|
| Deploy or apply configuration changes | `docker compose up -d` |
| Inspect project status | `docker compose ps -a` |
| Follow project logs | `docker compose logs -f --tail=100` |
| Restart a running service | `docker compose restart <service>` |
| Stop a project without removing containers | `docker compose stop` |
| Resume stopped containers | `docker compose start` |
| Remove project containers and project-created networks | `docker compose down` |

A restart does not apply all Compose configuration changes; use `docker compose up -d` after editing a Compose file to recreate services as required. Likewise, stopping a container is not the same as removing its persistent data.

Avoid routine use of `docker compose down -v` or indiscriminate volume pruning: named and anonymous volumes may contain application state. Never remove a volume or bind-mounted directory without checking its purpose and preserving a recoverable copy.

## 3. Network management

The external `proxy` bridge must exist before any project that declares it starts:

```bash
docker network ls
docker network inspect proxy
```

Create the bridge once during deployment if it does not already exist, as described in the [deployment guide](installation.md). It is not owned by an individual Compose project and is not removed when that project is brought down.

Immich and n8n create additional project-specific bridge networks. The main application containers join `proxy`; their supporting components remain on their own project networks. AdGuard Home uses host networking instead. Consult [Network Topology](../diagrams/network-topology.md) for the complete network layout.

When adding a web service, attach the application container to `proxy`, configure the appropriate Caddy route and add its Homepage discovery labels. Avoid direct host port mappings for web interfaces that should only be reached through Caddy.

Validate and reload Caddy after editing its configuration, using its [service-specific instructions](../docker/caddy/README.md).

## 4. Persistent storage management

| Storage type | Role in this infrastructure |
|---|---|
| Bind mount | Data is stored in explicit host directories, commonly under `/srv/appdata` or `/srv/media`. |
| Named volume | Docker manages selected application state, such as the n8n data volume and Immich model cache. |
| Configuration mount | A host-side configuration file is made available to a container, such as the Caddyfile or SearXNG settings. |

Use `docker volume ls` to identify Docker-managed volumes. Inspect the specific Compose file and [storage inventory](storage-layout.md) before changing data paths, ownership or volume names. Container replacement is safe for application data only if the required persistent state is correctly retained. Backup procedures must include the database, its related data and any matching encryption or configuration material where required.

## 5. Controlled updates

Application images are generally pinned to selected versions. Updates are performed deliberately rather than through automatic container replacement.

1. Review release notes and compatibility with the current application and supporting components.
2. Confirm recent, recoverable backups of the relevant state and configuration.
3. Update the image tag or version variable in the appropriate Compose project, keeping related service versions compatible.
4. Validate the configuration and pull the selected images:

   ```bash
   docker compose config -q
   docker compose pull
   ```

5. Apply the deployment and check the resulting status:

   ```bash
   docker compose up -d
   docker compose ps -a
   docker compose logs --tail=100
   ```

6. Verify the service through Caddy, check the relevant Uptime Kuma monitor and perform an application-level functional check.

Pulling an explicitly pinned tag is not the same as selecting a new application release. For multi-container projects such as Immich and n8n, maintain compatible image versions and respect the vendor's upgrade guidance.

If an update fails, inspect its logs and the release-specific recovery guidance. Reverting a Compose image tag alone may be unsafe if the application upgraded its database or on-disk format; recover the corresponding pre-update data from a verified backup if required.

## 6. Operational checks

- Review Uptime Kuma service and backup-health monitors.
- Check available disk capacity on Debian and the external backup HDD.
- Review scheduled backup results and systemd service logs.
- Inspect Docker project status and investigate unexpected unhealthy or stopped services. Some initialization containers are intentionally short-lived.
- Check Proxmox CPU, memory, storage and network utilization.

See [Automation and Monitoring](monitoring.md) and [Backup Strategy and Disaster Recovery](disaster-recovery.md) for the associated scripts, thresholds, schedules and recovery procedures.
