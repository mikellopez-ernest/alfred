#!/usr/bin/env python3
"""Create production secrets locally on the server; never print their values."""

import json
import os
from pathlib import Path
import secrets


def create(root: Path) -> None:
    folder = root / '.secrets'
    folder.mkdir(mode=0o700, exist_ok=True)
    folder.chmod(0o700)
    values = {}
    for name in ('postgres_password', 'admin_password', 'app_password', 'viewer_password', 'pgadmin_password'):
        path = folder / name
        if not path.exists():
            # The containing directory is private. Readable mounted files let
            # different container UIDs use Compose's file-backed secrets.
            descriptor = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o444)
            with os.fdopen(descriptor, 'w') as stream:
                stream.write(secrets.token_urlsafe(36) + '\n')
        path.chmod(0o444)
        value = path.read_text().strip()
        if len(value) < 40 or any(char in value for char in '\n:\\'):
            raise SystemExit(f'Unexpected secret format in {name}; inspect privately.')
        values[name] = value
    passfile = folder / 'viewer_pgpass'
    if not passfile.exists():
        descriptor = os.open(passfile, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o444)
        with os.fdopen(descriptor, 'w') as stream:
            stream.write(f"postgres:5432:alfred:alfred_viewer:{values['viewer_password']}\n")
    passfile.chmod(0o444)

    credentials = root / 'credentials.json'
    payload = {
        'pgadmin': {'url': 'http://127.0.0.1:5050', 'email': 'admin@alfred.iernestlluch.info', 'password': values['pgadmin_password']},
        'database': {'host_from_application_network': 'postgres', 'port': 5432, 'database': 'alfred'},
        'roles': {role: {'username': username, 'password': values[key]} for role, username, key in (
            ('cluster_administrator', 'postgres', 'postgres_password'),
            ('database_administrator', 'alfred_admin', 'admin_password'),
            ('application', 'alfred_app', 'app_password'),
            ('read_only', 'alfred_viewer', 'viewer_password'),
        )},
    }
    if credentials.exists():
        if json.loads(credentials.read_text()) != payload:
            raise SystemExit('Existing credential manifest differs from secret files; inspect privately.')
    else:
        descriptor = os.open(credentials, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(descriptor, 'w') as stream:
            json.dump(payload, stream, indent=2)
            stream.write('\n')
    credentials.chmod(0o600)
    print('Protected secret files are ready; existing passwords were preserved.')


if __name__ == '__main__':
    create(Path(__file__).resolve().parent)
