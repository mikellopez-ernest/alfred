#!/usr/bin/env python3
"""Install the tested database stack without resetting existing data or secrets."""

from datetime import datetime, timezone
import json
from pathlib import Path
import shutil
import subprocess


STAGING = Path(__file__).resolve().parent
TARGET = Path('/home/super/stacks/alfred-database')


def run(*args, **kwargs):
    result = subprocess.run(args, capture_output=True, text=True, **kwargs)
    if result.returncode:
        message = result.stdout + result.stderr
        for folder in (STAGING / '.secrets', TARGET / '.secrets'):
            for path in folder.glob('*_password'):
                message = message.replace(path.read_text().strip(), '[REDACTED]')
        raise RuntimeError(message)
    return result


def main():
    tests = json.loads((STAGING / 'test-result.json').read_text())
    assert tests['backup_restore'] == tests['role_boundaries'] == 'passed'
    existing = TARGET.exists()
    if existing:
        if not (TARGET / '.alfred-database-managed').is_file():
            raise SystemExit('Existing deployment directory is unmanaged; inspect before proceeding.')
        if (TARGET / 'schema-manifest.json').read_bytes() != (STAGING / 'schema-manifest.json').read_bytes():
            raise SystemExit('Schema snapshot changed. Create a versioned migration instead of rerunning initial bootstrap.')
    else:
        for volume in ('alfred_postgres_data', 'alfred_pgadmin_data'):
            if subprocess.run(['docker','volume','inspect',volume],capture_output=True).returncode == 0:
                raise SystemExit('An existing data volume requires inspection before initial deployment: ' + volume)
    for name in ('alfred-postgres', 'alfred-pgadmin'):
        result = subprocess.run(['docker','inspect',name,'--format','{{index .Config.Labels "com.docker.compose.project.working_dir"}}'],capture_output=True,text=True)
        if result.returncode == 0 and result.stdout.strip() != str(TARGET):
            raise SystemExit('Container name is already in use by another stack: ' + name)
    if shutil.disk_usage('/').free < 2 * 1024**3:
        raise SystemExit('Less than 2 GiB free; resolve disk capacity before deployment.')

    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    backup = Path('/home/super/backups') / f'alfred-database-{stamp}'
    backup.mkdir(mode=0o700, parents=True, exist_ok=False)
    if existing:
        # A logical dump is required before recreating an existing DB container.
        run('python3', str(TARGET / 'backup.py'), str(backup / 'before'))
        shutil.copytree(TARGET, backup / 'configuration.before', ignore=shutil.ignore_patterns('.secrets', 'credentials.json'))
    TARGET.mkdir(mode=0o750, exist_ok=True)
    for name in ('bootstrap','init','pgadmin','schema'):
        shutil.copytree(STAGING / name, TARGET / name, dirs_exist_ok=True)
    for path in (STAGING).glob('*'):
        if path.name != 'credentials.json' and path.is_file() and (path.suffix in ('.py','.sh','.json','.yml','.md','.command') or path.name == '.gitignore'):
            shutil.copy2(path, TARGET / path.name)
    for path in (TARGET / 'init').glob('*.sh'):
        path.chmod(0o755)
    (TARGET / '.alfred-database-managed').touch()
    print(run('python3', str(TARGET / 'create-secrets.py')).stdout, end='', flush=True)
    run('docker','compose','-f',str(TARGET / 'docker-compose.yml'),'config','--quiet')
    run('docker','compose','-f',str(TARGET / 'docker-compose.yml'),'up','-d','--wait','--wait-timeout','180')
    print(run('docker','compose','-f',str(TARGET / 'docker-compose.yml'),'ps').stdout, end='', flush=True)
    print(run('python3', str(TARGET / 'verify.py')).stdout, end='', flush=True)
    print(run('python3', str(TARGET / 'backup.py'), str(backup / 'after')).stdout, end='', flush=True)
    print('Deployment backup:', backup, flush=True)


if __name__ == '__main__':
    main()
