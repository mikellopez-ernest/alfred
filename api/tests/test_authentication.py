"""Real database tests: local login, Google binding, cookies, replay, and revocation."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from types import SimpleNamespace
from uuid import uuid4

import jwt
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

from app.auth.google import GoogleVerifier
from app.auth.security import AuthError, now, password_hasher, token_hash
from app.auth.service import AuthService
from app.core.config import Settings
from app.main import create_app


def seed(admin, account="student", must_change=False):
    uid, pid = uuid4(), uuid4()
    login = uuid4().hex + "@school.test"
    encoded = password_hasher.hash("example_password_1234")
    with admin() as db:
        db.execute(
            "INSERT INTO people.parties(id,party_type,created_by,updated_by) "
            "VALUES (%s,'person',%s,%s)",
            (pid, uid, uid),
        )
        db.execute(
            "INSERT INTO people.persons(party_id,display_name,name_structure_status) "
            "VALUES (%s,'Example Person','unparsed')",
            (pid,),
        )
        if account == "student":
            db.execute(
                "INSERT INTO people.students(person_id,official_student_id,student_email) "
                "VALUES (%s,%s,%s)",
                (pid, uuid4().hex, login),
            )
        if account == "teacher":
            login = uuid4().hex + "@iernestlluch.cat"
            db.execute(
                "INSERT INTO teachers.teachers(person_id,teacher_code,institutional_email) "
                "VALUES (%s,%s,%s)",
                (pid, uuid4().hex, login),
            )
        db.execute(
            "INSERT INTO auth.users(id,person_id,account_type,status) VALUES (%s,%s,%s,'active')",
            (uid, pid, account),
        )
        db.execute(
            "INSERT INTO security.principals(principal_type,user_id) VALUES ('user',%s)", (uid,)
        )
        # Also insert a teacher credential to prove the API never permits teacher password login.
        db.execute(
            "INSERT INTO auth.local_credentials(user_id,login_name,password_hash,algorithm,"
            "algorithm_parameters,must_change_password,password_changed_at) "
            "VALUES (%s,%s,%s,'argon2id','{}',%s,now())",
            (uid, login, encoded, must_change),
        )
    return str(uid), login


@pytest.fixture
def context(database, signing_key):
    admin, url = database
    settings = Settings(
        _env_file=None,
        environment="test",
        database_url=url,
        jwt_key_file=signing_key,
        google_client_id="example_client.apps.googleusercontent.com",
    )
    service = AuthService(settings)
    try:
        yield SimpleNamespace(
            admin=admin, settings=settings, service=service, app=create_app(settings, service)
        )
    finally:
        service.close()


def login(client, name):
    return client.post("/auth/login", json={"login": name, "password": "example_password_1234"})


def header(access):
    return {"Authorization": "Bearer " + access}


@pytest.mark.parametrize("account", ["student", "parent"])
def test_local_login_cookie_security_and_logout(context, account):
    uid, name = seed(context.admin, account)
    with TestClient(context.app) as client:
        response = login(client, name.upper())
        assert response.status_code == 200
        payload = response.json()
        token = payload["access_token"]
        assert payload["user"]["id"] == uid
        assert "_refresh" not in payload and "password_hash" not in response.text
        assert response.headers["cache-control"] == "no-store"
        cookies = response.headers.get_list("set-cookie")
        assert any(
            "alfred_refresh=" in c and "HttpOnly" in c and "SameSite=strict" in c for c in cookies
        )
        assert client.get("/health", headers=header(token)).json() == {"status": "ok"}
        assert client.get("/auth/me", headers=header(token)).json()["id"] == uid
        assert client.post("/auth/logout", headers=header(token)).status_code == 204
        assert client.get("/health", headers=header(token)).status_code == 401
        assert client.post("/auth/refresh").status_code == 401


def test_refresh_rotates_and_replay_revocation_commits(context):
    uid, name = seed(context.admin)
    with TestClient(context.app) as client:
        original = login(client, name).json()
        old_refresh = client.cookies.get("alfred_refresh")
        new = client.post("/auth/refresh", headers={"X-CSRF-Token": original["csrf_token"]})
        assert new.status_code == 200
        fresh = new.json()
        assert fresh["access_token"] != original["access_token"]
        assert client.cookies.get("alfred_refresh") != old_refresh
        with TestClient(context.app) as attacker:
            attacker.cookies.set("alfred_refresh", old_refresh, path="/auth")
            attacker.cookies.set("alfred_csrf", original["csrf_token"], path="/")
            replay = attacker.post(
                "/auth/refresh", headers={"X-CSRF-Token": original["csrf_token"]}
            )
        assert replay.status_code == 401
        assert client.get("/health", headers=header(fresh["access_token"])).status_code == 401
    with context.admin() as db:
        assert db.execute(
            "SELECT revoked_at FROM auth.sessions WHERE user_id=%s", (uid,)
        ).fetchone()["revoked_at"]
        assert (
            db.execute(
                "SELECT count(*) AS n FROM auth.security_events "
                "WHERE user_id=%s AND event_type='refresh_token_reuse'",
                (uid,),
            ).fetchone()["n"]
            == 1
        )


def test_refresh_requires_csrf(context):
    _, name = seed(context.admin)
    with TestClient(context.app) as client:
        payload = login(client, name).json()
        assert client.post("/auth/refresh").status_code == 403
        assert (
            client.post("/auth/refresh", headers={"X-CSRF-Token": "example_wrong"}).status_code
            == 403
        )
        assert (
            client.post(
                "/auth/refresh", headers={"X-CSRF-Token": payload["csrf_token"]}
            ).status_code
            == 200
        )


@pytest.mark.parametrize("mutation", ["disabled", "revoked", "expired", "principal_disabled"])
def test_server_side_state_is_checked_on_every_request(context, mutation):
    uid, name = seed(context.admin)
    with TestClient(context.app) as client:
        access = login(client, name).json()["access_token"]
        with context.admin() as db:
            if mutation == "disabled":
                db.execute("UPDATE auth.users SET status='disabled' WHERE id=%s", (uid,))
            if mutation == "revoked":
                db.execute("UPDATE auth.sessions SET revoked_at=now() WHERE user_id=%s", (uid,))
            if mutation == "expired":
                db.execute(
                    "UPDATE auth.sessions SET created_at=now()-interval '2 days',"
                    "expires_at=now()-interval '1 day' WHERE user_id=%s",
                    (uid,),
                )
            if mutation == "principal_disabled":
                db.execute("UPDATE security.principals SET active=false WHERE user_id=%s", (uid,))
        assert client.get("/health", headers=header(access)).status_code == 401


def test_teacher_password_login_is_denied(context):
    _, name = seed(context.admin, "teacher")
    with TestClient(context.app) as client:
        assert login(client, name).status_code == 401


def test_password_failures_lock_and_are_persisted(context):
    uid, name = seed(context.admin)
    with TestClient(context.app) as client:
        for _ in range(5):
            assert (
                client.post(
                    "/auth/login", json={"login": name, "password": "example_wrong_password"}
                ).status_code
                == 401
            )
        assert login(client, name).status_code == 401
    with context.admin() as db:
        row = db.execute(
            "SELECT failed_attempts,locked_until FROM auth.local_credentials WHERE user_id=%s",
            (uid,),
        ).fetchone()
        assert row["failed_attempts"] == 5 and row["locked_until"] > now()


def test_unknown_logins_are_rate_limited(context):
    with TestClient(context.app) as client:
        for _ in range(10):
            assert login(client, "example_unknown").status_code == 401
        assert login(client, "example_unknown").status_code == 429


def test_mandatory_password_change_limits_access_and_revokes_old_sessions(context):
    _, name = seed(context.admin, must_change=True)
    with TestClient(context.app) as client:
        old = login(client, name).json()["access_token"]
        assert client.get("/health", headers=header(old)).status_code == 403
        assert client.get("/auth/me", headers=header(old)).status_code == 200
        response = client.post(
            "/auth/password",
            headers=header(old),
            json={
                "current_password": "example_password_1234",
                "new_password": "example_replacement_5678",
            },
        )
        assert response.status_code == 200
        assert client.get("/health", headers=header(old)).status_code == 401
        assert (
            client.get("/health", headers=header(response.json()["access_token"])).status_code
            == 200
        )


def google_provider(context, email, **overrides):
    import json

    private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    public = (
        private.public_key()
        .public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo)
        .decode()
    )
    response = SimpleNamespace(status=200, data=json.dumps({"example-key": public}).encode())
    provider = GoogleVerifier(context.settings, request_factory=lambda: lambda *a, **kw: response)
    context.service.google = provider

    def credential(nonce):
        claims = {
            "sub": "example_google_subject",
            "iss": "https://accounts.google.com",
            "aud": context.settings.google_client_id,
            "iat": now(),
            "exp": now() + timedelta(minutes=5),
            "email": email,
            "email_verified": True,
            "hd": "iernestlluch.cat",
            "nonce": nonce,
        }
        claims.update(overrides)
        return jwt.encode(claims, private, algorithm="RS256", headers={"kid": "example-key"})

    return credential


def test_verified_google_login_binds_existing_teacher_and_nonce_is_single_use(context):
    uid, email = seed(context.admin, "teacher")
    credential = google_provider(context, email)
    with TestClient(context.app) as client:
        config = client.get("/auth/google/config").json()
        signed = credential(config["nonce"])
        response = client.post("/auth/google", json={"id_token": signed})
        assert response.status_code == 200
        assert response.json()["user"]["id"] == uid
        client.cookies.set("alfred_google_nonce", config["nonce"], path="/auth")
        assert client.post("/auth/google", json={"id_token": signed}).status_code == 401


@pytest.mark.parametrize(
    "override",
    [
        {"aud": "example_wrong_audience"},
        {"iss": "https://example.com"},
        {"hd": "outside.test"},
        {"email_verified": False},
        {"nonce": "example_wrong_nonce"},
        {"exp": now() - timedelta(minutes=5)},
    ],
)
def test_google_rejects_invalid_identity_claims(context, override):
    _, email = seed(context.admin, "teacher")
    credential = google_provider(context, email, **override)
    with TestClient(context.app) as client:
        config = client.get("/auth/google/config").json()
        assert (
            client.post("/auth/google", json={"id_token": credential(config["nonce"])}).status_code
            == 401
        )


def test_unknown_school_google_user_cannot_enroll_themselves(context):
    credential = google_provider(context, "example_unregistered@iernestlluch.cat")
    with TestClient(context.app) as client:
        config = client.get("/auth/google/config").json()
        assert (
            client.post("/auth/google", json={"id_token": credential(config["nonce"])}).status_code
            == 401
        )


def test_developer_bootstrap_is_exact_allowlist_and_grants_no_profiles(context):
    email = "example_developer@iernestlluch.cat"
    context.settings.environment = "development"
    context.settings.dev_teacher_email = email
    credential = google_provider(context, email)
    with TestClient(context.app) as client:
        config = client.get("/auth/google/config").json()
        assert (
            client.post("/auth/google", json={"id_token": credential(config["nonce"])}).status_code
            == 200
        )
    with context.admin() as db:
        assert db.execute("SELECT count(*) AS n FROM auth.users").fetchone()["n"] == 1
        assert (
            db.execute("SELECT count(*) AS n FROM security.direct_profile_assignments").fetchone()[
                "n"
            ]
            == 0
        )


def test_parallel_refreshes_cannot_both_succeed(context):
    _, name = seed(context.admin)
    with TestClient(context.app) as client:
        payload = login(client, name).json()
        refresh = client.cookies.get("alfred_refresh")

    def renew():
        try:
            context.service.refresh(refresh, payload["csrf_token"], payload["csrf_token"])
            return 200
        except AuthError as error:
            return error.status

    with ThreadPoolExecutor(max_workers=2) as pool:
        statuses = list(pool.map(lambda _: renew(), range(2)))
    assert sorted(statuses) == [200, 401]


@pytest.mark.parametrize(
    "mutation",
    [
        "expired",
        "audience",
        "issuer",
        "subject",
        "session",
        "purpose",
        "missing_exp",
        "algorithm",
        "signature",
    ],
)
def test_access_token_validation(context, mutation):
    _, name = seed(context.admin)
    with TestClient(context.app) as client:
        original = login(client, name).json()["access_token"]
        claims = jwt.decode(original, options={"verify_signature": False})
        key = context.settings.jwt_key_file.read_text()
        algorithm = "HS256"
        if mutation == "expired":
            claims["exp"] = now() - timedelta(minutes=1)
        if mutation == "audience":
            claims["aud"] = "example_wrong_audience"
        if mutation == "issuer":
            claims["iss"] = "example_wrong_issuer"
        if mutation == "subject":
            claims["sub"] = str(uuid4())
        if mutation == "session":
            claims["sid"] = str(uuid4())
        if mutation == "purpose":
            claims["token_type"] = "refresh"
        if mutation == "missing_exp":
            del claims["exp"]
        if mutation == "algorithm":
            algorithm = "HS384"
        if mutation == "signature":
            key = "example_signing_key_" * 8
        forged = jwt.encode(claims, key, algorithm=algorithm)
        assert client.get("/health", headers=header(forged)).status_code == 401


def test_production_session_cookies_are_secure_and_refresh_is_hashed(context):
    uid, name = seed(context.admin)
    context.settings.environment = "production"
    with TestClient(context.app, base_url="https://testserver") as client:
        result = login(client, name)
        assert result.status_code == 200
        assert all("Secure" in cookie for cookie in result.headers.get_list("set-cookie"))
        raw_refresh = client.cookies.get("alfred_refresh")
        with context.admin() as db:
            stored = db.execute(
                "SELECT refresh_token_hash FROM auth.sessions WHERE user_id=%s", (uid,)
            ).fetchone()["refresh_token_hash"]
            assert stored == token_hash(raw_refresh) and stored != raw_refresh
        assert client.get("/auth/dev-login").status_code == 404


def test_teacher_subject_cannot_be_rebound_by_email(context):
    _, email = seed(context.admin, "teacher")
    first = google_provider(context, email)
    with TestClient(context.app) as client:
        config = client.get("/auth/google/config").json()
        assert (
            client.post("/auth/google", json={"id_token": first(config["nonce"])}).status_code
            == 200
        )
        other = google_provider(context, email, sub="example_different_google_subject")
        config = client.get("/auth/google/config").json()
        assert (
            client.post("/auth/google", json={"id_token": other(config["nonce"])}).status_code
            == 401
        )


def test_cli_provisioning_sets_a_password_timestamp_and_forces_change(context, monkeypatch):
    from app.cli import provision

    uid, name = seed(context.admin)
    with context.admin() as db:
        person_id = db.execute("SELECT person_id FROM auth.users WHERE id=%s", (uid,)).fetchone()[
            "person_id"
        ]
        db.execute("DELETE FROM auth.local_credentials WHERE user_id=%s", (uid,))
        db.execute("DELETE FROM security.principals WHERE user_id=%s", (uid,))
        db.execute("DELETE FROM auth.users WHERE id=%s", (uid,))
        monkeypatch.setattr(
            "app.cli.prompt_password", lambda: password_hasher.hash("example_password_1234")
        )
        provision(db, SimpleNamespace(person_id=str(person_id), account_type="student", login=name))
    with TestClient(context.app) as client:
        response = login(client, name)
        assert response.status_code == 200
        assert response.json()["user"]["must_change_password"] is True


def test_application_role_cannot_change_schema(context):
    import psycopg

    with psycopg.connect(context.settings.database_url.get_secret_value()) as db:
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            db.execute("UPDATE auth.schema_migrations SET name=name")
        db.rollback()
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            db.execute("CREATE TABLE auth.example_forbidden(id integer)")


def test_google_invalid_signature_is_rejected(context):
    _, email = seed(context.admin, "teacher")
    credential = google_provider(context, email)
    with TestClient(context.app) as client:
        config = client.get("/auth/google/config").json()
        signed = credential(config["nonce"])
        parts = signed.split(".")
        parts[2] = ("A" if parts[2][0] != "A" else "B") + parts[2][1:]
        forged = ".".join(parts)
        assert client.post("/auth/google", json={"id_token": forged}).status_code == 401


def test_password_change_and_refresh_share_a_safe_lock_order(context):
    _, name = seed(context.admin)
    with TestClient(context.app) as client:
        payload = login(client, name).json()
        refresh = client.cookies.get("alfred_refresh")
    principal = context.service.authenticate(payload["access_token"])

    def change():
        return context.service.change_password(
            principal,
            "example_password_1234",
            "example_new_password_5678",
            "example-agent",
            "127.0.0.1",
        )

    def renew():
        try:
            return context.service.refresh(refresh, payload["csrf_token"], payload["csrf_token"])
        except AuthError as error:
            assert error.status == 401
            return None

    with ThreadPoolExecutor(max_workers=2) as pool:
        change_future = pool.submit(change)
        renew_future = pool.submit(renew)
        changed = change_future.result(timeout=10)
        renew_future.result(timeout=10)
    assert (
        context.service.authenticate(changed["access_token"])["user"]["id"]
        == principal["user"]["id"]
    )
