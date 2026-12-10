"""All FastAPI operations require authentication unless explicitly marked public."""

from typing import Annotated

from fastapi import Request, Security
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.auth.security import AuthError

bearer = HTTPBearer(scheme_name="BearerAuth", bearerFormat="JWT", auto_error=False)


def public_endpoint(function):
    function.__alfred_public__ = True
    return function


def allow_password_change(function):
    function.__alfred_password_change__ = True
    return function


def enforce_auth(
    request: Request,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Security(bearer)],
):
    endpoint = request.scope.get("endpoint")
    if getattr(endpoint, "__alfred_public__", False):
        return
    if not credentials or credentials.scheme.lower() != "bearer":
        raise AuthError(401, "authentication_required")
    principal = request.app.state.auth.authenticate(credentials.credentials)
    if principal["user"]["must_change_password"] and not getattr(
        endpoint, "__alfred_password_change__", False
    ):
        raise AuthError(403, "password_change_required")
    request.state.principal = principal


def principal(request: Request) -> dict:
    return request.state.principal
