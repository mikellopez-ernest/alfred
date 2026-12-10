# Authentication Database Specification

Status: agreed initial specification.

## 1. Purpose

The `auth` PostgreSQL schema authenticates the people who use A.L.F.R.E.D.

Authentication methods are fixed by account type:

- Teachers authenticate only through Google using their verified `@iernestlluch.cat` account.
- Students authenticate with an A.L.F.R.E.D. username or email and password.
- Parents authenticate with their own A.L.F.R.E.D. username or email and password.

Authorization—what an authenticated user or service may see or do—is defined in [Modular Authorization and Access-Control Database Specification](access-control.md).

## 2. Principles

1. Every application user is linked to one natural person in `people.persons`.
2. A parent has one account even when related to several students. Child access derives from `people.student_relationships`.
3. Teachers never receive a local password credential.
4. Google identity uses Google's stable subject identifier, not email alone.
5. Teacher login also requires a verified email in the `iernestlluch.cat` hosted domain.
6. Local passwords are one-way derived hashes and are never encrypted, reversible, logged, or returned by an API.
7. Password verification uses a maintained security library, not custom cryptographic code.
8. Argon2id is preferred. PBKDF2-HMAC-SHA256 is accepted when configured with a strong iteration count and a unique random salt.
9. Refresh and one-time tokens are stored only as hashes.
10. Authentication security events are append-only.
11. Background integrations use named service accounts. Their credentials remain in a secret manager and are never stored in these tables.

## 3. Relationships

```mermaid
erDiagram
    PERSONS ||--o| USERS : authenticates_as
    USERS ||--o| GOOGLE_IDENTITIES : may_use
    USERS ||--o| LOCAL_CREDENTIALS : may_use
    USERS ||--o{ SESSIONS : opens
    USERS ||--o{ ONE_TIME_TOKENS : receives
    USERS ||--o{ SECURITY_EVENTS : generates
    SERVICE_ACCOUNTS ||--o{ SECURITY_EVENTS : generates
```

`PERSONS` represents `people.persons`. All other entities belong to `auth`.

## 4. Tables

### 4.1 `auth.users`

One A.L.F.R.E.D. application account.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `person_id` | UUID | No | Unique FK to `people.persons.party_id` |
| `account_type` | VARCHAR(20) | No | `teacher`, `student`, or `parent` |
| `status` | VARCHAR(20) | No | `pending`, `active`, `locked`, or `disabled` |
| `created_at` | TIMESTAMPTZ | No | Creation timestamp |
| `updated_at` | TIMESTAMPTZ | No | Latest update timestamp |
| `last_login_at` | TIMESTAMPTZ | Yes | Latest successful login |
| `version` | INTEGER | No | Optimistic concurrency counter; default `1` |

Rules:

- `account_type = teacher` requires a matching `teachers.teachers` row.
- `account_type = student` requires a matching `people.students` row.
- `account_type = parent` requires the person to participate in at least one active or historically valid `people.student_relationships` row before student data is exposed.
- `disabled` accounts cannot authenticate or refresh sessions.
- `locked` accounts cannot use local credentials until unlocked; Google teacher access may also be administratively locked.

### 4.2 `auth.google_identities`

Google identity used exclusively by teachers.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `user_id` | UUID | No | Unique FK to `auth.users.id` |
| `google_subject` | VARCHAR(255) | No | Unique stable Google/OIDC `sub` identifier |
| `email` | CITEXT | No | Verified institutional email |
| `hosted_domain` | CITEXT | No | Must equal `iernestlluch.cat` |
| `created_at` | TIMESTAMPTZ | No | First linked login |
| `last_login_at` | TIMESTAMPTZ | Yes | Latest successful Google login |

Rules:

- The linked user must have `account_type = teacher`.
- The email must equal the corresponding `teachers.teachers.institutional_email` after normalization.
- Login requires Google's email-verification claim and hosted-domain verification.
- Email changes do not create a new identity when `google_subject` remains the same; the institutional teacher email and identity record are updated together through an authorized workflow.

### 4.3 `auth.local_credentials`

Password credential used by students and parents.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `user_id` | UUID | No | Primary key and FK to `auth.users.id` |
| `login_name` | CITEXT | No | Unique normalized username or email |
| `password_hash` | TEXT | No | Complete encoded password hash |
| `algorithm` | VARCHAR(40) | No | For example `argon2id` or `pbkdf2_sha256` |
| `algorithm_parameters` | JSONB | No | Validated non-secret parameters used by this hash |
| `password_changed_at` | TIMESTAMPTZ | No | Latest password assignment/change |
| `must_change_password` | BOOLEAN | No | Default `FALSE` |
| `failed_attempts` | INTEGER | No | Non-negative consecutive failures; default `0` |
| `locked_until` | TIMESTAMPTZ | Yes | Temporary lockout expiration |
| `updated_at` | TIMESTAMPTZ | No | Latest credential update |

Rules:

- The linked user must have `account_type = student` or `parent`.
- `password_hash` contains the salt and derived hash in the standard library encoding. The separate algorithm fields allow policy inspection and controlled rehash decisions.
- Successful login resets `failed_attempts` and may transparently rehash an outdated password using the current policy.
- Authentication responses never reveal whether a particular username belongs to a parent or student.

### 4.4 `auth.sessions`

Server-side record for browser and mobile refresh sessions.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `user_id` | UUID | No | FK to `auth.users.id` |
| `refresh_token_hash` | TEXT | No | Unique hash of the issued refresh token |
| `created_at` | TIMESTAMPTZ | No | Session creation |
| `expires_at` | TIMESTAMPTZ | No | Absolute expiration |
| `last_used_at` | TIMESTAMPTZ | Yes | Latest successful refresh |
| `revoked_at` | TIMESTAMPTZ | Yes | Logout or administrative revocation |
| `device_name` | VARCHAR(200) | Yes | User-facing device description |
| `ip_address` | INET | Yes | Restricted security information |
| `user_agent` | TEXT | Yes | Restricted client information |

Short-lived access tokens are not stored. A session is invalid when expired, revoked, or owned by a non-active user.

### 4.5 `auth.one_time_tokens`

Used for account activation, local-email verification, and password recovery.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `user_id` | UUID | No | FK to `auth.users.id` |
| `purpose` | VARCHAR(30) | No | `activation`, `verify_email`, or `password_reset` |
| `token_hash` | TEXT | No | Unique hash; raw token is never stored |
| `created_at` | TIMESTAMPTZ | No | Creation timestamp |
| `expires_at` | TIMESTAMPTZ | No | Expiration timestamp |
| `used_at` | TIMESTAMPTZ | Yes | First successful use |
| `revoked_at` | TIMESTAMPTZ | Yes | Explicit invalidation |

Tokens are single-use, purpose-bound, and invalid after expiration, use, revocation, or user disablement.

### 4.6 `auth.security_events`

Append-only authentication audit.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `user_id` | UUID | Yes | FK when the user can be safely resolved |
| `service_account_id` | UUID | Yes | FK when a background service can be safely resolved |
| `event_type` | VARCHAR(50) | No | Login success/failure, lockout, password change/reset, session refresh/revocation, or identity-link event |
| `occurred_at` | TIMESTAMPTZ | No | Event time |
| `ip_address` | INET | Yes | Restricted security information |
| `user_agent` | TEXT | Yes | Restricted client information |
| `details` | JSONB | No | Validated non-secret diagnostic data; default `{}` |

Passwords, raw tokens, password hashes, Google tokens, and secrets are forbidden in `details`.

Exactly zero or one of `user_id` and `service_account_id` is populated.

### 4.7 `auth.service_accounts`

Identity metadata for integrations and scheduled processes. Authentication secrets are external.

| Field | Type | Null | Rules |
| --- | --- | ---: | --- |
| `id` | UUID | No | Primary key |
| `code` | VARCHAR(80) | No | Unique stable code |
| `name` | VARCHAR(180) | No | Display name |
| `description` | TEXT | Yes | Intended integration or process |
| `status` | VARCHAR(20) | No | `active`, `disabled`, or `retired` |
| `created_at` | TIMESTAMPTZ | No | Creation time |
| `updated_at` | TIMESTAMPTZ | No | Latest update |
| `last_authenticated_at` | TIMESTAMPTZ | Yes | Latest verified service authentication |

Disabling a service account prevents new authorization. API keys, client secrets, private keys, and raw tokens are forbidden in this table.

## 5. Authentication flows

### 5.1 Teacher Google login

1. Validate the Google/OIDC signature, issuer, audience, expiry, email verification, and hosted domain.
2. Resolve `auth.google_identities.google_subject`.
3. Confirm the linked active user is a teacher and the verified email matches the canonical institutional email.
4. Create an `auth.sessions` row and record the successful event.

### 5.2 Parent or student password login

1. Normalize `login_name` and load the credential without revealing account type.
2. Apply lockout/rate-limit checks.
3. Verify the encoded password hash with the configured library.
4. On success, reset failure state, optionally rehash, create a session, and record the event.
5. On failure, update failure/lockout state and record a non-sensitive event.

## 6. Indexes and constraints

Required constraints include:

- Unique `auth.users.person_id`.
- Unique `auth.google_identities.google_subject` and `user_id`.
- Unique case-insensitive Google email and local `login_name`.
- Unique `auth.local_credentials.user_id`.
- Unique token hashes for sessions and one-time tokens.
- Indexes on active sessions by user and expiration.
- Indexes on one-time tokens by user, purpose, and expiration.
- Index on security events by user and descending occurrence time.
- Unique service-account code and security-event index by service account and descending occurrence time.

## 7. Open choice

The schema supports either email addresses or separate usernames in `local_credentials.login_name`. The product decision about which identifier parents and students will enter on the login screen remains open; it does not require a schema change.
