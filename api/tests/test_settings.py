"""Configuration precedence without reading real local settings."""

from app.core.config import API_ROOT, Settings


def test_environment_takes_precedence_over_dotenv(monkeypatch, tmp_path):
    dotenv = tmp_path / ".env"
    dotenv.write_text(
        "ALFRED_APP_NAME=From file\nALFRED_ENVIRONMENT=development\nALFRED_DOCS_ENABLED=true\n"
    )
    monkeypatch.setenv("ALFRED_APP_NAME", "From environment")
    monkeypatch.setenv("ALFRED_ENVIRONMENT", "production")
    monkeypatch.setenv("ALFRED_DOCS_ENABLED", "false")

    settings = Settings(_env_file=dotenv)

    assert settings.app_name == "From environment"
    assert settings.environment == "production"
    assert settings.docs_enabled is False


def test_default_dotenv_location_does_not_depend_on_working_directory(monkeypatch, tmp_path):
    monkeypatch.chdir(tmp_path)
    assert Settings.model_config["env_file"] == API_ROOT / ".env"
    assert Settings.model_config["env_file"].is_absolute()
