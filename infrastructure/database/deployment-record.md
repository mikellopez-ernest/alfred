# PostgreSQL and pgAdmin Deployment Record

Deployed and verified on 2026-12-07 at `/home/super/stacks/alfred-database`.

| Component or check | Observed result |
| --- | --- |
| PostgreSQL | 18.7, Debian build `18.7-1.pgdg12+5`; container `alfred-postgres` healthy |
| pgAdmin | 4 version 9.19; container `alfred-pgadmin` healthy |
| Database | `alfred`, owned by non-login role `alfred_owner` |
| Business schemas / tables | 15 / 169 |
| Required extensions | `btree_gist`, `citext`, `pgcrypto` |
| Initial registry rows | 12 security modules and 4 integration providers |
| PostgreSQL network | Only `alfred_database`, an internal Docker network; no host port bindings |
| pgAdmin networks | `alfred_database` and `alfred_database_admin`; neither service joins the shared public `proxy` network |
| pgAdmin published port | Host `127.0.0.1:5050` to container `8080`; accessed from the Mac through SSH |
| Schema bootstrap | Passed against an isolated, memory-backed PostgreSQL test container before production creation |
| Role boundaries | Viewer SELECT allowed, writes and DDL denied; application DML allowed, DDL denied; administrator owner membership works |
| Password authentication | SCRAM database connections passed for administrator, application, and viewer roles |
| pgAdmin authentication | Configured login accepted through `/authenticate/login` |
| pgAdmin database access | Read-only connection from the pgAdmin container selected the expected registry rows using its private password file |
| Logical restore test | Custom-format dump restored into a separate test database; table count matched |
| Baseline backup | `/home/super/backups/alfred-database-20261207T183147Z` |
| Backup contents | `alfred.dump`, `roles.sql`, `schema-manifest.json`, protected `recovery-secrets.tar.gz` |
| Schema manifest SHA-256 | `fd86730c5a4e4f63001739eb655e5e5a3e1708b455a1fd411f8d2d4e6b84c0d2` |
| Local credentials | `/Users/mikellopez/Documents/Codex/hetzner/alfred-database/credentials.json`, mode `600`, outside the project |

The initial test exposed an existing schema inconsistency: `creation_request_contacts.relationship_type_id` referenced a nonexistent UUID column in `people.relationship_types`. The canonical SQL and student-creation specification now use `relationship_type VARCHAR(30)` referencing the catalogue's `code`, consistent with the people specification. The generated infrastructure schema snapshot includes that correction.

The user approved removing unused Docker build cache because the root filesystem was initially 98% full. Cache older than seven days was pruned, reclaiming 2.71 GB. No application image, running container, or existing data volume was removed. After deployment, the root filesystem had approximately 3.18 GiB free out of 73.04 GiB. Additional storage headroom remains an operational priority.

The PostgreSQL/pgAdmin images are pinned by digest in Compose. There is no project Git commit because the workspace has no Git repository at its root. The persistent production database was not reset during pgAdmin startup or verification fixes.

No Caddy or DNS changes were needed for this private administration setup. Backups currently remain on the same server; off-server copies, retention, scheduled backups, point-in-time recovery, monitoring, and credential rotation are not configured by this release.
