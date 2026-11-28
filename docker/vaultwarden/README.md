# Vaultwarden

Vaultwarden provides self-hosted password management through Bitwarden-compatible clients. It is intended for private access via the homelab's internal network and Tailscale.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `vaultwarden/server:1.37.4` |
| Container | `vaultwarden` |
| Network | External `proxy` bridge |
| Access | `https://vaultwarden.home.arpa` via Caddy |
| Restart policy | `unless-stopped` |

## Design decisions

- The application does not publish its web port on the host. Caddy provides the HTTPS endpoint through the shared `proxy` network, and `DOMAIN` matches that URL.
- The local environment supplies the administrative token through `ADMIN_TOKEN`. Its actual value is not included in the repository.
- The Compose configuration includes `WEBSOCKET_ENABLED: 'true'`, a warning-level log setting and `no-new-privileges:true`.
- Account registration is currently enabled (`SIGNUPS_ALLOWED: 'true'`). Whether registration should remain enabled is an access-control decision to review after account provisioning; the original setting is preserved here.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/appdata/vaultwarden` | `/data` | Vault database and application state |

## Deployment considerations

Create a local `.env` using `.env.example` as a reference, supplying the private administrative token. Do not overwrite a working deployment's `.env` with the placeholder example. Ensure the external `proxy` network and application data directory exist, then run from `/opt/stacks/vaultwarden/`:

```bash
docker compose config -q
docker compose up -d
docker compose ps
```

Verify HTTPS access and trusted client synchronization. Recovery requires a consistent backup of the persistent application data and appropriate private settings; treat the vault backup as sensitive and store it securely.

The [application database backup](../../scripts/backup-app-databases.md) captures a consistent SQLite snapshot daily at 03:00 and retains 14 days of local archives. The full VM backup also preserves attachments and additional application state. See [Backup Strategy and Disaster Recovery](../../docs/disaster-recovery.md).
