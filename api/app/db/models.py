"""Explicit mappings for authentication's existing tables and required columns.

Canonical-domain tables are intentionally partial mappings. This metadata must
never be used to create/synchronize the database or generate schema migrations.
"""

from __future__ import annotations

from datetime import datetime
from ipaddress import IPv4Address, IPv6Address
from typing import Any
from uuid import UUID

from sqlalchemy import (
    CHAR,
    Boolean,
    DateTime,
    FetchedValue,
    ForeignKey,
    Integer,
    String,
    Text,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import CITEXT, INET, JSONB
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


class Base(DeclarativeBase):
    pass


class Party(Base):
    __tablename__ = "parties"
    __table_args__ = {"schema": "people"}

    id: Mapped[UUID] = mapped_column(
        PG_UUID, primary_key=True, server_default=func.gen_random_uuid()
    )
    party_type: Mapped[str] = mapped_column(String(20))
    registry_status: Mapped[str] = mapped_column(String(20), server_default=text("'active'"))
    created_by: Mapped[UUID] = mapped_column(PG_UUID)
    updated_by: Mapped[UUID] = mapped_column(PG_UUID)


class Person(Base):
    __tablename__ = "persons"
    __table_args__ = {"schema": "people"}

    party_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("people.parties.id", ondelete="RESTRICT"), primary_key=True
    )
    display_name: Mapped[str] = mapped_column(String(250))
    name_structure_status: Mapped[str] = mapped_column(String(20))
    party: Mapped[Party] = relationship(lazy="raise")


class Student(Base):
    __tablename__ = "students"
    __table_args__ = {"schema": "people"}

    person_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("people.persons.party_id", ondelete="RESTRICT"), primary_key=True
    )
    official_student_id: Mapped[str] = mapped_column(String(50))
    student_email: Mapped[str] = mapped_column(CITEXT)
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    person: Mapped[Person] = relationship(lazy="raise")


class Teacher(Base):
    __tablename__ = "teachers"
    __table_args__ = {"schema": "teachers"}

    person_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("people.persons.party_id", ondelete="RESTRICT"), primary_key=True
    )
    teacher_code: Mapped[str] = mapped_column(String(50))
    institutional_email: Mapped[str] = mapped_column(CITEXT)
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    person: Mapped[Person] = relationship(lazy="raise")


class User(Base):
    __tablename__ = "users"
    __table_args__ = {"schema": "auth"}

    id: Mapped[UUID] = mapped_column(
        PG_UUID, primary_key=True, server_default=func.gen_random_uuid()
    )
    person_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("people.persons.party_id", ondelete="RESTRICT"), unique=True
    )
    account_type: Mapped[str] = mapped_column(String(20))
    status: Mapped[str] = mapped_column(String(20))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), server_onupdate=FetchedValue()
    )
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    version: Mapped[int] = mapped_column(Integer, server_default=text("1"))
    person: Mapped[Person] = relationship(lazy="raise")


class Principal(Base):
    __tablename__ = "principals"
    __table_args__ = {"schema": "security"}

    id: Mapped[UUID] = mapped_column(
        PG_UUID, primary_key=True, server_default=func.gen_random_uuid()
    )
    principal_type: Mapped[str] = mapped_column(String(20))
    user_id: Mapped[UUID | None] = mapped_column(
        PG_UUID, ForeignKey("auth.users.id", ondelete="RESTRICT"), unique=True
    )
    active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    user: Mapped[User | None] = relationship(lazy="raise")


class GoogleIdentity(Base):
    __tablename__ = "google_identities"
    __table_args__ = {"schema": "auth"}

    id: Mapped[UUID] = mapped_column(
        PG_UUID, primary_key=True, server_default=func.gen_random_uuid()
    )
    user_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("auth.users.id", ondelete="CASCADE"), unique=True
    )
    google_subject: Mapped[str] = mapped_column(String(255), unique=True)
    email: Mapped[str] = mapped_column(CITEXT, unique=True)
    hosted_domain: Mapped[str] = mapped_column(CITEXT)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    user: Mapped[User] = relationship(lazy="raise")


class LocalCredential(Base):
    __tablename__ = "local_credentials"
    __table_args__ = {"schema": "auth"}

    user_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("auth.users.id", ondelete="CASCADE"), primary_key=True
    )
    login_name: Mapped[str] = mapped_column(CITEXT, unique=True)
    password_hash: Mapped[str] = mapped_column(Text)
    algorithm: Mapped[str] = mapped_column(String(40))
    algorithm_parameters: Mapped[dict[str, Any]] = mapped_column(
        JSONB, server_default=text("'{}'::jsonb")
    )
    password_changed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    must_change_password: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    failed_attempts: Mapped[int] = mapped_column(Integer, server_default=text("0"))
    locked_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), server_onupdate=FetchedValue()
    )
    user: Mapped[User] = relationship(lazy="raise")


class AuthSession(Base):
    __tablename__ = "sessions"
    __table_args__ = {"schema": "auth"}

    id: Mapped[UUID] = mapped_column(
        PG_UUID, primary_key=True, server_default=func.gen_random_uuid()
    )
    user_id: Mapped[UUID] = mapped_column(PG_UUID, ForeignKey("auth.users.id", ondelete="CASCADE"))
    refresh_token_hash: Mapped[str] = mapped_column(Text, unique=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    last_used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    device_name: Mapped[str | None] = mapped_column(String(200))
    ip_address: Mapped[IPv4Address | IPv6Address | None] = mapped_column(INET)
    user_agent: Mapped[str | None] = mapped_column(Text)
    user: Mapped[User] = relationship(lazy="raise")


class RefreshToken(Base):
    __tablename__ = "session_refresh_tokens"
    __table_args__ = {"schema": "auth"}

    token_hash: Mapped[str] = mapped_column(CHAR(64), primary_key=True)
    session_id: Mapped[UUID] = mapped_column(
        PG_UUID, ForeignKey("auth.sessions.id", ondelete="CASCADE")
    )
    csrf_token_hash: Mapped[str] = mapped_column(CHAR(64))
    issued_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    session: Mapped[AuthSession] = relationship(lazy="raise")


class LoginThrottle(Base):
    __tablename__ = "login_throttles"
    __table_args__ = {"schema": "auth"}

    bucket_key: Mapped[str] = mapped_column(CHAR(64), primary_key=True)
    window_started: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    attempts: Mapped[int] = mapped_column(Integer)


class GoogleLoginChallenge(Base):
    __tablename__ = "google_login_challenges"
    __table_args__ = {"schema": "auth"}

    nonce_hash: Mapped[str] = mapped_column(CHAR(64), primary_key=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class SecurityEvent(Base):
    __tablename__ = "security_events"
    __table_args__ = {"schema": "auth"}

    id: Mapped[UUID] = mapped_column(
        PG_UUID, primary_key=True, server_default=func.gen_random_uuid()
    )
    user_id: Mapped[UUID | None] = mapped_column(
        PG_UUID, ForeignKey("auth.users.id", ondelete="SET NULL")
    )
    event_type: Mapped[str] = mapped_column(String(50))
    occurred_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now()
    )
    details: Mapped[dict[str, Any]] = mapped_column(JSONB, server_default=text("'{}'::jsonb"))
    user: Mapped[User | None] = relationship(lazy="raise")
