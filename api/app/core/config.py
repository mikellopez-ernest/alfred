"""Typed settings loaded from the API's private .env or process environment."""

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

API_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="ALFRED_",
        env_file=API_ROOT / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = Field(default="ALFRED API", min_length=1)
    environment: Literal["development", "test", "production"] = "development"
    docs_enabled: bool = True


@lru_cache
def get_settings() -> Settings:
    return Settings()
