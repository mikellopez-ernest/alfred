"""Application factory and Uvicorn entry point."""

from fastapi import FastAPI

from app.api.router import router
from app.core.config import Settings, get_settings


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings if settings is not None else get_settings()
    show_docs = settings.docs_enabled
    application = FastAPI(
        title=settings.app_name,
        description="ALFRED school administration API. Initial application skeleton.",
        version="0.1.0",
        docs_url="/docs" if show_docs else None,
        redoc_url="/redoc" if show_docs else None,
        openapi_url="/openapi.json" if show_docs else None,
        swagger_ui_parameters={"tryItOutEnabled": True, "displayRequestDuration": True},
    )
    application.state.settings = settings
    application.include_router(router)
    return application


app = create_app()
