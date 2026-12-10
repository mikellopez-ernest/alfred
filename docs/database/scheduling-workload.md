# Timetables and Teaching Workload Database Specification

Status: agreed initial specification.

## 1. Purpose

The `scheduling` PostgreSQL schema stores the school's current timetable imported from Untis GPU001. It supports fast timetable views for teachers, groups, classrooms, and students.

Teaching workload remains part of the `academic` schema. It is calculated from teaching assignments and other assigned responsibilities; it is not copied into a separate summary table.

## 2. Scope and Principles

1. GPU001 is the timetable source.
2. The database stores only the current imported timetable. Repeated imports replace the previous current state; more than one hundred imports per year do not create timetable history.
3. Keep the current raw GPU001 rows as import evidence and a normalized current timetable for application queries.
4. Untis codes resolve through explicit `integration` mappings before they become canonical references.
5. Student timetables are derived from their active base-class and subject-group memberships, including optional subjects.
6. The timetable retains the original teacher. A substitute's effective timetable is resolved dynamically for the requested date.
7. Teacher workload is derived from canonical academic records. Do not store redundant totals.
8. PostgreSQL indexes and set-based queries are the first performance strategy. A separate cache is not initially required.

## 3. Relationships

```mermaid
erDiagram
    TIME_SLOTS ||--o{ TIMETABLE_SESSIONS : schedules
    ROOMS ||--o{ TIMETABLE_SESSIONS : hosts
    TEACHING_GROUPS o|--o{ TIMETABLE_SESSIONS : receives
    ACTIVITY_TYPES o|--o{ TIMETABLE_SESSIONS : classifies
    TIMETABLE_SESSIONS ||--o{ SESSION_TEACHERS : staffed_by
    TEACHERS ||--o{ SESSION_TEACHERS : owns
    TEACHING_ASSIGNMENTS o|--o{ SESSION_TEACHERS : explains
    UNTIS_GPU001_ROWS o|--o{ SESSION_TEACHERS : originated_from

    TEACHERS ||--o{ TEACHING_ASSIGNMENTS : teaches
    TEACHERS ||--o{ POSITION_HOLDERS : occupies
    POSITIONS ||--o{ POSITION_HOLDERS : held_as
```

`TEACHING_GROUPS` and `TEACHING_ASSIGNMENTS` belong to `academic`. `POSITIONS` and `POSITION_HOLDERS` belong to `organization`. `TEACHERS` belongs to `teachers`.

## 4. Tables

### 4.1 `scheduling.time_slots`

Canonical weekly teaching periods.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(40) | No | Unique stable code |
| `name` | VARCHAR(80) | No | Display label |
| `starts_at` | TIME | No | Start time |
| `ends_at` | TIME | No | End time |
| `display_order` | INTEGER | No | Interface order |
| `active` | BOOLEAN | No | Default `TRUE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

`ends_at` must be later than `starts_at`. Overlapping active slots require explicit administrative validation.

### 4.2 `scheduling.rooms`

Canonical classrooms and other schedulable spaces.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique canonical code |
| `name` | VARCHAR(120) | No | Display name |
| `location` | VARCHAR(200) | Yes | Building, floor, or description |
| `capacity` | SMALLINT | Yes | Non-negative capacity |
| `active` | BOOLEAN | No | Default `TRUE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

External Untis room codes map to these records through `integration.room_mappings`.

### 4.3 `scheduling.untis_gpu001_rows`

Current raw rows from the latest accepted GPU001 import. This is not a historical import log.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `source_line_number` | INTEGER | No | Original row number |
| `untis_activity_id` | VARCHAR(120) | Yes | Activity identifier when supplied |
| `group_code` | VARCHAR(120) | Yes | Raw Untis group code |
| `teacher_code` | VARCHAR(120) | Yes | Raw Untis teacher code |
| `subject_code` | VARCHAR(120) | Yes | Raw Untis subject code |
| `room_code` | VARCHAR(120) | Yes | Raw Untis room code |
| `weekday` | SMALLINT | No | ISO weekday, `1` to `7` |
| `slot_number` | SMALLINT | No | Raw Untis period number |
| `loaded_at` | TIMESTAMPTZ | No | Time of the accepted import |

The importer may retain additional GPU001 columns if the real export contains them, but the canonical timetable must not depend on undocumented positional assumptions.

### 4.4 `scheduling.activity_types`

Configurable catalogue for non-class timetable activities such as `GUARDIA`, `GUARDIA_PATI`, responsibilities, meetings, and family-tutoring periods.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable canonical code |
| `name` | VARCHAR(160) | No | Editable display name |
| `show_in_teacher_absence_panel` | BOOLEAN | No | Include when the teacher selects affected timetable items |
| `creates_cover_requirement` | BOOLEAN | No | An absent teacher creates a cover row for this activity |
| `provides_guard_candidate` | BOOLEAN | No | The effective teacher is eligible to cover another row during this activity |
| `display_order` | INTEGER | No | Interface ordering |
| `active` | BOOLEAN | No | Default `TRUE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

These flags are independent. Application behaviour never depends on labels such as “GUARDIA”.

### 4.5 `scheduling.timetable_sessions`

One recurring weekly item in the current timetable.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `untis_activity_id` | VARCHAR(120) | Yes | Current external activity key |
| `teaching_group_id` | UUID | Yes | FK to `academic.teaching_groups.id` |
| `activity_type_id` | UUID | Yes | FK to `scheduling.activity_types.id` for a non-class activity |
| `weekday` | SMALLINT | No | ISO weekday, `1` to `7` |
| `time_slot_id` | UUID | No | FK to `scheduling.time_slots.id` |
| `room_id` | UUID | Yes | FK to `scheduling.rooms.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Rules:

- Exactly one of `teaching_group_id` and `activity_type_id` is populated.
- Class sessions use a teaching group; non-class sessions use a configured activity type.
- The import rejects ambiguous group, subject, teacher, room, or time-slot mappings rather than creating duplicate canonical entities.
- The natural import identity must prevent duplicate current sessions while permitting legitimate parallel teachers or rooms.

### 4.6 `scheduling.session_teachers`

Links the original timetable owner or owners to a session.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `session_id` | UUID | No | FK to `scheduling.timetable_sessions.id` |
| `teacher_id` | UUID | No | FK to `teachers.teachers.person_id`; original timetable teacher |
| `teaching_assignment_id` | UUID | Yes | FK to `academic.teaching_assignments.id` |
| `source_gpu001_row_id` | UUID | Yes | FK to `scheduling.untis_gpu001_rows.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Unique `(session_id, teacher_id)`. Multiple rows support co-teaching without duplicating the timetable session.

## 5. GPU001 Import

Each import is processed as one transaction:

1. Load the file into a temporary staging structure.
2. Validate file shape, weekdays, periods, and duplicate rows.
3. Resolve Untis teachers, subjects, groups, non-class activities, and rooms through `integration` mappings.
4. Report every missing or ambiguous mapping and stop before replacing the current timetable.
5. Replace `untis_gpu001_rows` with the accepted current rows.
6. Merge the normalized sessions and teacher links. Preserve a session UUID when its canonical identity is unchanged, and remove sessions no longer present.
7. Commit only when the complete current timetable is valid.

Operational records that optionally refer to a current timetable session, such as attendance registers, use `ON DELETE SET NULL` and retain their own date/time snapshot. A future timetable import must never delete historical attendance or guard records.

## 6. Timetable Views

### Teacher timetable

Read `session_teachers` and `timetable_sessions` for the original teacher. For a requested calendar date, join active `teachers.leave_periods` and `teachers.substitution_assignments` to determine the effective teacher.

The API may return both:

- `original_teacher`: owner recorded by Untis.
- `effective_teacher`: substitute on the requested date, otherwise the original teacher.

This avoids rewriting every session when a substitution starts or ends. It assumes the existing substitution assignment covers the teacher's complete timetable for its date range. Partial substitutions would require a separately agreed scope model.

### Group and classroom timetables

- Group timetable: filter by `teaching_group_id`.
- Base-class timetable: resolve the class through `academic.teaching_group_class_groups`.
- Classroom timetable: filter by `room_id`.

### Student timetable

For the requested date:

1. Find the student's active `academic.enrolment`.
2. Obtain active `academic.student_subject_enrolments` and their teaching groups.
3. Include sessions for those teaching groups.
4. Resolve effective teachers for the date.

Optional subjects require no timetable-specific copy: selecting an option creates the corresponding student-subject enrolment, which makes the correct teaching-group sessions appear automatically.

## 7. Teaching Workload

Teaching workload is owned by the Academic module and calculated for an academic year:

- Direct teaching hours come from active `academic.teaching_assignments.weekly_hours`.
- Coordination, tutoring, management, and other assigned time come from positions actively held in `organization.position_holders`.
- `organization.positions.weekly_hours` and `counts_as_teaching_time` control their contribution to the displayed total.

The API returns the components and the calculated total. No `workload_totals`, timetable-history, or guard-load summary table is stored. Guard duty actually performed belongs to the future guard/absence module, not to planned academic workload.

## 8. Performance and Indexes

Required indexes include:

- `timetable_sessions(teaching_group_id, weekday, time_slot_id)`.
- `timetable_sessions(room_id, weekday, time_slot_id)`.
- `timetable_sessions(weekday, time_slot_id)`.
- `timetable_sessions(activity_type_id, weekday, time_slot_id)`.
- `session_teachers(teacher_id, session_id)`.
- `session_teachers(teaching_assignment_id, session_id)`.
- Current raw-row lookups by each Untis external code.
- Date-range indexes for teacher leave and substitution assignments.
- Existing academic indexes for active enrolments and student subject-group membership.

FastAPI must load each timetable with set-based joins, not one query per session. A normal daily or weekly teacher/student timetable is expected to be fast in PostgreSQL with these indexes. Redis or a materialized view should be added only if measured production traffic demonstrates a need; invalidation would otherwise add unnecessary complexity.

## 9. Security and Audit

- Teachers may view schedules permitted by their role; student schedules follow student-data access rules.
- Timetable import requires an administrative capability.
- Failed imports expose validation errors but never provider secrets.
- The accepted import time and acting user are recorded in the audit log.
- Raw GPU001 rows contain scheduling identifiers only and must not become a place for personal or sensitive notes.

## 10. Open Implementation Decisions

1. Exact GPU001 column layout and any additional retained raw fields.
2. Initial time-slot catalogue and how Untis period numbers map to it.
3. Canonical identity rule for Untis activities that lack a stable activity identifier.
4. Whether legitimate sessions can occupy multiple rooms and therefore require a future `session_rooms` join table.
5. Whether the school ever needs partial-teacher substitutions rather than complete timetable substitution.
6. Initial behaviour flags for every non-class Untis activity.
