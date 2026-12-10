# Integrations and Correspondences Database Specification

Status: agreed initial specification.

## 1. Purpose

The `integration` PostgreSQL schema stores explicit correspondences between A.L.F.R.E.D. canonical records and the identifiers used by external applications.

Initial connected systems include:

- Dinantia.
- Untis.
- Esfera.
- Google Workspace.

The same canonical subject, activity, position, group, student, teacher, level, room, or coexistence incident must not be duplicated merely because another application uses a different identifier or code.

Examples:

```text
Untis subject code DIG4 -> academic subject DIGITALITZACIO
Dinantia group Digitalització3 -> annual teaching group for Digitalització
Dinantia group 4t ESO B -> annual class group 4t ESO B
Untis teacher code MLV -> canonical teacher
```

## 2. Design principles

1. Correspondences use explicit entity-specific tables with real foreign keys.
2. A generic polymorphic `entity_type + entity_id` mapping table is not used.
3. External IDs and codes never replace A.L.F.R.E.D. UUIDs or canonical codes.
4. Provider display names are descriptive and cannot establish identity by themselves.
5. Annual entities map to annual canonical records.
6. Reusable catalogue entities map to reusable canonical records.
7. Mapping validity can be limited by academic year or dates when an external system reuses codes.
8. Deactivating a mapping prevents new use but preserves existing references.
9. Credentials, API tokens, passwords, and authorization headers are never stored in these tables.

## 3. Shared mapping contract

Every mapping table contains these common fields unless a stricter rule is documented:

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `provider_id` | UUID | No | FK to `integration.providers.id` |
| `external_id` | VARCHAR(250) | Yes | Provider's stable identifier when available |
| `external_code` | VARCHAR(250) | Yes | Provider-specific code |
| `external_name` | VARCHAR(500) | Yes | Provider display label |
| `valid_from` | DATE | Yes | Optional first valid date |
| `valid_until` | DATE | Yes | Optional final valid date |
| `active` | BOOLEAN | No | Available for current resolution; default `TRUE` |
| `verified_at` | TIMESTAMPTZ | Yes | Last verification time |
| `verified_by` | UUID | Yes | Verifying user or service |
| `created_at` | TIMESTAMPTZ | No | Creation timestamp |
| `updated_at` | TIMESTAMPTZ | No | Latest update timestamp |

Rules:

- At least one of `external_id` or `external_code` is required.
- `valid_until` cannot precede `valid_from`.
- One external identity cannot point to two active canonical records during an overlapping validity period.
- External code uniqueness is evaluated within the provider, mapping type, and applicable academic context.

## 4. Tables

### 4.1 `integration.providers`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(50) | No | Unique stable code, such as `DINANTIA`, `UNTIS`, `ESFERA`, or `GOOGLE_WORKSPACE` |
| `name` | VARCHAR(150) | No | Display name |
| `active` | BOOLEAN | No | Provider enabled for mappings and integrations |
| `created_at` | TIMESTAMPTZ | No | Creation timestamp |
| `updated_at` | TIMESTAMPTZ | No | Latest update timestamp |

Connection secrets and deployment-specific endpoints remain outside this table.

### 4.2 `integration.subject_mappings`

Adds to the shared contract:

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `subject_id` | UUID | No | FK to `academic.subjects.id` |
| `level_id` | UUID | Yes | Optional FK to `academic.levels.id` when the external code has level-specific meaning |

This table maps codes such as Untis `DIG4` to the canonical subject `DIGITALITZACIO`. If one external code means different subjects at different levels, `level_id` is mandatory for those mappings.

### 4.3 `integration.level_mappings`

Adds `level_id`, a required FK to `academic.levels.id`. It maps external course/level codes to reusable canonical levels such as `ESO_4`.

### 4.4 `integration.class_group_mappings`

Adds:

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `class_group_id` | UUID | No | FK to `academic.class_groups.id` |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id`; must match the class group year |

It maps external base/tutor groups such as a Dinantia `4t ESO B` group to the corresponding annual canonical class group.

### 4.5 `integration.teaching_group_mappings`

Adds:

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `teaching_group_id` | UUID | No | FK to `academic.teaching_groups.id` |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id`; must match the teaching group year |

This is the explicit correspondence between Dinantia subject groups and A.L.F.R.E.D. subject/teaching groups. For example, Dinantia `Digitalització3` can map to the annual Digitalització teaching group containing its actual students and teachers.

A Dinantia subject group must not map directly to `academic.subjects`, because the external group represents an annual taught group, not only a reusable subject definition.

### 4.6 `integration.teacher_mappings`

Adds `teacher_id`, a required FK to `teachers.teachers.person_id`. It maps identifiers such as Untis teacher codes and Dinantia staff account IDs to the canonical teacher.

### 4.7 `integration.student_mappings`

Adds `student_id`, a required FK to `people.students.person_id`. It maps Esfera, Dinantia, Google Workspace, and other external student identifiers to the canonical student.

Institutional email remains a required student field as already specified. An email may help locate a student, but provider mappings use stable external IDs/codes whenever available.

### 4.8 `integration.room_mappings`

Adds `room_id`, a required FK to `scheduling.rooms.id`. It maps Untis and other external classroom codes to canonical rooms.

### 4.9 `integration.activity_type_mappings`

Adds `activity_type_id`, a required FK to `scheduling.activity_types.id`. It maps external non-class timetable codes such as Untis `GUARDIA` and `GUARDIA_PATI` to configurable canonical activity types.

An external code maps either to a canonical subject/teaching group or to a non-class activity type in the applicable context. Ambiguous mappings are rejected.

### 4.10 `integration.incident_mappings`

Adds:

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `incident_id` | UUID | No | FK to `coexistence.incidents.id` |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id`; must match the incident |

This maps a Dinantia tracking/incident identifier to exactly one A.L.F.R.E.D. incident. It provides idempotent imports and prevents the same provider incident from being inserted twice.

### 4.11 `integration.position_mappings`

Adds:

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `position_id` | UUID | No | FK to `organization.positions.id` |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id`; must match the position |

This maps annual rows or identifiers such as those from `Càrrega lectiva -> carrecs` to canonical annual positions. Position-type review and holder resolution occur before the mapping is activated.

## 5. Resolution rules

When resolving an external value:

1. Select the explicit mapping table for the entity being resolved.
2. Filter by provider.
3. Prefer exact `external_id` when available.
4. Otherwise use exact normalized `external_code` within the relevant academic year, level, or validity period.
5. Reject ambiguous active matches.
6. Use `external_name` only for display and assisted review, never as the final identity key.

## 6. Integrity and indexes

Every mapping table requires:

- An index on its canonical foreign key.
- An index on `(provider_id, external_id)` when `external_id` is present.
- An index on `(provider_id, external_code)` when `external_code` is present.
- An exclusion or equivalent application/database constraint preventing overlapping active mappings for the same external identity and context.
- A check that any supplied annual context agrees with the referenced annual canonical entity.

## 7. Configuration

Authorized administrators manage providers and mappings from the configuration area. They may activate, deactivate, verify, or replace a mapping without changing canonical academic, student, or teacher codes.
