"""Authentication policy and atomic refresh/session lifecycle."""

import hmac
from datetime import timedelta

from app.auth.google import GoogleVerifier
from app.auth.repository import repository
from app.auth.security import (
    AuthError,
    Tokens,
    new_token,
    now,
    password_hasher,
    token_hash,
    verify_password,
)
from app.core.config import Settings
from app.db.database import Database


def active(user) -> bool:
    return bool(
        user and user["status"] == "active" and user["identity_active"] and user["principal_active"]
    )


def public_user(user) -> dict:
    return {
        "id": str(user["id"]),
        "account_type": user["account_type"],
        "display_name": user["display_name"],
        "email": user["email"],
        "must_change_password": user["must_change_password"],
    }


class AuthService:
    def __init__(self, settings: Settings, repo_factory=None, google_verifier=None):
        self.settings = settings
        self.tokens = Tokens(settings)
        self.database = Database(settings) if repo_factory is None else None
        self.repo_factory = repo_factory or (lambda: repository(self.database))
        self.google = google_verifier or GoogleVerifier(settings)

    def close(self):
        if self.database is not None:
            self.database.dispose()

    def throttle(self, ip: str, identity: str = ""):
        allowed = True
        with self.repo_factory() as repo:
            allowed = repo.rate_limit(self.tokens.rate_key("ip:" + ip), 60, 30)
            if identity:
                allowed = (
                    repo.rate_limit(self.tokens.rate_key("user:" + identity), 300, 10) and allowed
                )
        if not allowed:
            raise AuthError(429, "too_many_login_attempts")

    def issue(self, repo, user, user_agent: str) -> dict:
        refresh, csrf = new_token(), new_token()
        expiry = now() + timedelta(days=self.settings.refresh_token_days)
        sid = repo.new_session(
            user["id"], token_hash(refresh), token_hash(csrf), expiry, user_agent
        )
        access, lifetime = self.tokens.access(str(user["id"]), sid, expiry)
        return {
            "access_token": access,
            "token_type": "bearer",
            "expires_in": lifetime,
            "csrf_token": csrf,
            "user": public_user(user),
            "_refresh": refresh,
            "_cookie_age": int((expiry - now()).total_seconds()),
        }

    def password_login(self, login: str, password: str, ip: str, user_agent: str) -> dict:
        login = login.strip().lower()
        self.throttle(ip, login)
        failure = False
        result = None
        with self.repo_factory() as repo:
            user = repo.local_user(login)
            eligible = user and user["account_type"] in ("student", "parent")
            valid, replacement = verify_password(
                password, user["password_hash"] if eligible else None
            )
            locked = bool(user and user["locked_until"] and user["locked_until"] > now())
            if not valid or not active(user) or not eligible or locked:
                if user and eligible and not locked:
                    repo.password_failure(user)
                repo.audit(user["id"] if user else None, "login_failure")
                failure = True
            else:
                repo.password_success(user, replacement)
                result = self.issue(repo, user, user_agent)
                repo.audit(user["id"], "password_login_success")
        if failure:
            raise AuthError(401, "invalid_credentials")
        return result

    def google_config(self, ip: str) -> dict:
        if not self.settings.google_client_id:
            raise AuthError(503, "google_login_not_configured")
        self.throttle(ip)
        nonce = new_token()
        with self.repo_factory() as repo:
            repo.google_challenge(token_hash(nonce))
        return {"client_id": self.settings.google_client_id, "nonce": nonce}

    def google_login(self, credential: str, nonce: str, ip: str, user_agent: str) -> dict:
        self.throttle(ip)
        claims = self.google.verify(credential, nonce)
        error = None
        result = None
        with self.repo_factory() as repo:
            if not repo.consume_google_challenge(token_hash(nonce)):
                error = AuthError(401, "invalid_google_credentials")
            else:
                user = repo.google_user(claims["sub"], claims["email"])
                if (
                    user is None
                    and self.settings.environment == "development"
                    and self.settings.dev_teacher_email
                    and claims["email"] == self.settings.dev_teacher_email
                ):
                    user = repo.bootstrap_teacher(claims)
                if (
                    not active(user)
                    or user["account_type"] != "teacher"
                    or user["email"].lower() != claims["email"]
                    or user["google_subject"] not in (None, claims["sub"])
                ):
                    repo.audit(user["id"] if user else None, "google_login_denied")
                    error = AuthError(401, "invalid_credentials")
                else:
                    repo.bind_google(user, claims["sub"], claims["email"])
                    result = self.issue(repo, user, user_agent)
                    repo.audit(user["id"], "google_login_success")
        if error:
            raise error
        return result

    def authenticate(self, access: str) -> dict:
        claims = self.tokens.decode(access)
        with self.repo_factory() as repo:
            session = repo.session(claims["sid"], claims["sub"])
            user = repo.user(claims["sub"])
        if (
            not active(user)
            or not session
            or session["revoked_at"]
            or session["expires_at"] <= now()
        ):
            raise AuthError(401, "invalid_access_token")
        return {"user": public_user(user), "session_id": claims["sid"]}

    def refresh(self, refresh: str, csrf_header: str, csrf_cookie: str) -> dict:
        if not refresh:
            raise AuthError(401, "refresh_token_required", clear_cookies=True)
        if (
            not csrf_header
            or not csrf_cookie
            or not hmac.compare_digest(token_hash(csrf_header), token_hash(csrf_cookie))
        ):
            raise AuthError(403, "invalid_csrf_token")
        error = None
        result = None
        with self.repo_factory() as repo:
            row = repo.refresh(token_hash(refresh))
            if not row:
                error = AuthError(401, "invalid_refresh_token", clear_cookies=True)
            elif not hmac.compare_digest(row["csrf_token_hash"], token_hash(csrf_header)):
                error = AuthError(403, "invalid_csrf_token")
            elif row["used_at"] or row["token_hash"] != row["refresh_token_hash"]:
                repo.revoke(row["session_id"])
                repo.audit(row["user_id"], "refresh_token_reuse")
                error = AuthError(401, "invalid_refresh_token", clear_cookies=True)
            else:
                user = repo.user(row["user_id"], lock=True)
                if not active(user) or row["revoked_at"] or row["expires_at"] <= now():
                    error = AuthError(401, "invalid_refresh_token", clear_cookies=True)
                else:
                    replacement, csrf = new_token(), new_token()
                    repo.rotate(row, token_hash(replacement), token_hash(csrf))
                    access, lifetime = self.tokens.access(
                        str(user["id"]), str(row["session_id"]), row["expires_at"]
                    )
                    repo.audit(user["id"], "session_refresh")
                    result = {
                        "access_token": access,
                        "token_type": "bearer",
                        "expires_in": lifetime,
                        "csrf_token": csrf,
                        "user": public_user(user),
                        "_refresh": replacement,
                        "_cookie_age": int((row["expires_at"] - now()).total_seconds()),
                    }
        # Raise only after commit: replay revocation must survive this error response.
        if error:
            raise error
        return result

    def logout(self, principal: dict):
        with self.repo_factory() as repo:
            repo.revoke(principal["session_id"])
            repo.audit(principal["user"]["id"], "session_logout")

    def change_password(self, principal, current, replacement, user_agent, ip):
        self.throttle(ip, "password-change:" + principal["user"]["id"])
        error = None
        result = None
        with self.repo_factory() as repo:
            user = repo.user(principal["user"]["id"], lock=True)
            valid, _ = verify_password(current, user["password_hash"] if user else None)
            locked = bool(user and user["locked_until"] and user["locked_until"] > now())
            if (
                not active(user)
                or user["account_type"] not in ("student", "parent")
                or not valid
                or locked
            ):
                if user and user["account_type"] in ("student", "parent") and not locked:
                    repo.password_failure(user)
                repo.audit(user["id"] if user else None, "password_change_failure")
                error = AuthError(401, "invalid_credentials")
            else:
                encoded = password_hasher.hash(replacement)
                repo.change_password(user["id"], encoded)
                user["must_change_password"] = False
                repo.audit(user["id"], "password_change")
                result = self.issue(repo, user, user_agent)
        if error:
            raise error
        return result
