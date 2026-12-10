# Configuration and Catalogues Database Specification

Status: agreed initial specification.

## 1. Purpose

A.L.F.R.E.D. must allow authorized administrators to change school catalogues, evaluation structures, workflows, labels, ordering, and annual business configuration without changing code or database structure.

This specification defines:

- Which values are configurable.
- Which values require historical versioning.
- Which values remain fixed system invariants.
- How configurable values retain stable identity and behavioural meaning.
- How all domain-specific configuration appears in one administrative configuration area without collapsing into an untyped generic table.

## 2. Core Principles

1. Important catalogues use dedicated relational tables in their owning schema.
2. A generic key/value table must not replace domain tables, foreign keys, or validation.
3. Every catalogue value has a stable code and editable presentation data.
4. Codes are never reused for a different meaning.
5. Referenced values are deactivated or retired, never hard-deleted.
6. Labels, colours, help text, and display order may change without changing semantic identity.
7. Business logic uses explicit capability or outcome fields, never editable labels.
8. Configuration affecting historical results is versioned and immutable after publication.
9. Non-versioned catalogues use effective dates or active state when history is required.
10. Configuration changes record actor, timestamp, and optimistic concurrency version.
11. Draft configuration can be previewed but cannot govern production records until published or activated.
12. Secrets, passwords, tokens, and encryption keys never belong in configuration tables.

## 3. Standard Catalogue Contract

Unless a domain specification defines stricter fields, a configurable catalogue contains:

| Field | Type | Rules |
| --- | --- | --- |
| `id` | UUID | Primary key |
| `code` | VARCHAR | Unique stable semantic code |
| `name` | VARCHAR | Editable display name |
| `description` | TEXT | Optional administrative explanation |
| `active` | BOOLEAN | Available for new assignments |
| `display_order` | INTEGER | Interface ordering |
| `created_at` | TIMESTAMPTZ | Creation timestamp |
| `created_by` | UUID | Creating user/service |
| `updated_at` | TIMESTAMPTZ | Latest update timestamp |
| `updated_by` | UUID | Last updating user/service |
| `version` | INTEGER | Optimistic concurrency counter |

A domain row may continue storing the stable catalogue code as a VARCHAR foreign key or may store the catalogue UUID. The DDL must choose one strategy consistently within each catalogue. Display labels are never copied into operational rows unless an immutable historical snapshot explicitly requires them.

## 4. Versioning Rules

Configuration is versioned when changing it would alter the interpretation or reconstruction of historical data.

Versioned configuration includes:

- Evaluation forms and form fields.
- Evaluation choice sets and option presentation.
- Evaluation workflows and stages.
- Curricula when legal or structural meaning changes.
- Any future report or publication template whose exact historical output must be reproducible.

Version statuses are fixed system values:

- `draft`
- `published`
- `retired`

Rules:

- Draft versions are editable and cannot govern production results.
- Published versions are immutable.
- Retired versions cannot be assigned to new processes but continue governing existing configurations and historical records.
- A new version may be cloned from an earlier version.
- Running processes reference exact version IDs and never resolve a global current version.

## 5. School Settings

`config.school_settings` stores non-secret, school-wide scalar settings that are not relational catalogues.

| Field | Type | Null | Purpose |
| --- | --- | ---: | --- |
| `id` | UUID | No | Singleton row identifier |
| `locale` | VARCHAR(20) | No | Default locale, initially `ca-ES` |
| `time_zone` | VARCHAR(80) | No | IANA time zone, initially `Europe/Madrid` |
| `default_country_code` | CHAR(2) | No | Default address and phone-country context |
| `institutional_email_domain` | VARCHAR(255) | No | School-managed email domain |
| `teacher_code_strategy` | VARCHAR(40) | No | Fixed supported strategy code selected by configuration |
| `created_at` | TIMESTAMPTZ | No | Creation timestamp |
| `created_by` | UUID | No | Creating user/service |
| `updated_at` | TIMESTAMPTZ | No | Latest update timestamp |
| `updated_by` | UUID | No | Last updating user/service |
| `version` | INTEGER | No | Optimistic concurrency counter |

Rules:

- Exactly one school-settings row exists for a deployment.
- Domain changes do not rewrite existing email addresses or teacher codes automatically.
- Supported strategy implementations remain application code; configuration selects among them.
- API credentials and provider secrets are excluded.

## 6. People Catalogues

The following dedicated catalogue tables belong to the `people` schema:

| Table | Purpose | Management |
| --- | --- | --- |
| `people.sex_codes` | Official sex/gender values accepted by official imports | Centrally/officially managed |
| `people.organization_types` | Types of organizations related to people | School configurable |
| `people.identifier_types` | DNI, NIE, passport, TIS, and other document types | Centrally managed with school activation |
| `people.contact_method_types` | Email, phone, and future communication channels | System-supported catalogue |
| `people.contact_labels` | Personal, work, mobile, home, and similar labels | School configurable |
| `people.street_types` | Official or normalized street-type abbreviations | Centrally managed |
| `people.address_types` | Residence, correspondence, custody home, etc. | School configurable |
| `people.relationship_types` | Mother, father, guardian, institution, other, unknown | Centrally managed legal semantics |
| `people.legal_status_types` | Emancipated, legally guarded, shared custody, etc. | Centrally managed legal semantics |
| `people.file_types` | Managed document categories | School configurable |
| `people.note_categories` | Permitted note categories and default sensitivity | School configurable with permission controls |

Additional behavioural fields:

- `people.relationship_types`: `guardian_capable`, `organization_allowed`, and default notification behaviour when appropriate.
- `people.identifier_types`: `sensitive`, `requires_issuing_country`, and normalization/validation strategy code.
- `people.contact_method_types`: supported normalization strategy and whether verification is available.
- `people.note_categories`: default sensitivity and required permission capability.

Countries and languages are standards-backed reference data, not freely editable school configuration.

The following remain fixed system state machines: party type, registry status, merge mechanics, external-account lifecycle, and sensitivity enforcement levels.

## 7. Teacher Catalogues

### 7.1 `teachers.specialties`

Already defined as a configurable catalogue. It appears in the configuration interface with activation, ordering, and historical-use protection.

### 7.2 `teachers.appointment_types`

Configurable appointment catalogue.

In addition to the standard catalogue contract:

| Field | Type | Purpose |
| --- | --- | --- |
| `is_permanent` | BOOLEAN | Reporting and validation classification |
| `requires_end_date` | BOOLEAN | Whether active appointments require an end date |
| `official_code` | VARCHAR | Optional official-system mapping |

`teachers.employment_periods.appointment_type` and onboarding requested appointment type reference this catalogue.

`substitute` remains excluded because substitution is an assignment, not an employment appointment.

### 7.3 `teachers.leave_types`

Configurable leave-category catalogue. Leave lifecycle statuses remain fixed because application state transitions depend on them.

## 8. Academic Catalogues

Existing programmes, levels, subjects, subject options, option choices, departments, and annual groups are already data-driven. The following remaining classifications become dedicated catalogues.

### 8.1 `academic.programme_types`

Classifies programmes such as ESO, Batxillerat, CFGM, and PFI. `academic.programmes.programme_type` references its stable code.

### 8.2 `academic.curricula`

Replaces free-text curriculum versions.

Additional fields:

| Field | Type | Purpose |
| --- | --- | --- |
| `valid_from` | DATE | Legal/effective start |
| `valid_until` | DATE | Legal/effective end |
| `legal_reference` | TEXT | Optional legal reference |

`academic.curriculum_subjects.curriculum_version` references `academic.curricula.code`.

### 8.3 `academic.subject_types`

Classifies curriculum subjects. Behaviour fields:

| Field | Type | Purpose |
| --- | --- | --- |
| `is_optional` | BOOLEAN | Subject is chosen rather than automatically assigned |
| `requires_student_selection` | BOOLEAN | Selection row is required |
| `allows_option_slot` | BOOLEAN | Can participate in subject options |
| `included_in_ordinary_evaluation` | BOOLEAN | Eligible for ordinary evaluation configuration |

Application logic uses these capabilities, not labels such as “optional”.

### 8.4 `academic.teaching_group_types`

Behaviour fields:

| Field | Type | Purpose |
| --- | --- | --- |
| `allows_multiple_base_classes` | BOOLEAN | Group may draw from several classes |
| `allows_multiple_levels` | BOOLEAN | Group may span levels |
| `requires_curriculum_subject` | BOOLEAN | Subject association is mandatory |

### 8.5 `academic.department_types`

Configurable types such as department, professional family, and coordination area.

### 8.6 `academic.department_roles`

Configurable semantic membership labels such as member or collaborator. Application permissions do not live in this catalogue: department access is granted through module profiles and record rules. Every active department member remains eligible to evaluate that department's pending subjects under the Evaluation module's configured profile/rule.

### 8.7 `academic.teaching_assignment_roles`

Configurable presentation for primary teacher, co-teacher, support, and substitute assignments. Stable capability fields identify whether the role is primary or represents substitution. Employment appointment logic remains separate.

### 8.8 `academic.calendar_period_types`

Configurable shared period kinds used by evaluation, coexistence, and reporting. Stable behaviour includes whether periods of the same type may overlap; labels and ordering remain editable.

## 9. Evaluation Configuration

### 9.1 Evaluation forms and choice sets

The following are already versioned configuration:

- `evaluation.forms`
- `evaluation.form_versions`
- `evaluation.fields`
- `evaluation.form_fields`
- `evaluation.choice_sets`
- `evaluation.choice_options`
- `evaluation.choice_set_versions`
- `evaluation.choice_set_version_options`

Labels, option membership, colours, ordering, required fields, validation limits, and UI presentation are configuration.

### 9.2 `evaluation.period_types`

Configurable catalogue for initial, term, final, extraordinary, and future evaluation types. `evaluation.evaluation_periods.period_type` references the stable catalogue code.

### 9.3 Evaluation workflows

`evaluation.workflows` defines a reusable process, such as ordinary ESO evaluation or initial evaluation.

`evaluation.workflow_versions` contains immutable draft/published/retired versions.

`evaluation.workflow_stages` belongs to one workflow version and contains:

| Field | Type | Purpose |
| --- | --- | --- |
| `code` | VARCHAR | Stable within the workflow version |
| `name` | VARCHAR | Display name |
| `display_order` | INTEGER | Stage ordering |
| `teachers_can_edit` | BOOLEAN | Teacher-entry capability |
| `tutors_can_edit` | BOOLEAN | Tutor capability |
| `coordinators_can_edit` | BOOLEAN | Coordinator capability |
| `evaluation_board_can_edit` | BOOLEAN | Evaluation-board capability |
| `management_can_edit` | BOOLEAN | Management capability |
| `results_visible` | BOOLEAN | Whether results are visible outside entry views |
| `is_closed_stage` | BOOLEAN | Ordinary changes are blocked |

Each evaluation period references an exact workflow version and one stage from that version. No period-stage history table is required.

### 9.4 Pending-subject grade configuration

A pending process references an exact published choice-set version. The available grade codes are not hardcoded.

`evaluation.choice_set_version_options.outcome_code` records the system-understood outcome for that versioned option when applicable:

- `recovered`
- `not_recovered`
- `not_graded`
- `not_applicable`

Outcome codes are fixed semantic capabilities. Administrators configure which option maps to which outcome.

For example, the initial pending scale may map:

| Option | Outcome |
| --- | --- |
| `NA` | `not_recovered` |
| `AS` | `recovered` |
| `AN` | `recovered` |
| `AE` | `recovered` |

A future published choice-set version may add or remove options without a code deployment. Every option available to a pending process must have a non-null supported outcome.

Annual pending subjects, responsible departments, recovery criteria, assignments, and selected scale version are also configuration/data managed through the administrative interface.

## 10. Integration Providers And Correspondences

Providers and explicit subject, activity, position, level, class-group, teaching-group, teacher, student, room, and incident correspondences are defined in [Integrations and Correspondences Database Specification](integrations.md).

The configuration interface manages these records. Connection secrets remain outside PostgreSQL configuration.

## 11. Reconstructed Operational Catalogues

The archived applications prove that the following values were maintained as spreadsheet constants or configuration and must remain editable data in the new application:

| Domain | Catalogue/configuration | Behaviour kept outside labels |
| --- | --- | --- |
| Student services | Authorization document models and student models | Which sections/fields apply |
| Organization | Unit types, units, position types, annual positions, workload defaults, and holders | Real school structure, annual scope, workload, and position-derived access |
| Scheduling | Time slots, rooms, and non-class activity types | Slot order/time, absence-panel visibility, cover requirement, and guard-candidate eligibility |
| Teacher absence | Absence reasons and permit/licence categories | `ordinary` versus `recoverable`, document requirements |
| Guards | Guard posts | Post priority |
| Convivència | Incident types and restorative-measure types | Default points and required child workflow |
| Convivència | 3R outcomes, measure capacities, 3R/study weekdays, responsible staff, and expulsion templates/recipients | Outcome semantics, annual scheduling, and document delivery |
| Student attendance | Attendance status types | `absent`, `justified`, or `late` behavioural category |
| Evaluation operations | Mail-quota reserve, retry limits, document templates | Worker safety and artifact type |

Default points, labels, colours, recipients, weekdays, and ordering may change. Stored incident points, historical assignments, published evaluation configuration, and completed delivery evidence are never rewritten when configuration changes.

## 12. Fixed System Invariants

The following are deliberately not school-configurable:

- Database value-storage types: choice, text, boolean, integer, decimal, date.
- Party being a person or organization.
- Draft/published/retired version mechanics.
- Result revision and supersession mechanics.
- Merge and archive behaviour.
- Encryption algorithms, key handling, and security enforcement levels.
- Audit requirements.
- UUID and uniqueness rules.
- Core lifecycle mechanics such as cancellation, closure, and supersession.
- Assignment provenance such as official import, manual creation, or migration.
- The distinction between employment appointment and substitution assignment.

Editable labels may be presented for fixed states, but their semantic codes and transitions remain application controlled.

## 13. Configuration Interface

The administrative configuration section groups dedicated editors by domain:

- School settings.
- People catalogues.
- Teacher specialties, appointment types, and leave types.
- School organization units, position types, annual positions, and holders.
- Security modules, profiles, profile inheritance, access rights, capabilities, structured record rules, field rules, and position-profile mappings.
- Programmes, levels, curricula, subjects, option slots, teaching-group types, departments, and roles.
- Evaluation period types, workflows, forms, fields, choice sets, and pending-subject configuration.
- Student authorization models; schedule slots, rooms, and non-class activity policies; absence reasons, permit/licence types, and guard posts; attendance statuses; shared academic calendar periods; coexistence incidents, measures, outcomes, schedules, and expulsion templates.
- Integration providers and reviewed mappings.

Every editor must support permission checks, validation, active/retired handling, audit metadata, and optimistic concurrency. Published version editors are read-only and offer a clone-to-new-draft action.

## 14. Migration Rules

- Existing distinct controlled values are normalized and reviewed before catalogue creation.
- Case, accents, punctuation, and legacy abbreviations do not silently create duplicate semantic values.
- Historical references are mapped before legacy free-text columns become foreign keys.
- Unknown or ambiguous values enter a review queue.
- Initial behaviour flags are explicitly reviewed rather than inferred only from labels.
- Existing evaluation grade scales become published versioned choice sets.
- The first pending scale maps current options to configured recovery outcomes.
- Existing evaluation states map to workflow stages and capabilities.
- Deactivated legacy values remain available for historical references.
