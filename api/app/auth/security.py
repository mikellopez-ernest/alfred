"""Cryptographic operations; credentials never appear in errors or logs."""

import hashlib
import hmac
import secrets
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import jwt
from pwdlib import PasswordHash
from pwdlib.exceptions import UnknownHashError

from app.core.config import Settings

password_hasher = PasswordHash.recommended()
_dummy_hash = password_hasher.hash(secrets.token_urlsafe(32))


class AuthError(Exception):
    def __init__(self, status: int, code: str, *, clear_cookies: bool = False):
        self.status = status
        self.code = code
        self.clear_cookies = clear_cookies


def now() -> datetime:
    return datetime.now(UTC)


def token_hash(value: str) -> str:
    return hashlib.sha256(value.encode()).hexdigest()


def new_token() -> str:
    return secrets.token_urlsafe(48)


def verify_password(password: str, encoded: str | None) -> tuple[bool, str | None]:
    try:
        valid, replacement = password_hasher.verify_and_update(password, encoded or _dummy_hash)
        return valid and encoded is not None, replacement
    except (ValueError, UnknownHashError):
        password_hasher.verify(password, _dummy_hash)
        return False, None


@dataclass
class Tokens:
    settings: Settings

    def key(self) -> str:
        try:
            value = self.settings.jwt_key_file.read_text().strip()
        except OSError:
            raise AuthError(503, "authentication_not_configured") from None
        if len(value) < 64:
            raise AuthError(503, "authentication_not_configured")
        return value

    def access(self, user_id: str, session_id: str, session_expiry: datetime) -> tuple[str, int]:
        issued = now()
        expiry = min(issued + timedelta(minutes=self.settings.access_token_minutes), session_expiry)
        claims = {
            "sub": user_id,
            "sid": session_id,
            "iss": self.settings.jwt_issuer,
            "aud": self.settings.jwt_audience,
            "iat": issued,
            "exp": expiry,
            "jti": str(uuid4()),
            "token_type": "access",
        }
        return jwt.encode(claims, self.key(), algorithm="HS256"), int(
            (expiry - issued).total_seconds()
        )

    def decode(self, value: str) -> dict:
        key = self.key()
        try:
            claims = jwt.decode(
                value,
                key,
                algorithms=["HS256"],
                issuer=self.settings.jwt_issuer,
                audience=self.settings.jwt_audience,
                options={
                    "require": ["sub", "sid", "iss", "aud", "iat", "exp", "jti", "token_type"]
                },
            )
            if claims["token_type"] != "access":
                raise ValueError("Unexpected token purpose")
            for name in ("sub", "sid", "jti"):
                UUID(claims[name])
            return claims
        except (jwt.PyJWTError, ValueError, TypeError, AttributeError):
            raise AuthError(401, "invalid_access_token") from None

    def rate_key(self, value: str) -> str:
        return hmac.new(
            self.key().encode(), b"login-rate:" + value.encode(), hashlib.sha256
        ).hexdigest()
