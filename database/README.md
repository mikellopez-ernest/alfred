# A.L.F.R.E.D. PostgreSQL Database

This directory bootstraps the A.L.F.R.E.D. database defined in `docs/database`.

The deployed PostgreSQL/pgAdmin stack, container creation, credential handling, private access, and backups are maintained in [infrastructure/database](../infrastructure/database/README.md). Its `schema/` directory is a generated deployment snapshot of the canonical SQL here. The production database has already been initialized; use versioned migrations for subsequent schema changes.

## Requirements

- PostgreSQL 15 or newer.
- A database owner allowed to create schemas and extensions.
- Extensions available: `citext`, `pgcrypto`, and `btree_gist`.

## Install

```bash
cd database
DATABASE_URL='postgresql://user:password@localhost:5432/alfred' ./apply.sh
```

The installer runs every numbered SQL file in one transaction and stops on the first error.

For `psql` parameters instead of a URL:

```bash
PGHOST=localhost PGPORT=5432 PGUSER=postgres PGDATABASE=alfred ./apply.sh
```

## Files

- `sql/00_foundation.sql`: extensions, schemas, shared trigger functions.
- `sql/10_core_people_teachers_auth.sql`: people, teachers, and authentication.
- `sql/20_academic_scheduling_organization.sql`: academic structure, timetable, and school positions.
- `sql/30_security_integration.sql`: modular authorization and external correspondences.
- `sql/40_evaluation.sql`: evaluation configuration, results, history, and pending subjects.
- `sql/50_student_services.sql`: student creation, authorizations, and attendance.
- `sql/60_staff_and_coexistence.sql`: teacher absences, guards, incidents, measures, and expulsions.
- `sql/70_configuration.sql`: school-wide non-secret settings.
- `sql/80_indexes_and_guards.sql`: reporting indexes, timestamps, and immutable audit/snapshot guards.
- `sql/90_seed_security_modules.sql`: idempotent seed rows for the fixed module registry.
- `sql/99_validation.sql`: post-install structural checks.

School-specific catalogues, profiles, access rights, record rules, academic years, subjects, and position holders are intentionally not invented by this bootstrap. They are configured after installation.

## Safety

The scripts create missing objects and do not drop existing schemas or data. They are intended for a new database. Future changes should use versioned migrations rather than editing a database that has already been deployed.

## Versioned API migrations

After the initial bootstrap, apply additive migrations from `migrations/` using
`uv run --locked python -m app.cli migrate` from `api/`. This requires a separate
private administrative connection and records migration checksums. See the
[API provisioning guide](../api/README.md#administrative-provisioning-and-migrations).
Do not edit an applied bootstrap or migration to update an existing database.
