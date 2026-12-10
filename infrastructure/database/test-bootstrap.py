#!/usr/bin/env python3
"""Exercise the complete bootstrap and role boundaries in disposable tmpfs."""

import json
from pathlib import Path
import subprocess
import time
import uuid


ROOT = Path(__file__).resolve().parent
IMAGE = 'postgres:18.7-bookworm@sha256:e742a2668255221388004f3a42b6150a2103f5054ab3a4a93ae9e4f01e551c35'


def redact(message: str) -> str:
    for path in (ROOT / '.secrets').glob('*_password'):
        message = message.replace(path.read_text().strip(), '[REDACTED]')
    return message


def run(*args, **kwargs):
    result = subprocess.run(args, capture_output=True, **kwargs)
    if result.returncode:
        error = result.stderr.decode() if isinstance(result.stderr, bytes) else result.stderr
        raise RuntimeError(redact(error))
    return result


def check_roles(container: str) -> dict:
    def sql(statement, success=True):
        result = subprocess.run(['docker', 'exec', container, 'psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'alfred', '-c', statement], capture_output=True, text=True)
        if success and result.returncode:
            raise RuntimeError(redact(result.stderr))
        if not success and (result.returncode == 0 or 'permission denied' not in result.stderr):
            raise RuntimeError('Expected a database privilege denial, received: ' + redact(result.stdout + result.stderr))
        return result.stdout.strip()

    modules = int(sql('SELECT count(*) FROM security.modules'))
    assert modules == 12, modules
    tables = int(sql("SELECT count(*) FROM pg_tables WHERE tableowner = 'alfred_owner'"))
    assert tables > 150, tables
    extensions = sql("SELECT string_agg(extname, ',' ORDER BY extname) FROM pg_extension WHERE extname IN ('citext','pgcrypto','btree_gist')")
    assert extensions == 'btree_gist,citext,pgcrypto', extensions
    assert sql("SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind='r' AND n.nspname='people' AND c.relname='students'") == '1'
    sql('BEGIN; SET LOCAL ROLE alfred_viewer; SELECT count(*) FROM people.students; ROLLBACK;')
    sql("BEGIN; SET LOCAL ROLE alfred_viewer; UPDATE security.modules SET name=name WHERE false; ROLLBACK;", success=False)
    sql("BEGIN; SET LOCAL ROLE alfred_viewer; CREATE TABLE public.alfred_forbidden(id integer); ROLLBACK;", success=False)
    sql("BEGIN; SET LOCAL ROLE alfred_app; INSERT INTO security.modules(code,name,display_order) VALUES ('INFRA_TEST','Infrastructure test',999); DELETE FROM security.modules WHERE code='INFRA_TEST'; ROLLBACK;")
    sql("BEGIN; SET LOCAL ROLE alfred_app; CREATE TABLE academic.alfred_forbidden(id integer); ROLLBACK;", success=False)
    sql("BEGIN; SET LOCAL ROLE alfred_admin; SET LOCAL ROLE alfred_owner; CREATE TABLE academic.alfred_permission_probe(id integer); INSERT INTO academic.alfred_permission_probe VALUES (1); SET LOCAL ROLE alfred_viewer; SELECT * FROM academic.alfred_permission_probe; ROLLBACK;")
    auth = run('docker', 'exec', container, 'bash', '-c', 'export PGPASSWORD="$(cat /run/secrets/viewer_password)"; exec psql -X -At -v ON_ERROR_STOP=1 -h 127.0.0.1 -U alfred_viewer -d alfred -c "SELECT current_user"', text=True)
    assert auth.stdout.strip() == 'alfred_viewer'
    return {'tables': tables, 'security_modules': modules, 'extensions': extensions}


def main():
    subprocess.run(['python3', str(ROOT / 'create-secrets.py')], check=True)
    name = 'alfred-bootstrap-check-' + uuid.uuid4().hex[:10]
    command = ['docker', 'run', '--detach', '--name', name, '--label', 'alfred.disposable=bootstrap-test', '--network', 'none', '--tmpfs', '/var/lib/postgresql:rw,size=512m', '--env', 'POSTGRES_USER=postgres', '--env', 'POSTGRES_DB=postgres', '--env', 'POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password', '--env', 'POSTGRES_INITDB_ARGS=--auth-host=scram-sha-256 --auth-local=trust']
    for source, target in [('init','/docker-entrypoint-initdb.d'), ('bootstrap','/opt/alfred/bootstrap'), ('schema','/opt/alfred/schema')]:
        command.extend(['--volume', f'{ROOT / source}:{target}:ro'])
    for filename in ('postgres_password','admin_password','app_password','viewer_password'):
        command.extend(['--volume', f'{ROOT / ".secrets" / filename}:/run/secrets/{filename}:ro'])
    command.append(IMAGE)
    run(*command, text=True)
    try:
        for attempt in range(60):
            ready = subprocess.run(['docker','exec',name,'sh','-c','test -f "$PGDATA/.alfred-bootstrap-complete" && pg_isready -h 127.0.0.1 -U postgres -d alfred'], capture_output=True)
            if ready.returncode == 0:
                break
            state = run('docker','inspect',name,'--format','{{.State.Status}}',text=True).stdout.strip()
            if state == 'exited':
                raise RuntimeError('Temporary PostgreSQL initialization exited.')
            time.sleep(1)
        else:
            raise RuntimeError('Temporary database did not finish initialization in 60 seconds.')
        evidence = check_roles(name)
        dump = run('docker','exec',name,'pg_dump','-U','postgres','-d','alfred','--format=custom').stdout
        run('docker','exec',name,'createdb','-U','postgres','--owner=alfred_owner','alfred_restore_check',text=True)
        run('docker','exec','-i',name,'pg_restore','-U','postgres','--exit-on-error','--dbname=alfred_restore_check', input=dump)
        restored = run('docker','exec',name,'psql','-X','-At','-U','postgres','-d','alfred_restore_check','-c',"SELECT count(*) FROM pg_tables WHERE tableowner='alfred_owner'",text=True).stdout.strip()
        assert int(restored) == evidence['tables']
        (ROOT / 'test-result.json').write_text(json.dumps({**evidence, 'role_boundaries': 'passed', 'scram_login': 'passed', 'backup_restore': 'passed'}, indent=2) + '\n')
        print('Disposable PostgreSQL bootstrap, role boundaries, SCRAM login, and backup/restore passed:', json.dumps(evidence), flush=True)
    except Exception:
        logs = subprocess.run(['docker','logs','--tail','50',name],capture_output=True,text=True)
        print(redact(logs.stdout + logs.stderr), flush=True)
        raise
    finally:
        label = run('docker','inspect',name,'--format','{{index .Config.Labels "alfred.disposable"}}',text=True).stdout.strip()
        if label == 'bootstrap-test':
            run('docker','rm','--force','--volumes',name,text=True)


if __name__ == '__main__':
    main()
