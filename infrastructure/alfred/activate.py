#!/usr/bin/env python3
"""Install the static holding page and gracefully add its shared Caddy route."""

from datetime import datetime, timezone
from pathlib import Path
import os
import shutil
import subprocess


STAGING = Path(__file__).resolve().parent
TARGET = Path('/home/super/stacks/alfred')
CADDYFILE = Path('/home/super/stacks/automation-framework/infrastructure/caddy/Caddyfile')
BEGIN = '# BEGIN ALFRED MANAGED ROUTE'
END = '# END ALFRED MANAGED ROUTE'


def run(*command: str, **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(command, check=True, text=True, **kwargs)


def write_mounted_config(content: str) -> None:
    # Keep the existing inode: Caddy has this individual file bind-mounted.
    with CADDYFILE.open('w') as stream:
        stream.write(content)
        stream.flush()
        os.fsync(stream.fileno())


def main() -> None:
    if STAGING == TARGET:
        raise SystemExit('Run this installer from its uploaded staging directory.')
    if TARGET.exists() and not (TARGET / '.alfred-static-managed').is_file():
        raise SystemExit('Deployment path already exists and is not managed by this installer.')
    original = CADDYFILE.read_text()
    fragment = (STAGING / 'alfred.caddy').read_text().strip()
    managed = f'{BEGIN}\n{fragment}\n{END}\n'
    if original.count(BEGIN) != original.count(END) or original.count(BEGIN) > 1:
        raise SystemExit('Unexpected managed Caddy markers; inspect configuration manually.')
    if BEGIN in original:
        before, _, remaining = original.partition(BEGIN)
        _, _, after = remaining.partition(END)
        candidate = before + managed.rstrip('\n') + after
    elif 'alfred.iernestlluch.info' in original:
        raise SystemExit('An unmanaged A.L.F.R.E.D. route already exists; inspect it first.')
    else:
        candidate = original.rstrip() + '\n\n' + managed

    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    backup = Path('/home/super/backups') / f'alfred-{stamp}'
    backup.mkdir(parents=True, mode=0o700, exist_ok=False)
    shutil.copy2(CADDYFILE, backup / 'Caddyfile.before')
    if TARGET.exists():
        shutil.copytree(TARGET, backup / 'previous-alfred')
    candidate_path = backup / 'Caddyfile.candidate'
    candidate_path.write_text(candidate)
    print(f'Backup: {backup}', flush=True)

    run('docker', 'compose', '-f', str(STAGING / 'docker-compose.yml'), 'config', '--quiet')
    run('docker', 'cp', str(candidate_path), 'caddy:/tmp/alfred-caddy.validate')
    run('docker', 'exec', 'caddy', 'caddy', 'validate', '--config', '/tmp/alfred-caddy.validate', '--adapter', 'caddyfile')

    existing = subprocess.run(
        ['docker', 'inspect', 'alfred', '--format', '{{index .Config.Labels "com.docker.compose.project.working_dir"}}'],
        capture_output=True, text=True,
    )
    if existing.returncode == 0 and existing.stdout.strip() != str(TARGET):
        raise SystemExit('Container name alfred is already used by another stack.')

    TARGET.mkdir(exist_ok=True)
    shutil.copytree(STAGING / 'site', TARGET / 'site', dirs_exist_ok=True)
    shutil.copy2(STAGING / 'docker-compose.yml', TARGET / 'docker-compose.yml')
    shutil.copy2(STAGING / 'alfred.caddy', TARGET / 'alfred.caddy')
    (TARGET / '.alfred-static-managed').touch()
    run('docker', 'compose', '-f', str(TARGET / 'docker-compose.yml'), 'up', '-d', '--wait', '--wait-timeout', '60', 'alfred')
    result = run('docker', 'exec', 'caddy', 'wget', '-qO-', 'http://alfred:8080/', capture_output=True)
    if '<title>A.L.F.R.E.D. · Pròximament</title>' not in result.stdout:
        raise SystemExit('Static upstream did not return the expected page; shared Caddy is unchanged.')

    if CADDYFILE.read_text() != original:
        raise SystemExit('Shared Caddy configuration changed during deployment; inspect before retrying.')
    try:
        write_mounted_config(candidate)
        run('docker', 'exec', 'caddy', 'caddy', 'reload', '--config', '/etc/caddy/Caddyfile', '--adapter', 'caddyfile')
    except Exception:
        write_mounted_config(original)
        run('docker', 'exec', 'caddy', 'caddy', 'reload', '--config', '/etc/caddy/Caddyfile', '--adapter', 'caddyfile')
        raise

    run('docker', 'compose', '-f', str(TARGET / 'docker-compose.yml'), 'ps')
    print('A.L.F.R.E.D. upstream is healthy; shared Caddy route reloaded.', flush=True)


if __name__ == '__main__':
    main()
