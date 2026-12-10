# ALFRED API Production Readiness

Status: requirements recorded on 2026-12-10 for a future production release.
Unchecked items are release requirements, not completed work. Creating this
document does not deploy the API or apply a production migration.

## Baseline and intended transition

Development runs FastAPI on the developer's machine and PostgreSQL in an isolated
Docker stack. The development and production database Compose files currently
pin the same PostgreSQL 18.7 image and digest. The API can use the existing
production PostgreSQL database through configuration and versioned migrations.
Production packaging, routing, and verification still need to be implemented.

| Area | Development | Production requirement |
| --- | --- | --- |
| PostgreSQL | `alfred-api-development`, loopback port 55432, separate volume | Existing database stack on its private Docker network |
| API runtime | Uvicorn with reload on the developer's machine | Reproducible API container, HTTPS proxy, no reload |
| Credentials | Ignored local `.env` and `.secrets/` | Independently provisioned private server configuration |
| Google login | Localhost origins and development sign-in helper | Production HTTPS origins and a production login interface |
| Developer bootstrap | Explicit single-email allowlist | Empty allowlist; normal account provisioning |
| Data/schema | Local development data plus migrations | Existing production data plus reviewed pending migrations |

The recorded production baseline is in the [database deployment record](../../infrastructure/database/deployment-record.md).
Reinspect the actual server before release. At the time these requirements were
recorded, authentication migration `0001_api_authentication.sql` had been applied
only to local development.

## 1. Decide URLs and browser behavior

- [ ] Record the public API URL, frontend URL, deployment directory, and service
  name. Keep the existing holding page and unrelated services intact.
- [ ] Prefer a same-origin frontend/API layout for the currently implemented
  cookie flow. If using different origins, implement and test the exact CORS,
  credential, cookie, CSRF, and browser-fetch behavior before release.
- [ ] If mounting behind an external prefix such as `/api`, review proxy prefix
  stripping, ASGI `root_path`, OpenAPI URLs, and cookie paths. Current auth/Google
  nonce cookies use `/auth`, and the CSRF cookie uses `/`; a prefixed deployment
  may require application changes, not just a proxy rule. Test cookie deletion too.
- [ ] Provide the production Google sign-in interface. `/auth/dev-login` is a
  development helper and returns 404 in production.
- [ ] Keep Swagger active with its **Authorize** button. Record whether access
  to the documentation pages needs network or browser-login restrictions while
  preserving authorized endpoint testing.

## 2. Package and connect the API

- [ ] Add an API Dockerfile and production Compose configuration. Select and pin
  a supported Python runtime compatible with the project, and build for the
  actual server architecture.
- [ ] Install the versions in `uv.lock` using a locked installation without
  development dependencies. Identify the release by Git commit and image digest.
- [ ] Add `.dockerignore` and use a deliberate build context/copy list. Exclude
  `.env`, `.secrets/`, credentials, OAuth downloads, local environments, private
  records, and development artifacts. `.gitignore` alone does not exclude files
  from a Docker build context. Verify the resulting image contains no secrets.
- [ ] Run Uvicorn without `--reload`, as a non-root process, with restart and
  graceful-shutdown behavior defined. Mount secrets only where the API needs them.
- [ ] Join the existing private `alfred_database` network and the proxy network
  needed by Caddy. Use the database service's private hostname and port 5432;
  the development address `127.0.0.1:55432` is not the container's database address.
- [ ] Keep PostgreSQL and the API's application port off the public host
  interfaces. Preserve the existing loopback/SSH-only pgAdmin access.
- [ ] Set worker/thread concurrency and database connection limits together.
  The API uses a fresh SQLAlchemy Session per repository transaction and a
  bounded pool per API process (defaults: five persistent plus five overflow
  connections). Budget `worker_count * (pool_size + max_overflow)` plus other
  clients against the recorded PostgreSQL limit of 50. Reserve administrative
  capacity and load-test the selected settings; pooling alone is not a capacity test.

## 3. Provision production configuration and accounts

- [ ] Set `ALFRED_ENVIRONMENT=production` and keep
  `ALFRED_DEV_TEACHER_EMAIL` empty. Do not copy the development allowlist or
  developer-created database records into production.
- [ ] Configure `ALFRED_DATABASE_URL` with the production `alfred_app` role.
  Keep the administrative migration connection separate from the API runtime.
- [ ] Generate a new production signing key, mount it privately through
  `ALFRED_JWT_KEY_FILE`, and verify the API user can read it without exposing it
  to other services. Do not reuse the development key or put it in the image.
- [ ] Confirm JWT issuer, audience, access/session lifetimes, and consistent key
  provisioning across API workers. Document signing-key rotation and recovery.
- [ ] Configure the intended Google Web client ID and authorized production
  HTTPS JavaScript origins. Confirm consent-screen/test-user/Workspace access
  settings permit the intended school accounts.
- [ ] Provision real canonical teacher/student/parent records, active ALFRED
  accounts, and security principals through the supported administrative flow.
  School-domain membership alone must not create production accounts or grants.
- [ ] Keep secrets outside Git and images, and out of logs, command arguments,
  deployment evidence, and exported Compose configuration. Use restricted server
  file permissions and a defined secret backup/rotation process.

## 4. Prepare the database release

- [ ] Inspect the actual production schema, roles, grants, migration ledger,
  version, and available capacity before deciding which migrations are pending.
- [ ] Create a protected pre-release backup and verify a restore into an isolated
  target. Include the database, roles, configuration, and necessary recovery keys.
- [ ] Review and test pending files under `database/migrations/`, including
  `0001_api_authentication.sql` if not already applied to the target.
- [ ] Apply migrations separately with the protected administrative connection
  and `SET ROLE alfred_owner`, using the CLI's advisory lock and checksum ledger.
  Confirm table ownership, application grants, and migration-ledger write denial.
- [ ] Preserve the canonical bootstrap and applied migrations. Create new
  migrations for later changes; do not rebootstrap an existing database or copy
  the development volume over production.
- [ ] Record the applied migration names/checksums and their verification
  results. The API must not perform migrations automatically on startup.

## 5. Configure HTTPS and the shared proxy

- [ ] Configure DNS, valid TLS, HTTP-to-HTTPS behavior, and the chosen API route.
  Validate Caddy configuration, back up the shared file, and preserve other routes.
- [ ] Review response headers per route. The current holding-page CSP blocks
  scripts and frames; applying it unchanged to Swagger or Google login would
  break them. Set an appropriate policy and test the actual browser flows.
- [ ] Trust forwarded headers only from the intended proxy boundary. Verify the
  application receives the correct client IP for throttling and that untrusted
  clients cannot spoof it through forwarded headers.
- [ ] Verify refresh and Google nonce cookies are `Secure` under HTTPS, refresh
  cookies remain `HttpOnly`, and SameSite/CSRF behavior matches the chosen layout.
- [ ] Set and test proxy timeouts and request limits for the deployed routes.

## 6. Verify behavior before exposing business data

- [ ] Run the API tests, lint, formatting, privacy guard, and container checks
  against the exact release. Require the PostgreSQL integration tests to run;
  a test run with skipped database tests is not sufficient release evidence.
- [ ] Confirm protected routes, including `/health`, reject missing, invalid,
  expired, and revoked tokens with 401. Confirm a valid user's token works.
  A 401-only probe does not establish that database-backed authentication works.
- [ ] Verify real Google sign-in for an enrolled teacher on the production URL,
  reject unregistered/conflicting identities, and confirm teacher password login
  and development bootstrap are unavailable.
- [ ] Verify student/parent login, password lockout, mandatory password change,
  logout, session revocation, and password-change revocation using approved test
  accounts. Avoid unnecessary access to real student records during verification.
- [ ] Verify refresh rotation, CSRF rejection, consumed-token replay revocation,
  and concurrent refresh/password-change behavior through the deployed proxy.
- [ ] Confirm Swagger **Authorize** sends Bearer tokens and does not persist
  tokens across reloads. Verify browser cookies, errors, caches, and logs do not
  expose credentials.
- [ ] Before enabling business endpoints, enforce the approved module,
  capability, record, field, and parent-child relationship permissions. An active
  account/security principal alone does not authorize access to school records.

## 7. Establish operations and recovery

- [ ] Define container liveness/readiness and external monitoring without
  weakening endpoint authentication. `/health` requires a user token today;
  decide how probes authenticate or use an appropriate internal process check.
  Do not embed a user token in an image or silently make the endpoint public.
- [ ] Establish alerts for availability, authentication/database failures, disk
  space, resource pressure, certificate expiry, and failed backups.
- [ ] Define encrypted off-server backups, retention, recovery ownership, and
  periodic restore tests. Existing same-host backups alone are not sufficient.
- [ ] Schedule retention cleanup for expired sessions, their refresh history,
  expired/used Google challenges, and stale throttle buckets. Retain consumed
  refresh hashes through session expiry; preserve append-only audit requirements.
- [ ] Identify a known-good application image and proxy configuration and test
  the rollback procedure. Check compatibility with the migrated schema before
  reverting code. Database restoration is a separate recovery decision, not an
  automatic destructive reverse migration. Never use `down -v` for recovery.
- [ ] Record release time/operator, source commit, image digest, configuration
  version, applied migrations, protected backup reference, verification evidence,
  rollback target, and unresolved limitations. Store references, not secret values.

## Release decision

Deploy only after the applicable requirements are verified and the release
scope is explicit. An auth-only API release and a full school-data application
release have different functional scope; neither can claim unimplemented
authorization or recovery work as complete. Mark each completed item with dated,
sanitized evidence when preparing the actual release.

Related references: [API setup and authentication](../../api/README.md),
[database operations](../../infrastructure/database/README.md),
[authentication specification](../database/authentication.md),
[authorization requirements](../database/access-control.md), and
[existing holding-page hosting](alfred-hosting.md).
