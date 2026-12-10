# Modular Authorization and Access-Control Database Specification

Status: agreed target specification. As of 2026-12-10, authentication verifies that the caller has an active security principal, but the complete module-profile, capability, record-rule, field-access, and position-derived authorization model described here is not yet implemented by the API.

Authentication is defined in [Authentication Database Specification](authentication.md). School positions are defined in [School Organization Database Specification](organization.md).

## 1. Purpose

The `security` PostgreSQL schema implements an Odoo-inspired authorization model adapted to A.L.F.R.E.D.:

- Every application module owns its profiles, resources, capabilities, record rules, and field rules.
- A school position grants profiles in one or more modules.
- Profiles grant model-level operations and application capabilities.
- Record rules limit which rows are accessible.
- Field rules determine whether individual fields are hidden, masked, visible, editable, or decryptable.
- Active position holders receive the position's profiles and scope automatically.

Permissions belong to the institutional position. Replacing a tutor, coordinator, or manager transfers the resulting access without copying grants from one person to another.

## 2. Odoo-Inspired Semantics

1. Access is denied when no applicable profile grants it.
2. Model access rights are additive across all effective profiles.
3. Global record rules intersect: every applicable global rule must match.
4. Profile record rules unite within the applicable profile-rule set: at least one must match.
5. Global and profile rule results intersect.
6. A resource marked as requiring scoped rules is denied when no applicable rule safely constrains it.
7. Field restrictions are checked after model and record access.
8. Frontend menus and hidden buttons are presentation only, never security boundaries.
9. Direct database access and background jobs must use the same authorization service or a specifically authorized service principal.
10. Record-rule definitions are structured data, never executable Python, SQL, or arbitrary expressions.

## 3. Relationships

```mermaid
erDiagram
    MODULES ||--o{ RESOURCES : owns
    MODULES ||--o{ PROFILES : owns
    RESOURCES ||--o{ RESOURCE_FIELDS : exposes
    PROFILES ||--o{ PROFILE_INHERITANCE : implies
    PROFILES ||--o{ PROFILE_ACCESS_RIGHTS : grants
    RESOURCES ||--o{ PROFILE_ACCESS_RIGHTS : protects
    MODULES ||--o{ CAPABILITIES : defines
    PROFILES ||--o{ PROFILE_CAPABILITIES : receives
    CAPABILITIES ||--o{ PROFILE_CAPABILITIES : grants
    RESOURCES ||--o{ RECORD_RULES : filters
    RECORD_RULES ||--o{ RECORD_RULE_PROFILES : applies_to
    PROFILES ||--o{ RECORD_RULE_PROFILES : uses
    RESOURCE_FIELDS ||--o{ FIELD_ACCESS_RULES : protects
    PROFILES ||--o{ FIELD_ACCESS_RULES : receives

    POSITION_TYPES ||--o{ POSITION_PROFILE_MAPPINGS : grants
    PROFILES ||--o{ POSITION_PROFILE_MAPPINGS : assigned_as
    ACCOUNT_TYPE_PROFILE_MAPPINGS }o--|| PROFILES : grants
    PRINCIPALS ||--o{ DIRECT_PROFILE_ASSIGNMENTS : exceptionally_receives
    PROFILES ||--o{ DIRECT_PROFILE_ASSIGNMENTS : assigned_as
    DIRECT_PROFILE_ASSIGNMENTS ||--o{ DIRECT_ASSIGNMENT_SCOPES : constrained_by
    PRINCIPALS ||--o{ ACCESS_AUDIT_EVENTS : acts
```

## 4. Module and Resource Registry

### 4.1 `security.modules`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(60) | No | Unique stable code, for example `STUDENTS` or `EVALUATION` |
| `name` | VARCHAR(150) | No | Display name |
| `description` | TEXT | Yes | Administrative explanation |
| `active` | BOOLEAN | No | Module enabled for authorization configuration |
| `display_order` | INTEGER | No | Interface order |

Initial modules correspond to the approved business areas: Students, Teachers, Academic, Evaluation, Authentication, Scheduling, Student Attendance, Teacher Absence and Guards, Coexistence, Integrations, Configuration, and Organization.

### 4.2 `security.resources`

Protected business models within one module.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `module_id` | UUID | No | FK to `security.modules.id` |
| `code` | VARCHAR(100) | No | Stable within the module |
| `name` | VARCHAR(180) | No | Display name |
| `requires_scoped_rule` | BOOLEAN | No | Deny record access unless safely scoped |
| `active` | BOOLEAN | No | Default `TRUE` |

Unique `(module_id, code)`. A resource may represent one table or a coherent API resource; its code is application-controlled.

### 4.3 `security.resource_fields`

Security-relevant fields exposed by a resource.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `resource_id` | UUID | No | FK to `security.resources.id` |
| `code` | VARCHAR(100) | No | Stable field/API-field code |
| `name` | VARCHAR(180) | No | Display name |
| `sensitivity` | VARCHAR(20) | No | `ordinary`, `restricted`, `sensitive`, or `encrypted` |
| `masking_strategy` | VARCHAR(50) | Yes | Supported application masking strategy |
| `active` | BOOLEAN | No | Default `TRUE` |

Unique `(resource_id, code)`. Encryption and key handling remain fixed application security, not editable configuration.

## 5. Module Profiles

### 5.1 `security.module_profiles`

A profile belongs to exactly one module.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `module_id` | UUID | No | FK to `security.modules.id` |
| `code` | VARCHAR(80) | No | Stable within the module |
| `name` | VARCHAR(180) | No | Display name |
| `description` | TEXT | Yes | Intended responsibility |
| `active` | BOOLEAN | No | Available for mappings and direct assignments |
| `display_order` | INTEGER | No | Interface order |

Unique `(module_id, code)`.

The same display concept may exist independently in several modules. `STUDENTS/TUTOR` and `EVALUATION/TUTOR` are different profiles with different permissions and rules.

### 5.2 `security.profile_inheritance`

Odoo-style implied profiles, restricted to the same module.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `implied_profile_id` | UUID | No | FK to `security.module_profiles.id` |

Primary key `(profile_id, implied_profile_id)`. The graph must be acyclic and both profiles must belong to the same module.

## 6. Access Rights and Capabilities

### 6.1 `security.profile_access_rights`

Odoo-style model access rights.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `resource_id` | UUID | No | FK to `security.resources.id` in the same module |
| `can_read` | BOOLEAN | No | Default `FALSE` |
| `can_create` | BOOLEAN | No | Default `FALSE` |
| `can_update` | BOOLEAN | No | Default `FALSE` |
| `can_delete` | BOOLEAN | No | Default `FALSE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Unique `(profile_id, resource_id)`. Rights only grant; absence of a grant denies the operation.

### 6.2 `security.capabilities`

Named operations that do not map cleanly to CRUD, such as decrypting an identity field, publishing evaluation results, importing Dinantia incidents, assigning guards, or generating an expulsion document.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `module_id` | UUID | No | FK to `security.modules.id` |
| `code` | VARCHAR(100) | No | Stable application-defined code |
| `name` | VARCHAR(180) | No | Display name |
| `description` | TEXT | Yes | Exact protected operation |
| `sensitivity` | VARCHAR(20) | No | `ordinary`, `restricted`, or `critical` |
| `active` | BOOLEAN | No | Default `TRUE` |

Unique `(module_id, code)`. Administrators assign capabilities but cannot invent codes unknown to the application.

### 6.3 `security.profile_capabilities`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `capability_id` | UUID | No | FK to `security.capabilities.id` in the same module |

Primary key `(profile_id, capability_id)`.

## 7. Record Rules

### 7.1 `security.record_rules`

Structured row-level rules owned by a module resource.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `resource_id` | UUID | No | FK to `security.resources.id` |
| `code` | VARCHAR(100) | No | Stable within the resource |
| `name` | VARCHAR(200) | No | Administrative description |
| `rule_scope` | VARCHAR(20) | No | `global` or `profile` |
| `rule_type` | VARCHAR(60) | No | Supported application evaluator |
| `parameters` | JSONB | No | Validated parameters for that rule type; default `{}` |
| `applies_read` | BOOLEAN | No | Default `TRUE` |
| `applies_create` | BOOLEAN | No | Default `TRUE` |
| `applies_update` | BOOLEAN | No | Default `TRUE` |
| `applies_delete` | BOOLEAN | No | Default `TRUE` |
| `active` | BOOLEAN | No | Default `TRUE` |

Unique `(resource_id, code)`.

Supported rule types include:

- `self`.
- `related_students`.
- `active_teaching_groups`.
- `position_scope`.
- `tutored_class_group`.
- `coordinated_level`.
- `department_membership`.
- `record_owner`.
- `whole_school`.

Each module registers and tests the rule types it supports. Parameters are validated against a schema. Raw SQL, Python expressions, and arbitrary field paths are forbidden.

### 7.2 `security.record_rule_profiles`

Associates profile rules with profiles.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `record_rule_id` | UUID | No | FK to a `profile` record rule |
| `profile_id` | UUID | No | FK to a profile in the same module |

Primary key `(record_rule_id, profile_id)`. Global rules have no profile rows.

## 8. Field Access

### 8.1 `security.field_access_rules`

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `resource_field_id` | UUID | No | FK to a field in the same module |
| `read_mode` | VARCHAR(20) | No | `hidden`, `masked`, or `full` |
| `can_update` | BOOLEAN | No | Default `FALSE` |
| `can_decrypt` | BOOLEAN | No | Default `FALSE`; valid only for encrypted fields |

Unique `(profile_id, resource_field_id)`.

Across several effective profiles, the most permissive granted field mode applies, subject to mandatory global restrictions. Every decrypted read is purpose-limited and audited.

Default field behaviour:

- Ordinary fields follow the authorized resource read unless a field rule restricts them.
- Restricted and sensitive fields are hidden unless an effective profile explicitly grants masked or full access.
- Encrypted fields return a masked representation by default after resource authorization. Returning plaintext additionally requires `read_mode = full`, `can_decrypt = TRUE`, an explicit purpose, and an audit event.

## 9. Principals and Profile Acquisition

### 9.1 `security.principals`

Common authorization identity.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `principal_type` | VARCHAR(20) | No | `user` or `service` |
| `user_id` | UUID | Yes | Unique FK to `auth.users.id` |
| `service_account_id` | UUID | Yes | Unique FK to `auth.service_accounts.id` |
| `active` | BOOLEAN | No | Authorization enabled |
| `created_at` | TIMESTAMPTZ | No | Creation time |

Exactly one identity FK is populated.

### 9.2 `security.position_profile_mappings`

Maps a real school position type to module profiles.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `position_type_id` | UUID | No | FK to `organization.position_types.id` |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `active` | BOOLEAN | No | Default `TRUE` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |

Unique `(position_type_id, profile_id)`. The active annual position supplies scope; the type supplies the profile mapping.

Examples:

| Position type | Module profile | Scope source |
| --- | --- | --- |
| Teacher | Students / Teacher | Active teaching-group relationships |
| Teacher | Evaluation / Subject teacher | Active teaching assignments |
| Tutor | Students / Tutor | Position class group |
| Tutor | Evaluation / Tutor | Position class group |
| Level coordinator | Students / Coordinator | Position annual level |
| Department head | Evaluation / Department manager | Position department |
| COCOBE | Coexistence / Manager | Position or whole-school scope |
| Director | Teachers / Management | Whole school |

### 9.3 `security.account_type_profile_mappings`

Baseline profiles for authenticated students and parents.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `account_type` | VARCHAR(20) | No | `student` or `parent` |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `active` | BOOLEAN | No | Default `TRUE` |

Student rules constrain access to self. Parent rules constrain access through active `people.student_relationships`.

### 9.4 `security.direct_profile_assignments`

Exceptional profile assignment not derived from a position or account type.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `principal_id` | UUID | No | FK to `security.principals.id` |
| `profile_id` | UUID | No | FK to `security.module_profiles.id` |
| `academic_year_id` | UUID | Yes | Optional FK to `academic.academic_years.id` |
| `starts_at` | TIMESTAMPTZ | No | Effective start |
| `ends_at` | TIMESTAMPTZ | Yes | Effective end |
| `reason` | TEXT | No | Required justification |
| `created_by_principal_id` | UUID | No | Authorizing principal |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `revoked_at` | TIMESTAMPTZ | Yes | Explicit revocation |
| `revoked_by_principal_id` | UUID | Yes | Revoking principal |

Direct assignments are exceptional, visible to administrators, time-bound where practical, and audited.

### 9.5 `security.direct_assignment_scopes`

Concrete scope for a direct assignment.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `direct_assignment_id` | UUID | No | FK to `security.direct_profile_assignments.id` |
| `scope_kind` | VARCHAR(30) | No | Supported scope type |
| `academic_year_id` | UUID | Yes | FK to `academic.academic_years.id` |
| `academic_year_level_id` | UUID | Yes | FK to `academic.academic_year_levels.id` |
| `class_group_id` | UUID | Yes | FK to `academic.class_groups.id` |
| `teaching_group_id` | UUID | Yes | FK to `academic.teaching_groups.id` |
| `department_id` | UUID | Yes | FK to `academic.departments.id` |
| `evaluation_period_id` | UUID | Yes | FK to `evaluation.evaluation_periods.id` |
| `student_id` | UUID | Yes | FK to `people.students.person_id` |

Exactly one scope FK is populated and must agree with `scope_kind`. A direct assignment without scope rows is whole-school only when its profile explicitly supports whole-school access.

## 10. Effective Profiles and Scope

At request time, the authorization service resolves:

1. Baseline account-type profiles.
2. Active position holdings and their position-to-profile mappings.
3. Profile inheritance.
4. Active direct assignments.
5. The position, teaching-assignment, department, family-relationship, or direct-assignment scopes needed by record rules.

Examples:

- Replacing the holder of “Tutor of 1r ESO A” transfers Students/Tutor and Evaluation/Tutor access to the new holder.
- A teacher's Students/Teacher scope follows current student membership in the teacher's active teaching groups.
- A department member's pending-evaluation scope follows current department membership.
- A parent sees all children covered by active guardian-capable relationships.

Effective authorization is derived and is not copied into permanent per-user permission rows.

## 11. Audit

### 11.1 `security.access_audit_events`

Append-only authorization and sensitive-access audit.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `principal_id` | UUID | Yes | FK when identity is known |
| `module_id` | UUID | No | FK to `security.modules.id` |
| `resource_id` | UUID | Yes | FK to `security.resources.id` |
| `capability_id` | UUID | Yes | FK to `security.capabilities.id` |
| `operation` | VARCHAR(30) | No | CRUD, capability, decrypt, document access, or administration |
| `decision` | VARCHAR(10) | No | `allow` or `deny` |
| `reason_code` | VARCHAR(80) | No | Stable decision reason |
| `resource_identity_masked` | VARCHAR(300) | Yes | Non-sensitive resource reference |
| `purpose` | VARCHAR(300) | Yes | Required for decrypted or specially protected reads |
| `request_correlation_id` | UUID | Yes | Request trace |
| `ip_address` | INET | Yes | Restricted security metadata |
| `user_agent` | TEXT | Yes | Restricted security metadata |
| `occurred_at` | TIMESTAMPTZ | No | Event time |
| `details` | JSONB | No | Validated non-secret metadata |

Always audit denials, mutations, configuration changes, direct assignments, document access, and sensitive/decrypted reads. Ordinary successful list reads may use aggregate operational logging rather than one permanent row per returned record.

## 12. Enforcement and Safety

- FastAPI authenticates first and authorizes every server-side read, mutation, action, export, and document operation.
- Query filters implementing record rules are applied before rows are loaded.
- Bulk endpoints authorize every affected resource set.
- Background services use active service principals with narrowly assigned profiles.
- Provider credentials, passwords, tokens, encryption keys, and raw authorization headers are never stored in security configuration or audit details.
- Security-configuration changes invalidate relevant cached decisions.
- The frontend may use effective profiles to shape navigation, but the backend remains authoritative.
- No anonymous access is enabled by omission. A future public route requires an explicit reviewed policy.

## 13. Indexes and Constraints

Required indexes include:

- Module, resource, profile, capability, and rule lookup by stable code.
- Profile rights by resource and operation.
- Record rules by resource, operation, scope, and active state.
- Position mappings by position type and profile.
- Direct assignments by principal, profile, validity, and revocation.
- Direct scope lookup by every concrete scope FK.
- Audit lookup by principal, module, decision, resource, and descending time.

Cross-module foreign-key and application validation ensures profiles, resources, capabilities, fields, and rules belong to the declared module.
