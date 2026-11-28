#!/usr/bin/env python3
"""Report backup freshness and capacity to an Uptime Kuma Push monitor."""

import argparse
import json
import os
import re
import shutil
import ssl
import stat
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlencode, urlsplit, urlunsplit
from urllib.request import HTTPRedirectHandler, HTTPSHandler, Request, build_opener

DAILY_MAX_AGE = 26 * 3600
WEEKLY_MAX_AGE = 9 * 24 * 3600
GIB = 1024 ** 3
BACKUP_MOUNT = Path('/mnt/backup-usb')
APP_BACKUPS = Path('/srv/backups/application-db')


@dataclass
class Check:
    name: str
    ok: bool
    detail: str


def regular_file(path):
    """Return metadata only for nonempty regular files (not symlinks)."""
    try:
        info = path.lstat()
        return info if stat.S_ISREG(info.st_mode) and info.st_size > 0 else None
    except OSError:
        return None


def has_checksum_manifest(path):
    sidecar = Path(str(path) + '.sha256')
    if not regular_file(sidecar):
        return False
    try:
        with sidecar.open(encoding='utf-8') as stream:
            line = stream.readline(512).rstrip('\r\n')
        return re.fullmatch(r'[0-9a-fA-F]{64} [ *]' + re.escape(path.name), line) is not None
    except (OSError, UnicodeError):
        return False


def latest_backup(name, directory, pattern, max_age, checksum=False, now=None):
    """Find the newest complete-looking archive, without rereading its contents."""
    now = time.time() if now is None else now
    directory = Path(directory)
    try:
        candidates = []
        for path in directory.glob(pattern):
            info = regular_file(path)
            if info and (not checksum or has_checksum_manifest(path)):
                candidates.append((info.st_mtime, path))
        if not candidates:
            return Check(name, False, 'no nonempty backup' + (' with checksum manifest' if checksum else ''))
        timestamp, _ = max(candidates, key=lambda item: item[0])
        age = now - timestamp
        if age < -300:
            return Check(name, False, 'backup timestamp is in the future; verify clock')
        if age > max_age:
            return Check(name, False, f'latest backup is {age / 3600:.1f}h old')
        return Check(name, True, f'latest backup is {max(0, age) / 3600:.1f}h old')
    except OSError:
        return Check(name, False, 'cannot inspect backup directory')


def capacity(name, path, min_free_gib, min_free_fraction):
    try:
        usage = shutil.disk_usage(path)
        required = max(min_free_gib * GIB, usage.total * min_free_fraction)
        detail = f'{usage.free / GIB:.1f} GiB free; minimum {required / GIB:.1f} GiB'
        return Check(name, usage.free >= required, detail)
    except OSError:
        return Check(name, False, 'cannot measure disk space')


def verify_backup_mount(mount):
    if mount.is_symlink() or not os.path.ismount(mount):
        return Check('USB storage', False, 'backup disk not mounted')
    expected = os.environ.get('BACKUP_DISK_UUID', '').strip()
    if expected:
        try:
            actual = subprocess.check_output(
                ['findmnt', '-n', '-o', 'UUID', '--mountpoint', str(mount)],
                text=True, timeout=5, stderr=subprocess.DEVNULL,
            ).strip()
            if actual.lower() != expected.lower():
                return Check('USB storage', False, 'unexpected filesystem UUID')
        except (OSError, subprocess.SubprocessError):
            return Check('USB storage', False, 'cannot verify filesystem UUID')
    return Check('USB storage', True, 'mounted')


def check_proxmox(mount=BACKUP_MOUNT):
    mount = Path(mount)
    mounted = verify_backup_mount(mount)
    if not mounted.ok:
        return [mounted]
    return [
        mounted,
        capacity('USB capacity', mount, 100, 0.15),
        latest_backup('Debian VM', mount / 'dump', 'vzdump-qemu-100-*.vma.zst', DAILY_MAX_AGE),
        latest_backup('Proxmox configuration', mount / 'proxmox-config', 'proxmox-config-*.tar.gz', DAILY_MAX_AGE, checksum=True),
    ]


def check_debian():
    return [
        capacity('Debian backup filesystem', Path('/srv/backups'), 5, 0.10),
        latest_backup('Immich', '/srv/media/immich/backups', 'immich-db-backup-*.sql.gz', DAILY_MAX_AGE),
        latest_backup('Trilium daily', '/srv/appdata/trilium/backup', 'backup-daily.db', DAILY_MAX_AGE),
        latest_backup('Trilium weekly', '/srv/appdata/trilium/backup', 'backup-weekly.db', WEEKLY_MAX_AGE),
        latest_backup('Vaultwarden', APP_BACKUPS / 'vaultwarden', 'vaultwarden-db-*.tar.gz', DAILY_MAX_AGE, checksum=True),
        latest_backup('n8n', APP_BACKUPS / 'n8n', 'n8n-db-*.tar.gz', DAILY_MAX_AGE, checksum=True),
    ]


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def push_status(checks):
    # The token in the URL is confidential. Never log the URL or raw exceptions.
    raw_url = os.environ.get('KUMA_PUSH_URL', '').strip()
    parsed = urlsplit(raw_url)
    if (parsed.scheme != 'https' or not parsed.hostname or parsed.username
            or parsed.password or not re.fullmatch(r'/api/push/[^/]+', parsed.path)
            or 'REPLACE' in parsed.path):
        raise ValueError('KUMA_PUSH_URL must contain a valid HTTPS Push URL')
    failed = [check for check in checks if not check.ok]
    status = 'down' if failed else 'up'
    message = '; '.join(f'{check.name}: {check.detail}' for check in failed)
    if not failed:
        message = f'All {len(checks)} backup checks passed'
    query = urlencode({'status': status, 'msg': message[:240]})
    url = urlunsplit((parsed.scheme, parsed.netloc, parsed.path, query, ''))
    context = ssl.create_default_context()
    extra_ca = os.environ.get('KUMA_CA_FILE', '').strip()
    if extra_ca:
        context.load_verify_locations(cafile=extra_ca)
    opener = build_opener(NoRedirect(), HTTPSHandler(context=context))
    with opener.open(Request(url, headers={'User-Agent': 'homelab-backup-healthcheck/1.0'}), timeout=15) as response:
        result = json.loads(response.read(4096))
        if response.status != 200 or result.get('ok') is not True:
            raise RuntimeError('Kuma did not acknowledge the report')
    print(f'Kuma acknowledged status={status}', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('profile', choices=['proxmox', 'debian'])
    parser.add_argument('--check-only', action='store_true', help='Run checks without contacting Kuma')
    args = parser.parse_args()
    checks = check_proxmox() if args.profile == 'proxmox' else check_debian()
    for check in checks:
        print(f'{"OK" if check.ok else "FAIL"} | {check.name} | {check.detail}', flush=True)
    overall_ok = all(check.ok for check in checks)
    if not args.check_only:
        try:
            push_status(checks)
        except Exception as exc:
            # Avoid printing a confidential Push URL (including via HTTP errors).
            print(f'ERROR | Cannot report to Kuma ({type(exc).__name__})', flush=True)
            return 2
    return 0 if overall_ok else 1


if __name__ == '__main__':
    raise SystemExit(main())
