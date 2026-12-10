"""Database-first mappings, Session transactions, pooling, and private errors."""

import logging
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.conninfo import conninfo_to_dict
from sqlalchemy import URL, event, inspect, select, text
from sqlalchemy.exc import InvalidRequestError

from app.auth.repository import repository
from app.auth.security import AuthError, token_hash
from app.auth.service import AuthService
from app.core.config import Settings
from app.db.database import Database
from app.db.models import Base, GoogleLoginChallenge, Party, Person
from app.main import create_app


@pytest.fixture
def orm_database(database):
    _, value = database
    result = Database(Settings(_env_file=None, environment="test", database_url=value))
    try:
        yield result
    finally:
        result.dispose()


def test_mapped_columns_match_the_existing_database(orm_database):
    with orm_database.engine.connect() as connection:
        physical = inspect(connection)
        for table in Base.metadata.sorted_tables:
            columns = {
                item["name"]: item for item in physical.get_columns(table.name, schema=table.schema)
            }
            primary_key = physical.get_pk_constraint(table.name, schema=table.schema)
            foreign_keys = physical.get_foreign_keys(table.name, schema=table.schema)
            for column in table.c:
                actual = columns[column.name]
                assert column.nullable == actual["nullable"], column
                assert column.primary_key == (column.name in primary_key["constrained_columns"])
                assert column.type.compile(dialect=connection.dialect) == actual["type"].compile(
                    dialect=connection.dialect
                ), column
                if column.server_default is not None:
                    assert actual["default"] is not None, column
                for reference in column.foreign_keys:
                    target = reference.column
                    assert any(
                        item["constrained_columns"] == [column.name]
                        and item["referred_schema"] == target.table.schema
                        and item["referred_table"] == target.table.name
                        and item["referred_columns"] == [target.name]
                        and item["options"].get("ondelete") == reference.ondelete
                        for item in foreign_keys
                    ), reference


def test_orm_commit_and_application_exception_rollback(database, orm_database):
    admin, _ = database
    committed = token_hash("example_commit")
    rolled_back = token_hash("example_rollback")
    with repository(orm_database) as repo:
        repo.google_challenge(committed)
    with pytest.raises(RuntimeError, match="example_abort"):
        with repository(orm_database) as repo:
            repo.google_challenge(rolled_back)
            raise RuntimeError("example_abort")
    with admin() as connection:
        rows = connection.execute("SELECT nonce_hash FROM auth.google_login_challenges").fetchall()
    assert {row["nonce_hash"] for row in rows} == {committed}
    assert orm_database.engine.pool.checkedout() == 0


def test_database_failure_is_sanitized_and_the_pool_recovers(orm_database, caplog):
    hidden = token_hash("example_private_parameter")
    with caplog.at_level(logging.INFO, logger="sqlalchemy.engine.Engine"):
        with repository(orm_database) as repo:
            repo.google_challenge(hidden)
        with pytest.raises(AuthError) as raised:
            with repository(orm_database) as repo:
                repo.google_challenge(hidden)  # Existing PK must reject this transaction.
    assert raised.value.status == 503
    assert raised.value.code == "authentication_database_unavailable"
    assert hidden not in caplog.text
    assert hidden not in str(raised.value)
    with repository(orm_database) as repo:
        repo.google_challenge(token_hash("example_after_failure"))
    assert orm_database.engine.pool.checkedout() == 0


def test_fresh_sessions_do_not_reuse_stale_entities(database, orm_database):
    admin, _ = database
    hashed = token_hash("example_identity_map")
    with repository(orm_database) as repo:
        repo.google_challenge(hashed)
    with orm_database.transaction() as first:
        old = first.get(GoogleLoginChallenge, hashed)
        assert old.used_at is None
    with admin() as connection:
        connection.execute(
            "UPDATE auth.google_login_challenges SET used_at=now() WHERE nonce_hash=%s", (hashed,)
        )
    with orm_database.transaction() as second:
        current = second.get(GoogleLoginChallenge, hashed)
        assert current.used_at is not None
        assert current is not old
        assert second is not first
    assert inspect(old).detached


def test_pool_capacity_is_bounded_and_timeout_is_sanitized(database):
    _, value = database
    db = Database(
        Settings(
            _env_file=None,
            environment="test",
            database_url=value,
            database_pool_size=1,
            database_max_overflow=0,
            database_pool_timeout_seconds=1,
        )
    )
    try:
        with db.transaction() as occupied:
            assert occupied.scalar(select(1)) == 1
            with pytest.raises(AuthError) as raised:
                with db.transaction() as waiting:
                    waiting.scalar(select(1))
            assert raised.value.status == 503
            assert db.engine.pool.checkedout() == 1
        with db.transaction() as recovered:
            assert recovered.scalar(select(1)) == 1
        assert db.engine.pool.checkedout() == 0
    finally:
        db.dispose()


def test_pre_ping_recovers_an_idle_connection_closed_by_postgres(database, orm_database):
    admin, _ = database
    with orm_database.transaction() as first:
        old_pid = first.scalar(text("SELECT pg_backend_pid()"))
    with admin() as connection:
        assert connection.execute(
            "SELECT pg_terminate_backend(%s) AS closed", (old_pid,)
        ).fetchone()["closed"]
    with orm_database.transaction() as recovered:
        assert recovered.scalar(text("SELECT pg_backend_pid()")) != old_pid


def test_relationships_require_explicit_loading(orm_database):
    person_id, author = uuid4(), uuid4()
    with orm_database.transaction() as session:
        session.add(Party(id=person_id, party_type="person", created_by=author, updated_by=author))
        session.flush()
        session.add(
            Person(
                party_id=person_id, display_name="Example Person", name_structure_status="unparsed"
            )
        )
        session.flush()
        person = session.get(Person, person_id)
        with pytest.raises(InvalidRequestError):
            _ = person.party


def test_orm_runtime_never_emits_schema_ddl(orm_database):
    verbs = []

    def record(connection, cursor, statement, params, context, many):
        verbs.append(statement.lstrip().split()[0].upper())

    event.listen(orm_database.engine, "before_cursor_execute", record)
    try:
        with repository(orm_database) as repo:
            repo.google_challenge(token_hash("example_no_ddl"))
            assert repo.user(uuid4()) is None
    finally:
        event.remove(orm_database.engine, "before_cursor_execute", record)
    assert verbs
    assert not {"CREATE", "ALTER", "DROP", "TRUNCATE", "GRANT", "REVOKE"}.intersection(verbs)


def test_postgresql_uri_and_libpq_configuration_are_both_supported(database):
    _, value = database
    fields = conninfo_to_dict(value)
    uri = URL.create(
        "postgresql",
        username=fields["user"],
        password=fields["password"],
        host=fields["host"],
        port=int(fields["port"]),
        database=fields["dbname"],
    ).render_as_string(hide_password=False)
    db = Database(Settings(_env_file=None, environment="test", database_url=uri))
    try:
        with db.transaction() as session:
            assert session.scalar(select(1)) == 1
        assert db.engine.url.username is None and db.engine.url.password is None
        assert db.engine.hide_parameters
    finally:
        db.dispose()


def test_connection_error_does_not_expose_driver_text(database, monkeypatch):
    _, value = database

    def unavailable(*args, **kwargs):
        raise psycopg.OperationalError("example_private_connection_detail")

    monkeypatch.setattr("app.db.database.psycopg.connect", unavailable)
    db = Database(Settings(_env_file=None, environment="test", database_url=value))
    try:
        with pytest.raises(AuthError) as raised:
            with db.transaction() as session:
                session.scalar(select(1))
        assert raised.value.code == "authentication_database_unavailable"
        assert "example_private_connection_detail" not in str(raised.value)
    finally:
        db.dispose()


def test_application_shutdown_disposes_the_pool(database, signing_key):
    _, value = database
    settings = Settings(
        _env_file=None, environment="test", database_url=value, jwt_key_file=signing_key
    )
    service = AuthService(settings)
    try:
        with service.database.transaction() as session:
            session.scalar(select(1))
        assert service.database.engine.pool.checkedin() == 1
        with TestClient(create_app(settings, service)) as client:
            assert client.get("/health").status_code == 401
            assert client.get("/docs").status_code == 200
        assert service.database.engine.pool.checkedin() == 0
    finally:
        service.close()


def test_unconfigured_database_fails_closed():
    db = Database(Settings(_env_file=None, environment="test", database_url=None))
    with pytest.raises(AuthError) as raised:
        with db.transaction():
            pytest.fail("An unconfigured database must not yield a Session")
    assert raised.value.status == 503 and raised.value.code == "database_not_configured"
    db.dispose()
