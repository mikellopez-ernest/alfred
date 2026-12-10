# Coexistence and Disciplinary Management Database Specification

Status: agreed initial specification.

## 1. Purpose

The `coexistence` PostgreSQL schema supports the behaviour-management applications already used by the school:

- Positive and negative incidents with signed points.
- Annual and academic-period point summaries.
- Student review meetings.
- One restorative or disciplinary measure per meeting.
- Tuesday study-group sessions.
- Team 3R sessions and outcomes.
- Direct or meeting-generated expulsions.
- Generated expulsion documents and notification delivery.

The design is based on the existing incident-points, meeting, Tuesday-session, Team 3R, and expulsion applications in `OldSources/AppsUsed/Convivencia`.

## 2. Principles

1. Every student starts each academic year with zero coexistence points.
2. The signed point value stored on an incident is authoritative. Changing an incident type's default never rewrites history.
3. Point totals are calculated from non-voided incidents and are never stored as mutable balances.
4. Incidents may be imported from Dinantia or created manually in A.L.F.R.E.D.
5. Dinantia imports use an external stable identity so repeated synchronization cannot duplicate incidents.
6. An imported family message is retained but is never sent again by A.L.F.R.E.D.
7. Internal notes are restricted and never mixed into family-visible content.
8. A review meeting assigns at most one measure.
9. Measures and their individual sessions are cancelled rather than physically deleted.
10. Tuesday and Team 3R dates support more than one student. Capacity is configuration, not a uniqueness constraint on the date.
11. Academic term boundaries use shared `academic.calendar_periods`; coexistence does not maintain a duplicate calendar.
12. Expulsion master documents, generated documents, and delivery results are retained.

## 3. Relationships

```mermaid
erDiagram
    ACADEMIC_YEARS ||--o{ INCIDENTS : contains
    CALENDAR_PERIODS ||--o{ REVIEW_MEETINGS : contextualizes
    INCIDENT_TYPES ||--o{ INCIDENTS : classifies
    STUDENTS ||--o{ INCIDENTS : receives
    TEACHERS ||--o{ INCIDENTS : reports

    STUDENTS ||--o{ REVIEW_MEETINGS : reviewed_in
    REVIEW_MEETINGS o|--o| STUDENT_MEASURES : assigns
    MEASURE_TYPES ||--o{ STUDENT_MEASURES : classifies
    STUDENTS ||--o{ STUDENT_MEASURES : receives

    STUDENT_MEASURES ||--o{ MEASURE_SESSIONS : schedules
    MEASURE_OUTCOME_TYPES o|--o{ MEASURE_SESSIONS : concludes_as
    MEASURE_TYPES ||--o{ MEASURE_SCHEDULE_RULES : schedules_by
    MEASURE_SCHEDULE_RULES ||--o{ MEASURE_SCHEDULE_RULE_TEACHERS : staffs_by_default
    MEASURE_TYPES ||--o{ SESSION_STAFFING : staffs

    STUDENT_MEASURES ||--o| EXPULSIONS : specializes
    EXPULSION_DOCUMENT_TEMPLATES ||--o{ EXPULSIONS : generates
    EXPULSIONS ||--o{ EXPULSION_NOTIFICATION_DELIVERIES : notifies
```

## 4. Configurable Catalogues

### 4.1 `coexistence.incident_types`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Editable display name |
| `category` | VARCHAR(20) | No | `positive`, `negative`, `compensatory`, or `neutral` |
| `default_points` | NUMERIC(8,2) | No | Proposed signed value for new incidents |
| `family_message_expected` | BOOLEAN | No | Whether entry normally includes a family-visible message |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Default `0` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

The category supports filtering and validation. Calculations always use `incidents.points`, not the category or current default.

### 4.2 `coexistence.measure_types`

Configurable restorative and disciplinary measures.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(200) | No | Display name |
| `requires_sessions` | BOOLEAN | No | Measure is fulfilled through dated sessions |
| `requires_expulsion_record` | BOOLEAN | No | Measure requires an `expulsions` child |
| `supports_outcomes` | BOOLEAN | No | Sessions may select configured outcomes |
| `default_session_capacity` | SMALLINT | Yes | Positive capacity; null means no configured limit |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Default `0` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Initial evidence-backed types include `EXPULSION`, `TUESDAY_STUDY`, and `TEAM_3R`. Behaviour uses capability fields, never labels.

### 4.3 `coexistence.measure_outcome_types`

Configurable outcomes available to one measure type.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `measure_type_id` | UUID | No | FK to `coexistence.measure_types.id` |
| `code` | VARCHAR(80) | No | Stable within the measure type |
| `name` | VARCHAR(200) | No | Display label |
| `outcome_category` | VARCHAR(30) | No | Stable semantic category |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Default `0` |

Unique `(measure_type_id, code)`. Initial Team 3R outcomes include successful completion and absent/unsuccessful.

## 5. Incidents

### 5.1 `coexistence.incidents`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `student_id` | UUID | No | FK to `people.students.person_id` |
| `incident_type_id` | UUID | No | FK to `coexistence.incident_types.id` |
| `origin` | VARCHAR(20) | No | `dinantia_import` or `manual` |
| `teaching_group_id` | UUID | Yes | FK to `academic.teaching_groups.id` |
| `subject_id` | UUID | Yes | FK to `academic.subjects.id` |
| `points` | NUMERIC(8,2) | No | Actual signed point value |
| `occurred_at` | TIMESTAMPTZ | No | Incident date and time |
| `reported_by_teacher_id` | UUID | No | FK to `teachers.teachers.person_id` |
| `family_message` | TEXT | Yes | Family-visible message |
| `family_message_already_sent` | BOOLEAN | No | True for imported Dinantia messages; prevents resend |
| `internal_note` | TEXT | Yes | Restricted staff-only note |
| `created_by_principal_id` | UUID | No | FK to `security.principals.id`; human user or integration service |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `voided_at` | TIMESTAMPTZ | Yes | Cancellation time |
| `voided_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `void_reason` | TEXT | Yes | Required when voided |
| `version` | INTEGER | No | Optimistic concurrency counter; default `1` |

Rules:

- The academic year must contain `occurred_at`.
- Imported students, teachers, subjects, and groups resolve through explicit integration mappings.
- An unresolved or ambiguous mapping stops the import row for review; it does not create a duplicate canonical record.
- `family_message_already_sent = TRUE` prevents A.L.F.R.E.D. from notifying the family again.
- A voided incident remains visible to authorized historical views but contributes zero to calculated totals.
- Manual family-notification delivery is outside this initial schema until that workflow is explicitly defined.

### 5.2 Point calculation

For a student and academic year:

```text
points = SUM(incidents.points WHERE voided_at IS NULL)
```

For a shared academic calendar period, additionally restrict `occurred_at` to the inclusive `academic.calendar_periods.starts_on` and `ends_on` dates.

No current-balance, term-balance, or student-points cache table is stored initially.

## 6. Meetings and Measures

### 6.1 `coexistence.review_meetings`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `calendar_period_id` | UUID | Yes | FK to `academic.calendar_periods.id` |
| `student_id` | UUID | No | FK to `people.students.person_id` |
| `meeting_date` | DATE | No | Review date |
| `points_snapshot` | NUMERIC(8,2) | No | Total shown when the meeting was saved |
| `internal_comment` | TEXT | Yes | Restricted staff-facing comment |
| `status` | VARCHAR(20) | No | `active` or `cancelled` |
| `cancelled_at` | TIMESTAMPTZ | Yes | Cancellation time |
| `cancelled_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `cancellation_reason` | TEXT | Yes | Required when cancelled |
| `created_by_user_id` | UUID | No | FK to `auth.users.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `version` | INTEGER | No | Optimistic concurrency counter |

The snapshot records what participants reviewed. It does not replace recalculation from current non-voided incidents.

### 6.2 `coexistence.student_measures`

Common parent for every assigned measure.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `student_id` | UUID | No | FK to `people.students.person_id` |
| `measure_type_id` | UUID | No | FK to `coexistence.measure_types.id` |
| `review_meeting_id` | UUID | Yes | FK to `coexistence.review_meetings.id`; unique when present |
| `assigned_on` | DATE | No | Assignment date |
| `internal_comment` | TEXT | Yes | Staff-only context |
| `status` | VARCHAR(20) | No | `planned`, `active`, `completed`, or `cancelled` |
| `cancelled_at` | TIMESTAMPTZ | Yes | Cancellation time |
| `cancelled_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `cancellation_reason` | TEXT | Yes | Required when cancelled |
| `created_by_user_id` | UUID | No | FK to `auth.users.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `version` | INTEGER | No | Optimistic concurrency counter |

The unique nullable `review_meeting_id` enforces zero or one measure per meeting. Direct expulsions have no review meeting.

Cancelling a meeting does not silently erase its measure. The operation must explicitly cancel the linked measure and future sessions in the same authorized transaction or leave them active with an explicit confirmation.

## 7. Scheduled Measures

### 7.1 `coexistence.measure_schedule_rules`

Annual default schedule for a measure type.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `measure_type_id` | UUID | No | FK to `coexistence.measure_types.id` |
| `weekday` | SMALLINT | No | ISO weekday, `1` to `7` |
| `capacity` | SMALLINT | Yes | Positive maximum students; null means unlimited |
| `active` | BOOLEAN | No | Default `TRUE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Multiple weekdays may be configured for one measure. No uniqueness rule limits a date to one student.

### 7.2 `coexistence.measure_schedule_rule_teachers`

Default responsible teachers for an annual schedule rule.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `schedule_rule_id` | UUID | No | FK to `coexistence.measure_schedule_rules.id` |
| `teacher_id` | UUID | No | FK to `teachers.teachers.person_id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Unique `(schedule_rule_id, teacher_id)`.

### 7.3 `coexistence.measure_sessions`

One student's attendance at one dated measure session.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `student_measure_id` | UUID | No | FK to `coexistence.student_measures.id` |
| `session_date` | DATE | No | Session date |
| `comment` | TEXT | Yes | Editable session follow-up |
| `outcome_type_id` | UUID | Yes | FK to `coexistence.measure_outcome_types.id` |
| `outcome_recorded_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `outcome_recorded_at` | TIMESTAMPTZ | Yes | Outcome time |
| `status` | VARCHAR(20) | No | `scheduled`, `completed`, or `cancelled` |
| `cancelled_at` | TIMESTAMPTZ | Yes | Cancellation time |
| `cancelled_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `cancellation_reason` | TEXT | Yes | Required when cancelled |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `updated_by_user_id` | UUID | No | FK to `auth.users.id` |
| `version` | INTEGER | No | Optimistic concurrency counter |

Rules:

- Unique `(student_measure_id, session_date)`.
- The outcome must belong to the parent measure's type.
- Multiple students may have sessions on the same date.
- Capacity is validated against active, non-cancelled sessions for the applicable rule.
- Moving a session updates its date and retains its identity and audit history.
- Cancelling one session never cancels the student's other sessions.

### 7.4 `coexistence.session_staffing`

Actual teachers assigned to operate one measure type on a date.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `measure_type_id` | UUID | No | FK to `coexistence.measure_types.id` |
| `session_date` | DATE | No | Actual date |
| `teacher_id` | UUID | No | FK to `teachers.teachers.person_id` |
| `notes` | TEXT | Yes | Staffing note |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Unique `(measure_type_id, session_date, teacher_id)`. Actual staffing can differ from the annual weekday defaults without changing student session rows.

## 8. Expulsions and Documents

### 8.1 `coexistence.expulsion_document_templates`

Stores the master-document configuration. The master document itself remains in the configured document provider and is never edited by the generation process.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `academic_year_id` | UUID | Yes | Optional annual scope |
| `code` | VARCHAR(80) | No | Stable template code |
| `name` | VARCHAR(200) | No | Display name |
| `storage_provider` | VARCHAR(40) | No | Initially `GOOGLE_DRIVE` |
| `master_document_external_id` | VARCHAR(500) | No | Provider document identifier |
| `destination_folder_external_id` | VARCHAR(500) | No | Provider destination folder |
| `version_number` | INTEGER | No | Positive template version |
| `valid_from` | DATE | Yes | Effective start |
| `valid_until` | DATE | Yes | Effective end |
| `active` | BOOLEAN | No | Available for new expulsions |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Unique `(code, version_number)`. Replacing a master creates a new template version so historical expulsions retain the template reference used.

### 8.2 `coexistence.expulsion_document_creator_roles`

Configurable “Com a” values available for one template.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `template_id` | UUID | No | FK to `coexistence.expulsion_document_templates.id` |
| `code` | VARCHAR(80) | No | Stable code |
| `label` | VARCHAR(200) | No | Text inserted into the document |
| `active` | BOOLEAN | No | Default `TRUE` |
| `display_order` | INTEGER | No | Interface order |

### 8.3 `coexistence.expulsion_template_recipients`

Configured notification recipients for a template.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `template_id` | UUID | No | FK to `coexistence.expulsion_document_templates.id` |
| `recipient_email` | VARCHAR(320) | No | Valid normalized email |
| `active` | BOOLEAN | No | Default `TRUE` |

### 8.4 `coexistence.expulsions`

Specialized one-to-one child of a student measure.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `student_measure_id` | UUID | No | Unique FK to `coexistence.student_measures.id` |
| `template_id` | UUID | No | FK to exact `coexistence.expulsion_document_templates.id` |
| `document_creator_name` | VARCHAR(200) | No | Person shown as signer/creator |
| `document_creator_role_id` | UUID | No | FK to `coexistence.expulsion_document_creator_roles.id` |
| `class_group_id` | UUID | Yes | FK to `academic.class_groups.id` at creation time |
| `class_name_snapshot` | VARCHAR(160) | No | Class text inserted into the generated document |
| `starts_on` | DATE | No | First day out of school |
| `returns_on` | DATE | No | First day back |
| `incident_description` | TEXT | No | Text inserted in the document |
| `generated_file_id` | UUID | Yes | FK to `people.party_files.id`; must belong to the student party |
| `generated_document_external_id` | VARCHAR(500) | Yes | Provider object identifier |
| `generated_document_url` | TEXT | Yes | Authorized editor/open link when retained |
| `generation_status` | VARCHAR(20) | No | `pending`, `generated`, or `failed` |
| `generation_error` | TEXT | Yes | Restricted latest error |
| `generated_at` | TIMESTAMPTZ | Yes | Successful generation time |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Rules:

- The parent measure type must require an expulsion record.
- `returns_on > starts_on`.
- Direct creation uses a parent measure with null `review_meeting_id`.
- Document generation copies the exact master template; it never edits the master.
- External document generation is retryable. A failure leaves a visible `failed` record rather than pretending the expulsion completed.
- The generated document is retained and protected as student information.

### 8.5 `coexistence.expulsion_notification_deliveries`

One delivery record per generated-document recipient.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `expulsion_id` | UUID | No | FK to `coexistence.expulsions.id` |
| `recipient_email` | VARCHAR(320) | No | Recipient snapshot |
| `status` | VARCHAR(20) | No | `pending`, `sent`, or `failed` |
| `attempt_count` | INTEGER | No | Default `0` |
| `last_attempt_at` | TIMESTAMPTZ | Yes | Latest attempt |
| `sent_at` | TIMESTAMPTZ | Yes | Successful delivery |
| `last_error` | TEXT | Yes | Restricted latest error |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Unique `(expulsion_id, recipient_email)`. Delivery retries never generate a second expulsion document.

## 9. Cancellation and Lifecycle Rules

- Incidents are voided, not deleted.
- Meetings, measures, and sessions use explicit cancellation fields and reasons.
- Cancelling a measure cancels its future scheduled sessions transactionally; completed sessions remain completed historical evidence.
- Cancelling one session leaves the parent measure and its other sessions unchanged.
- Expulsion cancellation retains its document and delivery history.
- Catalogue values referenced by historical records are deactivated, never deleted.
- Elevated correction tools may repair erroneous records, but every correction is audited.

## 10. Dinantia Synchronization

1. Read the Dinantia incident/tracking feed.
2. Resolve the student, reporting teacher, subject, and group through integration mappings.
3. Resolve the configured incident type.
4. Locate the external incident through `integration.incident_mappings`.
5. Insert a new incident and mapping only when no mapping exists.
6. Reconcile permitted provider corrections without resending the stored family message.
7. Send unresolved or ambiguous rows to integration review rather than silently duplicating data.

Manual A.L.F.R.E.D. incidents have `origin = 'manual'` and no Dinantia incident mapping.

## 11. Indexes and Constraints

Required indexes include:

- Incidents by academic year, student, occurrence time, type, and voided state.
- Point-report index on `(academic_year_id, student_id, occurred_at)` where `voided_at IS NULL`.
- Meetings by student, academic year, and descending meeting date.
- Unique measure by non-null review meeting.
- Measures by student, type, status, and academic year.
- Sessions by measure, date, status, and outcome.
- Capacity lookup by measure type and session date.
- Staffing by measure type, date, and teacher.
- Expulsions by student measure, start date, return date, and generation status.
- Notification deliveries by status and attempt time.
- Active catalogue lookup by stable code and display order.

Cross-table validation ensures that academic years, calendar periods, students, measure types, outcomes, templates, and creator roles agree.

## 12. Security and Audit

- Family messages may appear in authorized family-facing views; internal notes never do.
- Incident notes, meeting comments, measures, outcomes, expulsions, documents, and delivery errors require role-based capabilities.
- Generated document links are not public application data and must be returned only after authorization.
- Document-provider credentials and email credentials are stored outside these tables.
- Sensitive reads and every mutation are audited.
- Dinantia synchronization runs as an identified service principal.

## 13. Open Implementation Decisions

1. Initial incident-type catalogue, default points, and family-message expectations.
2. Initial measure-type capabilities, capacities, weekdays, outcome values, and responsible teachers.
3. Exact Dinantia tracking identifier and correction semantics exposed by the production API/export.
4. Expulsion template placeholders, initial recipients, creator-role values, and document retention period.
5. Permissions for creating manual incidents, voiding incidents, assigning measures, recording outcomes, and generating expulsions.
