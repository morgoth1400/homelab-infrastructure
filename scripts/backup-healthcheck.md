# Automated Backup Monitoring

Two Uptime Kuma Push monitors receive backup-health reports from independent systemd timers on the Proxmox host and Debian VM. The script reads backup metadata and disk capacity without touching production databases or changing backup files. It requires Python 3's standard library only.

## Checks

| Profile | Check | Threshold |
|---|---|---|
| `proxmox` | USB backup mount | Must be mounted; optional expected filesystem UUID |
| `proxmox` | USB free capacity | At least 100 GiB and 15% free |
| `proxmox` | VM 100 archive | Nonempty archive no older than 26 hours |
| `proxmox` | Proxmox configuration archive | Nonempty archive and checksum manifest, no older than 26 hours |
| `debian` | Backup filesystem free capacity | At least 5 GiB and 10% free |
| `debian` | Immich SQL dump | No older than 26 hours |
| `debian` | TriliumNext daily backup | No older than 26 hours |
| `debian` | TriliumNext weekly backup | No older than nine days |
| `debian` | Vaultwarden and n8n archives | Each no older than 26 hours, with a checksum manifest |

The daily threshold includes a two-hour tolerance for scheduling variations. These are metadata checks, not repeated archive integrity tests. The backup scripts already verify their own newly created archives. A recent file or checksum manifest is not proof that its contents can be restored, particularly for a VM archive in progress; scheduled backup task results and periodic recovery tests remain necessary.

## Configure Uptime Kuma

Create two **Push** monitors with distinct names (`Proxmox Backup Health` and `Application Backup Health`), a heartbeat interval of 900 seconds and zero retries. Attach the existing Telegram notification channel. Save each monitor's generated Push URL privately. Treat the token as a secret and do not commit it to GitHub.

## Install on each host

Copy the script, templated service and templated timer to both hosts. From the directory containing them:

```bash
sudo install -m 0700 backup-healthcheck.py /usr/local/sbin/
sudo install -m 0644 backup-healthcheck@.service /etc/systemd/system/
sudo install -m 0644 backup-healthcheck@.timer /etc/systemd/system/
sudo install -d -m 0700 /etc/homelab-backup-health
sudo systemctl daemon-reload
```

On Proxmox, install the Proxmox environment example as `proxmox.env`; inside Debian, install the Debian example as `debian.env`. Edit each environment file using `sudo nano`, replacing its placeholder with the corresponding Push URL from Kuma. Use the URL including or excluding its generated query parameters; the script replaces the query with the current status. The files must be readable only by root.

```bash
# Proxmox only
sudo install -m 0600 proxmox-healthcheck.env.example /etc/homelab-backup-health/proxmox.env
sudo nano /etc/homelab-backup-health/proxmox.env

# Debian only
sudo install -m 0600 debian-healthcheck.env.example /etc/homelab-backup-health/debian.env
sudo nano /etc/homelab-backup-health/debian.env
```

For Proxmox, securely copy the existing public Caddy root certificate (not its private key) to `/etc/homelab-backup-health/caddy-root.crt`, and verify its fingerprint against the trusted certificate. If Debian does not already trust the CA via its system trust store, set `KUMA_CA_FILE` there too. Ensure both hosts resolve `uptime-kuma.home.arpa` correctly. TLS verification remains enabled.

Optionally set `BACKUP_DISK_UUID` on Proxmox to the filesystem UUID reported by `findmnt -no UUID --target /mnt/backup-usb`. This detects a mounted but incorrect replacement filesystem.

## Validate and schedule

On each host, use the matching profile (`proxmox` or `debian`):

```bash
PROFILE=proxmox  # Change to debian on the VM
sudo python3 /usr/local/sbin/backup-healthcheck.py "$PROFILE" --check-only
sudo systemctl start "backup-healthcheck@$PROFILE.service"
sudo journalctl -u "backup-healthcheck@$PROFILE.service" -n 30 --no-pager
sudo systemctl enable --now "backup-healthcheck@$PROFILE.timer"
systemctl list-timers "backup-healthcheck@$PROFILE.timer"
```

Verify that the appropriate Push monitor turns green and that the timer runs every ten minutes. A stale or missing backup results in `down`; a completely missed heartbeat also triggers the corresponding monitor's notification after its interval. To test the missed-heartbeat behavior safely, stop only the healthcheck timer and wait for the alert, then re-enable it and run the service manually. Do not delete real backups for testing.

## Limitations

Because Uptime Kuma runs in the monitored Debian VM, an outage of the VM, Kuma itself or the entire host can prevent notification delivery. This architecture detects backup problems when the monitoring service is reachable; it is not an external availability monitor. Store the private Push URLs securely and never include them in screenshots or version control.
