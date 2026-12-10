"""Typed settings loaded from the API's private .env or process environment."""

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

API_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="ALFRED_",
        env_file=API_ROOT / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
        hide_input_in_errors=True,
    )

    app_name: str = Field(default="ALFRED API", min_length=1)
    environment: Literal["development", "test", "production"] = "development"
    docs_enabled: bool = True
    database_url: SecretStr | None = None
    database_pool_size: int = Field(default=5, ge=1, le=25)
    database_max_overflow: int = Field(default=5, ge=0, le=25)
    database_pool_timeout_seconds: int = Field(default=5, ge=1, le=60)
    jwt_key_file: Path = API_ROOT / ".secrets" / "jwt_signing_key"
    jwt_issuer: str = "alfred"
    jwt_audience: str = "alfred-api"
    access_token_minutes: int = Field(default=15, ge=1, le=60)
    refresh_token_days: int = Field(default=7, ge=1, le=30)
    google_client_id: str = ""
    google_domain: str = "iernestlluch.cat"
    dev_teacher_email: str = ""

    @model_validator(mode="after")
    def validate_developer_account(self):
        self.google_client_id = self.google_client_id.strip()
        self.google_domain = self.google_domain.strip().lower()
        if self.google_client_id and not self.google_client_id.endswith(
            ".apps.googleusercontent.com"
        ):
            raise ValueError("Google configuration requires an OAuth Web client ID")
        self.dev_teacher_email = self.dev_teacher_email.strip().lower()
        if self.dev_teacher_email and self.environment != "development":
            raise ValueError("Developer teacher bootstrap is available only in development")
        if self.dev_teacher_email and not self.dev_teacher_email.endswith(
            "@" + self.google_domain.lower()
        ):
            raise ValueError("Developer teacher must belong to the configured school domain")
        if not self.jwt_key_file.is_absolute():
            self.jwt_key_file = API_ROOT / self.jwt_key_file
        return self

    @property
    def secure_cookies(self) -> bool:
        return self.environment == "production"


@lru_cache
def get_settings() -> Settings:
    return Settings()
