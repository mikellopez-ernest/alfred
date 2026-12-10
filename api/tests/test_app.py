"""Public health contract and configurable interactive API documentation."""

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app


def test_health_returns_only_liveness_status():
    settings = Settings(_env_file=None, environment="test")
    with TestClient(create_app(settings)) as client:
        response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


@pytest.mark.parametrize("environment", ["development", "test", "production"])
def test_swagger_enabled_by_default_in_every_environment(environment, monkeypatch):
    monkeypatch.delenv("ALFRED_DOCS_ENABLED", raising=False)
    settings = Settings(_env_file=None, environment=environment)
    with TestClient(create_app(settings)) as client:
        docs = client.get("/docs")
        assert docs.status_code == 200
        assert '"tryItOutEnabled": true' in docs.text
        schema = client.get("/openapi.json").json()
    assert "/health" in schema["paths"]
    assert "200" in schema["paths"]["/health"]["get"]["responses"]


@pytest.mark.parametrize("path", ["/docs", "/redoc", "/openapi.json"])
def test_documentation_can_be_explicitly_disabled(path):
    settings = Settings(_env_file=None, environment="production", docs_enabled=False)
    with TestClient(create_app(settings)) as client:
        assert client.get(path).status_code == 404
        assert client.get("/health").status_code == 200
