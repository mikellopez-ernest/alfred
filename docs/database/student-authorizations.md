# Student Authorizations Database Specification

Status: agreed initial specification.

## 1. Purpose

Family and student authorizations belong to the Students module. The `student_services` PostgreSQL schema stores the authorization answers, authenticated acceptances, and authorized pickup people.

Users are already authenticated:

- Parents and students use their A.L.F.R.E.D. account.
- Teachers and internal staff use Google authentication.

The authorization structure therefore contains no invitation, email-verification, launcher-session, or access-token table. The authenticated `auth.users.id` identifies who submitted and accepted the authorization.

## 2. Principles

1. One current authorization may exist per student and academic year.
2. Authorization answers are stored as explicit typed columns, not an unvalidated JSON form response.
3. A null authorization value means the question was not applicable or has not yet been answered; it is different from `FALSE`.
4. People and relationships already known to A.L.F.R.E.D. are referenced through the people schema.
5. Authentication replaces handwritten or hidden signature fields.
6. A submitted authorization is immutable.
7. Correcting a submitted authorization invalidates it and creates a new draft, preserving the former submitted record.
8. Health and medication text is encrypted and follows the audited-decryption policy in `people-parties.md`.
9. No raw password, authentication token, or provider credential is stored in this schema.

## 3. Relationships

```mermaid
erDiagram
    STUDENTS ||--o{ AUTHORIZATIONS : receives
    ACADEMIC_YEARS ||--o{ AUTHORIZATIONS : governs
    AUTHORIZATIONS ||--o{ AUTHORIZATION_ACCEPTANCES : accepted_by
    USERS ||--o{ AUTHORIZATION_ACCEPTANCES : gives
    AUTHORIZATIONS ||--o{ AUTHORIZED_PICKUP_PEOPLE : permits
    PERSONS o|--o{ AUTHORIZED_PICKUP_PEOPLE : may_identify
```

## 4. Tables

### 4.1 `student_services.authorizations`

Stores one draft, submitted, or invalidated authorization response.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `student_id` | UUID | No | FK to `people.students.person_id` |
| `academic_year_id` | UUID | No | FK to `academic.academic_years.id` |
| `status` | VARCHAR(20) | No | `draft`, `submitted`, or `invalidated` |
| `leave_school_alone` | BOOLEAN | Yes | Authorization to leave alone outside teaching hours |
| `leave_during_recess` | BOOLEAN | Yes | Authorization to leave during recess when applicable |
| `unforeseen_schedule_exit` | BOOLEAN | Yes | Authorization for timetable-gap entry or exit |
| `academic_communication_allowed` | BOOLEAN | Yes | Academic information may be communicated to the selected contact |
| `municipal_trips_allowed` | BOOLEAN | Yes | Pedagogical trips inside the municipality |
| `image_intranet_allowed` | BOOLEAN | Yes | Image or voice in restricted school spaces |
| `image_web_allowed` | BOOLEAN | Yes | Image or voice on open school web spaces |
| `image_external_allowed` | BOOLEAN | Yes | Image or voice on externally managed platforms |
| `external_platforms_text` | TEXT | Yes | Applicable external platforms or details |
| `work_open_publication_allowed` | BOOLEAN | Yes | Student work on open platforms |
| `work_school_publication_allowed` | BOOLEAN | Yes | Student work in school communication spaces |
| `work_library_preservation_allowed` | BOOLEAN | Yes | Preservation in the school library |
| `work_repository_preservation_allowed` | BOOLEAN | Yes | Preservation in the institutional repository |
| `external_platform_declaration_accepted` | BOOLEAN | Yes | Acknowledgement of platform information |
| `health_communication_allowed` | BOOLEAN | Yes | Health information may be communicated to the selected emergency contact |
| `medication_administration_allowed` | BOOLEAN | Yes | Medication administration during school hours |
| `paracetamol_allowed` | BOOLEAN | Yes | Paracetamol authorization when applicable |
| `commitment_letter_accepted` | BOOLEAN | Yes | Educational commitment acknowledgement |
| `mobile_phone_consent` | BOOLEAN | Yes | Consent for the student to bring a mobile phone under school rules |
| `academic_contact_relationship_id` | UUID | Yes | FK to `people.student_relationships.id` |
| `emergency_contact_relationship_id` | UUID | Yes | FK to `people.student_relationships.id` |
| `health_problems_encrypted` | BYTEA | Yes | Encrypted diagnosed health information |
| `other_health_information_encrypted` | BYTEA | Yes | Encrypted additional health information |
| `medication_name_encrypted` | BYTEA | Yes | Encrypted medication name |
| `medication_posology_encrypted` | BYTEA | Yes | Encrypted posology |
| `medication_dose_encrypted` | BYTEA | Yes | Encrypted dose |
| `created_by` | UUID | No | FK to `auth.users.id` |
| `created_at` | TIMESTAMPTZ | No | Draft creation time |
| `updated_by` | UUID | No | FK to `auth.users.id` |
| `updated_at` | TIMESTAMPTZ | No | Latest draft update |
| `submitted_by_user_id` | UUID | Yes | FK to `auth.users.id` |
| `submitted_at` | TIMESTAMPTZ | Yes | Submission time |
| `invalidated_by` | UUID | Yes | FK to `auth.users.id` |
| `invalidated_at` | TIMESTAMPTZ | Yes | Invalidation time |
| `invalidation_reason` | TEXT | Yes | Required reason for invalidation |
| `version` | INTEGER | No | Optimistic concurrency counter while draft; default `1` |

Constraints and rules:

- At most one non-invalidated authorization exists for `(student_id, academic_year_id)`.
- A selected academic or emergency relationship must belong to the same student.
- Only `draft` rows and their pickup people may be edited.
- Submission validates every question applicable to the student's age, programme, level, and current school policy.
- Submission and insertion of the required authenticated acceptances occur in one transaction.
- `submitted` requires `submitted_by_user_id` and `submitted_at`.
- `invalidated` requires `invalidated_by`, `invalidated_at`, and `invalidation_reason`.
- Invalidated records remain available to authorized historical views but are not used as the student's current authorization.

### 4.2 `student_services.authorization_acceptances`

Records the authenticated users who accepted a submitted authorization.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `authorization_id` | UUID | No | FK to `student_services.authorizations.id` |
| `user_id` | UUID | No | FK to `auth.users.id` |
| `acceptance_role` | VARCHAR(30) | No | `parent`, `student`, or `legal_guardian` |
| `accepted_at` | TIMESTAMPTZ | No | Server-recorded acceptance time |

Constraints and rules:

- Unique `(authorization_id, user_id, acceptance_role)`.
- The authenticated user must be entitled to act in the selected role for that student.
- A parent or legal guardian must have an applicable `people.student_relationships` record.
- A student acceptance must use the `auth.users` account linked to the same student.
- Acceptances are immutable and cannot be transferred to a replacement authorization.
- Required acceptance roles are determined by the student's age, programme, legal situation, and configured school policy.

### 4.3 `student_services.authorized_pickup_people`

Stores people authorized to collect the student under one authorization.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `authorization_id` | UUID | No | FK to `student_services.authorizations.id` |
| `person_id` | UUID | Yes | Optional FK to `people.persons.party_id` |
| `full_name` | VARCHAR(250) | No | Name displayed on the authorization |
| `relationship_text` | VARCHAR(150) | Yes | Relationship or capacity, such as grandparent or babysitter |
| `display_order` | INTEGER | No | Non-negative display order |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Constraints and rules:

- Unique `(authorization_id, display_order)`.
- `full_name` is retained as the submitted snapshot even when `person_id` is present.
- A pickup person need not have an A.L.F.R.E.D. account.
- Pickup rows may be changed only while the parent authorization is a draft.
- A submitted authorization may have zero or many pickup people.

## 5. Submission flow

1. Resolve the authenticated user and student access.
2. Load or create the student's current draft for the academic year.
3. Validate applicable authorization answers, selected relationships, health fields, and pickup people.
4. Create the required `authorization_acceptances` using authenticated user IDs.
5. Set the authorization to `submitted` in the same transaction.
6. Return the submitted authorization as read-only.

Changing a submitted authorization requires invalidating it with a reason and creating a new draft copied from its current values. No verification or invitation token participates in this flow.

## 6. Indexes and security

Required indexes include:

- Partial unique current authorization by student and academic year.
- Authorization lookup by student, academic year, and status.
- Acceptance lookup by authorization and user.
- Pickup-person lookup by authorization and display order.

Health and medication columns are decrypted only by FastAPI after an explicit permission check. Every decryption is written to the security audit log, and ordinary APIs return masked or omitted values.
