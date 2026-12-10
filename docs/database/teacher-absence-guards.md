# Teacher Absence and Guard Management Database Specification

Status: agreed initial specification.

## 1. Purpose

The `staff_attendance` PostgreSQL schema supports the existing Faltaré workflow and daily guard-management panel:

- Teachers communicate short-term absences.
- Affected timetable sessions and student work are recorded.
- Recoverable hours are scheduled.
- Required cover and permanent guard posts are managed by date and time slot.
- Guard teachers are proposed fairly and assignments can be edited manually.
- Assignment changes retain an append-only history.

This module does not replace medium- and long-term `teachers.leave_periods` or `teachers.substitution_assignments`. Those records determine the effective teacher; this module handles daily absence notices and guard coverage.

The design is based on the existing `attendance_form`, `control_panel`, and `admin_page` applications documented under `OldSources/AppsUsed/Professors`.

## 2. Principles

1. Teacher absence data is separate from student attendance.
2. An absence request stores its current state. Ordinary edits are captured by the general audit log rather than by versioning every form field.
3. Guard-assignment changes also create dedicated, immutable assignment events.
4. Fairness statistics restart each academic year.
5. Fairness follows the original guard-duty identity when a substitute is temporarily covering that teacher's timetable.
6. Non-class timetable activities are configurable. Their labels never determine application behaviour.
7. Manual substitutions are supported but do not send email notifications.
8. Historical absence records retain timetable snapshots because the scheduling module stores only the current timetable.
9. Counts such as affected sessions and recovery hours are derived from child rows and are not duplicated on the request.

## 3. Relationships

```mermaid
erDiagram
    ABSENCE_REASON_TYPES ||--o{ ABSENCE_REQUESTS : classifies
    PERMIT_LICENSE_TYPES o|--o{ ABSENCE_REQUESTS : specifies
    TEACHERS ||--o{ ABSENCE_REQUESTS : reports
    ABSENCE_REQUESTS ||--o{ ABSENCE_AFFECTED_SESSIONS : affects
    ABSENCE_AFFECTED_SESSIONS ||--o{ ABSENCE_SESSION_SOURCES : originated_from
    TIMETABLE_SESSIONS o|--o{ ABSENCE_SESSION_SOURCES : snapshots
    ABSENCE_REQUESTS ||--o{ RECOVERY_COMMITMENTS : schedules

    ACADEMIC_YEARS ||--o{ GUARD_ASSIGNMENTS : contains
    ABSENCE_AFFECTED_SESSIONS o|--o{ GUARD_ASSIGNMENTS : covered_by
    GUARD_POSTS o|--o{ GUARD_ASSIGNMENTS : staffed_by
    TEACHERS ||--o{ GUARD_ASSIGNMENTS : assigned_to
    GUARD_ASSIGNMENTS ||--o{ GUARD_ASSIGNMENT_EVENTS : records
```

## 4. Configurable Catalogues

### 4.1 `staff_attendance.absence_reason_types`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Editable display name |
| `processing_route` | VARCHAR(20) | No | `ordinary` or `recoverable` |
| `documentation_policy` | VARCHAR(20) | No | `not_allowed`, `optional`, or `required` |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Default `0` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Application behaviour uses `processing_route` and `documentation_policy`, not the editable name.

### 4.2 `staff_attendance.permit_license_types`

Configurable permit, licence, and ordinary-absence values used by the administrative review.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Display name |
| `is_ordinary_absence` | BOOLEAN | No | Semantic classification |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Default `0` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

### 4.3 `staff_attendance.guard_posts`

Permanent duties inserted into the guard panel independently of a teacher absence.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Display name |
| `panel_priority` | INTEGER | No | Ordering among cover rows |
| `active` | BOOLEAN | No | Default `TRUE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Initial evidence-backed posts are `CORRIDOR_LOWER` and `CORRIDOR_UPPER`. They remain configurable records, not hardcoded pseudo-identifiers.

Non-class timetable activities such as `GUARDIA` and `GUARDIA_PATI` are configured in `scheduling.activity_types`, as defined in the scheduling specification.

## 5. Operational Tables

### 5.1 `staff_attendance.absence_requests`

One short-term absence communication.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `teacher_id` | UUID | No | FK to `teachers.teachers.person_id`; absent teacher |
| `submitted_by_user_id` | UUID | No | FK to `auth.users.id` |
| `absence_date` | DATE | No | First or only absence date |
| `is_multi_day` | BOOLEAN | No | Default `FALSE` |
| `reincorporation_date` | DATE | Yes | Required for multi-day absence; first day back |
| `full_day` | BOOLEAN | Yes | Required for one-day absence |
| `starts_at` | TIME | Yes | Inclusive boundary for a partial day |
| `returns_at` | TIME | Yes | Exclusive return boundary for a partial day |
| `accompanying_teacher` | BOOLEAN | No | Default `FALSE` |
| `reason_type_id` | UUID | No | FK to `staff_attendance.absence_reason_types.id` |
| `permit_license_type_id` | UUID | Yes | FK to `staff_attendance.permit_license_types.id` |
| `confidential_context` | TEXT | Yes | Restricted explanation |
| `multi_day_student_work` | TEXT | Yes | General work for a multi-day absence |
| `supporting_file_id` | UUID | Yes | FK to `people.party_files.id`; file must belong to the teacher party |
| `status` | VARCHAR(20) | No | `pending`, `managed`, or `cancelled` |
| `managed_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `managed_at` | TIMESTAMPTZ | Yes | Management time |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest modification |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `version` | INTEGER | No | Optimistic concurrency counter; default `1` |

Rules:

- A one-day full-day request has no explicit start or return time.
- A one-day partial request requires both boundaries and `returns_at > starts_at`.
- A multi-day request requires `reincorporation_date > absence_date`; one-day time fields are null.
- Documentation follows the selected reason's policy.
- Confidential context and supporting documents require a dedicated permission and are audited when accessed.
- Marking a request as managed records the actor and time. Editing does not create an `updated` business status.

### 5.2 `staff_attendance.absence_affected_sessions`

One displayed affected item. A displayed item may aggregate several source timetable rows, matching the existing grouped panel behaviour.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `absence_request_id` | UUID | No | FK to `staff_attendance.absence_requests.id` |
| `item_index` | INTEGER | No | Positive display order within the request |
| `session_date` | DATE | No | Actual affected date |
| `time_slot_id` | UUID | No | FK to `scheduling.time_slots.id` |
| `subject_id` | UUID | Yes | Snapshot reference to `academic.subjects.id` |
| `activity_type_id` | UUID | Yes | Snapshot reference to `scheduling.activity_types.id` |
| `subject_or_activity_name_snapshot` | VARCHAR(250) | No | Historical display value |
| `groups_snapshot` | TEXT | Yes | Historical grouped display value |
| `rooms_snapshot` | TEXT | Yes | Historical classroom display value |
| `student_work` | TEXT | Yes | Work left for students |
| `no_cover_required` | BOOLEAN | No | Default derived from activity policy but editable by the teacher |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Constraints:

- Unique `(absence_request_id, item_index)`.
- At most one of `subject_id` and `activity_type_id` is present; historical snapshots remain authoritative for display.
- Non-class sessions are included only when their activity type is configured to appear in the absence panel.
- The initial cover requirement comes from whether the class session or activity type creates a cover requirement.

### 5.3 `staff_attendance.absence_session_sources`

Relates a grouped affected item to its current timetable source rows.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `affected_session_id` | UUID | No | FK to `staff_attendance.absence_affected_sessions.id` |
| `timetable_session_id` | UUID | No | FK to `scheduling.timetable_sessions.id`; `ON DELETE CASCADE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Unique `(affected_session_id, timetable_session_id)`. When the current timetable is replaced, these source links may be deleted; the affected-session snapshots remain intact.

### 5.4 `staff_attendance.recovery_commitments`

One promised recovery period for a recoverable absence.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `absence_request_id` | UUID | No | FK to `staff_attendance.absence_requests.id` |
| `item_index` | INTEGER | No | Positive display order |
| `recovery_date` | DATE | No | Recovery date |
| `time_slot_id` | UUID | Yes | FK to `scheduling.time_slots.id` |
| `starts_at` | TIME | Yes | Explicit time when no canonical slot applies |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Exactly one of `time_slot_id` and `starts_at` is populated. Recovery commitments are allowed only for reasons whose processing route is `recoverable`.

### 5.5 `staff_attendance.guard_assignments`

Current saved state for one guard-panel row.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id`; fairness boundary |
| `assignment_date` | DATE | No | Calendar date |
| `time_slot_id` | UUID | No | FK to `scheduling.time_slots.id` |
| `assignment_type` | VARCHAR(20) | No | `absence`, `post`, or `manual` |
| `affected_session_id` | UUID | Yes | FK to `staff_attendance.absence_affected_sessions.id` |
| `guard_post_id` | UUID | Yes | FK to `staff_attendance.guard_posts.id` |
| `manual_absent_teacher_id` | UUID | Yes | FK to `teachers.teachers.person_id` |
| `manual_subject_id` | UUID | Yes | FK to `academic.subjects.id` |
| `assigned_teacher_id` | UUID | Yes | FK to `teachers.teachers.person_id` |
| `assignment_state` | VARCHAR(30) | No | `assigned`, `unassigned`, or `no_cover_required` |
| `fairness_source_teacher_id` | UUID | Yes | Original owner of the guard timetable activity |
| `effective_candidate_teacher_id` | UUID | Yes | Effective teacher when the assignment was saved |
| `created_by_user_id` | UUID | No | FK to `auth.users.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest modification |
| `version` | INTEGER | No | Optimistic concurrency counter; default `1` |

Rules:

- Exactly one target applies: affected session, guard post, or the manual absent-teacher/subject pair.
- `assigned` requires `assigned_teacher_id`; the other states require it to be null.
- A real teacher can be assigned at most once for one date and time slot.
- The manually absent teacher cannot also be assigned as the guard teacher in that slot.
- Manual assignments produce no email or other notification.
- Saving one panel slot replaces its current state transactionally and creates events for every material change.
- Snapshot identity fields preserve fairness continuity when a substitute is covering the original guard-duty teacher.

### 5.6 `staff_attendance.guard_assignment_events`

Append-only history for guard assignment changes.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `guard_assignment_id` | UUID | Yes | FK to `staff_attendance.guard_assignments.id`; `ON DELETE SET NULL` |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `assignment_date` | DATE | No | Event's assignment date |
| `time_slot_id` | UUID | No | FK to `scheduling.time_slots.id` |
| `event_type` | VARCHAR(30) | No | `created`, `changed`, `swapped`, `unassigned`, `no_cover_required`, or `removed` |
| `previous_state` | JSONB | Yes | Validated before-image |
| `new_state` | JSONB | Yes | Validated after-image |
| `actor_user_id` | UUID | No | FK to `auth.users.id` |
| `occurred_at` | TIMESTAMPTZ | No | Event time |

Event rows are immutable. JSON snapshots are permitted here because they are audit evidence, not relational operational state.

## 6. Panel Construction

For a selected date and slot, the panel contains:

1. Affected class sessions requiring cover.
2. Affected non-class activities whose configured policy creates a cover requirement.
3. Active permanent guard posts.
4. Existing manual substitutions.

Rows marked `no_cover_required` remain visible but do not consume a candidate. Initial row order follows configurable panel priorities while preserving the existing default: ESO 1–4 absences, lower corridor, other absences, upper corridor.

## 7. Candidate Selection and Fairness

A teacher is eligible when:

- Their effective timetable contains an activity whose `provides_guard_candidate` flag is true for the selected weekday and slot; or
- They have a recovery commitment for the exact date and slot.

Exclude teachers who are absent in the same slot, inactive, already assigned in the slot, or otherwise unavailable. Recovery teachers are preferred even if they do not have an ordinary guard activity.

After preferred recovery candidates, order ordinary candidates by:

1. Fewest real guard substitutions in the same academic year, weekday, and time slot.
2. Oldest most-recent assignment.
3. First surname, second surname, and name.

Fairness history uses both `fairness_source_teacher_id` and `effective_candidate_teacher_id`. Therefore, assignments completed by a substitute while covering an original teacher's guard timetable remain part of that timetable identity's count when the original teacher returns. Counts restart because every query is constrained by `academic_year_id`.

Manual editing may swap teachers, preserve a formerly eligible saved teacher, or leave rows unassigned. It may never duplicate a real teacher within the same date and slot.

## 8. Transactions and Audit

- Creating or editing an absence validates its reason, dates, time boundaries, documentation policy, affected sessions, and recovery commitments in one transaction.
- Editing replaces the current affected-session and recovery collections while the general audit log records the before and after state.
- Saving a guard-panel slot locks and revalidates the current assignments, teacher availability, timetable policies, and candidate identities.
- Assignment rows and their corresponding immutable events commit together.
- A timetable refresh cannot erase historical absence or assignment snapshots.
- There is no email delivery step for manual substitutions.

## 9. Indexes

Required indexes include:

- Absence requests by teacher, date, and status.
- Affected sessions by request, date, and time slot.
- Recovery commitments by date and time slot.
- Guard assignments by academic year, date, and time slot.
- Unique assigned teacher by date and time slot when `assignment_state = 'assigned'`.
- Fairness lookup by academic year, time slot, source teacher, effective teacher, and assignment date.
- Guard events by assignment and descending event time.
- Active catalogue lookups by stable code and display order.

## 10. Security

- Teachers may create and edit requests permitted by the access policy; acting for another teacher requires an explicit capability.
- Administrative management and guard assignment require separate capabilities.
- Confidential context, documents, and permit/licence information are restricted fields.
- Access to restricted data and every mutation is audited.
- Ordinary guard-panel responses do not expose confidential absence context or supporting documents.

## 11. Open Implementation Decisions

1. Initial absence reasons and permit/licence catalogue values.
2. Exact retention policy for supporting documents and confidential context.
3. Initial activity policies for `GUARDIA`, `GUARDIA_PATI`, and every other Untis non-class code.
4. Final default panel priority values for permanent posts and affected activity categories.
