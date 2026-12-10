"""Public health contract and configurable interactive API documentation."""

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app


def test_health_requires_authentication():
    settings = Settings(_env_file=None, environment="test")
    with TestClient(create_app(settings)) as client:
        response = client.get("/health")
    assert response.status_code == 401
    assert response.headers["www-authenticate"] == "Bearer"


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
        assert client.get("/health").status_code == 401


def test_new_routes_are_protected_without_individual_auth_annotations():
    app = create_app(Settings(_env_file=None, environment="test"))

    @app.get("/future-business-route")
    def future_route():
        return {"private": "example"}

    with TestClient(app) as client:
        assert client.get("/future-business-route").status_code == 401


def test_swagger_bearer_scheme_and_public_credential_exchanges():
    with TestClient(create_app(Settings(_env_file=None, environment="test"))) as client:
        schema = client.get("/openapi.json").json()
    assert schema["components"]["securitySchemes"]["BearerAuth"]["scheme"] == "bearer"
    assert schema["paths"]["/health"]["get"]["security"] == [{"BearerAuth": []}]
    assert schema["paths"]["/auth/login"]["post"]["security"] == []
    assert schema["paths"]["/auth/google"]["post"]["security"] == []


def test_validation_never_echoes_credentials():
    with TestClient(create_app(Settings(_env_file=None, environment="test"))) as client:
        response = client.post(
            "/auth/login", json={"login": "", "password": "example_private_value"}
        )
    assert response.status_code == 422
    assert "example_private_value" not in response.text
    assert all("input" not in error for error in response.json()["detail"])
