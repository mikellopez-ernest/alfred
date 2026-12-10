"""Application-scoped pooling and one fresh ORM Session per transaction."""

from collections.abc import Iterator
from contextlib import contextmanager

import psycopg
from sqlalchemy import Engine, create_engine
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, sessionmaker

from app.auth.security import AuthError
from app.core.config import Settings


class Database:
    def __init__(self, settings: Settings):
        self.engine: Engine | None = None
        self._sessions: sessionmaker[Session] | None = None
        value = settings.database_url.get_secret_value().strip() if settings.database_url else ""
        if not value:
            return

        def connect():
            # Supports both existing PostgreSQL URIs and libpq connection strings.
            # Keep credentials out of the Engine URL and use positional DBAPI rows.
            return psycopg.connect(value, connect_timeout=5)

        self.engine = create_engine(
            "postgresql+psycopg://",
            creator=connect,
            pool_size=settings.database_pool_size,
            max_overflow=settings.database_max_overflow,
            pool_timeout=settings.database_pool_timeout_seconds,
            pool_pre_ping=True,
            pool_recycle=1800,
            pool_reset_on_return="rollback",
            hide_parameters=True,
            echo=False,
            isolation_level="READ COMMITTED",
        )
        self._sessions = sessionmaker(self.engine, autoflush=False, expire_on_commit=False)

    @contextmanager
    def transaction(self) -> Iterator[Session]:
        if self._sessions is None:
            raise AuthError(503, "database_not_configured")
        try:
            with self._sessions.begin() as session:
                yield session
        except (SQLAlchemyError, psycopg.Error):
            # Neither SQLAlchemy parameters nor DBAPI error/connection text are public.
            raise AuthError(503, "authentication_database_unavailable") from None

    def dispose(self):
        if self.engine is not None:
            self.engine.dispose()
