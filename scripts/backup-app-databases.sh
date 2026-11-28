#!/usr/bin/env bash
# Create consistent online SQLite backups inside the Debian VM.
set -Eeuo pipefail
umask 077

BACKUP_ROOT=/srv/backups/application-db
RETENTION_DAYS=14
VAULTWARDEN_DB=/srv/appdata/vaultwarden/db.sqlite3
N8N_DATA=/var/lib/docker/volumes/n8n_n8n-data/_data
N8N_DB="$N8N_DATA/database.sqlite"
N8N_CONFIG="$N8N_DATA/config"

log() { printf '[%s] %s\n' "$(date -Is)" "$*"; }
fail() { log "ERROR: $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || fail 'Run this script as root on Debian.'
for command in python3 flock tar sha256sum cmp; do
    command -v "$command" >/dev/null || fail "Missing dependency: $command"
done

exec 9>/run/lock/backup-app-databases.lock
flock -n 9 || fail 'Another application backup is running.'

for source in "$VAULTWARDEN_DB" "$N8N_DB" "$N8N_CONFIG"; do
    [[ -f "$source" && -r "$source" ]] || fail "Required source is unavailable: $source"
done

for dir in /srv/backups "$BACKUP_ROOT" "$BACKUP_ROOT/vaultwarden" "$BACKUP_ROOT/n8n"; do
    [[ ! -L "$dir" ]] || fail "Backup directory must not be a symbolic link: $dir"
    install -d -m 0700 -o root -g root -- "$dir"
done

STAGING=$(mktemp -d "$BACKUP_ROOT/.staging.XXXXXXXX")
trap 'rm -rf -- "$STAGING"' EXIT
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "$STAGING/vaultwarden" "$STAGING/n8n"

log 'Creating consistent SQLite snapshots of Vaultwarden and n8n.'
python3 - "$VAULTWARDEN_DB" "$N8N_DB" "$STAGING" <<'PY'
import sqlite3
import sys
from contextlib import closing
from pathlib import Path

staging = Path(sys.argv[3])
sources = [
    (Path(sys.argv[1]), staging / 'vaultwarden' / 'db.sqlite3'),
    (Path(sys.argv[2]), staging / 'n8n' / 'database.sqlite'),
]

for source_path, destination_path in sources:
    source_uri = source_path.resolve().as_uri() + '?mode=ro'
    with closing(sqlite3.connect(source_uri, uri=True, timeout=30)) as source:
        with closing(sqlite3.connect(destination_path)) as destination:
            source.backup(destination, pages=256, sleep=0.1)
            result = destination.execute('PRAGMA quick_check').fetchall()
            if result != [('ok',)]:
                raise RuntimeError(f'Integrity check failed for {destination_path.name}')
    destination_path.chmod(0o600)
    print(f'SQLite integrity check passed: {destination_path.parent.name}', flush=True)
PY

# Keep n8n's instance configuration alongside its database. It can contain
# the encryption key needed to access stored credentials after recovery.
install -m 0600 -- "$N8N_CONFIG" "$STAGING/n8n/config"
cmp -s -- "$N8N_CONFIG" "$STAGING/n8n/config" || fail 'n8n configuration changed during backup.'

# Record the original ownership and permissions for a controlled restore.
{
    printf 'Backup time (UTC): %s\n' "$STAMP"
    stat -c '%n | UID=%u GID=%g mode=%a' "$VAULTWARDEN_DB"
} > "$STAGING/vaultwarden/manifest.txt"
{
    printf 'Backup time (UTC): %s\n' "$STAMP"
    stat -c '%n | UID=%u GID=%g mode=%a' "$N8N_DB" "$N8N_CONFIG"
} > "$STAGING/n8n/manifest.txt"

# Finish and verify both archives before publishing or pruning anything.
for app in vaultwarden n8n; do
    name="${app}-db-${STAMP}.tar.gz"
    archive="$BACKUP_ROOT/$app/$name"
    [[ ! -e "$archive" && ! -e "$archive.sha256" ]] || fail "Backup already exists: $name"
    log "Creating and verifying $app archive."
    tar -czf "$STAGING/$name" -C "$STAGING" "$app"
    tar -tzf "$STAGING/$name" >/dev/null
    (cd "$STAGING" && sha256sum "$name" > "$name.sha256")
done

for app in vaultwarden n8n; do
    name="${app}-db-${STAMP}.tar.gz"
    destination="$BACKUP_ROOT/$app"
    mv -- "$STAGING/$name" "$destination/$name"
    mv -- "$STAGING/$name.sha256" "$destination/$name.sha256"
    chmod 0600 -- "$destination/$name" "$destination/$name.sha256"
    (cd "$destination" && sha256sum -c "$name.sha256")
done

# Retain 14 days, only deleting our own precisely named expired archives.
for app in vaultwarden n8n; do
    while IFS= read -r -d '' old; do
        base=${old##*/}
        [[ "$base" =~ ^${app}-db-[0-9]{8}T[0-9]{6}Z\.tar\.gz$ ]] || continue
        log "Pruning expired backup: $base"
        rm -f -- "$old" "$old.sha256"
    done < <(find "$BACKUP_ROOT/$app" -maxdepth 1 -type f -name "${app}-db-*.tar.gz" \
        -mtime +$((RETENTION_DAYS - 1)) -print0)
done

log "Application database backups completed: $BACKUP_ROOT"
