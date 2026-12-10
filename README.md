# ErnestTools · A.L.F.R.E.D.

A.L.F.R.E.D. brings school administration tools into a shared application and PostgreSQL data model. This repository stores the active project source, database specifications, infrastructure, and branding.

**Current implementation:** the database bootstrap, PostgreSQL/pgAdmin stack, static holding page, and a FastAPI backend exist. The API supports Google teacher login, student/parent password login, protected endpoints, rotating sessions, and interactive Swagger documentation. Business endpoints and the full application frontend remain to be implemented.

The instructions below recreate the checked-in code, a fresh database, and a local page preview. Live school records, credentials, browser sessions, and production backups are deliberately excluded from Git and must be obtained through the project's private access process. `OldSources/` contains older learning/reference material that remains local and is excluded in its entirety; none of the setup steps depends on it.

## Project map

| Path | Purpose |
| --- | --- |
| [`api/`](api/README.md) | FastAPI backend, typed environment settings, locked Python dependencies, and tests |
| [`database/sql/`](database/sql/) | Canonical PostgreSQL schema, structural validation, and fixed registry seeds |
| [`database/apply.sh`](database/apply.sh) | Install the canonical schema into a new PostgreSQL database |
| [`docs/database/`](docs/database/README.md) | Business rules, schema design, authentication, authorization, and integrations |
| [`infrastructure/database/`](infrastructure/database/README.md) | PostgreSQL/pgAdmin Compose stack, generated schema snapshot, role bootstrap, verification, and backups |
| [`infrastructure/alfred/site/`](infrastructure/alfred/site/) | Static holding page: HTML, CSS, and logo |
| [`infrastructure/alfred/`](infrastructure/alfred/) | Holding-page container and production deployment scripts |
| [`infrastructure/caddy/`](infrastructure/caddy/) | Shared proxy snapshot and A.L.F.R.E.D. route fragment |
| [`docs/infrastructure/`](docs/infrastructure/README.md) | Hosting, external automation dependency, deployment history, and operational limits |
| [`logos/`](logos/) | Branding source and exported assets |
| [`tools/check-private-data.py`](tools/check-private-data.py) | Check staged content before committing |
| [`.githooks/`](.githooks/) | Repository-managed local commit hook |

Start with the [database specifications](docs/database/README.md) and [infrastructure overview](docs/infrastructure/README.md) when developing application modules.

## Requirements

| Work | Requirements |
| --- | --- |
| Read and edit source | Git and a text editor |
| Preview the holding page | Python 3; no Node.js dependencies or build step |
| Run the API | Python 3.11+, uv, and the locked dependencies in `api/` |
| Recreate the container database | Docker Engine/Desktop running, Docker Compose v2, Python 3, and Bash |
| Install SQL without containers | PostgreSQL 15+, `psql`, a new database, and permission to create the required schemas/extensions |
| Operate the existing remote stacks | Authorized SSH access, OpenSSH/SCP, `expect`, Bash, Python 3, Docker/Compose on the target, and the private SSH helper configuration described below |

The Python infrastructure scripts use the Python standard library. API dependencies are managed separately in `api/pyproject.toml` and `api/uv.lock`. There is no root `requirements.txt`, npm installation, or Node.js requirement.

Container image versions and digests are recorded in the Compose files. Use those files as the source of truth; do not silently substitute another PostgreSQL major version. Python and host operating-system versions are not yet pinned by a repository-wide toolchain file. Record your selected runtime versions when extending the project.

From the repository root, confirm the local tools:

```bash
git --version
python3 --version
bash --version
docker version
docker compose version
```

## Get the source

Clone the GitHub repository, then use its root as the working directory:

```bash
git clone https://github.com/mikellopez-ernest/alfred.git
cd alfred
```

All subsequent commands assume the repository root as the working directory. Links to the detailed component instructions are included where relevant.

## Run the FastAPI backend locally

```bash
cd api
uv sync --locked
uv run --locked python -m app.cli init-dev --teacher-email '<YOUR_SCHOOL_EMAIL>'
docker compose -f dev/docker-compose.yml up -d --wait --wait-timeout 180
uv run --locked python -m app.cli migrate
uv run --locked uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Replace the email placeholder with your institutional address. Local setup
creates an ignored `.env` and secret files; existing values are preserved.
Follow the [Google client setup](api/README.md#google-client-setup) to set
`ALFRED_GOOGLE_CLIENT_ID`, then open the
[developer sign-in page](http://localhost:8000/auth/dev-login). Copy your access
token into **Authorize** in [Swagger](http://localhost:8000/docs).
`/health` now requires authentication too. The isolated API development database
uses loopback port 55432 and its own volume. See the [API guide](api/README.md)
for account provisioning, tests, and deployment details. Return to the repository
root before running infrastructure commands below.

## Recreate the database locally

This procedure creates an **empty local school database** with the schema and fixed registries. It does not import production records. Use a Docker installation where the `alfred-postgres` and `alfred-pgadmin` container names and `alfred_postgres_data` / `alfred_pgadmin_data` volumes are available; the supplied Compose stack uses fixed names.

### 1. Prepare and test the schema

```bash
python3 infrastructure/database/prepare-schema.py
python3 infrastructure/database/test-bootstrap.py
```

The preparation script copies canonical files from `database/sql/` into `infrastructure/database/schema/` and records their SHA-256 hashes in `schema-manifest.json`. Edit canonical SQL rather than the generated snapshot.

The test script:

- Creates distinct random local passwords if they do not already exist.
- Keeps secrets in ignored `.secrets/` and `credentials.json` files inside `infrastructure/database/`.
- Starts an isolated PostgreSQL container with temporary memory-backed storage and no network.
- Checks schema creation, required extensions, seeded registries, role boundaries, and password authentication.
- Makes a logical dump and restores it into a temporary verification database.
- Removes its disposable container after the test.

The pinned image may need to be downloaded on the first run. Success produces a sanitized summary and a local `test-result.json` report. The temporary test database is separate from the persistent stack started next.

### 2. Start the persistent local stack

```bash
docker compose -f infrastructure/database/docker-compose.yml config --quiet
docker compose -f infrastructure/database/docker-compose.yml up -d --wait --wait-timeout 180
docker compose -f infrastructure/database/docker-compose.yml ps
python3 infrastructure/database/verify.py
```

The verifier checks database structure, role logins/permissions, pgAdmin login, and pgAdmin's read-only database connection. It writes a local `deployment-verification.json` report. Keep these reports out of Git.

PostgreSQL is accessible inside the private Docker database network and has **no published host port**. pgAdmin is published only on the host's loopback interface.

### 3. Open pgAdmin

Open [http://127.0.0.1:5050](http://127.0.0.1:5050). Read the login identifier and password privately from `infrastructure/database/credentials.json`, under `pgadmin`. Do not paste that file into an issue, commit, chat, or screenshot.

The saved read-only connection uses `alfred_viewer`. The administrative connection uses `alfred_admin` and requests its separate password, available under `roles.database_administrator` in the same private file. The saved connection group may be labelled “Producció”; when using this local stack it points to the local `postgres` container.

The SSH tunnel scripts are for the remote server; they are not needed for this local stack.

For a local SQL shell without exposing a host port:

```bash
docker compose -f infrastructure/database/docker-compose.yml exec postgres psql -U postgres -d alfred
```

That shell has cluster administrator privileges. Use it for deliberate maintenance; application connections should use the application role.

### Stop and resume

```bash
docker compose -f infrastructure/database/docker-compose.yml stop
docker compose -f infrastructure/database/docker-compose.yml start
```

To remove the containers while preserving named database volumes:

```bash
docker compose -f infrastructure/database/docker-compose.yml down
```

Do not add `--volumes` / `-v` to routine shutdown commands. The initialization scripts run only when the PostgreSQL data directory is empty. Restarting containers does not reapply edited bootstrap files, and deleting secret files does not rotate passwords stored in an existing database.

### Alternative: an existing PostgreSQL installation

Create a new database using your normal administrator process. PostgreSQL 15 or newer must provide `citext`, `pgcrypto`, and `btree_gist`. Then supply ordinary `psql` connection parameters without placing a password in the command:

```bash
PGHOST=127.0.0.1 PGPORT=5432 PGUSER='<DATABASE_OWNER>' PGDATABASE='<NEW_DATABASE>' bash database/apply.sh
```

Use a private PostgreSQL password file or the authentication mechanism approved for your environment. The installer applies the numbered SQL files in one transaction and stops on the first error. This alternative installs the canonical schema; it does not provision the Compose stack's administrator, application, or viewer roles, pgAdmin, or backup tooling. See [database installation](database/README.md).

## Preview the holding page locally

```bash
python3 -m http.server 8080 --bind 127.0.0.1 --directory infrastructure/alfred/site
```

Open [http://127.0.0.1:8080](http://127.0.0.1:8080). Stop the preview with `Ctrl+C`. The page uses local HTML/CSS/SVG and requires no database, JavaScript runtime, remote fonts, or package install.

The production static Compose file expects an existing external `proxy` network and a separate shared Caddy server. Use the Python preview for local page work; the production deployment scripts are not local preview commands.

## Configuration, secrets, and access

### Database roles

| Role | Intended use |
| --- | --- |
| `postgres` | Cluster administration and initial bootstrap |
| `alfred_owner` | Non-login owner of business objects |
| `alfred_admin` | Database administration through owner membership, without cluster superuser/create-role/create-database privileges |
| `alfred_app` | Application read/write access, without schema-changing privileges |
| `alfred_viewer` | Read-only browsing and a read-only transaction default |

Application database privileges do not replace per-person authorization. The future application must enforce the access-control rules in [the business specifications](docs/database/access-control.md). Migrations must create business objects under `alfred_owner` so ownership and default grants remain consistent.

### Private configuration

- `create-secrets.py` generates file-backed Docker secrets and a protected credential manifest; existing secret values are retained.
- The containing `.secrets/` directory is private. Individual mounted files are readable by the different container UIDs that need them.
- An existing volume and its passwords belong together. Rotate passwords through a coordinated database/service procedure rather than regenerating files.
- Future application environment files, private keys, provider credentials, browser authentication state, student/teacher/contact exports, database dumps, and backups belong outside source control.
- Provider and application credentials belong in private runtime configuration or a managed secret store, not source files.

The tracked documentation retains non-secret operational identifiers such as deployment URLs, service names, hostnames, and historical infrastructure metadata. These identify resources and do not grant the required access by themselves. **Use a private GitHub repository for this project.** The checker and ignore rules reduce accidental disclosure; they do not prove that every possible private value has been identified.

## Production and external dependencies

Before deploying the API, complete the [production-readiness requirements](docs/infrastructure/production-readiness.md).
They cover container packaging, private configuration, Google login, database
migrations, HTTPS routing, release verification, and recovery.

Production operations require authorized server access and private configuration that is intentionally absent from this repository. A fresh clone is not sufficient to operate the existing server.

The deployment/tunnel scripts depend on a separate Automation Framework checkout named `script_incidencies`. Its `ops/` directory supplies `_ssh_env.sh` and `remote_exec.sh`; the first loads private SSH settings. Set the helper path explicitly on a new machine:

```bash
export ALFRED_SSH_OPS_DIR="<ABSOLUTE_PATH_TO_PRIVATE_AUTOMATION_CHECKOUT>/ops"
export ALFRED_CREDENTIALS_DIR="<ABSOLUTE_PATH_TO_PRIVATE_CREDENTIAL_DIRECTORY>"
```

Populate those private files using the existing secure handover process. Do not copy their secrets into this repository. The deployment scripts also encode the existing server's layout and service names; review them before targeting another host.

For authorized production work, the existing entry points are:

```bash
bash infrastructure/database/deploy.sh
bash infrastructure/database/fetch-credentials.sh
bash infrastructure/alfred/deploy.sh
```

These commands change remote services or fetch private credentials. They are separate from local setup. The database deployer tests a staging copy, preserves existing secrets, refuses a changed bootstrap snapshot on an existing installation, and backs up before replacing the stack. The holding-page installer validates and reloads the shared Caddy configuration while retaining other routes. The shared reverse proxy, Docker `proxy` network, DNS/TLS configuration, and SSH helpers must already be established.

To access remote pgAdmin after the private SSH helpers are configured:

```bash
bash infrastructure/database/open-pgadmin.sh
bash infrastructure/database/close-pgadmin.sh
```

Keep the tunnel command running while using pgAdmin and close it when finished. If port 5050 is occupied, set `ALFRED_PGADMIN_LOCAL_PORT` consistently for opening and closing the tunnel. This changes the local SSH forwarding port; it does not change the local database Compose port or the verifier's port.

The external Dinantia Automation Framework is maintained in its own repository and is documented in [the integration reference](docs/infrastructure/automation-framework.md). Its API token and browser session are separate credentials. This repository does not include that service's code, live configuration, or authenticated browser state.

See [infrastructure documentation](docs/infrastructure/README.md) and [hosting procedures](docs/infrastructure/alfred-hosting.md) for the recorded deployment state. Historical verification records describe the date recorded; they are not a current health guarantee.

## Validation and troubleshooting

| Symptom | Check |
| --- | --- |
| Docker connection fails | Start Docker and confirm `docker version` succeeds before running bootstrap tests |
| Image download fails | Check access to the image registry and support for the pinned image on the host; retain the recorded pin until a deliberate update is validated |
| A container name or volume is already present | Inspect the existing installation and preserve its data; fixed names must not be shared by unrelated local setups |
| pgAdmin port 5050 is busy | Stop the competing local service/tunnel or plan a coordinated Compose/verifier port override; the remote tunnel's port variable does not configure Compose |
| Bootstrap fails with existing storage | Inspect container state/logs and the original initialization error; do not delete the volume as a routine repair |
| Credentials no longer work after recreating files | Existing PostgreSQL and pgAdmin data retain their configured credentials; restore the matching private configuration or perform a coordinated rotation |
| An SQL edit is absent from the database | Initial bootstrap is only for empty storage; apply a reviewed versioned migration to an existing installation |
| A generated schema differs | Edit `database/sql/`, regenerate with `prepare-schema.py`, and review the resulting SQL/manifest diff |
| Remote helpers cannot be found | Set `ALFRED_SSH_OPS_DIR` to the separately provisioned private `ops/` directory |

Useful local inspection commands:

```bash
bash -n database/apply.sh
bash -n infrastructure/database/deploy.sh
bash -n infrastructure/database/init/10-create-database.sh
bash -n infrastructure/alfred/deploy.sh
docker compose -f infrastructure/database/docker-compose.yml config --quiet
docker compose -f infrastructure/alfred/docker-compose.yml config --quiet
docker compose -f infrastructure/database/docker-compose.yml ps
```

Inspect logs privately when needed and review them for credentials and personal information before sharing. Avoid publishing expanded Compose configuration or private credential/session files. Run the API checks in [its guide](api/README.md#checks), use the database verification scripts for database changes, and inspect the local page preview for page changes. Complete application behavior is still under development.

## Backups and recovery

For an already running local database, write a uniquely named protected backup under the ignored backup directory:

```bash
python3 infrastructure/database/backup.py "infrastructure/database/backups/local-$(date -u +%Y%m%dT%H%M%SZ)"
```

Pass the destination explicitly for local use: the script's default destination is intended for the existing server. A backup includes a custom-format database dump, role definitions, the schema manifest, and a recovery archive containing secrets. **Treat the entire backup directory as private.** Role definitions can contain password hashes, and the recovery archive contains credentials.

The bootstrap test validates a logical dump/restore in a disposable database. It does not establish a complete production disaster-recovery process. Recovery still needs the correct PostgreSQL version, role/ownership configuration, matching secret files, service configuration, tested restoration into an isolated target, and application validation before cutover.

Existing deployment backups are on the same host. Off-server storage, encryption policy, retention, automated schedules, monitoring, password rotation, and point-in-time recovery require their own operational setup. Container images and source code do not back up named volumes, Google resources, external provider state, or browser sessions. Preserve those assets separately before production changes.

## Keep Git free of private data

The root `.gitignore` excludes `OldSources/` entirely, private configuration, credentials/keys, authentication state, school data exports, backups/dumps, local linkage, dependencies, caches, and generated runtime artifacts. Active source, sanitized examples, documentation, and required branding assets belong in Git. Old applications remain local; they will not be available in a clone and are not required to run the active project.

Enable the committed pre-commit hook in every new clone; Git does not automatically copy local hook configuration:

```bash
git config core.hooksPath .githooks
```

The local repository is configured to run that hook. It invokes the staged privacy checker before a commit. Keep the explicit review below as part of the workflow, especially before the first upload.

The initial import uses the project identity `ErnestTools <ernesttools@localhost>` for its author and committer, keeping the operator's personal email out of that commit. Future commits use your normal Git configuration; select an author name and email that you intend to include in shared history.

An ignore rule prevents an untracked matching path from being added normally. It does not inspect a source file's contents, remove a previously tracked secret, or protect against `git add -f`. Review new files and staged changes before every commit.

```bash
git status --short --ignored
git add '<REVIEWED_PATHS>'
python3 tools/check-private-data.py --staged
git diff --cached --stat
git diff --cached
```

The checker is an additional guard; a clean result cannot prove that arbitrary personal data or every possible credential format is absent. Keep real student, teacher, family, and contact records out of fixtures and examples, and use visibly synthetic values. Do not force-add ignored private files. If Git ignores a legitimate sanitized source fixture, review a narrowly scoped exception and its contents instead of broadly weakening the ignore rules.

Use `git check-ignore -v <PATH>` to identify the rule responsible for an exclusion. If a credential is ever committed or shared, revoke/rotate it and coordinate history cleanup before pushing; merely deleting it from the newest file does not remove it from history.

## GitHub workflow

The repository is connected to GitHub as `origin`. After reviewing and committing changes, check the configured remote and run the privacy guard before pushing:

```bash
git remote -v
python3 tools/check-private-data.py --staged
git push origin main
```

Run the privacy review before the initial commit and again for later changes. A GitHub upload should contain reproducible source and sanitized configuration examples; obtain private runtime configuration and school data through the separate access process.
