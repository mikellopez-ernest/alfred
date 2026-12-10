# Student Creation Database Specification

Status: agreed initial specification.

## 1. Purpose

Student creation belongs to the Students module. It is not a separate application domain, but it uses dedicated workflow tables in the `student_lifecycle` PostgreSQL schema.

The workflow receives a pending student and family contacts, records the intended academic placement and option-subject choices, creates the definitive records in the existing schemas, provisions external accounts, and supports safe retries when one external step fails.

Definitive data continues to belong to:

- `people.persons` and `people.students` for the student.
- `people.persons` and `people.student_relationships` for relatives and guardians.
- `academic.enrolments` for the annual level and base-class placement.
- `academic.student_subject_enrolments` for subjects, option slots, and teaching groups.
- `auth.users` and `auth.local_credentials` for student application access.
- `integration.*_mappings` and `people.external_accounts` for external systems.

The creation tables preserve the workflow and its progress; they do not replace those definitive records.

## 2. Relationships

```mermaid
erDiagram
    CREATION_REQUESTS ||--o{ CREATION_REQUEST_CONTACTS : includes
    CREATION_REQUESTS ||--o{ CREATION_REQUEST_SUBJECT_SELECTIONS : chooses
    CREATION_REQUESTS ||--o{ CREATION_PROVISIONING_STEPS : processes
    CREATION_REQUESTS o|--o| STUDENTS : creates
    CREATION_REQUEST_CONTACTS o|--o| PERSONS : resolves_to
    CREATION_REQUEST_SUBJECT_SELECTIONS }o--|| SUBJECT_OPTIONS : fills
    CREATION_REQUEST_SUBJECT_SELECTIONS }o--|| CURRICULUM_SUBJECTS : selects
    CREATION_REQUEST_SUBJECT_SELECTIONS }o--o| TEACHING_GROUPS : allocated_to
```

## 3. Tables

### 3.1 `student_lifecycle.creation_requests`

One row per student-creation request.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `official_student_id` | VARCHAR(50) | No | Requested official student identifier; stored as text |
| `given_name` | VARCHAR(120) | No | Submitted given name |
| `surname_1` | VARCHAR(120) | No | Submitted first surname |
| `surname_2` | VARCHAR(120) | Yes | Submitted second surname |
| `birth_date` | DATE | No | Required; cannot be in the future |
| `academic_year_level_id` | UUID | No | FK to `academic.academic_year_levels.id` |
| `requested_class_group_id` | UUID | Yes | FK to `academic.class_groups.id`; may remain null until placement |
| `proposed_student_email` | CITEXT | Yes | Finalized before definitive student creation |
| `comment` | TEXT | Yes | Administrative creation comment |
| `status` | VARCHAR(30) | No | Fixed workflow state |
| `created_student_id` | UUID | Yes | Unique FK to `people.students.person_id` after creation |
| `submitted_by` | UUID | No | FK to `auth.users.id` |
| `submitted_at` | TIMESTAMPTZ | No | Submission time |
| `reviewed_by` | UUID | Yes | FK to `auth.users.id` |
| `reviewed_at` | TIMESTAMPTZ | Yes | Review time |
| `completed_at` | TIMESTAMPTZ | Yes | Full workflow completion |
| `archived_at` | TIMESTAMPTZ | Yes | Administrative archive time |
| `version` | INTEGER | No | Optimistic concurrency counter; default `1` |

Fixed statuses:

- `submitted`
- `under_review`
- `ready`
- `processing`
- `partially_completed`
- `completed`
- `rejected`
- `archived`

Rules:

- `requested_class_group_id`, when present, must belong to `academic_year_level_id`.
- `proposed_student_email` is mandatory before status becomes `ready`.
- `created_student_id` is set only after the definitive person/student transaction succeeds.
- `completed` requires all mandatory provisioning steps to be completed or explicitly skipped by policy.
- `archived` and `rejected` requests cannot start new provisioning steps.
- The submitted name and birth date remain as the request snapshot even after the definitive person record is corrected later.

### 3.2 `student_lifecycle.creation_request_contacts`

Relatives or guardians entered with the request.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `creation_request_id` | UUID | No | FK to `student_lifecycle.creation_requests.id` |
| `full_name` | VARCHAR(250) | No | Submitted contact name |
| `email` | CITEXT | No | Valid normalized email |
| `phone_e164` | VARCHAR(32) | No | Normalized E.164 telephone |
| `relationship_type` | VARCHAR(30) | No | FK to the centrally managed `people.relationship_types.code` |
| `display_order` | INTEGER | No | Non-negative form order |
| `matched_person_id` | UUID | Yes | FK to an existing or newly created `people.persons.party_id` |
| `created_relationship_id` | UUID | Yes | FK to the resulting `people.student_relationships.id` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest correction |

Rules:

- Unique `(creation_request_id, display_order)`.
- Pending contact values may be corrected before processing.
- Processing first attempts an authorized match to an existing person; otherwise it creates a person.
- The definitive relationship is created only after the student exists.
- A contact row remains a request snapshot and does not become the canonical contact-method record.

### 3.3 `student_lifecycle.creation_request_subject_selections`

Stores the option subject chosen for the pending student and, when known, the annual teaching group in which it will be taught.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `creation_request_id` | UUID | No | FK to `student_lifecycle.creation_requests.id` |
| `subject_option_id` | UUID | No | FK to `academic.subject_options.id` |
| `curriculum_subject_id` | UUID | No | FK to `academic.curriculum_subjects.id` |
| `teaching_group_id` | UUID | Yes | FK to `academic.teaching_groups.id`; may be assigned later |
| `selected_by` | UUID | No | FK to `auth.users.id` |
| `selected_at` | TIMESTAMPTZ | No | Selection time |
| `updated_by` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest change |

Example:

```text
Option: ESO4_OPT_1
Curriculum subject: DIGITALITZACIO in the 4t ESO curriculum
Teaching group: Digitalització3
```

Rules:

- `(subject_option_id, curriculum_subject_id)` must exist as an active `academic.subject_option_choices` row valid for the request's academic year.
- The option and curriculum subject must belong to the request's level.
- The number of selected rows per request and option must satisfy `selection_min` and `selection_max` before the request becomes `ready`.
- A teaching group, when present, must teach the selected curriculum subject in the same academic year and compatible level.
- The teaching group must accept students from the requested base class when a class has already been selected.
- Duplicate `(creation_request_id, subject_option_id, curriculum_subject_id)` rows are rejected.
- On definitive creation, each row produces one `academic.student_subject_enrolments` row carrying the same option, curriculum subject, and teaching group.

This table replaces a generic list of selected Dinantia groups. External Dinantia group membership is derived from the canonical class group and teaching groups through `integration.class_group_mappings` and `integration.teaching_group_mappings`.

### 3.4 `student_lifecycle.creation_provisioning_steps`

Tracks each creation step independently so completed work is not repeated after a partial failure.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `creation_request_id` | UUID | No | FK to `student_lifecycle.creation_requests.id` |
| `step_code` | VARCHAR(60) | No | Fixed operation code |
| `provider_id` | UUID | Yes | FK to `integration.providers.id` for provider-specific steps |
| `status` | VARCHAR(20) | No | `pending`, `running`, `completed`, `failed`, or `skipped` |
| `attempt_count` | INTEGER | No | Non-negative; default `0` |
| `idempotency_key` | UUID | No | Unique stable key for safe retries |
| `external_identifier` | VARCHAR(250) | Yes | Created provider identifier when applicable |
| `started_at` | TIMESTAMPTZ | Yes | Latest attempt start |
| `completed_at` | TIMESTAMPTZ | Yes | Successful completion |
| `last_error` | TEXT | Yes | Restricted failure information |
| `created_at` | TIMESTAMPTZ | No | Creation timestamp |
| `updated_at` | TIMESTAMPTZ | No | Latest update timestamp |

Initial step codes:

- `create_student_record`
- `create_academic_enrolment`
- `assign_option_subjects`
- `create_local_login`
- `create_google_workspace_account`
- `create_dinantia_account`
- `assign_external_groups`
- `send_notifications`

Rules:

- Unique `(creation_request_id, step_code)`.
- The local steps `create_student_record`, `create_academic_enrolment`, `assign_option_subjects`, and `create_local_login` complete atomically inside the definitive creation transaction. If that transaction fails, none is marked completed.
- A completed step is not run again during an ordinary retry.
- External calls use the stable `idempotency_key` whenever the provider supports idempotency; otherwise the application checks existing provider state before retrying.
- `assign_option_subjects` records the successful validation and creation of the definitive `academic.student_subject_enrolments` rows from section 3.3.
- `assign_external_groups` runs only after definitive class and subject-group assignments exist and their integration mappings resolve without ambiguity.
- Errors never contain passwords, API secrets, raw tokens, or full provider authorization payloads.
- The request becomes `partially_completed` when at least one required step completed and another required step failed.

## 4. Definitive creation transaction

The local database creation path must be transactional:

1. Revalidate request identity, academic placement, contacts, and option-subject selections.
2. Reject a duplicate official student ID or definitive student email.
3. Create or match the student person and create `people.students`.
4. Create or match contact people and create `people.student_relationships`.
5. Create `academic.enrolments` with the selected annual level and base class.
6. Create `academic.student_subject_enrolments` from every option-subject selection.
7. Create the student's `auth.users` record and activation flow when required.
8. Link `created_student_id`, matched contacts, relationships, and resulting records to the request.

The transaction either commits all local definitive records or none of them. Provider provisioning occurs after this transaction and is independently retryable.

## 5. Validation summary

A request cannot become `ready` until:

- Required identity and birth-date fields are present.
- The annual level is active.
- The selected class, when present, belongs to that annual level.
- The proposed institutional email is valid and available locally.
- Every contact has a valid email, E.164 phone, and relationship type.
- Every required option slot satisfies its minimum and maximum selections.
- Every selected subject is allowed for its option and level.
- Every assigned teaching group is compatible with the selected subject, year, level, and base class.

## 6. Audit and sensitive data

- Request changes, reviews, option-subject changes, retries, rejection, archive, and completion record the acting authenticated user.
- Provisioning errors are restricted administrative data.
- Passwords are never stored in creation tables. Local credentials follow `authentication.md`.
- External credentials and secrets remain outside PostgreSQL business tables.
