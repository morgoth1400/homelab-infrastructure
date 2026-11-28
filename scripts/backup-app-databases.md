# Application Database Backups

This backup runs inside the Debian VM, independently of the Proxmox host configuration backup. It creates separate archives for Vaultwarden and n8n, using SQLite's online backup API rather than copying their live database files. Services do not need to be stopped while the backup is created. Each database is checked using `PRAGMA quick_check`, and the resulting archives are verified and provided with SHA-256 checksums.

## Scope

| Application | Contents |
|---|---|
| Vaultwarden | Consistent `db.sqlite3` snapshot and original file metadata |
| n8n | Consistent `database.sqlite` snapshot, instance `config` and original file metadata |

n8n's instance configuration may contain the encryption key needed to recover stored credentials. The backup is sensitive; actual archives are never committed to the public repository.

The archives are deliberately not complete application filesystem backups. Other state, such as Vaultwarden attachments and key files, n8n binary data, deployment configuration and private environment files, is covered by the full VM backup. Application database recovery should use the matching instance configuration and application version.

The 14-day retention applies independently to each application. Backups are stored under `/srv/backups/application-db/`, inside the VM and outside the Samba shares, so that the subsequent 04:00 Proxmox VM backup also captures them. These local copies improve recovery granularity but do not provide a separate physical copy by themselves. They are not encrypted; directory and archive permissions are restricted to root.

## Install and test on Debian

```bash
bash -n backup-app-databases.sh
sudo install -m 0700 backup-app-databases.sh /usr/local/sbin/
sudo install -m 0644 backup-app-databases.service /etc/systemd/system/
sudo install -m 0644 backup-app-databases.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl start backup-app-databases.service
sudo journalctl -u backup-app-databases.service -n 30 --no-pager
sudo ls -lh /srv/backups/application-db/{vaultwarden,n8n}
```

Once the manual execution succeeds, activate the timer:

```bash
sudo systemctl enable --now backup-app-databases.timer
systemctl list-timers backup-app-databases.timer
```

The timer runs at 03:00 in Debian's local timezone. Check its logs regularly to confirm the backup completes before Proxmox starts the VM backup. A successful checksum and database integrity check do not replace a tested application restoration.

## Restore considerations

Extract and verify the archive in a private working directory. Stop the affected application before replacing its database; preserve the current state, restore the database with matching ownership and permissions, and prevent stale SQLite WAL/SHM files from being paired with the restored snapshot. For n8n, the matching encryption configuration must be available. Perform recovery tests on an isolated VM before replacing production state, particularly with workflows that interact with external services.
