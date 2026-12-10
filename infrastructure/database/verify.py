#!/usr/bin/env python3
"""Verify deployed schemas, privilege boundaries, pgAdmin login and DB access."""

import http.cookiejar
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import subprocess
import urllib.parse
import urllib.request


ROOT = Path(__file__).resolve().parent


def run(*args, **kwargs):
    result = subprocess.run(args,capture_output=True,text=True,**kwargs)
    if result.returncode:
        message = result.stderr
        for path in (ROOT / '.secrets').glob('*_password'):
            message = message.replace(path.read_text().strip(),'[REDACTED]')
        raise RuntimeError(message)
    return result.stdout.strip()


def main():
    summary = json.loads(run('docker','exec','alfred-postgres','psql','-X','-At','-v','ON_ERROR_STOP=1','-U','postgres','-d','alfred','-c',"""
        SELECT json_build_object(
          'version', current_setting('server_version'),
          'schemas', (SELECT count(*) FROM pg_namespace WHERE nspowner=(SELECT oid FROM pg_roles WHERE rolname='alfred_owner')),
          'tables', (SELECT count(*) FROM pg_tables WHERE tableowner='alfred_owner'),
          'security_modules', (SELECT count(*) FROM security.modules),
          'providers', (SELECT count(*) FROM integration.providers),
          'viewer_select', has_table_privilege('alfred_viewer','people.students','SELECT'),
          'viewer_write', has_table_privilege('alfred_viewer','people.students','INSERT,UPDATE,DELETE'),
          'app_write', has_table_privilege('alfred_app','people.students','INSERT,UPDATE,DELETE'),
          'app_ddl', has_schema_privilege('alfred_app','academic','CREATE'),
          'non_superuser_roles', (SELECT bool_and(NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole) FROM pg_roles WHERE rolname IN ('alfred_app','alfred_admin','alfred_viewer'))
        );
    """))
    assert summary['schemas'] == 15 and summary['security_modules'] == 12 and summary['providers'] == 4, summary
    assert summary['viewer_select'] and not summary['viewer_write'] and summary['app_write'] and not summary['app_ddl'] and summary['non_superuser_roles'], summary
    for role, filename in [('alfred_admin','admin_password'),('alfred_app','app_password'),('alfred_viewer','viewer_password')]:
        command = f'export PGPASSWORD="$(cat /run/secrets/{filename})"; exec psql -X -At -v ON_ERROR_STOP=1 -h 127.0.0.1 -U {role} -d alfred -c "SELECT current_user"'
        assert run('docker','exec','alfred-postgres','bash','-c',command) == role
    pg_access = run('docker','exec','alfred-pgadmin','/venv/bin/python3','-c',"""
import psycopg
with psycopg.connect(host='postgres', port=5432, dbname='alfred', user='alfred_viewer', passfile='/var/lib/pgadmin/storage/admin_alfred.iernestlluch.info/.pgpass', connect_timeout=10) as conn:
    with conn.cursor() as cur:
        cur.execute('SELECT count(*) FROM security.modules')
        assert cur.fetchone()[0] == 12
print('read-only database connection passed')
""")
    assert 'passed' in pg_access

    class LoginForm(HTMLParser):
        token = None
        def handle_starttag(self, tag, attrs):
            attrs = dict(attrs)
            if tag == 'input' and attrs.get('name') == 'csrf_token':
                self.token = attrs.get('value')
    credentials = json.loads((ROOT / 'credentials.json').read_text())['pgadmin']
    client = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
    page = client.open('http://127.0.0.1:5050/login', timeout=15)
    form = LoginForm()
    login_html = page.read().decode()
    form.feed(login_html)
    if not form.token:
        token = re.search(r'''["']?csrfToken["']?\s*:\s*["']([^"']+)''', login_html)
        form.token = token.group(1) if token else None
    assert form.token, 'pgAdmin login CSRF token is missing'
    data = urllib.parse.urlencode({'email':credentials['email'],'password':credentials['password'],'csrf_token':form.token}).encode()
    client.open(urllib.request.Request('http://127.0.0.1:5050/authenticate/login', data=data, headers={'X-pgA-CSRFToken':form.token}),timeout=30)
    logged_in = client.open('http://127.0.0.1:5050/',timeout=30)
    assert '/browser' in logged_in.geturl(), 'pgAdmin did not accept the configured login'
    summary.update({'pgadmin_login':'passed','pgadmin_read_only_connection':'passed'})
    print(json.dumps(summary,indent=2))
    (ROOT / 'deployment-verification.json').write_text(json.dumps(summary,indent=2) + '\n')


if __name__ == '__main__':
    main()
