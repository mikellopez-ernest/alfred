# ALFRED API

FastAPI backend with Google teacher login, student/parent password login,
short-lived JWT access tokens, rotating refresh sessions, and Swagger testing.
Application endpoints require authentication by default, including `/health`.
Business data endpoints and module/record permission enforcement remain future
work against the [database specifications](../docs/database/README.md).

## Local setup

Requirements: Python 3.11+, [uv](https://docs.astral.sh/uv/getting-started/installation/),
and Docker Engine/Desktop with Compose. Run from the repository root:

```bash
cd api
uv sync --locked
uv run --locked python -m app.cli init-dev --teacher-email '<YOUR_SCHOOL_EMAIL>'
docker compose -f dev/docker-compose.yml up -d --wait --wait-timeout 180
uv run --locked python -m app.cli migrate
uv run --locked uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Replace the email placeholder with the institutional account you will use for
local development. Setup generates distinct random database passwords and a
JWT signing key under ignored `.secrets/`, plus a mode-600 ignored `.env`.
Existing non-empty settings and secrets are preserved. Do not overwrite that
`.env` by copying the example over it later.

The development PostgreSQL stack is isolated from production and from the
existing infrastructure stack: its Compose project is `alfred-api-development`,
its volume is `alfred-api-development_data`, and its host port is **127.0.0.1:55432**.
It initializes the canonical schema using the existing bootstrap and separate
local secrets. `migrate` then applies versioned additions from `database/migrations/`.
Production schema snapshots are untouched.

Stop/resume the local database with `docker compose -f dev/docker-compose.yml stop`
and `start`. Routine `down` preserves data. Do not add `-v` or delete secret files
as a troubleshooting step: existing data and credentials belong together.

## Google client setup

1. In [Google Cloud Console credentials](https://console.cloud.google.com/apis/credentials),
   select the Google project you intend to use for ALFRED.
2. Configure Google Auth Platform / the OAuth consent screen. Use **Internal**
   when the project belongs to the school's Workspace organization. If using an
   external app in testing, add your school account as a test user.
3. Create an **OAuth client ID → Web application**. Add these authorized
   JavaScript origins: `http://localhost` and `http://localhost:8000`.
4. Copy the **client ID** (ending in `.apps.googleusercontent.com`) into the private
   `api/.env` as `ALFRED_GOOGLE_CLIENT_ID=...`. This GIS popup flow does not need a
   client secret or a redirect URI. Do not commit downloaded OAuth credential files.
5. Restart the API, then use **http://localhost:8000/auth/dev-login**. Use `localhost`
   consistently for the page and Swagger so browser cookies have the same host.

Reference: [Google's web client setup](https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid).
A Workspace administrator may need to allow the OAuth application under the
organization's existing app-access policy.

## Authenticate yourself during development

The developer page uses Google's real Sign in with Google button. After a
successful Google exchange it displays a short-lived access token, with controls
to copy, renew, or revoke it. Tokens stay in page memory; refresh credentials are
kept in an HttpOnly cookie. The page never stores credentials in localStorage.

`ALFRED_DEV_TEACHER_EMAIL` explicitly allowlists **one** local developer account.
Its first verified Google login can create a minimal teacher/person/account and
active security principal in the local database. It grants no administrator or
module profiles. Other school accounts cannot register themselves merely by
having the school domain. This bootstrap and the developer page are development
only; non-empty developer allowlists are rejected outside development.

For normal production teacher accounts, an operator first provisions the canonical
teacher and ALFRED user. First verified login binds the stable Google subject;
subsequent logins cannot rebind the account by email alone.

## Test endpoints in Swagger

1. Open [developer login](http://localhost:8000/auth/dev-login), sign in, and copy
   the access token.
2. Open [Swagger](http://localhost:8000/docs), click **Authorize**, paste the JWT
   alone (without the `Bearer ` prefix), and confirm.
3. Execute `GET /auth/me` or `GET /health`. Swagger adds the Bearer header.

For a student/parent, execute `POST /auth/login` with their `login` and `password`,
then paste the returned `access_token` into Authorize. An initial/reset password
may require `POST /auth/password` before other application endpoints become available.

Refresh uses the same browser's HttpOnly cookie plus an `X-CSRF-Token` header.
Use the `csrf_token` returned by login/refresh as that header. Rotate refresh
requests serially: reusing an already consumed token revokes the whole session.
The developer page handles this header and cookie flow for its Renew button.
After renewal, copy the new access token into Swagger. Swagger does not persist
authorization across reloads or renew it automatically.

| Endpoint | Authentication |
| --- | --- |
| `POST /auth/login` | Student/parent password credentials |
| `GET /auth/google/config` | Public, rate-limited Google client/nonce bootstrap |
| `POST /auth/google` | Verified Google ID token and a single-use nonce cookie |
| `POST /auth/refresh` | Refresh cookie and matching CSRF header/cookie |
| `POST /auth/logout` | Access token; revokes its session and clears cookies |
| `GET /auth/me` | Access token; returns only the caller's own profile |
| `POST /auth/password` | Access token and current password; local accounts only |
| `GET /health` | Access token |

Swagger, ReDoc, and the OpenAPI schema remain available when docs are enabled.
The explicitly public credential/bootstrap routes above are necessary to obtain
a first access token; they do not expose school records. Every other FastAPI
operation inherits the application-wide authentication dependency, including
future routes that omit their own dependency annotation. `/auth/dev-login` is
a public development HTML helper and returns 404 outside development.

## Sessions and security behavior

- Access JWTs last 15 minutes by default. Claims contain opaque identifiers,
  issuer, audience, session, timestamps, and token purpose; no personal school data.
- Signature algorithm is fixed to HS256. Required claims, issuer, audience,
  expiry, and UUID identifiers are validated; token-provided algorithms are not trusted.
- Every authenticated call checks the current user's status, canonical identity,
  active security principal, and session expiry/revocation in PostgreSQL.
- Google verification checks the signature, audience, issuer, expiry, verified
  email, hosted domain, canonical teacher email, and one-time login nonce.
- Local credentials use Argon2id. Teacher password login is always rejected.
- Refresh tokens are random and stored only as SHA-256 hashes, with consumed-token
  history. Rotation and replay revocation use database transactions and row locks.
- Refresh sessions have an absolute seven-day lifetime. Logout, disablement, and
  session revocation invalidate access immediately on subsequent requests.
- Password changes/reset revoke old sessions. Mandatory changes restrict access
  to the caller's profile, password change, logout, and credential refresh.
- Login attempts are limited in PostgreSQL across workers: 30 per IP/minute,
  10 per identifier/five minutes, and local password lockout after five failures
  for 15 minutes. HTTP 401 does not reveal the account type or existence.
- Browser refresh cookies use HttpOnly and SameSite=Strict; production cookies
  also require HTTPS through Secure. CSRF headers are bound to stored token hashes.
- Validation responses omit raw input so passwords/tokens are not echoed in errors.
  Token/profile responses are not cacheable; audit events never contain raw credentials.

Retain consumed refresh hashes until their session expires so replay detection
works. An operational cleanup job can remove expired sessions (cascading their
refresh history), expired Google challenges, and throttle buckets older than a
day. Scheduling that retention job is separate operational work. Keep append-only
security audit records under the school's retention policy.

## Database access and schema ownership

The API uses SQLAlchemy 2 ORM with the existing psycopg driver. The existing
PostgreSQL schema and versioned SQL migrations remain authoritative.

- [`app/db/models.py`](app/db/models.py) maps the 13 existing tables used by
  authentication. Canonical-domain models intentionally map only required
  columns; extend mappings as modules need more fields. They are not a complete
  physical-schema description or input to autogenerated migrations.
- [`app/db/database.py`](app/db/database.py) owns a bounded Engine pool and
  creates a fresh Session/transaction for each repository context. Application
  shutdown disposes the pool. Sessions are not shared across concurrent work.
- [`app/auth/repository.py`](app/auth/repository.py) uses ORM entities for normal
  persistence, explicit joined projections for account state, PostgreSQL Core
  for atomic upserts/conditional updates, and parameterized advisory-lock SQL.
  Every operation within a repository context uses the same transaction.
- API request/response definitions remain separate Pydantic models. Repository
  results remain explicit dictionaries; credentials are not serialized through
  generic ORM entities. Relationships require explicit loading (`lazy="raise"`).
- The application never creates/synchronizes tables. The administrative CLI
  remains psycopg-based and applies the existing SQL migration files separately.

Normal transaction exit commits; an exception within the repository context
rolls back and returns the connection. Authentication policy deliberately raises
some denials **after** that scope, so failed-login counters/audits and refresh
replay revocation remain committed. Do not move those errors into a request-wide
rollback wrapper. Autoflush is disabled and writes are flushed explicitly to
preserve the user-before-session lock order.

Connection configuration accepts PostgreSQL URIs and libpq connection strings.
Credentials are supplied directly to psycopg rather than embedded in the Engine
URL. SQL echo is disabled and SQL parameters are hidden in SQLAlchemy diagnostics;
database and pool failures retain the generic HTTP 503 response. Keep SQL/result
debug logging disabled when handling real account data.

See the [implementation plan and validation record](../docs/development/sqlalchemy-repository-plan.md)
for the design, boundaries, and acceptance checks.

## Configuration and secrets

Settings load from `api/.env` regardless of working directory. Process environment
variables override file values. Restart after changing settings.

| Variable | Default | Purpose |
| --- | --- | --- |
| `ALFRED_APP_NAME` | `ALFRED API` | Documentation title |
| `ALFRED_ENVIRONMENT` | `development` | `development`, `test`, or `production` |
| `ALFRED_DOCS_ENABLED` | `true` | Swagger/ReDoc/OpenAPI availability |
| `ALFRED_DATABASE_URL` | none | PostgreSQL application-role connection; private |
| `ALFRED_DATABASE_POOL_SIZE` | `5` | Persistent connections per API process; range 1–25 |
| `ALFRED_DATABASE_MAX_OVERFLOW` | `5` | Extra connections per API process; range 0–25 |
| `ALFRED_DATABASE_POOL_TIMEOUT_SECONDS` | `5` | Maximum pool checkout wait; range 1–60 |
| `ALFRED_JWT_KEY_FILE` | `.secrets/jwt_signing_key` | Private random signing-key file |
| `ALFRED_JWT_ISSUER` / `ALFRED_JWT_AUDIENCE` | `alfred` / `alfred-api` | Expected JWT claims |
| `ALFRED_ACCESS_TOKEN_MINUTES` | `15` | Access token lifetime, maximum 60 |
| `ALFRED_REFRESH_TOKEN_DAYS` | `7` | Absolute session lifetime, maximum 30 |
| `ALFRED_GOOGLE_CLIENT_ID` | none | Google's Web client audience |
| `ALFRED_GOOGLE_DOMAIN` | `iernestlluch.cat` | Required hosted domain |
| `ALFRED_DEV_TEACHER_EMAIL` | none | One explicitly allowed development teacher |

Without configured keys/database the API fails closed: credential operations
return 503 and unauthenticated application operations return 401. No shared
fallback token, built-in password, or development identity bypass exists.

`.env`, `.secrets/`, OAuth credential downloads, private keys, data exports,
virtual environments, and local database contents stay out of Git. Only the
non-secret `.env.example` is tracked. Avoid logging settings or printing expanded
Compose configuration. Signing-key rotation invalidates existing access JWTs;
valid refresh sessions can then issue tokens signed by the replacement key.

The pool checks connections before reuse and recycles them after 30 minutes.
Budget the maximum as `worker_count * (pool_size + max_overflow)` plus database
administration and other clients. A full pool returns 503 after the configured
wait; it does not create unbounded connections. The recorded production database
allows 50 connections, so choose worker/pool settings together before deployment.

## Administrative provisioning and migrations

Administrative tools read a separate protected URL file; the running API uses
only the `alfred_app` connection. Local setup writes the developer administrative
URL to ignored `.secrets/admin_database_url`. For another environment, pass
`--admin-url-file /path/to/private/url-file` before the command. Do not put database
passwords or user passwords in command arguments.

```bash
uv run --locked python -m app.cli migrate
uv run --locked python -m app.cli provision-user --person-id '<UUID>' --account-type teacher
uv run --locked python -m app.cli provision-user --person-id '<UUID>' --account-type student --login '<LOGIN>'
uv run --locked python -m app.cli provision-user --person-id '<UUID>' --account-type parent --login '<LOGIN>'
uv run --locked python -m app.cli set-password --user-id '<UUID>'
```

Provisioning requires existing canonical people/teacher/student/parent relationship
records. It creates an active account/principal but grants no module permissions.
Student/parent passwords are entered through hidden prompts and require a change
at first login. Teachers do not receive local passwords.

Migrations run as `alfred_owner` under a database advisory lock and record
checksums. Applied migration edits are rejected. Back up an existing database
before applying new migrations; no production migration is executed by local
setup or by the API on startup.

## Checks

From `api/`, with the local development database running:

```bash
uv run --locked pytest
uv run --locked ruff check .
uv run --locked ruff format --check .
```

Integration tests create and drop a uniquely named `alfred_auth_test_*` database
on the local development cluster; they do not modify the developer `alfred`
database or a production database. Without local secrets, integration tests are
skipped. Cryptographic Google verification is tested using ephemeral signing
keys and certificate fixtures; real school-account sign-in additionally needs
the configured Google Web client and an interactive browser login.

After staging reviewed changes, run `python3 tools/check-private-data.py --staged`
from the repository root. Commit dependency changes together with `uv.lock`.

## Production deployment boundary

Use the [production-readiness checklist](../docs/infrastructure/production-readiness.md)
when planning the first API deployment. It records the packaging, URL/cookie,
Google login, migration, verification, and recovery requirements still to complete.

API deployment, Caddy routing, and live account provisioning are separate from
this local implementation. Configure the application-role database URL, mount
the signing key privately, set `ALFRED_ENVIRONMENT=production`, clear the developer
allowlist, apply migrations separately, and run behind HTTPS without `--reload`.
The current browser auth flow assumes same-origin API/frontend requests; no
cross-origin cookie/CORS policy has been enabled. Future business endpoints must
also enforce the module, record, and field permissions in the access-control spec.
