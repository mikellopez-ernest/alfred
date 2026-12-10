# Student Attendance Database Specification

Status: agreed initial specification.

## 1. Purpose

Student attendance belongs to the Students module. The `attendance` PostgreSQL schema stores actual attendance sessions and each student's current status in those sessions.

It covers:

- Absence without justification.
- Justified absence.
- Late arrival.
- Student, group, level, month, and academic-year summaries.
- Synchronization from Dinantia through the integration layer.

It does not cover teacher absence or guard assignments.

## 2. Principles

1. Store the underlying attendance sessions and student entries, not monthly cache rows.
2. Monthly and annual totals are derived from sessions and entries.
3. One student has at most one current attendance status in one session.
4. Provider student, teacher, and group identifiers are resolved through the explicit integration mappings.
5. Provider data never replaces canonical A.L.F.R.E.D. student, teacher, or group IDs.
6. The supported semantic statuses are `absent`, `justified`, and `late`.
7. Null means no attendance incident was recorded for that student; it is not another status.

## 3. Relationships

```mermaid
erDiagram
    PROVIDERS ||--o{ SESSIONS : supplies
    TEACHERS ||--o{ SESSIONS : registers
    TIMETABLE_SESSIONS o|--o{ SESSIONS : may_match
    SESSIONS ||--o{ SESSION_GROUPS : applies_to
    CLASS_GROUPS o|--o{ SESSION_GROUPS : may_identify
    TEACHING_GROUPS o|--o{ SESSION_GROUPS : may_identify
    SESSIONS ||--o{ ENTRIES : contains
    STUDENTS ||--o{ ENTRIES : receives
```

## 4. Tables

### 4.1 `attendance.sessions`

One attendance register for one date and teaching time.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `provider_id` | UUID | No | FK to `integration.providers.id` |
| `external_session_id` | VARCHAR(250) | No | Stable provider attendance identifier |
| `registered_by_teacher_id` | UUID | Yes | FK to `teachers.teachers.person_id` |
| `occurred_at` | TIMESTAMPTZ | No | Date and time of the attendance session |
| `timetable_session_id` | UUID | Yes | Optional FK to `scheduling.timetable_sessions.id`; `ON DELETE SET NULL` |
| `created_at` | TIMESTAMPTZ | No | First local creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest local update time |
| `last_synchronized_at` | TIMESTAMPTZ | No | Latest successful provider synchronization |

Constraints and rules:

- Unique `(provider_id, external_session_id)`.
- The provider's top-level account identifies the registering teacher, not the student.
- A teacher mapping is used when the provider supplies a teacher identifier.
- `timetable_session_id` is optional because a provider register may not resolve uniquely to a timetable row.
- Attendance retains its own occurrence time, so replacing the current timetable never deletes or rewrites historical attendance.

### 4.2 `attendance.session_groups`

Links an attendance session to the canonical group or groups involved.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `session_id` | UUID | No | FK to `attendance.sessions.id` |
| `class_group_id` | UUID | Yes | FK to `academic.class_groups.id` |
| `teaching_group_id` | UUID | Yes | FK to `academic.teaching_groups.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Constraints and rules:

- Exactly one of `class_group_id` or `teaching_group_id` is populated.
- A session may link to more than one group.
- Unique `(session_id, class_group_id)` when a class group is present.
- Unique `(session_id, teaching_group_id)` when a teaching group is present.
- External group identifiers resolve through `integration.class_group_mappings` or `integration.teaching_group_mappings`.

### 4.3 `attendance.entries`

Stores one student's attendance status in one session.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `session_id` | UUID | No | FK to `attendance.sessions.id` |
| `student_id` | UUID | No | FK to `people.students.person_id` |
| `status` | VARCHAR(20) | No | `absent`, `justified`, or `late` |
| `created_at` | TIMESTAMPTZ | No | First local creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest status update |

Constraints and rules:

- Unique `(session_id, student_id)`.
- The student must belong to at least one group represented by the session on the session date, unless an authorized exceptional correction is recorded by the integration process.
- Provider student IDs resolve through `integration.student_mappings`.
- A synchronization may change the current status, for example from `absent` to `justified`.

## 5. Derived summaries

No monthly summary or attendance-cache table is stored.

Student summaries:

- Group entries by student and calendar month.
- Count `absent`, `justified`, and `late` separately.
- The unique session/student constraint prevents duplicate status counting.

Level teaching-hour summaries:

- Resolve session groups to their academic-year level.
- Count sessions that contain at least one attendance entry.
- Deduplicate by level and normalized session date/time.
- Parallel groups at the same level, date, and time count as one level-wide registered teaching slot, matching the existing application.

These totals represent registered attendance sessions, not theoretical timetable duration.

## 6. Synchronization rules

1. Read provider sessions.
2. Resolve the provider, registering teacher, groups, and students through integration mappings.
3. Upsert `attendance.sessions` by provider and external session ID.
4. Replace or reconcile the session's group links.
5. Upsert each `attendance.entries` row by session and student.
6. Apply provider corrections to the current status and update synchronization timestamps.

The supplied Dinantia integration documents newest-first pagination but no reliable modification cursor or supported server-side student/date/group filters. Synchronization must therefore use an overlap or reconciliation strategy so later justification of an older absence is not missed. Undocumented filters are not relied upon.

## 7. Indexes and access

Required indexes include:

- Session lookup by provider and external session ID.
- Session lookup by occurrence time.
- Session-group lookup by class group and teaching group.
- Entry lookup by student and session.
- Entry reporting index by student, status, and session.

Attendance information is visible only to users authorized for the student or relevant academic group. Provider identifiers and synchronization diagnostics are not exposed in ordinary student-profile responses.
