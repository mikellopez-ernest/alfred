# Automation Framework

Status: existing service described by the handover and corroborated by local source inspection on 2026-12-07. No live export or production check was run.

## Ownership and purpose

Automation Framework is a FastAPI application that uses Playwright to automate Dinantia and return a tracking report as Excel. Its project/repository name is `script_incidencies`.

| Item | Value |
| --- | --- |
| Repository | [mikellopez-ernest/script_incidencies](https://github.com/mikellopez-ernest/script_incidencies) |
| Main branch | `main` |
| Existing local checkout | `/Users/mikellopez/Documents/Codex/hetzner/script_incidencies` |
| Locally inspected HEAD | `48a7fde` (`Increase Dinantia export download diagnostics`) |
| Production stack | `/home/super/stacks/automation-framework` |
| Public API base | `https://automation.hetzner.iernestlluch.info` |

Its code, deployments, and operational scripts remain in that separate repository. A.L.F.R.E.D. documents the dependency here; its database correspondence model is defined in [integrations and correspondences](../database/integrations.md).

## HTTP contract

```http
POST /api/v1/dinantia/tracking/export
Host: automation.hetzner.iernestlluch.info
Authorization: Bearer <AUTOMATION_API_TOKEN>
Content-Type: application/json
```

```json
{
  "school_year": "2026-27"
}
```

`<AUTOMATION_API_TOKEN>` is a placeholder, never a value to place in documentation. Use `school_year`, not `schoolYear`. The schema trims whitespace and rejects an empty value; the year must match the label available in Dinantia.

| HTTP status | Meaning |
| --- | --- |
| `200` | Excel file; `Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` |
| `401` | Missing or incorrect Bearer token |
| `405` | Unsupported method, including `GET` on the export route |
| `409` | Another automation holds the browser lock (`automation_busy`) |
| `422` | Invalid request body |
| `502` | Dinantia authentication or tracking failure, according to the local exception handlers |
| `503` | Missing server token, unavailable browser, download failure, or Dinantia export failure; inspect the error code |
| `500` | Other automation or unexpected internal failure |

The legacy `http://135.181.44.245/api/v1/dinantia/tracking/export` URL is intended to return `301` to the canonical HTTPS URL. New clients should call HTTPS directly rather than rely on redirect behavior for authenticated POST requests.

`GET /health` returns `{"status":"ok"}` in the local implementation. It checks the HTTP service without starting a browser or contacting Dinantia; it does not prove that login or exports work.

## Execution and integration constraints

1. FastAPI checks authentication and request validity.
2. A nonblocking process-local lock admits one browser automation; a competing request gets `409`.
3. The application creates a request-specific temporary download directory and starts Playwright.
4. It loads the persisted Dinantia session, authenticating again when needed.
5. It navigates to tracking, selects the requested school year, opens the detail view, and requests an export.
6. It waits for the Excel download and returns the file.
7. Response cleanup removes the temporary download directory; service failures also clean up that directory.

The API is synchronous: there is no job ID, progress polling, or later-download contract. The handover reports these production settings:

```text
AUTOMATION_BROWSER_TIMEOUT_MS=120000
AUTOMATION_BROWSER_SLOW_MO_MS=750
```

These are reported production values, not the code defaults and not independently verified remote values. Download retries can each wait up to 120 seconds, and an export can take several minutes. Approximately five minutes is a planning reference from the handover, not a guaranteed maximum. Coordinate caller and proxy timeouts with observed execution times.

A caller timeout does not establish that the server stopped working. Avoid blindly retrying long exports; a subsequent request may encounter the lock. If the eventual A.L.F.R.E.D. user flow cannot wait reliably, design queued execution with status and a later download as a separate change.

The lock is a Python `threading.Lock` within one API process. The Dockerfile runs one Uvicorn worker. Do not add workers or replicas while relying on this lock to serialize shared browser-session use; coordination across processes would require a different mechanism.

## Configuration

Production settings reside in the remote stack's `.env`, except for explicit Compose overrides. Only names and non-secret settings are recorded here.

| Variable | Purpose |
| --- | --- |
| `AUTOMATION_DOMAIN` | Proxy/deployment domain configuration; the checked-in Caddyfile currently uses literal hostnames |
| `AUTOMATION_API_TOKEN` | Shared Bearer credential for private API calls |
| `AUTOMATION_DINANTIA_USERNAME` | Dinantia account identifier |
| `AUTOMATION_DINANTIA_PASSWORD` | Dinantia account password |
| `AUTOMATION_DINANTIA_STORAGE_STATE_PATH` | Browser session path; Compose explicitly sets `/app/.playwright/auth/dinantia.json` |
| `AUTOMATION_BROWSER_ENGINE` | Playwright browser selection |
| `AUTOMATION_BROWSER_HEADLESS` | Headless versus visible browser mode |
| `AUTOMATION_BROWSER_TIMEOUT_MS` | Browser action timeout |
| `AUTOMATION_BROWSER_SLOW_MO_MS` | Deliberate delay between browser actions |
| `AUTOMATION_LOG_LEVEL` | Application logging level |

The local Dockerfile installs Firefox, and local settings default to Firefox. Older repository deployment prose mentions Chromium; the checked-in build currently installs Firefox. The effective production engine and headless setting still require verification without exposing credentials.

API authentication and Dinantia authentication are separate. A valid API token does not establish that the saved Dinantia session is valid. The local session path is normally `.playwright/auth/dinantia.json`; production persists it using the `automation_auth` Compose volume key.

## Source map and extension rules

Paths below are relative to the separate automation repository.

| Layer | Main paths |
| --- | --- |
| Application and router registration | `automation/api/app.py`, `automation/api/factory.py` |
| HTTP route and request schema | `automation/api/routes/v1/dinantia.py`, `automation/api/schemas/tracking.py` |
| Authentication, locking, errors | `automation/api/security.py`, `automation/api/locks.py`, `automation/api/errors.py` |
| Application service | `automation/api/services/tracking.py` |
| Provider facade | `automation/portals/dinantia/portal.py` |
| Export and authentication workflows | `automation/workflows/dinantia/tracking_export.py`, `automation/workflows/dinantia/authentication.py` |
| Page Objects | `automation/portals/dinantia/tracking.py`, `automation/portals/dinantia/detail.py` |
| Browser, downloads, and shared utilities | `automation/core/` |
| Tests | `tests/api/test_dinantia_tracking_routes.py`, `tests/api/test_tracking_schemas.py`, `tests/test_tracking_filters.py` |
| Proxy | `infrastructure/caddy/Caddyfile`, `infrastructure/caddy/docker-compose.yml` |

For new automations, follow: domain model → Page Objects → workflow → provider facade → application service → HTTP schema/router → tests → documentation. Keep selectors and navigation out of HTTP routes. Private routes need Bearer authentication, and browser work needs the concurrency guard.

Test authentication, validation, success, failures, cleanup, and concurrency as applicable. Verify changed navigation locally with a visible browser before deployment. Update the automation repository's `README.md`, `ENDPOINT_MAP.md`, and relevant technical docs alongside the code.
