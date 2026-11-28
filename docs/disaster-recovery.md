# Backup Strategy and Disaster Recovery

The infrastructure uses a three-level backup strategy designed to recover the entire Debian application environment, individual critical databases, and the Proxmox hypervisor configuration. The strategy is implemented with native application backups, Proxmox `vzdump`, and scheduled custom scripts. The initial VM restoration and backup-generation checks have been completed successfully.

## 1. Backup architecture

| Level | Scope | Backup location | Recovery purpose |
|---|---|---|---|
| 1 — Hypervisor configuration | Proxmox configuration database and host settings | External HDD, `/mnt/backup-usb/proxmox-config/` | Rebuild or recover the hypervisor configuration |
| 2 — Application databases | Immich, TriliumNext, Vaultwarden and n8n | Within the Debian VM | Recover a critical application's database without replacing the entire VM |
| 3 — Full virtual machine | Debian OS, application containers, persistent data, media and application backup files stored on the VM disk | External HDD, Proxmox storage `backup-usb` | Restore the complete application environment |

The application-level backups are intentionally stored inside the Debian VM. The later VM backup therefore also captures their database snapshots and supporting files. This provides application-consistent recovery points and more granular restoration without duplicating the full application environment in separate backup sets. It does not create an additional independent physical copy.

```mermaid
flowchart TD
    Apps[Critical application databases] --> AppBackups[Database backups inside Debian]
    AppBackups --> VM[Debian VM disk]
    VM -->|vzdump| HDD[External 1 TB HDD]
    PVE[Proxmox host configuration] -->|Custom backup script| HDD
```

## 2. Backup schedule and retention

The daily backup window runs from 02:00 to 05:00 in the respective machine's local timezone (CET/CEST in the reference deployment). The VM backup is scheduled after the application database backups, so that those files can be included in the VM archive.

| Time | Backup | Execution mechanism | Retention |
|---|---|---|---|
| 02:00 | Immich PostgreSQL dump | Application-native scheduled backup | 14 daily backups |
| Application-managed | TriliumNext note database | Application-native scheduled backup | Daily and weekly rotating snapshots observed |
| 03:00 | Vaultwarden and n8n SQLite snapshots | Debian systemd timer | 14 days per application |
| 04:00 | Full Debian VM (VM 100) | Proxmox scheduled `vzdump` job | 7 daily and 4 weekly recovery points |
| 05:00 | Proxmox host configuration | Proxmox systemd timer | 30 days |

TriliumNext manages its own backup cadence; its schedule is not assumed to be a configurable fixed time within this window. The two custom scripts use time-based retention: multiple manual runs on the same day can temporarily produce more copies than the number of retained days. Both prune their own expired archive files only after creating and verifying new backups.

The time separation reduces normal overlap but is not a cross-system dependency or guarantee of completion. If an application backup fails or takes unusually long, the VM backup can still run. Review backup status and logs to confirm the intended recovery points have been created. Both custom systemd timers use `Persistent=true` so missed timer executions can be triggered when the corresponding machine becomes available again.

## 3. External backup storage

A dedicated 1 TB USB HDD (approximately 931.5 GiB of raw capacity) is connected directly to the Proxmox host. It uses an ext4 partition and is mounted at `/mnt/backup-usb`. It remains separate from the SSD holding the Proxmox installation and VM disks.

### Persistent mounting

The existing ext4 filesystem is mounted by its filesystem UUID rather than its changeable Linux device name. The `/etc/fstab` entry follows this pattern, with the actual UUID kept outside the public repository:

```fstab
UUID=<BACKUP_DISK_UUID> /mnt/backup-usb ext4 defaults,nofail,x-systemd.device-timeout=10s 0 2
```

The `nofail` option allows the host to boot even if the external disk is absent. The disk must still be present for external backups to succeed.

### Register the Proxmox backup storage

The mounted disk is registered as a Directory storage restricted to backup content:

```bash
sudo pvesm add dir backup-usb \
  --path /mnt/backup-usb \
  --content backup \
  --is_mountpoint yes
```

The `is_mountpoint` requirement prevents Proxmox from treating an unmounted directory on the internal SSD as the backup disk. The custom host configuration backup separately checks the mount before creating its own files. A disconnected or incorrectly mounted disk must be investigated before attempting another backup.

Useful checks on the Proxmox host:

```bash
findmnt /mnt/backup-usb
sudo pvesm status
df -h /mnt/backup-usb
```

Only one filesystem should be mounted at this path. Avoid mounting the same partition repeatedly over the same directory. Unmount the disk only when no backup or other process is using it, and remount it before the next job.

## 4. Proxmox host configuration backup

The host configuration is protected separately because a VM archive does not restore the hypervisor's own configuration.

The [host backup script](../scripts/backup-proxmox-config.sh) is executed on Proxmox VE by a systemd oneshot service and a daily timer. See the [installation and verification instructions](../scripts/README.md).

The script:

- Verifies that the external filesystem is mounted, and supports an additional expected-UUID check.
- Prevents concurrent runs with a lock.
- Uses SQLite's online backup API to capture a consistent copy of `/var/lib/pve-cluster/config.db`, which contains the Proxmox cluster filesystem configuration.
- Verifies the database with SQLite `PRAGMA quick_check` and collects selected host configuration files.
- Captures relevant networking, mount configuration, SSH settings, identity records, sudo policy, package repository settings and local service definitions.
- Creates a timestamped compressed archive, verifies that it is readable and generates a SHA-256 checksum.
- Applies restrictive file permissions and retains configuration archives for 30 days.

Backups are stored under `/mnt/backup-usb/proxmox-config/`. The timestamp in each archive name is UTC. Files contain sensitive configuration, including potential authentication or key material; they are never included in the public repository.

The archive is not a complete host disk image and does not contain all local operating-system account secrets or home directories. It complements the reinstall-and-recover workflow rather than replacing it.

## 5. Critical application database backups

### Immich

Immich creates its PostgreSQL database dumps through its native backup schedule at 02:00. The backup inventory confirmed 14 daily compressed SQL dumps in `/srv/media/immich/backups/`. The media library under `/srv/media/immich/` and database-related state are retained in the complete VM backup. A database dump alone cannot recover the original photos and videos; the matching library files are also required.

### TriliumNext

TriliumNext's application-managed backups are stored under `/srv/appdata/trilium/backup/`. The observed rotating files are `backup-daily.db` and `backup-weekly.db`. These provide note database recovery points independent of replacing the complete VM. The full virtual machine backup captures the remainder of the application's data directory as well as these snapshots.

### Vaultwarden and n8n

The [application database backup script](../scripts/backup-app-databases.sh) runs inside Debian every day at 03:00 using a systemd service and timer. See its [deployment instructions](../scripts/backup-app-databases.md).

| Application | Source | Included in its individual backup |
|---|---|---|
| Vaultwarden | `/srv/appdata/vaultwarden/db.sqlite3` | Consistent SQLite database snapshot and file ownership/permission metadata |
| n8n | `/var/lib/docker/volumes/n8n_n8n-data/_data/` | Consistent `database.sqlite` snapshot, matching instance `config` file and file ownership/permission metadata |

The n8n instance configuration is preserved alongside the database because it can contain the key needed to decrypt existing stored credentials. The script uses SQLite's online backup API rather than copying active database files. It verifies both snapshots, creates separate timestamped archives, adds SHA-256 checksums and retains 14 days of archives for each application.

The local backup directories are root-owned with permissions restricted to the administrator running as root and are outside the Samba shares:

```text
/srv/backups/application-db/
├── vaultwarden/
│   ├── vaultwarden-db-<UTC_TIMESTAMP>.tar.gz
│   └── vaultwarden-db-<UTC_TIMESTAMP>.tar.gz.sha256
└── n8n/
    ├── n8n-db-<UTC_TIMESTAMP>.tar.gz
    └── n8n-db-<UTC_TIMESTAMP>.tar.gz.sha256
```

These individual archives protect the selected databases and, for n8n, instance configuration. They are not complete application directory backups. Additional data such as Vaultwarden attachments and key files, n8n binary data, deployment secrets and other persistent state is covered by the full VM backup.

## 6. Complete Debian VM backup

The scheduled Proxmox backup job uses the following settings:

| Setting | Value |
|---|---|
| Source | VM 100 (`debian`) |
| Destination | `backup-usb` |
| Schedule | Daily at 04:00 |
| Backup mode | Snapshot |
| Compression | Zstandard (`zstd`) |
| Retention | 7 daily and 4 weekly recovery points |

Snapshot mode allows the VM to continue providing services during the backup, with QEMU Guest Agent improving filesystem consistency. Application-level database backups complement the VM snapshot because filesystem consistency alone is not a guarantee of application-level consistency.

A manual backup can be initiated on Proxmox when needed:

```bash
sudo vzdump 100 --storage backup-usb --mode snapshot --compress zstd
```

The initial test produced a compressed `.vma.zst` archive of 30.50 GB in 4 minutes and 48 seconds. Although the VM disk is provisioned at 400 GiB, 344.25 GiB was reported as zero data, substantially reducing the size of the archived backup. Backup duration and archive size will increase as data grows.

At the initial observed size, retaining up to 11 daily and weekly recovery points would consume approximately 336 GB before accounting for storage overhead and other files. This is a starting estimate, not a permanent capacity guarantee. Leave sufficient space to create a new archive before retention pruning, review disk usage regularly and adjust the policy if the media library grows.

## 7. Recovery procedures

### Recover an individual application database

1. Identify the required recovery point and confirm compatibility with the deployed application version.
2. Locate the native backup or the relevant archive. If recovering after loss of the entire VM, first restore the VM or extract the corresponding files using a recovery environment.
3. For a custom archive, verify the SHA-256 checksum from its archive directory and inspect its contents before extracting it into a private directory.
4. Stop the affected application, preserve its current state and follow its supported database recovery procedure. Ensure any SQLite WAL and SHM files match the restored state; do not accidentally pair stale sidecar files with a restored database snapshot.
5. For n8n, preserve the matching encryption configuration. For Immich, restore the corresponding media library as well as the PostgreSQL dump. For Vaultwarden, retain the relevant additional application files when needed.
6. Restore correct ownership and permissions, restart the application and verify that the expected data and credentials are available. Test recovery in isolation before replacing production data.

These procedures are application-specific. The successful creation of a database backup does not by itself prove that an application-level restore has been tested.

### Recover the complete Debian VM

1. Ensure Proxmox is operational and the external backup storage is mounted and available.
2. Select the desired archive in the `backup-usb` storage's **Backups** view and choose **Restore**.
3. For a recovery test, select a new unused VM ID and `local-lvm` as the target storage. Do not overwrite the production VM. Leave automatic startup and start-after-restore disabled until the test environment is isolated.
4. Disconnect the restored VM's network adapter before booting it. This prevents duplicate network identities and avoids triggering production n8n workflows or interacting with external systems during the test.
5. Boot the restored VM using the Proxmox console. Verify Debian startup, storage, service status, Docker projects and the presence of persistent data. The production VM may be shut down temporarily to free resources, provided administration is performed through the local Proxmox address rather than relying on DNS or Tailscale provided by the guest.
6. Shut down the test VM before returning production to service. Remove the temporary test VM only after verifying its identity, ensuring the production VM remains intact.

For an actual disaster recovery, restore into the intended replacement environment, verify the network identity and access controls, and reconnect production networking only when safe. Validate DNS, Caddy HTTPS trust, Tailscale access, application logins and the expected persistent data before declaring recovery complete.

### Recover after failure of the Proxmox SSD

1. Install a compatible Proxmox VE version on the replacement disk, using the [deployment guide](installation.md) as reference. Do not format the external backup drive.
2. Mount the external HDD by its UUID and verify the configuration archives and VM backups.
3. Recover the Proxmox configuration database using the documented `pmxcfs` recovery procedure appropriate to the installed version. Review the archived host-specific configuration files rather than blindly overwriting the new host's settings. Recreate required local administrative accounts and confirm console access before applying firewall or SSH restrictions.
4. Verify network configuration, storage definitions, backup jobs and management access. The recovered configuration database may already contain guest definitions for disks that no longer exist; reconcile those definitions before restoring the VM, or use a new unused VM ID for initial recovery validation. Restore the Debian VM from the external backup storage to the intended VM disk storage without overwriting any unrelated guest.
5. Validate the full environment and re-enable scheduled backups only after checking their destinations and configurations.

The full hypervisor recovery procedure has not been exercised on a replacement host. The tested full-VM recovery demonstrates that the application environment can be restored from its archive; recovering the hypervisor itself remains a separate procedure.

## 8. Verification and operational checks

| Check | Validation evidence |
|---|---|
| Initial full VM backup | Completed successfully; 30.50 GB archive in 4m 48s |
| Full VM restoration | Successfully restored and checked as a separate test VM, without replacing production |
| Proxmox configuration backup | Manual run completed, archive readability and checksum verified; initial archive approximately 47 KB; daily timer enabled |
| Immich native backups | Fourteen daily compressed SQL dumps observed in the backup directory |
| TriliumNext native backups | Daily and weekly database backup files observed |
| Vaultwarden and n8n database backup | Backup generation and integrity checks confirmed by the administrator; individual application restoration is not recorded as tested |
| Complete bare-metal host recovery | Not yet tested |

Operational checks on Proxmox:

```bash
sudo pvesm status
df -h /mnt/backup-usb
systemctl list-timers backup-proxmox-config.timer
sudo journalctl -u backup-proxmox-config.service -n 30 --no-pager
```

Operational checks inside Debian:

```bash
systemctl list-timers backup-app-databases.timer
sudo journalctl -u backup-app-databases.service -n 30 --no-pager
sudo ls -lh /srv/backups/application-db/{vaultwarden,n8n}
sudo ls -lh /srv/media/immich/backups/ /srv/appdata/trilium/backup/
```

Review Proxmox's scheduled backup task results as well. An initial successful run confirms the procedure at that point in time; regular checks and periodic restore tests are required to maintain confidence as the infrastructure changes.

## 9. Limitations and future improvements

- The VM and independent host archives are both stored on the same external HDD. Application database archives produced inside the VM also rely on the full VM backup for physical separation. The current design has two physical storage devices, not a complete 3-2-1 backup strategy.
- The external HDD remains connected to the server. Simultaneous disk failure, theft, ransomware or other events affecting both devices can still cause data loss. An encrypted offline or off-site copy of irreplaceable data would address this exposure.
- The backup files are not encrypted. Restrictive directory and file permissions provide access control on the host, but cannot protect a drive that is physically removed or accessed by a privileged attacker.
- The daily schedule targets a maximum normal gap of approximately 24 hours between complete VM recovery points, assuming successful jobs. RTO is not yet formally measured; the backup duration is not a restoration-time measurement.
- Application-specific and bare-metal recovery exercises should be performed periodically. Backup freshness and storage capacity are automatically monitored through Uptime Kuma; missed-heartbeat and backup-failure notification behavior should be tested periodically. See [Automation and Monitoring](monitoring.md).

## References

- [Proxmox VE backup and restore documentation](https://pve.proxmox.com/pve-docs/chapter-vzdump.html)
- [Proxmox cluster filesystem recovery](https://pve.proxmox.com/pve-docs/chapter-pmxcfs.html)
- [Immich backup and restore](https://docs.immich.app/administration/backup-and-restore/)
- [TriliumNext backup documentation](https://docs.triliumnotes.org/user-guide/setup/backup)
- [Vaultwarden backup guidance](https://github.com/dani-garcia/vaultwarden/wiki/Backing-up-your-vault)
- [Python SQLite backup API](https://docs.python.org/3/library/sqlite3.html#sqlite3.Connection.backup)
