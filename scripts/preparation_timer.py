#!/usr/bin/env python3
"""Install the per-user systemd timer for accounting preparation previews."""
import argparse
import fcntl
import hashlib
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


PROJECT = Path(__file__).resolve().parents[1]
UNIT = 'acctrepl-preparation-preview'


def unit_directory():
    config = os.environ.get('XDG_CONFIG_HOME')
    return (Path(config) if config and Path(config).is_absolute() else Path.home() / '.config') / 'systemd/user'


def unit_arg(value):
    value = str(value)
    if any(ord(char) < 32 or ord(char) == 127 for char in value):
        raise ValueError('A service argument contains a control character')
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('%', '%%') + '"'


def render(project, executable, *, hour, minute, timezone, include_commit=None, ssh_identity=None,
           publish_timestamp_only=False):
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        raise ValueError('Hour must be 0–23 and minute must be 0–59')
    if not re.fullmatch(r'[A-Za-z0-9_+/-]+', timezone):
        raise ValueError('Expected an IANA timezone name')
    try:
        ZoneInfo(timezone)
    except (ZoneInfoNotFoundError, ValueError) as exc:
        raise ValueError(f'Unknown IANA timezone {timezone!r}') from exc
    if include_commit and not re.fullmatch(r'(?:[a-f0-9]{40}|[a-f0-9]{64})', include_commit):
        raise ValueError('Supply a full lowercase Git commit hash with --include-commit')
    publisher = project / 'scripts/preparation_publish.py'
    if not publisher.is_file() or publisher.resolve() != publisher:
        raise ValueError(f'Expected a local, regular preview publisher at {publisher}')
    # The ":" ExecStart prefix disables systemd environment-variable substitution.
    args = [':' + str(executable), publisher, 'preview']
    if include_commit:
        args.extend(('--include-commit', include_commit))
    if publish_timestamp_only:
        args.append('--publish-timestamp-only')
    args.append('--notify')
    identity_environment = ''
    if ssh_identity is not None:
        identity = Path(ssh_identity).expanduser()
        if not identity.is_absolute():
            raise ValueError('Supply an absolute or home-relative SSH identity path')
        identity_environment = 'Environment=' + unit_arg('ACCTREPL_SSH_IDENTITY=' + str(identity)) + '\n'
    service = (
        '[Unit]\nDescription=Preview reviewed accounting preparation changes\n'
        '\n[Service]\nType=oneshot\nUMask=0077\n' + identity_environment + 'ExecStart=' + ' '.join(map(unit_arg, args)) + '\n'
    )
    timer = (
        '[Unit]\nDescription=Daily accounting preparation preview\n'
        f'\n[Timer]\nOnCalendar=*-*-* {hour:02}:{minute:02}:00 {timezone}\n'
        'Persistent=true\n'
        f'Unit={UNIT}.service\n'
        '\n[Install]\nWantedBy=timers.target\n'
    )
    return {UNIT + '.service': service, UNIT + '.timer': timer}


def marked(project, body):
    owner = hashlib.sha256(os.fsencode(project)).hexdigest()
    digest = hashlib.sha256(body.encode()).hexdigest()
    return f'# acctrepl preparation_timer.py {owner} {digest}\n{body}'


def verify_existing(project, path):
    try:
        mode = path.lstat().st_mode
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(mode):
        raise ValueError(f'Expected a regular unit file at {path}')
    current = path.read_bytes().decode('utf-8')
    _, _, body = current.partition('\n')
    if marked(project, body) != current:
        raise ValueError(f'Unit belongs to another checkout or was edited independently: {path}')
    return current


def install(project, directory, documents, *, dry_run=False, enable=True):
    directory = directory.expanduser().absolute()
    if directory.resolve() != directory:
        raise ValueError(f'Expected a unit directory without symlinks or traversal: {directory}')
    if enable and not dry_run and directory != unit_directory().absolute():
        raise ValueError('Use --no-enable with a custom unit directory')
    payloads = {directory / name: marked(project, body) for name, body in documents.items()}
    if dry_run:
        for path, payload in payloads.items():
            verify_existing(project, path)
            print(f'{path}\n{payload}')
        return
    directory.mkdir(parents=True, exist_ok=True)
    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        changed = {path: data for path, data in payloads.items() if verify_existing(project, path) != data}
        with tempfile.TemporaryDirectory(dir=directory) as stage:
            for path, data in changed.items():
                draft = Path(stage) / path.name
                draft.write_text(data, encoding='utf-8')
                draft.chmod(0o644)
            for path in changed:
                os.replace(Path(stage) / path.name, path)
    finally:
        os.close(fd)
    if enable:
        subprocess.run(['systemctl', '--user', 'daemon-reload'], check=True)
        subprocess.run(['systemctl', '--user', 'enable', '--now', UNIT + '.timer'], check=True)
    print(f'Prepared {UNIT}.timer in {directory}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--hour', type=int, default=0, help='Scheduled hour, 0–23 (default: 0)')
    parser.add_argument('--minute', type=int, default=0, help='Scheduled minute, 0–59 (default: 0)')
    parser.add_argument('--timezone', default='Asia/Singapore', help='IANA timezone (default: Asia/Singapore)')
    parser.add_argument('--include-commit', help='Pin an approved infrastructure commit for the preview')
    parser.add_argument('--ssh-identity', help='Optional private SSH identity pathname passed to Git')
    parser.add_argument('--publish-timestamp-only', action='store_true',
                        help='Automatically publish updates that change only the Pages progress timestamp')
    parser.add_argument('--unit-dir', type=Path, default=unit_directory(), help='Destination for the two unit files')
    parser.add_argument('--dry-run', action='store_true', help='Print the proposed units')
    parser.add_argument('--no-enable', action='store_true', help='Write unit files only and skip systemctl')
    args = parser.parse_args()
    try:
        documents = render(PROJECT, Path(sys.executable).absolute(), hour=args.hour, minute=args.minute,
                           timezone=args.timezone, include_commit=args.include_commit, ssh_identity=args.ssh_identity,
                           publish_timestamp_only=args.publish_timestamp_only)
        install(PROJECT, args.unit_dir, documents, dry_run=args.dry_run, enable=not args.no_enable)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f'{exc}\n')


if __name__ == '__main__':
    main()
