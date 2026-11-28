# Uptime Kuma

Uptime Kuma provides service availability monitoring and Telegram notifications. It receives backup-health reports from the Proxmox host and Debian VM in addition to checking HTTP(S), DNS and TCP availability.

## Deployment configuration

| Setting | Value |
|---|---|
| Image | `louislam/uptime-kuma:2.5.11` |
| Container | `uptime-kuma` |
| Network | External `proxy` bridge |
| Access | `https://uptime-kuma.home.arpa` via Caddy |
| Restart policy | `unless-stopped` |
| Database | SQLite |

## Design decisions

- Caddy forwards the internal HTTPS hostname to the container's port 3001. No direct host port is published.
- The public Caddy root CA certificate is mounted read-only and registered through `NODE_EXTRA_CA_CERTS`, allowing the monitor to validate privately issued HTTPS certificates without ignoring TLS errors.
- The service does not mount the Docker socket; availability checks use application protocols rather than access to the Docker daemon.
- Monitoring state and notification configuration persist in a bind mount. The dashboard has its own administrator account and is listed in Homepage using Docker discovery labels.

## Persistent storage

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/appdata/uptime-kuma` | `/app/data` | Persistent monitor configuration, database and history |
| `/srv/appdata/caddy/data/caddy/pki/authorities/local/root.crt` | `/app/caddy-root.crt` (read-only) | Public root CA for HTTPS validation |

## Deployment considerations

Ensure Caddy has generated its local CA and that the certificate exists before creating the container. The existing external `proxy` network is required. From `/opt/stacks/uptime-kuma/`:

```bash
sudo install -d -m 0750 -o 1000 -g 1000 /srv/appdata/uptime-kuma
docker compose config -q
docker compose up -d
docker compose ps
```

Ensure the corresponding Caddy route is present, then open the HTTPS URL and complete initial account and database setup. Refer to [Monitoring and Automation](../../docs/monitoring.md) for the monitor configuration, notification setup, Push monitors and operational verification procedures.

Monitor definitions, alert credentials and history are retained in the full VM backup. Do not publish the monitoring database, Telegram token or private Push URLs.
