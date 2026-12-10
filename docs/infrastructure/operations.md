# Infrastructure Operations

Status: Automation Framework procedures based on the handover and local script inspection on 2026-12-07. Application deployment and Dinantia export procedures below were not run as part of the A.L.F.R.E.D. holding-page deployment.

All `ops/` commands in this document belong to the separate Automation Framework checkout, not the A.L.F.R.E.D. workspace.

For the A.L.F.R.E.D. static holding page, use the separate [hosting and deployment procedure](alfred-hosting.md). Its installer validates the shared Caddy configuration, backs it up, and reloads the running proxy without restarting it.

## Inspect before changing production

Start with local status, relevant documentation, and a read-only container inspection:

```bash
cd /Users/mikellopez/Documents/Codex/hetzner/script_incidencies
git status --short
./ops/remote_exec.sh "cd /home/super/stacks/automation-framework && docker compose ps"
./ops/remote_exec.sh "docker logs --tail 200 automation-framework"
```

The helper reads existing SSH configuration from outside the repository. Do not print `.env` files, expand credentials into visible commands, or share raw logs without reviewing them for sensitive content. Avoid dumping resolved Compose environment configuration because it can contain secrets.

Preserve local changes and the Dinantia session volume. Establish the affected stack, backup coverage, and recovery procedure before production changes. Do not delete data, remove volumes, or overwrite remote configuration as part of routine application work. Caddy is shared; an application-only change normally does not require restarting it.

## Local development and validation

Requirements: Python 3.11+, `uv`, and Firefox installed through Playwright for browser runs.

```bash
cd /Users/mikellopez/Documents/Codex/hetzner/script_incidencies
uv sync --dev
```

For a new local setup only, create `.env` from `.env.local.example` if `.env` does not already exist. Preserve existing settings and populate secrets only through the protected local environment.

```bash
uv run playwright install firefox
./ops/test_local.sh
```

The inspected test script runs `uv sync --dev`, `uv run pytest`, `uv run ruff check .`, and `uv run mypy`. All must pass before deployment.

Start the local API:

```bash
uv run uvicorn automation.api.app:app --host 127.0.0.1 --port 8001 --reload
```

For a deliberate browser test against Dinantia:

```bash
DEBUG_TIMEOUT_MS=120000 DEBUG_SLOW_MO_MS=750 TRACKING_REPORT_SCHOOL_YEAR=2026-27 uv run python ops/debug_tracking_visible.py
```

This uses real credentials/session state and requests a report; it is not an offline unit test.

## Deployment procedure

Use the existing application deployment flow after reviewing and validating a concrete change:

```bash
cd /Users/mikellopez/Documents/Codex/hetzner/script_incidencies
./ops/test_local.sh
./ops/smoke_prod.sh
./ops/deploy_prod.sh
./ops/smoke_prod.sh
```

The inspected deploy script:

1. Runs local tests again.
2. Copies the remote stack directory to `/home/super/stacks/automation-framework-backup-YYYYMMDD-HHMMSS`.
3. Uploads `automation`, `tests`, `docs`, `examples`, `infrastructure`, `Dockerfile`, `docker-compose.yml`, `pyproject.toml`, and `uv.lock`. Local environment and session files are not included in this upload list.
4. Builds the `automation` service image and runs `docker compose up -d automation`.
5. Shows container status and recent logs, then runs the production route smoke test.

The upload comes from the working directory rather than a clean Git checkout. Record the commit and any uncommitted changes actually deployed. The script reuses image tag `automation-framework:0.1.0`; that tag alone cannot identify a release. Copying `infrastructure/` does not itself reload the independent Caddy stack.

If the immediate smoke test returns `502`, inspect container status and logs. A brief startup gap may occur before Uvicorn listens; wait for startup and repeat verification before deciding whether recovery is necessary. A failing script can leave a newly recreated container running, so inspect the actual state before retrying deployment.

## Verification and smoke-test limits

The current `ops/smoke_prod.sh` checks:

| Check | Script expectation |
| --- | --- |
| Legacy IP URL | `301` with the canonical HTTPS redirect destination |
| `GET` on the export route | `405` |
| `POST` without token or body | Accepts `401` or `422` |

It does not submit an authenticated export. It also uses `curl -k`, so passing it does not verify TLS certificate trust or hostname validation. A `422` result alone is weaker evidence than explicitly confirming that a valid request body without a token is rejected with `401`.

For separate TLS and lightweight service checks, use normal certificate verification:

```bash
curl --fail --silent --show-error --max-time 15 https://automation.hetzner.iernestlluch.info/health
curl --silent --show-error --output /dev/null --write-out '%{http_code}\n' --max-time 15 --request POST --header 'Content-Type: application/json' --data '{"school_year":"2026-27"}' https://automation.hetzner.iernestlluch.info/api/v1/dinantia/tracking/export
```

Expected results from the local implementation are `{"status":"ok"}` for health and `401` for the valid-body request without authentication, provided the production API token is configured. A missing server token instead produces `503`.

When browser behavior changes, a separately planned authenticated end-to-end export is needed to verify Dinantia access and the resulting Excel file. Load the API credential through a protected mechanism, keep it out of visible commands and logs, and handle the report as private school data. Health and routing checks do not replace this functional verification.

After any deployment, record the source revision, working-tree changes if any, backup path, container state, relevant sanitized log findings, public checks, and any remaining failures or timing limitations.

## Backup and recovery limits

The timestamped backup is a same-server `cp -a` of the stack directory. It can include the remote `.env`, so treat the backup as sensitive. It does not snapshot Docker-managed volumes such as the Dinantia session or Caddy TLS data, and it is not a PostgreSQL backup.

Before a future release, identify its restore source and recovery steps. Recovery may require restoring selected code/configuration from a backup and rebuilding the previous application, but do not blindly copy a backup over production: determine whether configuration, persistent data, or migrations changed first. No tested automatic rollback or off-server recovery policy is established here.

Do not use `docker compose down -v` for routine recovery. Preserve the actual named volumes and document backup/restore coverage before operating on them. PostgreSQL recovery and schema rollback must be designed separately when the A.L.F.R.E.D. database hosting is chosen.

## Troubleshooting

| Symptom | First checks |
| --- | --- |
| `401` | Confirm the caller uses the configured Bearer credential without exposing its value |
| `405` | Use `POST` for export; `GET` is not supported |
| `409` | Another browser execution is active; a caller timeout may not have stopped it |
| `422` | Check JSON and the exact `school_year` field |
| `502` | Distinguish a Caddy upstream/startup problem from API error codes such as `dinantia_authentication_failed` or `dinantia_tracking_failed` |
| `503` | Inspect the structured error code: missing API token, unavailable browser, failed export, and failed download have different causes |
| Caller times out | Measure server execution and each caller/proxy timeout before increasing limits |

For `dinantia_export_failed`, inspect logs around the failure time, authenticated navigation, persisted session availability, the `Exportar` button, and Dinantia's report-generation time. Check the request year and caller timeout too. When available, diagnostics are in the application runtime's `/tmp/automation-diagnostics`; PNG/HTML files may contain personal data and must not be published.

Change selectors only after reproducing the flow locally. Measure where time is spent before increasing timeouts; consider queued execution if request durations routinely exceed what callers can wait for.
