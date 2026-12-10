# ALFRED API

FastAPI backend for A.L.F.R.E.D. This starter provides application configuration,
process liveness, and interactive Swagger API documentation. Database access,
authentication, authorization, and business endpoints will be implemented in
subsequent changes against the [database specifications](../docs/database/README.md).

## Local setup

Requirements: Python 3.11 or newer and [uv](https://docs.astral.sh/uv/getting-started/installation/).
The `.python-version` file selects Python 3.11 for local development. Run from
the repository root:

```bash
cd api
uv sync --locked
cp .env.example .env
uv run --locked uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Copy `.env.example` only when creating a new local environment; preserve your
existing `.env` on later updates. `uv sync --locked` creates the ignored `.venv/`
and installs the exact dependency versions in `uv.lock`, including development
tools. Python dependencies for this API are separate from the infrastructure
scripts at the repository root.

| URL | Purpose |
| --- | --- |
| [http://127.0.0.1:8000/health](http://127.0.0.1:8000/health) | Liveness: `{"status":"ok"}` |
| [http://127.0.0.1:8000/docs](http://127.0.0.1:8000/docs) | Swagger UI |
| [http://127.0.0.1:8000/redoc](http://127.0.0.1:8000/redoc) | ReDoc |
| [http://127.0.0.1:8000/openapi.json](http://127.0.0.1:8000/openapi.json) | OpenAPI schema |

`/health` checks this API process only. It does not confirm PostgreSQL, Dinantia,
or other providers are available. No database or credentials are required to
start this skeleton. Stop the development server with `Ctrl+C`.

## Test endpoints with Swagger

Open [Swagger UI](http://127.0.0.1:8000/docs) while the API is running. Expand an
endpoint, fill in any parameters or request body, then click **Execute**.
**Try it out** is enabled automatically, and responses show their HTTP status,
body, and request duration. Currently `/health` is the available application
endpoint; new registered endpoints appear in the generated schema automatically.

## Configuration and secrets

Settings load from `api/.env` regardless of the current working directory.
Process environment variables take precedence; settings are cached until the
application restarts.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ALFRED_APP_NAME` | `ALFRED API` | Application title in generated documentation |
| `ALFRED_ENVIRONMENT` | `development` | `development`, `test`, or `production` |
| `ALFRED_DOCS_ENABLED` | `true` | Enable Swagger UI, ReDoc, and the OpenAPI schema |

Swagger is enabled by default in every environment, including `production`.
Set `ALFRED_DOCS_ENABLED=false` explicitly to disable `/docs`, `/redoc`, and
`/openapi.json`. Restart the API after changing `.env` settings. Authentication
and application authorization are not part of this initial skeleton; add them
before introducing routes that expose school data.

Real `.env` files, `.secrets/`, credentials, private keys, data exports, and local
virtual environments are excluded by the root [`.gitignore`](../.gitignore).
Commit only the non-secret `.env.example`. Put future credentials in the ignored
local `.env`, file-backed secrets, or the deployment's secret manager. Do not log
settings objects or publish configuration files containing private values.

To check the ignore rules from this folder:

```bash
git check-ignore -v .env .env.production .secrets/database_password .venv/pyvenv.cfg
```

## Layout

```text
api/
  app/
    main.py                 Application factory and Uvicorn entry point
    core/config.py          Typed environment settings
    api/router.py           Router registration
    api/routes/health.py    Liveness endpoint and response schema
  tests/                    HTTP contract and configuration checks
  .env.example              Non-secret local configuration template
  .python-version           Default development interpreter
  pyproject.toml            Dependencies and development tooling
  uv.lock                   Exact resolved dependency versions
```

Keep HTTP handlers in route modules and application logic outside those
handlers as modules are added. The existing PostgreSQL bootstrap and ownership
rules remain in [`database/`](../database/README.md). Application database
connections should use `alfred_app`; schema changes require reviewed migrations.

## Checks

From `api/`:

```bash
uv run --locked pytest
uv run --locked ruff check .
uv run --locked ruff format --check .
```

After staging reviewed changes, run the repository privacy check from its root:

```bash
python3 tools/check-private-data.py --staged
```

Commit `pyproject.toml` and `uv.lock` together when changing dependencies. Use
`uv lock` to refresh the lock deliberately, then rerun the checks. For an
installation without development tools, use `uv sync --locked --no-dev`.

## Deployment boundary

This change provides local API source. Production routing, containers, secret
provisioning, database connectivity, and rollout are separate work. The existing
holding page and external Automation Framework retain their existing deployment
procedures. When the API is deployed, set `ALFRED_ENVIRONMENT=production` and run
Uvicorn without `--reload` behind the project's HTTPS proxy.
