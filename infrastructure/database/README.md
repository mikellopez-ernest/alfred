# A.L.F.R.E.D. PostgreSQL and pgAdmin

This stack runs PostgreSQL 18.7 and pgAdmin 4 9.19 independently from the public holding page. Images are pinned by digest. PostgreSQL has no published host port and uses the private internal network `alfred_database`. pgAdmin is published only on the server's `127.0.0.1:5050` and is reached through SSH.

See the [verified deployment record](deployment-record.md) for the installed schema, tests, backup location, and remaining operational work. Runtime reference: [official PostgreSQL image](https://hub.docker.com/_/postgres) and [pgAdmin container deployment](https://www.pgadmin.org/docs/pgadmin4/9.19/container_deployment.html).

## Open pgAdmin from this Mac

Double-click `Open-pgAdmin.command` in this folder to open the encrypted connection and your browser. Leave its connection window open while using pgAdmin. Alternatively:

```bash
bash infrastructure/database/open-pgadmin.sh
```

Then open [http://127.0.0.1:5050](http://127.0.0.1:5050). Sign in as `admin@alfred.iernestlluch.info`. This is a pgAdmin login identifier; no mailbox was provisioned. The password is in the `pgadmin.password` field of the private credentials file, outside this workspace:

```text
/Users/mikellopez/Documents/Codex/hetzner/alfred-database/credentials.json
```

The saved **A.L.F.R.E.D. — consulta** connection uses the read-only `alfred_viewer` role and a private server-side password file. Expand **Databases → alfred → Schemas** to inspect the business schemas. **A.L.F.R.E.D. — administració** uses `alfred_admin` and asks for its separate password, in `roles.database_administrator.password`, when administrative work is intended.

The SSH tunnel carries the connection encrypted over the Internet. The browser's HTTP connection terminates on this Mac's loopback interface. No Caddy route, public pgAdmin hostname, or DNS change is required. Close the tunnel with:

```bash
bash infrastructure/database/close-pgadmin.sh
```

Set `ALFRED_PGADMIN_LOCAL_PORT` before opening and closing the tunnel if local port 5050 is already occupied. The scripts use the existing protected SSH helper; `ALFRED_SSH_OPS_DIR` can override its checkout location.

## Provision and deploy

```bash
bash infrastructure/database/deploy.sh
bash infrastructure/database/fetch-credentials.sh
```

Production directory: `/home/super/stacks/alfred-database`. Persistent named volumes: `alfred_postgres_data` and `alfred_pgadmin_data`. The PostgreSQL 18 volume is mounted at `/var/lib/postgresql`, with the image's version-specific `PGDATA` subdirectory.

`prepare-schema.py` copies the canonical SQL from `database/sql` to this directory's `schema/` snapshot and records SHA-256 hashes in `schema-manifest.json`. Edit canonical SQL before an initial installation, not the generated copy. After installation, schema changes need versioned migrations; the deployer refuses a changed bootstrap snapshot on an existing deployment.

The deployer uploads only named non-secret files. It tests the complete schema, role boundaries, SCRAM login, and logical backup/restore inside an isolated disposable PostgreSQL container with temporary memory-backed storage. After those checks pass, it creates the production secrets on the server, creates/starts the persistent stack, checks pgAdmin authentication and database access, and creates a protected baseline backup. Initial bootstrap runs only against an empty PostgreSQL data directory.

Passwords are random, distinct, file-backed Docker Compose secrets. Existing secrets are retained on subsequent runs. The `.secrets` directory is host-private; secret files are readable through their container mounts so services with different UIDs can consume them. Never print or commit the secret directory or `credentials.json`. `fetch-credentials.sh` downloads the login details into a private directory outside the project, with directory mode 700 and file mode 600.

## Database roles

| Role | Purpose |
| --- | --- |
| `postgres` | Cluster administration and bootstrap only |
| `alfred_owner` | Non-login owner of the business schemas/tables |
| `alfred_admin` | Database administrator; inherits owner privileges, without cluster superuser/create-role/create-database rights |
| `alfred_app` | Application read/write access, without DDL or cluster privileges |
| `alfred_viewer` | Read-only browsing, with SELECT grants and a read-only transaction default |

Future migrations must `SET ROLE alfred_owner` before creating objects so ownership and default grants remain consistent. Application roles do not replace the per-person authorization rules in the business specifications; those must be enforced by the application.

No school-specific users, students, academic years, or catalogues are invented. The initial data consists only of the canonical security-module and integration-provider registries.

## Operations and backups

Run these on the server from the deployment directory:

```bash
docker compose ps
python3 verify.py
python3 backup.py
```

`backup.py` writes a custom-format `alfred.dump`, `roles.sql`, the schema manifest, and `recovery-secrets.tar.gz` to a new protected directory under `/home/super/backups`. Roles and recovery archives contain sensitive credentials or password hashes. Keep them private. Before redeploying an existing stack, the deployer makes a logical backup first.

Backups currently remain on the same server. Off-server storage, retention, scheduled backups, monitoring, password rotation, and point-in-time recovery still need a separate operational policy. Do not remove named volumes to troubleshoot an initialization failure, and do not change PostgreSQL major versions without a planned upgrade and tested restore.
