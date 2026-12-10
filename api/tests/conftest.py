"""Real PostgreSQL transactions in a newly created, disposable local database."""

from contextlib import contextmanager
from pathlib import Path
from uuid import uuid4

import psycopg
import pytest
from psycopg import sql
from psycopg.conninfo import make_conninfo
from psycopg.rows import dict_row

from app.cli import migrate
from app.core.config import API_ROOT


@pytest.fixture(scope="session")
def postgres_database():
    password_file = API_ROOT / ".secrets/postgres_password"
    if not password_file.is_file():
        pytest.skip(
            "Run init-dev and start api/dev/docker-compose.yml for PostgreSQL integration tests"
        )
    password = password_file.read_text().strip()
    connection_args = {"host": "127.0.0.1", "port": 55432, "user": "postgres", "password": password}
    name = "alfred_auth_test_" + uuid4().hex[:12]
    try:
        admin = psycopg.connect(
            **connection_args, dbname="postgres", autocommit=True, connect_timeout=3
        )
    except psycopg.OperationalError:
        pytest.fail("The isolated local developer PostgreSQL server must be running")
    admin.execute(sql.SQL("CREATE DATABASE {} OWNER alfred_owner").format(sql.Identifier(name)))
    try:
        with psycopg.connect(**connection_args, dbname=name, row_factory=dict_row) as setup:
            setup.execute(
                "CREATE EXTENSION citext; CREATE EXTENSION pgcrypto; CREATE EXTENSION btree_gist"
            )
            setup.execute("ALTER SCHEMA public OWNER TO alfred_owner; SET ROLE alfred_owner")
            for path in sorted((API_ROOT.parent / "database/sql").glob("*.sql")):
                setup.execute(path.read_text(), prepare=False)
            setup.execute(
                (
                    API_ROOT.parent / "infrastructure/database/bootstrap/90-privileges.sql"
                ).read_text()
            )
            migrate(setup)
            migrate(setup)  # Re-running unchanged migrations must preserve existing schema/data.
        yield connection_args, name
    finally:
        admin.execute(sql.SQL("DROP DATABASE {} WITH (FORCE)").format(sql.Identifier(name)))
        admin.close()


@pytest.fixture
def database(postgres_database):
    args, name = postgres_database

    @contextmanager
    def admin():
        with psycopg.connect(**args, dbname=name, row_factory=dict_row) as connection:
            yield connection

    with admin() as connection:
        connection.execute(
            "TRUNCATE people.parties, auth.login_throttles, auth.google_login_challenges CASCADE"
        )
    app_value = (API_ROOT / ".secrets/app_password").read_text().strip()
    app_url = make_conninfo(
        host="127.0.0.1", port=55432, dbname=name, user="alfred_app", password=app_value
    )
    return admin, app_url


@pytest.fixture
def signing_key(tmp_path):
    import secrets

    path: Path = tmp_path / "jwt_signing_key"
    path.write_text(secrets.token_urlsafe(64))
    return path
