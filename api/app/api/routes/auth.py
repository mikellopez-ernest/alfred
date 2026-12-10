"""Credential exchange, session refresh, logout, and the caller's own identity."""

from typing import Annotated

from fastapi import APIRouter, Cookie, Header, Request, Response
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field, SecretStr

from app.auth.dependencies import allow_password_change, public_endpoint

router = APIRouter(prefix="/auth", tags=["Authentication"])


class PasswordLogin(BaseModel):
    login: str = Field(min_length=1, max_length=320)
    password: SecretStr = Field(min_length=1, max_length=1024)


class GoogleLogin(BaseModel):
    id_token: SecretStr = Field(min_length=1, max_length=16384)


class PasswordChange(BaseModel):
    current_password: SecretStr = Field(min_length=1, max_length=1024)
    new_password: SecretStr = Field(min_length=12, max_length=1024)


class UserInfo(BaseModel):
    id: str
    account_type: str
    display_name: str
    email: str | None
    must_change_password: bool


class TokenResponse(BaseModel):
    access_token: str
    token_type: str
    expires_in: int
    csrf_token: str
    user: UserInfo


def set_session(response: Response, request: Request, issued: dict) -> dict:
    settings = request.app.state.settings
    response.set_cookie(
        "alfred_refresh",
        issued.pop("_refresh"),
        httponly=True,
        secure=settings.secure_cookies,
        samesite="strict",
        path="/auth",
        max_age=issued["_cookie_age"],
    )
    response.set_cookie(
        "alfred_csrf",
        issued["csrf_token"],
        httponly=False,
        secure=settings.secure_cookies,
        samesite="strict",
        path="/",
        max_age=issued.pop("_cookie_age"),
    )
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    return issued


def clear_session(response: Response, settings):
    response.delete_cookie(
        "alfred_refresh",
        path="/auth",
        secure=settings.secure_cookies,
        httponly=True,
        samesite="strict",
    )
    response.delete_cookie(
        "alfred_csrf", path="/", secure=settings.secure_cookies, samesite="strict"
    )


def client_ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


@router.post("/login", response_model=TokenResponse)
@public_endpoint
def password_login(body: PasswordLogin, request: Request, response: Response):
    issued = request.app.state.auth.password_login(
        body.login,
        body.password.get_secret_value(),
        client_ip(request),
        request.headers.get("user-agent", ""),
    )
    return set_session(response, request, issued)


@router.get("/google/config")
@public_endpoint
def google_config(request: Request, response: Response):
    config = request.app.state.auth.google_config(client_ip(request))
    response.set_cookie(
        "alfred_google_nonce",
        config["nonce"],
        max_age=600,
        httponly=True,
        secure=request.app.state.settings.secure_cookies,
        samesite="strict",
        path="/auth",
    )
    response.headers["Cache-Control"] = "no-store"
    return config


@router.post("/google", response_model=TokenResponse)
@public_endpoint
def google_login(
    body: GoogleLogin,
    request: Request,
    response: Response,
    nonce: Annotated[str, Cookie(alias="alfred_google_nonce")] = "",
):
    issued = request.app.state.auth.google_login(
        body.id_token.get_secret_value(),
        nonce,
        client_ip(request),
        request.headers.get("user-agent", ""),
    )
    response.delete_cookie(
        "alfred_google_nonce",
        path="/auth",
        secure=request.app.state.settings.secure_cookies,
        httponly=True,
        samesite="strict",
    )
    return set_session(response, request, issued)


@router.post("/refresh", response_model=TokenResponse)
@public_endpoint
def refresh(
    request: Request,
    response: Response,
    refresh_cookie: Annotated[str, Cookie(alias="alfred_refresh")] = "",
    csrf_cookie: Annotated[str, Cookie(alias="alfred_csrf")] = "",
    csrf_header: Annotated[str, Header(alias="X-CSRF-Token")] = "",
):
    return set_session(
        response, request, request.app.state.auth.refresh(refresh_cookie, csrf_header, csrf_cookie)
    )


@router.post("/logout", status_code=204)
@allow_password_change
def logout(request: Request, response: Response):
    request.app.state.auth.logout(request.state.principal)
    clear_session(response, request.app.state.settings)
    response.headers["Cache-Control"] = "no-store"


@router.get("/me", response_model=UserInfo)
@allow_password_change
def me(request: Request):
    return request.state.principal["user"]


@router.post("/password", response_model=TokenResponse)
@allow_password_change
def change_password(body: PasswordChange, request: Request, response: Response):
    issued = request.app.state.auth.change_password(
        request.state.principal,
        body.current_password.get_secret_value(),
        body.new_password.get_secret_value(),
        request.headers.get("user-agent", ""),
        client_ip(request),
    )
    return set_session(response, request, issued)


@router.get("/dev-login", response_class=HTMLResponse, include_in_schema=False)
@public_endpoint
def developer_login(request: Request):
    import secrets
    from pathlib import Path

    from fastapi import HTTPException

    if request.app.state.settings.environment != "development":
        raise HTTPException(404)
    page = Path(__file__).resolve().parents[2] / "auth" / "dev-login.html"
    script_nonce = secrets.token_urlsafe(24)
    content = page.read_text().replace("<script>", f'<script nonce="{script_nonce}">')
    return HTMLResponse(
        content,
        headers={
            "Cache-Control": "no-store",
            "Referrer-Policy": "no-referrer-when-downgrade",
            "X-Content-Type-Options": "nosniff",
            "Cross-Origin-Opener-Policy": "same-origin-allow-popups",
            "Content-Security-Policy": (
                "default-src 'self'; "
                f"script-src 'self' https://accounts.google.com 'nonce-{script_nonce}'; "
                "connect-src 'self' https://accounts.google.com; "
                "frame-src https://accounts.google.com; "
                "style-src 'self' 'unsafe-inline' https://accounts.google.com; "
                "img-src 'self' data: https://*.googleusercontent.com; "
                "base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
            ),
        },
    )
