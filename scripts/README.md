# Proxmox Host Configuration Backup

For database-level backups of Vaultwarden and n8n inside the Debian VM, see [Application Database Backups](backup-app-databases.md).

For recurring backup freshness, mount and capacity checks on both hosts, see [Automated Backup Monitoring](backup-healthcheck.md).

This script complements the virtual machine backups by preserving the hypervisor's configuration separately. It is intended to run directly on Proxmox VE, not inside the Debian guest.

The script checks that `/mnt/backup-usb` is mounted, takes a consistent online SQLite backup of the `pmxcfs` configuration database, collects selected host configuration files, verifies the archive and writes a SHA-256 checksum. It retains 30 days of configuration archives, independently of Proxmox's VM backup retention policy. It does not copy VM disks.

## Installation

Copy the three deployment files to the Proxmox host. Confirm that `python3` is available, then install the script and systemd units:

```bash
sudo install -m 0700 backup-proxmox-config.sh /usr/local/sbin/backup-proxmox-config.sh
sudo install -m 0644 backup-proxmox-config.service /etc/systemd/system/backup-proxmox-config.service
sudo install -m 0644 backup-proxmox-config.timer /etc/systemd/system/backup-proxmox-config.timer
sudo systemctl daemon-reload
sudo systemctl start backup-proxmox-config.service
sudo journalctl -u backup-proxmox-config.service -n 30 --no-pager
```

After confirming the manual run succeeds, enable the daily timer:

```bash
sudo systemctl enable --now backup-proxmox-config.timer
systemctl list-timers backup-proxmox-config.timer
```

The timer is scheduled for 05:00 in the host's local timezone. To require the exact backup partition rather than merely a mounted filesystem, set `Environment=BACKUP_UUID=<filesystem-UUID>` in a systemd service override; obtain the UUID using `findmnt -no UUID --target /mnt/backup-usb`.

## Backup scope and security

Archives are written to `/mnt/backup-usb/proxmox-config/` with restricted permissions. They include the Proxmox configuration database and host settings for networking, storage mounting, SSH, user/group identities, sudo policy, selected package sources and local services. These archives can contain private keys, authentication information and other sensitive configuration. Do not publish them in the repository. Filesystem permissions do not replace disk encryption or physical protection.

The archives are not full host disk images and do not include local Linux password hashes or personal home directories. The Proxmox database can be useful for hypervisor recovery; host files are reference material and should be reviewed before restoration rather than blindly overwritten onto a new installation. Recreate the necessary local administrative accounts and verify access. See the Proxmox administration guide's pmxcfs recovery procedure for restoring its database.

## Verification

Verify the checksum from the archive directory using `sha256sum -c <archive>.sha256`, and list the archive using `tar -tzf <archive>`. A checksum verifies archive integrity, not the success of an actual host restoration. Test recovery separately before assuming a complete disaster-recovery procedure is validated.
