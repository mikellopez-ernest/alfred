#!/usr/bin/env python3
"""Create protected logical backups and recovery secrets without printing data."""

from datetime import datetime, timezone
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile


ROOT = Path(__file__).resolve().parent


def main():
    os.umask(0o077)
    destination = Path(sys.argv[1]) if len(sys.argv)>1 else Path('/home/super/backups') / ('alfred-database-' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ'))
    destination.mkdir(parents=True,mode=0o700,exist_ok=True)
    destination.chmod(0o700)
    for filename, command in [
        ('alfred.dump',['pg_dump','-U','postgres','-d','alfred','--format=custom']),
        ('roles.sql',['pg_dumpall','-U','postgres','--roles-only']),
    ]:
        path = destination / filename
        # Do not silently overwrite an earlier recovery point.
        with path.open('xb') as stream:
            subprocess.run(['docker','exec','alfred-postgres',*command],stdout=stream,check=True)
        path.chmod(0o600)
    with (destination / 'alfred.dump').open('rb') as stream:
        subprocess.run(['docker','exec','-i','alfred-postgres','pg_restore','--list'],stdin=stream,stdout=subprocess.DEVNULL,check=True)
    with tarfile.open(destination / 'recovery-secrets.tar.gz','x:gz') as archive:
        archive.add(ROOT / '.secrets',arcname='.secrets')
        archive.add(ROOT / 'credentials.json',arcname='credentials.json')
    shutil.copy2(ROOT / 'schema-manifest.json',destination / 'schema-manifest.json')
    print('Protected PostgreSQL dump, roles, schema manifest, and recovery secrets saved:',destination)


if __name__ == '__main__':
    main()
