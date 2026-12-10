# School Organization Database Specification

Status: agreed initial specification.

## 1. Purpose

The `organization` PostgreSQL schema stores the real structure of the school: positions, their academic or organizational scope, and the teachers who occupy them during a period.

It replaces the overloaded `Càrrega lectiva -> carrecs` representation as the canonical source for:

- Tutorships.
- Level and programme coordination.
- Leadership and management positions.
- Secretariat and other school-wide positions.
- Department leadership.
- Other responsibilities carrying workload or timetable activity.
- The institutional positions from which application security profiles are derived.

Security belongs to the `security` schema. A position grants module profiles; a person does not permanently own the permissions associated with that position.

## 2. Principles

1. A position is independent from its current holder.
2. Position types are reusable; actual positions are created for an academic year.
3. Changing a holder transfers the position-derived access without editing security configuration.
4. Holder history is preserved with effective dates.
5. One position may have several simultaneous holders when its type permits it.
6. Positions may be scoped to the whole school, an organizational unit, an annual level, a class group, or a department.
7. Workload hours and scheduling activity belong to the position, not to the holder.
8. A position may contribute to workload without granting security access, or grant access without contributing hours.
9. Labels never determine security behaviour.
10. The old `is_carrec`, `Lectives?`, hours, timetable name, and assigned-person values become explicit relational fields.

## 3. Relationships

```mermaid
erDiagram
    ORGANIZATION_UNITS o|--o{ ORGANIZATION_UNITS : contains
    POSITION_TYPES ||--o{ POSITIONS : instantiates
    ORGANIZATION_UNITS o|--o{ POSITIONS : owns
    ACADEMIC_YEARS ||--o{ POSITIONS : defines_for
    ACADEMIC_YEAR_LEVELS o|--o{ POSITIONS : scopes
    CLASS_GROUPS o|--o{ POSITIONS : scopes
    DEPARTMENTS o|--o{ POSITIONS : scopes
    ACTIVITY_TYPES o|--o{ POSITIONS : schedules_as
    POSITIONS ||--o{ POSITION_HOLDERS : occupied_by
    TEACHERS ||--o{ POSITION_HOLDERS : occupies
```

## 4. Tables

### 4.1 `organization.unit_types`

Configurable kinds of organizational unit.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(60) | No | Unique stable code |
| `name` | VARCHAR(150) | No | Display name |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Interface order |

Initial examples may include leadership, coordination, administration, and academic department.

### 4.2 `organization.organization_units`

Persistent units in the school organization chart.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Display name |
| `unit_type_id` | UUID | No | FK to `organization.unit_types.id` |
| `parent_unit_id` | UUID | Yes | Self-FK for hierarchy |
| `department_id` | UUID | Yes | Optional unique FK to `academic.departments.id` |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Order within the parent |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

The hierarchy must be acyclic. A unit may represent an academic department without duplicating the canonical department.

### 4.3 `organization.position_types`

Reusable definitions such as `TEACHER`, `TUTOR`, `LEVEL_COORDINATOR`, `DEPARTMENT_HEAD`, `HEAD_OF_STUDIES`, `SECRETARY`, or `DIRECTOR`.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Display name |
| `description` | TEXT | Yes | Administrative explanation |
| `scope_kind` | VARCHAR(30) | No | `whole_school`, `unit`, `annual_level`, `class_group`, or `department` |
| `is_structural` | BOOLEAN | No | Equivalent to the legacy structural `is_carrec` meaning |
| `allows_multiple_holders` | BOOLEAN | No | Whether concurrent active holders are valid |
| `default_weekly_hours` | NUMERIC(5,2) | Yes | Optional non-negative default |
| `default_counts_as_teaching_time` | BOOLEAN | No | Default workload classification |
| `default_activity_type_id` | UUID | Yes | FK to `scheduling.activity_types.id` |
| `active` | BOOLEAN | No | Available for new annual positions |
| `display_order` | INTEGER | No | Configuration order |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Deactivation prevents new positions and preserves historical ones. Codes are never reused for another meaning.

### 4.4 `organization.positions`

An actual position for one academic year, such as “Tutor of 1r ESO A — 2026/2027”.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `position_type_id` | UUID | No | FK to `organization.position_types.id` |
| `code` | VARCHAR(100) | No | Stable within the academic year |
| `name` | VARCHAR(220) | No | Annual display name |
| `owner_unit_id` | UUID | Yes | Unit responsible for the position in the organization chart |
| `scope_organization_unit_id` | UUID | Yes | Unit access scope when `scope_kind = unit` |
| `academic_year_level_id` | UUID | Yes | FK to `academic.academic_year_levels.id` |
| `class_group_id` | UUID | Yes | FK to `academic.class_groups.id` |
| `department_id` | UUID | Yes | FK to `academic.departments.id` |
| `weekly_hours` | NUMERIC(5,2) | Yes | Explicit non-negative annual value |
| `counts_as_teaching_time` | BOOLEAN | No | Annual workload classification |
| `activity_type_id` | UUID | Yes | FK to `scheduling.activity_types.id` |
| `status` | VARCHAR(20) | No | `planned`, `active`, `closed`, or `cancelled` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `version` | INTEGER | No | Optimistic concurrency counter |

Rules:

- Unique `(academic_year_id, code)`.
- Scope columns must agree with the position type's `scope_kind`: whole-school has no scope FK; every other kind has exactly its corresponding scope FK. `owner_unit_id` is independent and may be present for any kind.
- Annual level and class group must belong to `academic_year_id`.
- Defaults are copied from the type when the position is created; later default changes do not rewrite annual positions.
- A common annual `TEACHER` position may have all active teachers as holders. Its security profiles use relationship-based rules such as active teaching groups rather than whole-school student access.

### 4.5 `organization.position_holders`

Temporal assignment of a teacher to a position.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `position_id` | UUID | No | FK to `organization.positions.id` |
| `teacher_id` | UUID | No | FK to `teachers.teachers.person_id` |
| `starts_on` | DATE | No | Inclusive start |
| `ends_on` | DATE | Yes | Inclusive end |
| `notes` | TEXT | Yes | Administrative note |
| `created_by_user_id` | UUID | No | FK to `auth.users.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `version` | INTEGER | No | Optimistic concurrency counter |

Rules:

- Dates must fall within the position's academic year.
- The teacher must have an active employment period covering the appointment.
- Overlapping holders are rejected unless the position type permits multiple holders.
- Ending one appointment immediately removes access derived from that appointment; historical access attribution remains available.

## 5. Academic-Year Rollover

Creating a new academic year may clone the previous year's position structure:

1. Reuse position types and persistent organization units.
2. Create new annual position UUIDs.
3. Resolve new annual levels and class groups.
4. Copy workload and scheduling defaults for review.
5. Do not copy holders automatically unless an authorized rollover workflow explicitly confirms them.
6. Security mappings remain attached to position types, so the new holder receives the same module profiles.

## 6. Workload and Scheduling

Teacher workload for a date is derived from:

- Active `academic.teaching_assignments.weekly_hours`.
- Active held positions where `counts_as_teaching_time = TRUE`, using `positions.weekly_hours`.

No separate responsibility or workload-total table is stored.

When `activity_type_id` and weekly hours are present, timetable/export processes may create teacher-only activity rows for every active holder. The canonical position remains the source; generated timetable rows are derived.

## 7. Legacy `carrecs` Correspondence

| Legacy field | Canonical destination |
| --- | --- |
| `carrec` | Position name/code and reviewed position type |
| `hores lectives` | `organization.positions.weekly_hours` |
| `nom en horaris` | `organization.positions.activity_type_id` through an integration mapping |
| `asignado?` | One `organization.position_holders` row per resolved teacher |
| `Lectives?` | `organization.positions.counts_as_teaching_time` |
| `is_carrec` | `organization.position_types.is_structural` |

Comma-separated holders are normalized into separate rows. Unknown teachers or ambiguous position types enter review rather than being silently created.

## 8. Indexes and Security

Required indexes include:

- Unit lookup by parent, type, and active state.
- Position type lookup by stable code.
- Position lookup by academic year, type, unit, and each scope FK.
- Holder lookup by position, teacher, and effective dates.
- Exclusion constraints preventing invalid overlapping holders.

Only authorized organization administrators may modify positions or holders. Changes affecting active holders invalidate cached authorization decisions immediately and are audited.
