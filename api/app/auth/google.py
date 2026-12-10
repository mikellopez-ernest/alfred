"""Google Identity verification using Google's maintained verification library."""

import threading

import requests
from cachecontrol import CacheControl
from google.auth.exceptions import GoogleAuthError, TransportError
from google.auth.transport.requests import Request
from google.oauth2.id_token import verify_oauth2_token

from app.auth.security import AuthError
from app.core.config import Settings


def google_request():
    transport = Request(session=CacheControl(requests.Session()))

    def fetch(url, **kwargs):
        kwargs.setdefault("timeout", 10)
        return transport(url, **kwargs)

    return fetch


class GoogleVerifier:
    def __init__(self, settings: Settings, request_factory=None):
        self.settings = settings
        self._local = threading.local()
        self._request_factory = request_factory or google_request

    def verify(self, credential: str, nonce: str) -> dict:
        if not self.settings.google_client_id:
            raise AuthError(503, "google_login_not_configured")
        if not nonce:
            raise AuthError(401, "invalid_google_credentials")
        if not hasattr(self._local, "request"):
            self._local.request = self._request_factory()
        try:
            claims = verify_oauth2_token(
                credential,
                self._local.request,
                audience=self.settings.google_client_id,
                clock_skew_in_seconds=15,
            )
        except (TransportError, requests.RequestException):
            raise AuthError(503, "google_verification_unavailable") from None
        except (ValueError, GoogleAuthError):
            raise AuthError(401, "invalid_google_credentials") from None
        raw_email = claims.get("email")
        email = raw_email.strip().lower() if isinstance(raw_email, str) else ""
        if (
            claims.get("email_verified") is not True
            or claims.get("hd") != self.settings.google_domain
            or not email.endswith("@" + self.settings.google_domain)
            or not isinstance(claims.get("sub"), str)
            or not claims["sub"]
            or len(claims["sub"]) > 255
            or not secrets_match(claims.get("nonce"), nonce)
        ):
            raise AuthError(401, "invalid_google_credentials")
        name = claims.get("name")
        return {
            "sub": claims["sub"],
            "email": email,
            "name": name[:250] if isinstance(name, str) and name else email,
        }


def secrets_match(actual, expected: str) -> bool:
    import hmac

    return isinstance(actual, str) and hmac.compare_digest(actual.encode(), expected.encode())
