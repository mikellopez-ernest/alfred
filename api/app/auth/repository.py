"""Hybrid ORM/Core persistence over existing tables, within one Session transaction."""

from contextlib import contextmanager
from datetime import timedelta
from uuid import UUID, uuid4

from sqlalchemy import and_, case, false, func, or_, select, text, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from app.auth.security import now
from app.db.database import Database
from app.db.models import (
    AuthSession,
    GoogleIdentity,
    GoogleLoginChallenge,
    LocalCredential,
    LoginThrottle,
    Party,
    Person,
    Principal,
    RefreshToken,
    SecurityEvent,
    Student,
    Teacher,
    User,
)


def _uuid(value) -> UUID:
    return value if isinstance(value, UUID) else UUID(str(value))


USER_QUERY = (
    select(
        User.id,
        User.person_id,
        User.account_type,
        User.status,
        Person.display_name,
        func.coalesce(Teacher.institutional_email, LocalCredential.login_name).label("email"),
        LocalCredential.password_hash,
        func.coalesce(LocalCredential.must_change_password, false()).label("must_change_password"),
        func.coalesce(LocalCredential.failed_attempts, 0).label("failed_attempts"),
        LocalCredential.locked_until,
        GoogleIdentity.google_subject,
        func.coalesce(Principal.active, false()).label("principal_active"),
        and_(
            Party.registry_status == "active",
            or_(
                User.account_type != "teacher",
                and_(Teacher.person_id.is_not(None), Teacher.archived_at.is_(None)),
            ),
            or_(
                User.account_type != "student",
                and_(Student.person_id.is_not(None), Student.archived_at.is_(None)),
            ),
        ).label("identity_active"),
    )
    .select_from(User)
    .join(Person, Person.party_id == User.person_id)
    .join(Party, Party.id == User.person_id)
    .outerjoin(Teacher, Teacher.person_id == User.person_id)
    .outerjoin(Student, Student.person_id == User.person_id)
    .outerjoin(LocalCredential, LocalCredential.user_id == User.id)
    .outerjoin(GoogleIdentity, GoogleIdentity.user_id == User.id)
    .outerjoin(Principal, Principal.user_id == User.id)
)


class Repository:
    def __init__(self, session: Session):
        self._session = session

    def one(self, statement, params=None):
        row = self.execute(statement, params).mappings().first()
        return dict(row) if row is not None else None

    def execute(self, statement, params=None):
        return self._session.execute(statement, params or {})

    def user(self, user_id, *, lock=False):
        statement = USER_QUERY.where(User.id == _uuid(user_id))
        return self.one(statement.with_for_update(of=User) if lock else statement)

    def local_user(self, login):
        return self.one(
            USER_QUERY.where(LocalCredential.login_name == login).with_for_update(of=User)
        )

    def google_user(self, subject, email):
        self.execute(
            text("SELECT pg_advisory_xact_lock(hashtextextended(:email,0))"), {"email": email}
        )
        return self.one(
            USER_QUERY.where(
                User.account_type == "teacher",
                or_(GoogleIdentity.google_subject == subject, Teacher.institutional_email == email),
            ).with_for_update(of=User)
        )

    def bind_google(self, user, subject, email):
        statement = insert(GoogleIdentity).values(
            user_id=user["id"],
            google_subject=subject,
            email=email,
            hosted_domain=email.split("@")[1],
            last_login_at=now(),
        )
        self.execute(
            statement.on_conflict_do_update(
                index_elements=[GoogleIdentity.user_id],
                set_={
                    "last_login_at": statement.excluded.last_login_at,
                    "email": statement.excluded.email,
                },
            )
        )

    def bootstrap_teacher(self, claims):
        user_id, person_id = uuid4(), uuid4()
        self._session.add(
            Party(id=person_id, party_type="person", created_by=user_id, updated_by=user_id)
        )
        self._session.flush()
        self._session.add(
            Person(
                party_id=person_id, display_name=claims["name"], name_structure_status="unparsed"
            )
        )
        self._session.flush()
        self._session.add_all(
            [
                Teacher(
                    person_id=person_id,
                    teacher_code="DEV-" + uuid4().hex[:16],
                    institutional_email=claims["email"],
                ),
                User(id=user_id, person_id=person_id, account_type="teacher", status="active"),
            ]
        )
        self._session.flush()
        self._session.add(Principal(principal_type="user", user_id=user_id))
        self._session.flush()
        return self.user(user_id, lock=True)

    def rate_limit(self, key, window_seconds, maximum):
        current = now()
        cutoff = current - timedelta(seconds=window_seconds)
        statement = insert(LoginThrottle).values(bucket_key=key, window_started=current, attempts=1)
        result = self.execute(
            statement.on_conflict_do_update(
                index_elements=[LoginThrottle.bucket_key],
                set_={
                    "attempts": case(
                        (LoginThrottle.window_started <= cutoff, 1),
                        else_=LoginThrottle.attempts + 1,
                    ),
                    "window_started": case(
                        (LoginThrottle.window_started <= cutoff, current),
                        else_=LoginThrottle.window_started,
                    ),
                },
            ).returning(LoginThrottle.attempts)
        ).scalar_one()
        return result <= maximum

    def password_failure(self, user):
        credential = self._session.get(LocalCredential, _uuid(user["id"]))
        credential.failed_attempts = user["failed_attempts"] + 1
        credential.locked_until = (
            now() + timedelta(minutes=15) if credential.failed_attempts >= 5 else None
        )
        self._session.flush()

    def password_success(self, user, replacement=None):
        credential = self._session.get(LocalCredential, _uuid(user["id"]))
        credential.failed_attempts = 0
        credential.locked_until = None
        if replacement is not None:
            credential.password_hash = replacement
        self._session.flush()

    def new_session(self, user_id, refresh_hash, csrf_hash, expiry, user_agent):
        session_id = uuid4()
        self._session.add(
            AuthSession(
                id=session_id,
                user_id=_uuid(user_id),
                refresh_token_hash=refresh_hash,
                expires_at=expiry,
                user_agent=user_agent[:500],
            )
        )
        self._session.flush()
        self._session.add(
            RefreshToken(token_hash=refresh_hash, session_id=session_id, csrf_token_hash=csrf_hash)
        )
        account = self._session.get(User, _uuid(user_id))
        account.last_login_at = now()
        self._session.flush()
        return str(session_id)

    def session(self, session_id, user_id):
        return self.one(
            select(*AuthSession.__table__.c).where(
                AuthSession.id == _uuid(session_id),
                AuthSession.user_id == _uuid(user_id),
            )
        )

    def refresh(self, hashed):
        hint = self.one(
            select(AuthSession.user_id)
            .select_from(RefreshToken)
            .join(
                AuthSession,
                AuthSession.id == RefreshToken.session_id,
            )
            .where(RefreshToken.token_hash == hashed)
        )
        if not hint:
            return None
        # All paths lock user before session/token rows, including password changes.
        self.execute(select(User.id).where(User.id == hint["user_id"]).with_for_update(of=User))
        return self.one(
            select(
                *RefreshToken.__table__.c,
                AuthSession.user_id,
                AuthSession.expires_at,
                AuthSession.revoked_at,
                AuthSession.refresh_token_hash,
            )
            .select_from(RefreshToken)
            .join(
                AuthSession,
                AuthSession.id == RefreshToken.session_id,
            )
            .where(RefreshToken.token_hash == hashed)
            .with_for_update(of=[AuthSession, RefreshToken])
        )

    def rotate(self, row, refresh_hash, csrf_hash):
        consumed = self._session.get(RefreshToken, row["token_hash"])
        consumed.used_at = now()
        self._session.flush()
        self._session.add(
            RefreshToken(
                token_hash=refresh_hash,
                session_id=row["session_id"],
                csrf_token_hash=csrf_hash,
            )
        )
        session = self._session.get(AuthSession, row["session_id"])
        session.refresh_token_hash = refresh_hash
        session.last_used_at = now()
        self._session.flush()

    def revoke(self, session_id):
        session = self._session.get(AuthSession, _uuid(session_id))
        if session is not None:
            session.revoked_at = session.revoked_at or now()
            self._session.flush()

    def change_password(self, user_id, encoded):
        user_id = _uuid(user_id)
        credential = self._session.get(LocalCredential, user_id)
        credential.password_hash = encoded
        credential.algorithm = "argon2id"
        credential.algorithm_parameters = {}
        credential.password_changed_at = now()
        credential.must_change_password = False
        credential.failed_attempts = 0
        credential.locked_until = None
        self._session.flush()
        self.execute(
            update(AuthSession)
            .where(
                AuthSession.user_id == user_id,
                AuthSession.revoked_at.is_(None),
            )
            .values(revoked_at=now())
            .execution_options(synchronize_session="fetch")
        )

    def audit(self, user_id, event):
        self._session.add(
            SecurityEvent(
                user_id=_uuid(user_id) if user_id else None,
                event_type=event,
                details={},
            )
        )
        self._session.flush()

    def google_challenge(self, hashed):
        self._session.add(
            GoogleLoginChallenge(nonce_hash=hashed, expires_at=now() + timedelta(minutes=10))
        )
        self._session.flush()

    def consume_google_challenge(self, hashed):
        return (
            self.execute(
                update(GoogleLoginChallenge)
                .where(
                    GoogleLoginChallenge.nonce_hash == hashed,
                    GoogleLoginChallenge.used_at.is_(None),
                    GoogleLoginChallenge.expires_at > now(),
                )
                .values(used_at=now())
                .returning(GoogleLoginChallenge.nonce_hash)
            ).scalar_one_or_none()
            is not None
        )


@contextmanager
def repository(database: Database):
    with database.transaction() as session:
        yield Repository(session)
