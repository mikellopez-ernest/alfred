"""Application factory and Uvicorn entry point."""

from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.openapi.utils import get_openapi
from fastapi.responses import JSONResponse
from fastapi.routing import APIRoute, iter_route_contexts

from app.api.router import router
from app.api.routes.auth import clear_session
from app.auth.dependencies import enforce_auth
from app.auth.security import AuthError
from app.auth.service import AuthService
from app.core.config import Settings, get_settings


def create_app(
    settings: Settings | None = None, auth_service: AuthService | None = None
) -> FastAPI:
    settings = settings if settings is not None else get_settings()
    show_docs = settings.docs_enabled
    auth = auth_service or AuthService(settings)

    @asynccontextmanager
    async def lifespan(application):
        try:
            yield
        finally:
            auth.close()

    application = FastAPI(
        title=settings.app_name,
        description="ALFRED API. Sign in, then use Authorize with your access token.",
        version="0.1.0",
        docs_url="/docs" if show_docs else None,
        redoc_url="/redoc" if show_docs else None,
        openapi_url="/openapi.json" if show_docs else None,
        swagger_ui_parameters={
            "tryItOutEnabled": True,
            "displayRequestDuration": True,
            "persistAuthorization": False,
        },
        dependencies=[Depends(enforce_auth)],
        lifespan=lifespan,
    )
    application.state.settings = settings
    application.state.auth = auth
    application.include_router(router)

    @application.middleware("http")
    async def privacy_headers(request: Request, call_next):
        response = await call_next(request)
        response.headers.setdefault("Cache-Control", "no-store")
        response.headers.setdefault("Referrer-Policy", "no-referrer")
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        return response

    @application.exception_handler(AuthError)
    async def authentication_error(request: Request, error: AuthError):
        response = JSONResponse(
            {"detail": error.code}, status_code=error.status, headers={"Cache-Control": "no-store"}
        )
        if error.status == 401:
            response.headers["WWW-Authenticate"] = "Bearer"
        if error.status == 429:
            response.headers["Retry-After"] = "60"
        if error.clear_cookies:
            clear_session(response, settings)
        return response

    @application.exception_handler(RequestValidationError)
    async def validation_error(request: Request, error: RequestValidationError):
        # FastAPI's default validation response includes raw input, including passwords.
        details = [{key: item[key] for key in ("loc", "msg", "type")} for item in error.errors()]
        return JSONResponse(
            {"detail": details}, status_code=422, headers={"Cache-Control": "no-store"}
        )

    def openapi():
        if application.openapi_schema is None:
            schema = get_openapi(
                title=application.title,
                version=application.version,
                description=application.description,
                routes=application.routes,
            )
            for route in iter_route_contexts(application.routes):
                if isinstance(route.original_route, APIRoute) and getattr(
                    route.original_route.endpoint, "__alfred_public__", False
                ):
                    for method in route.methods:
                        operation = (
                            schema.get("paths", {}).get(route.path_format, {}).get(method.lower())
                        )
                        if operation is not None:
                            operation["security"] = []
            application.openapi_schema = schema
        return application.openapi_schema

    application.openapi = openapi
    return application


app = create_app()
