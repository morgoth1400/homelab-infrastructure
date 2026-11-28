#!/usr/bin/env bash
# Back up the Proxmox host configuration to a separate, mounted disk.
set -Eeuo pipefail
umask 077

BACKUP_MOUNT="${BACKUP_MOUNT:-/mnt/backup-usb}"
BACKUP_UUID="${BACKUP_UUID:-}"
RETENTION_DAYS=30

log() { printf '[%s] %s\n' "$(date -Is)" "$*"; }
fail() { log "ERROR: $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || fail 'Run this script as root.'
for command in mountpoint findmnt flock python3 tar sha256sum; do
    command -v "$command" >/dev/null || fail "Missing dependency: $command"
done

exec 9>/run/lock/backup-proxmox-config.lock
flock -n 9 || fail 'Another configuration backup is running.'

# Never write backups to the host's root filesystem if the disk is absent.
[[ "$BACKUP_MOUNT" != / && ! -L "$BACKUP_MOUNT" ]] || fail 'Invalid mount path.'
mountpoint -q -- "$BACKUP_MOUNT" || fail "Backup disk is not mounted: $BACKUP_MOUNT"
if [[ -n "$BACKUP_UUID" ]]; then
    mounted_uuid=$(findmnt -n -o UUID --target "$BACKUP_MOUNT")
    [[ "$mounted_uuid" == "$BACKUP_UUID" ]] || fail 'Unexpected filesystem UUID.'
fi

BACKUP_DIR="$BACKUP_MOUNT/proxmox-config"
[[ ! -L "$BACKUP_DIR" ]] || fail 'Backup directory must not be a symbolic link.'
install -d -m 0700 -- "$BACKUP_DIR"
STAGING=$(mktemp -d "$BACKUP_DIR/.staging.XXXXXXXX")
trap 'rm -rf -- "$STAGING"' EXIT

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
NAME="proxmox-config-${STAMP}.tar.gz"
ARCHIVE="$BACKUP_DIR/$NAME"
[[ ! -e "$ARCHIVE" && ! -e "$ARCHIVE.sha256" ]] || fail 'Backup already exists.'

log 'Creating a consistent snapshot of the Proxmox configuration database.'
mkdir -p "$STAGING/pmxcfs"
python3 - "$STAGING/pmxcfs/config.db" <<'PY'
import sqlite3
import sys
from contextlib import closing

path = '/var/lib/pve-cluster/config.db'
with closing(sqlite3.connect(f'file:{path}?mode=ro', uri=True, timeout=30)) as source:
    with closing(sqlite3.connect(sys.argv[1])) as destination:
        source.backup(destination)
        result = destination.execute('PRAGMA quick_check').fetchall()
        if result != [('ok',)]:
            raise RuntimeError(f'Configuration database integrity check failed: {result}')
PY

# The pmxcfs database contains Proxmox storage, firewall, user and job settings.
# Keep relevant host-specific files as well; optional files may not exist.
paths=(
    etc/fstab
    etc/hostname
    etc/hosts
    etc/network/interfaces
    etc/network/interfaces.d
    etc/ssh
    etc/passwd
    etc/group
    etc/sudoers
    etc/sudoers.d
    etc/vzdump.conf
    etc/apt/sources.list
    etc/apt/sources.list.d
    etc/systemd/system
    usr/local/sbin/backup-proxmox-config.sh
)
present=()
for path in "${paths[@]}"; do
    if [[ -e "/$path" || -L "/$path" ]]; then
        present+=("$path")
    else
        log "Skipping absent optional path: /$path"
    fi
done

{
    printf 'Backup time (UTC): %s\n' "$STAMP"
    printf 'Host: %s\n' "$(hostname)"
    pveversion -v
} > "$STAGING/manifest.txt"

log 'Creating compressed configuration archive.'
tar -czf "$STAGING/$NAME" -C / "${present[@]}" \
    -C "$STAGING" pmxcfs/config.db manifest.txt

log 'Verifying archive readability and calculating SHA-256.'
tar -tzf "$STAGING/$NAME" >/dev/null
(cd "$STAGING" && sha256sum "$NAME" > "$NAME.sha256")

# Publish only a completed backup, then apply retention to our own archives.
mv -- "$STAGING/$NAME" "$ARCHIVE"
mv -- "$STAGING/$NAME.sha256" "$ARCHIVE.sha256"
chmod 0600 -- "$ARCHIVE" "$ARCHIVE.sha256"
(cd "$BACKUP_DIR" && sha256sum -c "$NAME.sha256")

while IFS= read -r -d '' old; do
    base=${old##*/}
    [[ "$base" =~ ^proxmox-config-[0-9]{8}T[0-9]{6}Z\.tar\.gz$ ]] || continue
    log "Pruning expired configuration backup: $base"
    rm -f -- "$old" "$old.sha256"
done < <(find "$BACKUP_DIR" -maxdepth 1 -type f -name 'proxmox-config-*.tar.gz' \
    -mtime +$((RETENTION_DAYS - 1)) -print0)

log "Configuration backup completed: $ARCHIVE"
