# Hetzner Server

Status: handover baseline supplemented by live container, proxy, DNS, and public HTTP checks on 2026-12-07. See [evidence and verification](README.md#evidence-and-verification) for the remaining limits.

## Server and service inventory

| Item | Recorded value |
| --- | --- |
| Provider | Hetzner |
| Server hostname | `hetzner.iernestlluch.info` |
| Verified public IPv4 address | `135.181.44.245`; hostname resolution and public HTTPS checked on 2026-12-07 |
| A.L.F.R.E.D. public hostname | `alfred.iernestlluch.info` |
| A.L.F.R.E.D. remote directory | `/home/super/stacks/alfred` |
| A.L.F.R.E.D. Compose service/container | `alfred`; static holding page on internal port `8080`, no published host ports |
| A.L.F.R.E.D. database stack | `/home/super/stacks/alfred-database` |
| PostgreSQL container | `alfred-postgres`, PostgreSQL 18.7; database `alfred`; no published host ports |
| pgAdmin container | `alfred-pgadmin`, pgAdmin 4 9.19; published only on `127.0.0.1:5050`, accessed over an SSH tunnel |
| Private database network | `alfred_database`, internal Docker network; separate from `proxy` |
| Automation public hostname | `automation.hetzner.iernestlluch.info` |
| Automation remote directory | `/home/super/stacks/automation-framework` |
| Automation Compose service | `automation` |
| Automation container | `automation-framework` |
| Automation image | `automation-framework:0.1.0` in the local Compose file; mutable tag |
| Reverse proxy container | `caddy` |
| Observed shared Caddy version | `v2.11.4` |
| Shared Caddy stack directory | `/home/super/stacks/automation-framework/infrastructure/caddy` |
| Shared external Docker network | `proxy` |
| Automation internal listener | Uvicorn on `0.0.0.0:8000`, inside its container |
| Uvicorn workers | One, as configured in the Dockerfile |
| Application restart policy | `unless-stopped` |
| Other configured upstream | `educa-api:8000`; stack location and ownership not yet documented |

The server OS, plan, region, installed Docker versions, storage capacity, SSH port, and backup schedule are not established by this baseline.

## Public routing and Docker networking

The live Caddyfile and matching local [shared snapshot](../../infrastructure/caddy/Caddyfile) define:

| Public entry point | Destination or behavior |
| --- | --- |
| `https://alfred.iernestlluch.info` | Reverse proxy to `alfred:8080`; public coming-soon page |
| `https://automation.hetzner.iernestlluch.info` | Reverse proxy to `automation:8000` |
| `https://hetzner.iernestlluch.info` | Reverse proxy to `educa-api:8000` |
| `http://135.181.44.245` | Permanent redirect to `https://automation.hetzner.iernestlluch.info`, preserving the URI |

Caddy manages HTTPS certificates and HTTP-to-HTTPS redirects for its hostname sites. The A.L.F.R.E.D. hostname has an Arsys-managed A record pointing to `135.181.44.245`; public HTTPS and the HTTP redirect were verified on 2026-12-07. Recheck current DNS before future routing changes.

The Caddy Compose file publishes TCP ports 80 and 443 and UDP port 443. The automation Compose file publishes no host ports. Both stacks join the existing external network `proxy`, which must exist before starting them.

The shared network allows container-to-container communication. It is not a dedicated private network for A.L.F.R.E.D. databases or other sensitive future services. Database networking remains an architecture decision.

The automation, A.L.F.R.E.D., and proxy stacks are deployed independently. Changing automation code normally requires recreating only the `automation` service. The live proxy mounts `/home/super/stacks/automation-framework/infrastructure/caddy/Caddyfile` as `/etc/caddy/Caddyfile`. Update that file in place, validate, and reload Caddy gracefully; replacing its inode can leave an individual-file bind mount reading the old contents.

## Configuration and secret locations

| Location | Purpose | Handling |
| --- | --- | --- |
| `/Users/mikellopez/Documents/Codex/hetzner/.env` | SSH connection settings used by the local operational helper | Outside the application repository; never print its contents |
| `/home/super/stacks/automation-framework/.env` | Production application environment | Keep on the server; do not overwrite as part of a code upload |
| Local automation repository `.env` | Local development settings | Ignored by Git; populate through the existing protected workflow |
| `/app/.playwright/auth/dinantia.json` | Container-side Dinantia session | Credential-equivalent browser state; do not copy into docs or Git |

The SSH environment contains the names `USER`, `PASS`, `URL`, and `PORT`. `ops/_ssh_env.sh` loads them for the operational scripts. These are file keys, not instructions to replace the shell's standard environment variables manually.

The production environment variable names and their roles are documented in [Automation Framework](automation-framework.md#configuration).

The automation repository's `.gitignore` excludes `.env`, `.env.*`, and `.playwright/`, with explicit exceptions for the example environment templates. Its rules also exclude downloaded spreadsheets and common generated files. Review staged paths explicitly before any future commit.

## Persistent and temporary data

| Data | Local configuration or reported location | Operational consequence |
| --- | --- | --- |
| Dinantia session | Compose volume key `automation_auth`, mounted at `/app/.playwright/auth` | Preserve across container recreation; deletion may require authentication again |
| Caddy runtime/TLS data | Live volume `caddy_caddy_data`, mounted at `/data` | Include in proxy recovery planning |
| Caddy configuration state | Live volume `caddy_caddy_config`, mounted at `/config` | Include in proxy recovery planning alongside the Caddyfile |
| Caddyfile | Read-only bind mount to `/etc/caddy/Caddyfile` | Maintain and validate independently from application releases |
| Export files | Request-scoped temporary directories | Removed after sending the response, or on service failure; not a report archive |
| Failure diagnostics | `/tmp/automation-diagnostics` in the application runtime | May contain student data; temporary and not configured as a persistent mount |
| A.L.F.R.E.D. PostgreSQL data | Named volume `alfred_postgres_data`, mounted at `/var/lib/postgresql` | Preserve across container changes; PostgreSQL 18 uses a version-specific data subdirectory |
| A.L.F.R.E.D. pgAdmin state | Named volume `alfred_pgadmin_data`, mounted at `/var/lib/pgadmin` | Keeps pgAdmin users, saved connections, settings, and the private read-only connection password file |

Compose may prefix volume keys with its project name. Inspect the running mounts to identify actual Docker volume names before backup or recovery operations.

The existing deployment backup copies the stack directory on the same server. It is not a backup of these named volumes, a PostgreSQL backup, or an off-server disaster-recovery copy. See [backup and recovery limits](operations.md#backup-and-recovery-limits).
