"""Parameterized PostgreSQL persistence. Each context is one transaction."""

from contextlib import contextmanager
from datetime import timedelta
from uuid import uuid4

import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from app.auth.security import AuthError, now
from app.core.config import Settings

USER_SELECT = """
SELECT u.id, u.person_id, u.account_type, u.status, p.display_name,
       COALESCE(t.institutional_email, c.login_name) AS email,
       c.password_hash, COALESCE(c.must_change_password, false) AS must_change_password,
       COALESCE(c.failed_attempts, 0) AS failed_attempts, c.locked_until,
       g.google_subject, COALESCE(pr.active, false) AS principal_active,
       (pa.registry_status = 'active' AND
         (u.account_type <> 'teacher' OR (t.person_id IS NOT NULL AND t.archived_at IS NULL)) AND
         (u.account_type <> 'student' OR (st.person_id IS NOT NULL AND st.archived_at IS NULL)))
         AS identity_active
FROM auth.users u JOIN people.persons p ON p.party_id = u.person_id
JOIN people.parties pa ON pa.id = u.person_id
LEFT JOIN teachers.teachers t ON t.person_id = u.person_id
LEFT JOIN people.students st ON st.person_id = u.person_id
LEFT JOIN auth.local_credentials c ON c.user_id = u.id
LEFT JOIN auth.google_identities g ON g.user_id = u.id
LEFT JOIN security.principals pr ON pr.user_id = u.id
"""


class Repository:
    def __init__(self, connection):
        self.connection = connection

    def one(self, sql, params=()):
        return self.connection.execute(sql, params).fetchone()

    def execute(self, sql, params=()):
        return self.connection.execute(sql, params)

    def user(self, user_id, *, lock=False):
        return self.one(
            USER_SELECT + " WHERE u.id = %s" + (" FOR UPDATE OF u" if lock else ""),
            (user_id,),
        )

    def local_user(self, login):
        return self.one(USER_SELECT + " WHERE c.login_name = %s FOR UPDATE OF u", (login,))

    def google_user(self, subject, email):
        self.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s,0))", (email,))
        return self.one(
            USER_SELECT + " WHERE u.account_type = 'teacher' AND "
            "(g.google_subject = %s OR t.institutional_email = %s) FOR UPDATE OF u",
            (subject, email),
        )

    def bind_google(self, user, subject, email):
        self.execute(
            "INSERT INTO auth.google_identities(user_id, google_subject, email, hosted_domain, "
            "last_login_at) VALUES (%s,%s,%s,%s,%s) ON CONFLICT (user_id) DO UPDATE SET "
            "last_login_at = EXCLUDED.last_login_at, email = EXCLUDED.email",
            (user["id"], subject, email, email.split("@")[1], now()),
        )

    def bootstrap_teacher(self, claims):
        # An explicit development allowlist is checked by the service before this method.
        user_id, person_id = uuid4(), uuid4()
        self.execute(
            "INSERT INTO people.parties(id,party_type,created_by,updated_by) "
            "VALUES (%s,'person',%s,%s)",
            (person_id, user_id, user_id),
        )
        self.execute(
            "INSERT INTO people.persons(party_id,display_name,name_structure_status) "
            "VALUES (%s,%s,'unparsed')",
            (person_id, claims["name"]),
        )
        self.execute(
            "INSERT INTO teachers.teachers(person_id,teacher_code,institutional_email) "
            "VALUES (%s,%s,%s)",
            (person_id, "DEV-" + uuid4().hex[:16], claims["email"]),
        )
        self.execute(
            "INSERT INTO auth.users(id,person_id,account_type,status) "
            "VALUES (%s,%s,'teacher','active')",
            (user_id, person_id),
        )
        self.execute(
            "INSERT INTO security.principals(principal_type,user_id) VALUES ('user',%s)", (user_id,)
        )
        return self.user(user_id, lock=True)

    def rate_limit(self, key, window_seconds, maximum):
        current = now()
        cutoff = current - timedelta(seconds=window_seconds)
        row = self.one(
            "INSERT INTO auth.login_throttles(bucket_key,window_started,attempts) VALUES (%s,%s,1) "
            "ON CONFLICT(bucket_key) DO UPDATE SET "
            "attempts=CASE WHEN auth.login_throttles.window_started <= %s "
            "THEN 1 ELSE auth.login_throttles.attempts+1 END, "
            "window_started=CASE WHEN auth.login_throttles.window_started <= %s "
            "THEN %s ELSE auth.login_throttles.window_started END RETURNING attempts",
            (key, current, cutoff, cutoff, current),
        )
        return row["attempts"] <= maximum

    def password_failure(self, user):
        attempts = user["failed_attempts"] + 1
        locked_until = now() + timedelta(minutes=15) if attempts >= 5 else None
        self.execute(
            "UPDATE auth.local_credentials SET failed_attempts=%s,locked_until=%s WHERE user_id=%s",
            (attempts, locked_until, user["id"]),
        )

    def password_success(self, user, replacement=None):
        self.execute(
            "UPDATE auth.local_credentials SET failed_attempts=0,locked_until=NULL,"
            "password_hash=COALESCE(%s,password_hash) WHERE user_id=%s",
            (replacement, user["id"]),
        )

    def new_session(self, user_id, refresh_hash, csrf_hash, expiry, user_agent):
        session_id = uuid4()
        self.execute(
            "INSERT INTO auth.sessions(id,user_id,refresh_token_hash,expires_at,user_agent) "
            "VALUES (%s,%s,%s,%s,%s)",
            (session_id, user_id, refresh_hash, expiry, user_agent[:500]),
        )
        self.execute(
            "INSERT INTO auth.session_refresh_tokens(token_hash,session_id,csrf_token_hash) "
            "VALUES (%s,%s,%s)",
            (refresh_hash, session_id, csrf_hash),
        )
        self.execute("UPDATE auth.users SET last_login_at=%s WHERE id=%s", (now(), user_id))
        return str(session_id)

    def session(self, session_id, user_id):
        return self.one(
            "SELECT * FROM auth.sessions WHERE id=%s AND user_id=%s", (session_id, user_id)
        )

    def refresh(self, hashed):
        # Match password changes' user -> session lock order to avoid deadlocks.
        hint = self.one(
            "SELECT s.user_id FROM auth.session_refresh_tokens r "
            "JOIN auth.sessions s ON s.id=r.session_id WHERE r.token_hash=%s",
            (hashed,),
        )
        if not hint:
            return None
        self.one("SELECT id FROM auth.users WHERE id=%s FOR UPDATE", (hint["user_id"],))
        return self.one(
            "SELECT r.*,s.user_id,s.expires_at,s.revoked_at,s.refresh_token_hash "
            "FROM auth.session_refresh_tokens r JOIN auth.sessions s ON s.id=r.session_id "
            "WHERE r.token_hash=%s FOR UPDATE OF s,r",
            (hashed,),
        )

    def rotate(self, row, refresh_hash, csrf_hash):
        self.execute(
            "UPDATE auth.session_refresh_tokens SET used_at=%s WHERE token_hash=%s",
            (now(), row["token_hash"]),
        )
        self.execute(
            "INSERT INTO auth.session_refresh_tokens(token_hash,session_id,csrf_token_hash) "
            "VALUES (%s,%s,%s)",
            (refresh_hash, row["session_id"], csrf_hash),
        )
        self.execute(
            "UPDATE auth.sessions SET refresh_token_hash=%s,last_used_at=%s WHERE id=%s",
            (refresh_hash, now(), row["session_id"]),
        )

    def revoke(self, session_id):
        self.execute(
            "UPDATE auth.sessions SET revoked_at=COALESCE(revoked_at,%s) WHERE id=%s",
            (now(), session_id),
        )

    def change_password(self, user_id, encoded):
        self.execute(
            "UPDATE auth.local_credentials SET password_hash=%s,algorithm='argon2id',"
            "algorithm_parameters='{}',password_changed_at=%s,must_change_password=false,"
            "failed_attempts=0,locked_until=NULL WHERE user_id=%s",
            (encoded, now(), user_id),
        )
        self.execute(
            "UPDATE auth.sessions SET revoked_at=%s WHERE user_id=%s AND revoked_at IS NULL",
            (now(), user_id),
        )

    def audit(self, user_id, event):
        self.execute(
            "INSERT INTO auth.security_events(user_id,event_type,details) VALUES (%s,%s,%s)",
            (user_id, event, Jsonb({})),
        )

    def google_challenge(self, hashed):
        self.execute(
            "INSERT INTO auth.google_login_challenges(nonce_hash,expires_at) VALUES (%s,%s)",
            (hashed, now() + timedelta(minutes=10)),
        )

    def consume_google_challenge(self, hashed):
        return (
            self.one(
                "UPDATE auth.google_login_challenges SET used_at=%s WHERE nonce_hash=%s "
                "AND used_at IS NULL AND expires_at>%s RETURNING nonce_hash",
                (now(), hashed, now()),
            )
            is not None
        )


@contextmanager
def repository(settings: Settings):
    if not settings.database_url or not settings.database_url.get_secret_value().strip():
        raise AuthError(503, "database_not_configured")
    try:
        with psycopg.connect(
            settings.database_url.get_secret_value(), connect_timeout=5, row_factory=dict_row
        ) as connection:
            yield Repository(connection)
    except psycopg.Error:
        # Database exceptions can include connection details and bound credentials.
        raise AuthError(503, "authentication_database_unavailable") from None
