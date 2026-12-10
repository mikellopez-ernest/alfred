"""Local setup and explicit administrative provisioning; never print credentials."""

import argparse
import getpass
import hashlib
import os
import secrets
from pathlib import Path
from uuid import UUID, uuid4

import psycopg
from dotenv import dotenv_values
from psycopg.conninfo import make_conninfo
from psycopg.rows import dict_row

from app.auth.security import password_hasher
from app.core.config import API_ROOT, Settings


def private_file(path: Path, value: str, *, mountable=False):
    path.parent.mkdir(parents=True, mode=0o700, exist_ok=True)
    if path.parent != API_ROOT:
        path.parent.chmod(0o700)
    if not path.exists():
        descriptor = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(descriptor, "w") as stream:
            stream.write(value + "\n")
    path.chmod(0o444 if mountable else 0o600)


def initialize_dev(teacher_email: str):
    settings = Settings(_env_file=None, environment="development", dev_teacher_email=teacher_email)
    folder = API_ROOT / ".secrets"
    for name in ("postgres_password", "admin_password", "app_password", "viewer_password"):
        private_file(folder / name, secrets.token_urlsafe(48), mountable=True)
    private_file(folder / "jwt_signing_key", secrets.token_urlsafe(64))
    app_value = (folder / "app_password").read_text().strip()
    admin_value = (folder / "admin_password").read_text().strip()
    private_file(
        folder / "admin_database_url",
        make_conninfo(
            host="127.0.0.1", port=55432, dbname="alfred", user="alfred_admin", password=admin_value
        ),
    )
    env_file = API_ROOT / ".env"
    if not env_file.exists():
        private_file(env_file, (API_ROOT / ".env.example").read_text().rstrip())
    values = dotenv_values(env_file)
    additions = {
        "ALFRED_DATABASE_URL": make_conninfo(
            host="127.0.0.1", port=55432, dbname="alfred", user="alfred_app", password=app_value
        ),
        "ALFRED_JWT_KEY_FILE": ".secrets/jwt_signing_key",
        "ALFRED_DEV_TEACHER_EMAIL": settings.dev_teacher_email,
    }
    content = env_file.read_text()
    # Preserve all existing non-empty configuration, including externally provisioned secrets.
    for name, value in additions.items():
        if not values.get(name) and value:
            content += f"\n{name}={value}\n"
    env_file.write_text(content)
    env_file.chmod(0o600)
    print("Local secrets and ignored .env are ready; existing values were preserved.")


def migrate(connection):
    connection.execute("SET ROLE alfred_owner")
    connection.execute("SELECT pg_advisory_xact_lock(726881934)")
    connection.execute(
        "CREATE TABLE IF NOT EXISTS auth.schema_migrations "
        "(name text PRIMARY KEY, sha256 char(64) NOT NULL, "
        "applied_at timestamptz NOT NULL DEFAULT now())"
    )
    connection.execute("REVOKE INSERT,UPDATE,DELETE ON auth.schema_migrations FROM alfred_app")
    directory = API_ROOT.parent / "database" / "migrations"
    for path in sorted(directory.glob("*.sql")):
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        applied = connection.execute(
            "SELECT sha256 FROM auth.schema_migrations WHERE name=%s", (path.name,)
        ).fetchone()
        if applied:
            if applied["sha256"] != digest:
                raise SystemExit("An applied migration changed; create a new migration instead.")
            continue
        connection.execute(path.read_text(), prepare=False)
        connection.execute(
            "INSERT INTO auth.schema_migrations(name,sha256) VALUES (%s,%s)", (path.name, digest)
        )
        print("Applied", path.name)


def provision(connection, args):
    person = UUID(args.person_id)
    if args.account_type == "teacher":
        valid = connection.execute(
            "SELECT person_id FROM teachers.teachers WHERE person_id=%s AND archived_at IS NULL",
            (person,),
        ).fetchone()
    elif args.account_type == "student":
        valid = connection.execute(
            "SELECT person_id FROM people.students WHERE person_id=%s AND archived_at IS NULL",
            (person,),
        ).fetchone()
    else:
        valid = connection.execute(
            "SELECT related_party_id FROM people.student_relationships WHERE related_party_id=%s",
            (person,),
        ).fetchone()
    if not valid:
        raise SystemExit(
            "The person needs the matching canonical teacher/student/parent record first."
        )
    existing = connection.execute(
        "SELECT id FROM auth.users WHERE person_id=%s", (person,)
    ).fetchone()
    if existing:
        raise SystemExit(
            "An account already exists; use set-password for a local credential reset."
        )
    encoded = None
    if args.account_type != "teacher":
        if not args.login:
            raise SystemExit("A student/parent login name is required.")
        encoded = prompt_password()
    user_id = uuid4()
    connection.execute(
        "INSERT INTO auth.users(id,person_id,account_type,status) VALUES (%s,%s,%s,'active')",
        (user_id, person, args.account_type),
    )
    connection.execute(
        "INSERT INTO security.principals(principal_type,user_id) VALUES ('user',%s)", (user_id,)
    )
    if encoded:
        connection.execute(
            "INSERT INTO auth.local_credentials(user_id,login_name,password_hash,algorithm,"
            "algorithm_parameters,must_change_password,password_changed_at) "
            "VALUES (%s,%s,%s,'argon2id','{}',true,now())",
            (user_id, args.login.strip().lower(), encoded),
        )
    connection.execute(
        "INSERT INTO auth.security_events(user_id,event_type) VALUES (%s,'account_provisioned')",
        (user_id,),
    )
    print("Account and security principal provisioned; no module permissions were granted.")


def prompt_password():
    password = getpass.getpass("New password (at least 12 characters): ")
    confirmation = getpass.getpass("Repeat password: ")
    if len(password) < 12 or len(password) > 1024 or password != confirmation:
        raise SystemExit("Password confirmation failed or length is outside 12–1024 characters.")
    return password_hasher.hash(password)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--admin-url-file", type=Path, default=API_ROOT / ".secrets/admin_database_url"
    )
    sub = parser.add_subparsers(dest="command", required=True)
    setup = sub.add_parser("init-dev")
    setup.add_argument("--teacher-email", default="")
    sub.add_parser("migrate")
    enroll = sub.add_parser("provision-user")
    enroll.add_argument("--person-id", required=True)
    enroll.add_argument("--account-type", choices=["teacher", "student", "parent"], required=True)
    enroll.add_argument("--login")
    reset = sub.add_parser("set-password")
    reset.add_argument("--user-id", required=True)
    args = parser.parse_args()
    if args.command == "init-dev":
        initialize_dev(args.teacher_email)
        return
    try:
        url = args.admin_url_file.read_text().strip()
        with psycopg.connect(url, connect_timeout=5, row_factory=dict_row) as connection:
            if args.command == "migrate":
                migrate(connection)
            elif args.command == "provision-user":
                provision(connection, args)
            else:
                user_id = UUID(args.user_id)
                user = connection.execute(
                    "SELECT u.account_type FROM auth.users u "
                    "JOIN auth.local_credentials c ON c.user_id=u.id "
                    "WHERE u.id=%s FOR UPDATE OF u",
                    (user_id,),
                ).fetchone()
                if not user or user["account_type"] not in ("student", "parent"):
                    raise SystemExit("Only student/parent accounts can have a local password.")
                connection.execute(
                    "UPDATE auth.local_credentials SET password_hash=%s,algorithm='argon2id',"
                    "algorithm_parameters='{}',must_change_password=true,password_changed_at=now(),"
                    "failed_attempts=0,locked_until=NULL WHERE user_id=%s",
                    (prompt_password(), user_id),
                )
                connection.execute(
                    "UPDATE auth.sessions SET revoked_at=now() "
                    "WHERE user_id=%s AND revoked_at IS NULL",
                    (user_id,),
                )
                connection.execute(
                    "INSERT INTO auth.security_events(user_id,event_type) "
                    "VALUES (%s,'password_reset')",
                    (user_id,),
                )
                print("Password reset; existing sessions revoked. Change required at next login.")
    except (OSError, ValueError, psycopg.Error):
        raise SystemExit(
            "Administrative operation failed. Check private configuration "
            "and database availability."
        ) from None


if __name__ == "__main__":
    main()
