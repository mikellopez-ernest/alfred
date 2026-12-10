# Authentication Database Specification

Status: approved design, aligned with the local authentication implementation on 2026-12-10.

Production note: migration `0001_api_authentication.sql` has been applied only to the local development database. This document does not record a production deployment.

## 1. Purpose and Boundary

The `auth` PostgreSQL schema supports authentication for A.L.F.R.E.D.:

- Teachers authenticate only with a verified Google identity belonging to the configured school Workspace domain.
- Students and parents authenticate with their own login and an Argon2id password credential.
- Browser and mobile sessions use short-lived access JWTs and rotating server-side refresh sessions.
- Named service accounts represent integrations and scheduled processes; their credentials remain outside these tables.

Authentication proves who the caller is. Authorization—what that caller may see or do—remains defined by [Modular Authorization and Access Control](access-control.md). The current API verifies that the user's security principal is active, but it does **not** yet implement the complete module-profile, record-rule, capability, or field-access model.

Parent access to children must continue to derive from active `people.student_relationships`. That authorization requirement is preserved even though family-scoped business endpoints are not implemented yet.

## 2. Enforcement Vocabulary

This specification distinguishes three kinds of rules:

- **Database-enforced:** represented by PostgreSQL types, primary keys, foreign keys, unique constraints, checks, defaults, indexes, privileges, or triggers.
- **API-enforced:** implemented in the FastAPI authentication service and tested against PostgreSQL, but not necessarily expressible by a table constraint.
- **Intended/not yet implemented:** approved behavior that remains required for future application or operational work.

The schema additions documented here do not structurally modify any pre-existing authentication table. They add four tables: `auth.session_refresh_tokens`, `auth.login_throttles`, `auth.google_login_challenges`, and `auth.schema_migrations`.

## 3. Core Principles

1. Every human application user is linked one-to-one to a natural person in `people.persons`.
2. A parent has one account even when related to several students.
3. Teachers never receive or use a local password credential through the supported authentication flow.
4. Google identity is bound to Google's stable subject identifier. Email may locate an unbound enrolled teacher, but email alone cannot replace an existing subject binding.
5. Student and parent password hashes use Argon2id and are never reversible, logged, or returned.
6. Raw refresh tokens, CSRF tokens, Google nonces, and migration credentials are never stored in business tables.
7. Access JWTs are not stored in PostgreSQL.
8. Every protected request rechecks current server-side account, identity, principal, and session state.
9. Refresh rotation is transactional. Reuse of a recognized consumed token revokes its entire session, and that revocation commits before the authentication error is returned.
10. Authentication audit rows are append-only, but audit coverage must be described only for events actually emitted.
11. Secrets, signing keys, OAuth credentials, database passwords, and raw tokens remain in private configuration or a secret manager.

## 4. Relationships

```mermaid
erDiagram
    PERSONS ||--o| USERS : authenticates_as
    USERS ||--o| GOOGLE_IDENTITIES : may_bind
    USERS ||--o| LOCAL_CREDENTIALS : may_have
    USERS ||--o{ SESSIONS : opens
    SESSIONS ||--o{ SESSION_REFRESH_TOKENS : rotates
    USERS ||--o{ ONE_TIME_TOKENS : receives
    USERS ||--o{ SECURITY_EVENTS : generates
    SERVICE_ACCOUNTS ||--o{ SECURITY_EVENTS : generates
    LOGIN_THROTTLES }o--|| LOGIN_RATE_BUCKET : represents
    GOOGLE_LOGIN_CHALLENGES }o--|| GOOGLE_NONCE : hashes
    SCHEMA_MIGRATIONS }o--|| MIGRATION_FILE : records
```

`PERSONS` represents `people.persons`. `LOGIN_RATE_BUCKET`, `GOOGLE_NONCE`, and `MIGRATION_FILE` are conceptual external inputs, not database tables. Every other entity in the diagram belongs to `auth`.

## 5. Tables

### 5.1 `auth.users`

One A.L.F.R.E.D. human account.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key; default `gen_random_uuid()` |
| `person_id` | UUID | No | Unique FK to `people.persons.party_id`; `ON DELETE RESTRICT` |
| `account_type` | VARCHAR(20) | No | Check: `teacher`, `student`, or `parent` |
| `status` | VARCHAR(20) | No | Check: `pending`, `active`, `locked`, or `disabled` |
| `created_at` | TIMESTAMPTZ | No | Default `now()` |
| `updated_at` | TIMESTAMPTZ | No | Default `now()`; shared update trigger maintains it |
| `last_login_at` | TIMESTAMPTZ | Yes | Latest successful login; no default |
| `version` | INTEGER | No | Default `1`; check greater than zero |

API-enforced rules:

- Authentication requires `status = active`.
- The linked party must have `registry_status = active`.
- Teachers require a non-archived `teachers.teachers` row; students require a non-archived `people.students` row.
- A parent can authenticate with an active party, but access to any child remains a separate relationship-scoped authorization decision.
- An active `security.principals` row linked to the user is required for every authenticated request.

### 5.2 `auth.google_identities`

Stable Google identity used only by teacher accounts.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key; default `gen_random_uuid()` |
| `user_id` | UUID | No | Unique FK to `auth.users.id`; `ON DELETE CASCADE` |
| `google_subject` | VARCHAR(255) | No | Unique stable Google `sub` |
| `email` | CITEXT | No | Unique verified email |
| `hosted_domain` | CITEXT | No | No default |
| `created_at` | TIMESTAMPTZ | No | Default `now()` |
| `last_login_at` | TIMESTAMPTZ | Yes | No default |

API-enforced rules:

- Google verifies signature, audience, issuer, expiry, verified email, hosted-domain claim, configured domain, and nonce.
- The account must be a registered, active teacher with an active canonical teacher record and security principal.
- On the first verified login, an enrolled teacher with no Google binding may be resolved by exact canonical institutional email and bound to the verified subject.
- Once bound, a different Google subject cannot claim the teacher merely by presenting the same email.
- The stored email and `last_login_at` may be refreshed for the already-bound user; the subject is not replaced.

### 5.3 `auth.local_credentials`

Password credential for student and parent accounts.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `user_id` | UUID | No | Primary key and FK to `auth.users.id`; `ON DELETE CASCADE` |
| `login_name` | CITEXT | No | Unique normalized login |
| `password_hash` | TEXT | No | Complete encoded password hash |
| `algorithm` | VARCHAR(40) | No | Current implementation writes `argon2id` |
| `algorithm_parameters` | JSONB | No | Default `{}` |
| `password_changed_at` | TIMESTAMPTZ | No | No default |
| `must_change_password` | BOOLEAN | No | Default `FALSE` |
| `failed_attempts` | INTEGER | No | Default `0`; check non-negative |
| `locked_until` | TIMESTAMPTZ | Yes | No default |
| `updated_at` | TIMESTAMPTZ | No | Default `now()`; shared update trigger maintains it |

API-enforced rules:

- Only students and parents may use password login.
- Password creation/reset and password-change inputs are limited to 12–1024 characters; password-login input is capped at 1024 characters.
- Verification uses the maintained Argon2id implementation supplied by `pwdlib`.
- A successful login resets `failed_attempts` and `locked_until` and may transparently replace an outdated encoded hash.
- Five consecutive eligible failures set `locked_until` to 15 minutes after the fifth failure. Attempts made while already locked do not increase the counter.
- Authentication responses do not disclose whether a login exists or which account type it belongs to.

### 5.4 `auth.sessions`

One server-side refresh session.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key; default `gen_random_uuid()` |
| `user_id` | UUID | No | FK to `auth.users.id`; `ON DELETE CASCADE` |
| `refresh_token_hash` | TEXT | No | Unique current refresh-token hash |
| `created_at` | TIMESTAMPTZ | No | Default `now()` |
| `expires_at` | TIMESTAMPTZ | No | Check greater than `created_at` |
| `last_used_at` | TIMESTAMPTZ | Yes | Latest successful rotation |
| `revoked_at` | TIMESTAMPTZ | Yes | Logout, replay, password operation, or administrative revocation |
| `device_name` | VARCHAR(200) | Yes | Present in schema; not populated by the current login flow |
| `ip_address` | INET | Yes | Present in schema; not populated by the current login flow |
| `user_agent` | TEXT | Yes | Populated from the login client, truncated by the API to 500 characters |

`refresh_token_hash` stores the hash of the **current** refresh token for quick session-state comparison. It does not provide complete rotation history; that history belongs to `auth.session_refresh_tokens`.

API-enforced rules:

- The configured absolute refresh-session lifetime defaults to seven days.
- Rotation never extends `expires_at`.
- A session is invalid when absent, expired, revoked, owned by a non-active account, linked to an inactive canonical identity, or linked to an inactive security principal.
- Logout revokes the current session.
- Password change and administrative password reset revoke all previously active sessions for the user.

### 5.5 `auth.session_refresh_tokens`

Refresh-token and CSRF-hash history for each session. Added by migration `0001_api_authentication.sql`.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `token_hash` | CHAR(64) | No | Primary key; no default |
| `session_id` | UUID | No | FK to `auth.sessions.id`; `ON DELETE CASCADE`; no default |
| `csrf_token_hash` | CHAR(64) | No | No default |
| `issued_at` | TIMESTAMPTZ | No | Default `now()` |
| `used_at` | TIMESTAMPTZ | Yes | No default; null while unconsumed |

Database-enforced index: `ix_refresh_tokens_session` on `(session_id)`. The primary key also indexes `token_hash`.

Lifecycle:

1. Session creation inserts the first hash into both `auth.sessions.refresh_token_hash` and this table, with a matching CSRF-token hash.
2. Successful rotation locks the user before the token/session rows, sets the consumed row's `used_at`, inserts the replacement token and CSRF hashes, and updates the session's current hash and `last_used_at` in one transaction.
3. A token row is current only when `used_at IS NULL` and its `token_hash` equals `auth.sessions.refresh_token_hash`.
4. Reuse of a recognized consumed or non-current token revokes the session and emits `refresh_token_reuse`. The service raises the authentication error only after the transaction commits.
5. Deleting a session cascades to its entire refresh-token history.

Consumed token hashes must remain until session expiry so replay can be detected. No cleanup scheduler is currently implemented.

### 5.6 `auth.login_throttles`

Shared PostgreSQL rate-limit buckets used across API workers. Added by migration `0001_api_authentication.sql`.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `bucket_key` | CHAR(64) | No | Primary key; no default |
| `window_started` | TIMESTAMPTZ | No | No default |
| `attempts` | INTEGER | No | No default; check greater than zero |

API-enforced rules:

- Bucket keys are HMAC-SHA256 values derived using the server signing key and a purpose prefix. Plaintext IP addresses and login identifiers are not stored in this table.
- The current limits are 30 attempts per IP per minute and 10 attempts per normalized identifier per five minutes.
- These counters count attempts, including successful attempts. Google configuration/login uses the IP bucket; password login uses IP and identifier buckets; password change uses IP and a user-specific identifier bucket.
- Window rollover and counter increment use a single PostgreSQL upsert.

The primary key is the only implemented index. Expired buckets may eventually be deleted, but no cleanup schedule exists.

### 5.7 `auth.google_login_challenges`

Single-use Google login challenges. Added by migration `0001_api_authentication.sql`.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `nonce_hash` | CHAR(64) | No | Primary key; no default |
| `expires_at` | TIMESTAMPTZ | No | No default |
| `used_at` | TIMESTAMPTZ | Yes | No default |

API-enforced rules:

- A newly issued challenge expires after ten minutes.
- Only a SHA-256 hash is stored; the raw nonce is returned to the browser and placed in a short-lived HttpOnly cookie.
- Consumption is an atomic update allowed only when `used_at IS NULL` and `expires_at` is in the future.
- Google verification also requires the token's nonce claim to equal the raw challenge nonce.

The primary key is the only implemented index. Expired or consumed challenges are retained until an operational cleanup is introduced; no cleanup scheduler currently exists.

### 5.8 `auth.one_time_tokens`

Schema reserved for activation, local-email verification, and password recovery.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key; default `gen_random_uuid()` |
| `user_id` | UUID | No | FK to `auth.users.id`; `ON DELETE CASCADE` |
| `purpose` | VARCHAR(30) | No | Check: `activation`, `verify_email`, or `password_reset` |
| `token_hash` | TEXT | No | Unique; no default |
| `created_at` | TIMESTAMPTZ | No | Default `now()` |
| `expires_at` | TIMESTAMPTZ | No | Check greater than `created_at` |
| `used_at` | TIMESTAMPTZ | Yes | No default |
| `revoked_at` | TIMESTAMPTZ | Yes | No default |

Intended rule: tokens are single-use, purpose-bound, and invalid after expiry, use, revocation, or user disablement. The current API has no activation, email-verification, or token-based password-reset endpoint; administrative password reset is performed by the CLI.

### 5.9 `auth.security_events`

Append-only authentication audit table.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key; default `gen_random_uuid()` |
| `user_id` | UUID | Yes | FK to `auth.users.id`; `ON DELETE SET NULL` |
| `service_account_id` | UUID | Yes | FK to `auth.service_accounts.id`; `ON DELETE SET NULL` |
| `event_type` | VARCHAR(50) | No | No default |
| `occurred_at` | TIMESTAMPTZ | No | Default `now()` |
| `ip_address` | INET | Yes | No default |
| `user_agent` | TEXT | Yes | No default |
| `details` | JSONB | No | Default `{}` |

Database-enforced rules:

- `num_nonnulls(user_id, service_account_id) <= 1`.
- The shared `trg_prevent_mutation` trigger rejects updates and deletes.

The implementation currently emits exactly these event types:

| Event | Emitted when |
| --- | --- |
| `account_provisioned` | CLI creates an account and principal |
| `password_reset` | CLI replaces a student/parent password and revokes sessions |
| `login_failure` | Password login fails after the account lookup/verification path |
| `password_login_success` | Student/parent password login succeeds |
| `google_login_denied` | A verified Google claim and consumed challenge resolve to an ineligible or conflicting account |
| `google_login_success` | Teacher Google login succeeds |
| `refresh_token_reuse` | A recognized consumed/non-current refresh token is reused and its session is revoked |
| `session_refresh` | Refresh rotation succeeds |
| `session_logout` | Authenticated logout revokes the current session |
| `password_change_failure` | Authenticated password change fails credential/account checks |
| `password_change` | Student/parent password change succeeds and prior sessions are revoked |

Current audit limitations:

- API-created events use `details = {}` and do not populate `ip_address` or `user_agent`.
- Invalid Google signatures/claims, invalid or expired challenges, unknown refresh hashes, CSRF failures, expired sessions, access-token failures, rate-limit rejection, and automatic local lockout do not currently emit dedicated audit rows.
- Google subject binding does not emit a separate identity-link event; a successful first binding emits `google_login_success`.

These are implementation facts, not permission to log credentials or weaken the append-only requirement.

### 5.10 `auth.service_accounts`

Identity metadata for integrations and scheduled processes. Authentication secrets are external.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key; default `gen_random_uuid()` |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(180) | No | Display name |
| `description` | TEXT | Yes | No default |
| `status` | VARCHAR(20) | No | Check: `active`, `disabled`, or `retired` |
| `created_at` | TIMESTAMPTZ | No | Default `now()` |
| `updated_at` | TIMESTAMPTZ | No | Default `now()`; shared update trigger maintains it |
| `last_authenticated_at` | TIMESTAMPTZ | Yes | No default |

Service-account authentication and credential verification are not implemented by the current authentication API. The approved rule remains that credentials are external and disabled/retired services cannot obtain authorization.

### 5.11 `auth.schema_migrations`

Migration ledger created by the CLI migration runner before it executes migration files. It is **not** created by `0001_api_authentication.sql`.

| Field | Type | Null | Database definition |
| --- | --- | ---: | --- |
| `name` | TEXT | No | Primary key; migration filename; no default |
| `sha256` | CHAR(64) | No | SHA-256 checksum of the exact file bytes; no default |
| `applied_at` | TIMESTAMPTZ | No | Default `now()` |

Migration-runner behavior:

1. Connect with the protected administrative connection and execute `SET ROLE alfred_owner`.
2. Obtain transaction advisory lock `726881934`, serializing migration runs.
3. Create `auth.schema_migrations` with `CREATE TABLE IF NOT EXISTS`.
4. Revoke `INSERT`, `UPDATE`, and `DELETE` on this table from `alfred_app`.
5. Read `database/migrations/*.sql` in lexical filename order.
6. Compute SHA-256 over each migration file's bytes.
7. Skip a migration only when the recorded filename and checksum match.
8. Abort if an already-applied filename's checksum differs; an applied migration must never be edited.
9. Execute each pending migration and insert its ledger row within the migration command's database transaction. A failure rolls back the invocation rather than recording a partial success.

The application role has no schema-creation privilege. The explicit DML revocation additionally prevents it from rewriting migration history. Production migration remains a separate reviewed operational action.

## 6. Authentication Lifecycles

### 6.1 Teacher Google login

1. Rate-limit the request by HMAC-derived IP bucket.
2. Issue and persist a ten-minute single-use nonce hash.
3. Verify Google's signature, issuer, audience, expiry, email verification, configured hosted domain, and nonce claim.
4. Atomically consume the challenge.
5. Serialize lookup/binding for the institutional email.
6. Resolve an existing Google subject or an unbound enrolled teacher with the exact canonical institutional email.
7. Require active user, party, teacher identity, and security principal state.
8. Reject a subject conflict; otherwise bind the first subject or update the existing identity's login timestamp/email.
9. Create a refresh session and return an access JWT, refresh cookie, and CSRF token.

An arbitrary user in the school Google domain cannot self-register.

#### Development-only exact-email bootstrap

One explicitly configured email may be allowlisted only when `environment = development`. After real Google verification and exact-email comparison, the first login may create a minimal person, teacher, active account, and active security principal. It grants no module profiles, direct profile assignments, or administrative permissions. The configuration is rejected outside development. Specifications and examples must never contain a real developer email.

### 6.2 Student or parent password login

1. Normalize the login to lowercase.
2. Increment shared IP and identifier throttle buckets before credential evaluation; successful attempts count too.
3. Lock and load the candidate account while using a dummy hash for unknown/ineligible identities.
4. Reject teachers, inactive accounts/identities/principals, active credential lockout, or invalid passwords using the same public error.
5. Increment eligible failed credentials and impose a 15-minute lock after five failures.
6. On success, reset credential failure state, optionally rehash, create a seven-day refresh session, and return a short-lived access token.

### 6.3 Access-token authentication

- Access JWT lifetime defaults to 15 minutes and is capped by the session's absolute expiry.
- Tokens use the configured issuer and audience and fixed HS256 verification; required claims include `sub`, `sid`, `iss`, `aud`, `iat`, `exp`, `jti`, and `token_type = access`.
- Access tokens are not stored.
- Every protected request loads the session and current user and verifies account status, party/canonical identity state, active security principal, session ownership, expiry, and revocation.
- This authentication check does not substitute for module, record, field, or relationship-scoped authorization.

### 6.4 Refresh rotation and CSRF

- The refresh credential is an HttpOnly, SameSite=Strict cookie. Production also sets `Secure`.
- The CSRF value is returned to the client and stored in a separate SameSite=Strict cookie; refresh requires a matching `X-CSRF-Token` header.
- Each refresh-token history row stores the CSRF hash associated with that exact token generation.
- Refresh lookup and password change/reset use a consistent user-before-session lock order to avoid deadlocks.
- Rotation is serialized and transactional; parallel use of one token permits at most one successful rotation.
- Recognized replay revokes the session and commits the revocation before returning HTTP 401.

### 6.5 Password change and reset

- Administrative CLI reset applies only to student/parent local credentials, writes Argon2id, sets `must_change_password = TRUE`, clears failure state, and revokes active sessions.
- Authenticated password change verifies the current password, writes Argon2id, clears mandatory-change and lock state, revokes prior sessions, and creates a replacement session.
- While `must_change_password` is true, protected application access is limited to the caller's profile, password change, and logout; the public refresh operation remains available and preserves the mandatory-change flag.

## 7. Implemented Indexes and Constraints

In addition to primary-key and unique-constraint indexes:

- `ix_auth_sessions_user_expiry` on `(user_id, expires_at)` where `revoked_at IS NULL`.
- `ix_auth_tokens_user_purpose` on `(user_id, purpose, expires_at)` where both `used_at` and `revoked_at` are null.
- `ix_refresh_tokens_session` on `auth.session_refresh_tokens(session_id)`.
- Primary-key lookup on `auth.login_throttles.bucket_key`.
- Primary-key lookup on `auth.google_login_challenges.nonce_hash`.
- Primary-key lookup on `auth.schema_migrations.name`.

No expiry/window cleanup indexes currently exist for refresh sessions, Google challenges, or throttle buckets beyond those listed above. No dedicated `auth.security_events` reporting index is currently implemented.

## 8. Retention and Cleanup

- Consumed refresh-token hashes remain until the parent session expires and is removed. Session deletion cascades to token history.
- Expired/revoked sessions, expired or consumed Google challenges, and stale throttle buckets are eligible for operational cleanup.
- Cleanup scheduling is **not implemented**.
- Authentication audit events remain append-only and follow the school's future approved security-retention policy.
- Access JWTs and raw credentials are never retained in PostgreSQL.
- Migration ledger rows are permanent operational history and must not be deleted or rewritten by the application.

## 9. Migration and Deployment Guidance

- Apply the canonical bootstrap first, then run the CLI migration command against the target environment.
- Run migrations with the protected administrative connection; the API does not migrate on startup.
- Back up an existing database before applying a new migration.
- Never edit an applied migration; create the next lexically ordered migration file.
- Keep production developer-bootstrap configuration empty.
- As of 2026-12-10, migration `0001_api_authentication.sql` is confirmed only in local development. Production remains unchanged.

## 10. Approved Requirements Not Yet Implemented

1. Full module-profile, capability, record-rule, field-access, and position-derived authorization enforcement.
2. Parent-to-child relationship scoping on family/student business endpoints.
3. Authentication cleanup scheduling and final retention intervals.
4. Token-based account activation, email verification, and password recovery using `auth.one_time_tokens`.
5. Service-account credential authentication.
6. Broader audit coverage and populated request metadata, subject to privacy review.
7. Dedicated authorized workflows for institutional-email changes and Google identity administration.

These gaps do not weaken the approved security model. New business endpoints must implement the missing authorization checks before exposure.

## 11. Product Choice Still Open

`auth.local_credentials.login_name` supports either email addresses or separate usernames. The final parent/student login-screen convention remains a product choice and does not require a schema change.
