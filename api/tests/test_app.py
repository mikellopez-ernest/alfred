"""Public health contract and environment-dependent API documentation."""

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


def test_development_exposes_documented_health_contract():
    settings = Settings(_env_file=None, environment="development")
    with TestClient(create_app(settings)) as client:
        assert client.get("/docs").status_code == 200
        schema = client.get("/openapi.json").json()
    assert "/health" in schema["paths"]
    assert "200" in schema["paths"]["/health"]["get"]["responses"]


@pytest.mark.parametrize("path", ["/docs", "/redoc", "/openapi.json"])
def test_production_hides_documentation_but_keeps_liveness(path):
    settings = Settings(_env_file=None, environment="production")
    with TestClient(create_app(settings)) as client:
        assert client.get(path).status_code == 404
        assert client.get("/health").status_code == 200
