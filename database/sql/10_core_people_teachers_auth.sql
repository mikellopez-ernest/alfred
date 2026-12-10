-- Configurable people catalogues
CREATE TABLE IF NOT EXISTS people.sex_codes (
  code varchar(20) PRIMARY KEY, name varchar(120) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS people.organization_types (
  code varchar(50) PRIMARY KEY, name varchar(150) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS people.identifier_types (
  code varchar(30) PRIMARY KEY, name varchar(120) NOT NULL, sensitive boolean NOT NULL DEFAULT true,
  requires_issuing_country boolean NOT NULL DEFAULT false, validation_strategy varchar(50), active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS people.contact_method_types (
  code varchar(20) PRIMARY KEY, name varchar(100) NOT NULL, normalization_strategy varchar(50) NOT NULL,
  verification_supported boolean NOT NULL DEFAULT false, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS people.contact_labels (
  code varchar(40) PRIMARY KEY, name varchar(100) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS people.street_types (
  code varchar(30) PRIMARY KEY, name varchar(100) NOT NULL, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS people.address_types (
  code varchar(30) PRIMARY KEY, name varchar(100) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS people.relationship_types (
  code varchar(30) PRIMARY KEY, name varchar(120) NOT NULL, guardian_capable boolean NOT NULL DEFAULT false,
  organization_allowed boolean NOT NULL DEFAULT false, default_receives_notifications boolean, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS people.legal_status_types (
  code varchar(40) PRIMARY KEY, name varchar(150) NOT NULL, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS people.file_types (
  code varchar(40) PRIMARY KEY, name varchar(150) NOT NULL, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS people.note_categories (
  code varchar(50) PRIMARY KEY, name varchar(150) NOT NULL, default_sensitivity varchar(20) NOT NULL DEFAULT 'restricted',
  active boolean NOT NULL DEFAULT true, CHECK (default_sensitivity IN ('normal','restricted','highly_restricted'))
);

CREATE TABLE IF NOT EXISTS people.parties (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  party_type varchar(20) NOT NULL CHECK (party_type IN ('person','organization')),
  registry_status varchar(20) NOT NULL DEFAULT 'active' CHECK (registry_status IN ('active','archived','merged')),
  merged_into_party_id uuid REFERENCES people.parties(id),
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK (merged_into_party_id IS NULL OR merged_into_party_id <> id),
  CHECK ((registry_status = 'merged') = (merged_into_party_id IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS people.persons (
  party_id uuid PRIMARY KEY REFERENCES people.parties(id) ON DELETE RESTRICT,
  display_name varchar(250) NOT NULL, given_name varchar(120), surname_1 varchar(120), surname_2 varchar(120), preferred_name varchar(120),
  name_structure_status varchar(20) NOT NULL CHECK (name_structure_status IN ('structured','partial','unparsed','generated')),
  birth_date date, sex_code varchar(20) REFERENCES people.sex_codes(code), birth_country_code char(2),
  birth_province varchar(120), birth_municipality varchar(120)
);
CREATE TABLE IF NOT EXISTS people.organizations (
  party_id uuid PRIMARY KEY REFERENCES people.parties(id) ON DELETE RESTRICT,
  legal_name varchar(250) NOT NULL, trade_name varchar(250), organization_type varchar(50) REFERENCES people.organization_types(code)
);
CREATE TABLE IF NOT EXISTS people.students (
  person_id uuid PRIMARY KEY REFERENCES people.persons(party_id) ON DELETE RESTRICT,
  official_student_id varchar(50) NOT NULL UNIQUE, student_email citext NOT NULL UNIQUE, photo_url text,
  created_at timestamptz NOT NULL DEFAULT now(), archived_at timestamptz
);
CREATE TABLE IF NOT EXISTS people.identifiers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE RESTRICT,
  identifier_type varchar(30) NOT NULL REFERENCES people.identifier_types(code), value_encrypted bytea NOT NULL,
  value_hash char(64) NOT NULL, value_last4 varchar(4), key_version smallint NOT NULL CHECK (key_version > 0),
  issuing_country_code char(2), is_primary boolean NOT NULL DEFAULT false, valid_from date, valid_until date,
  verified_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS people.person_nationalities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), person_id uuid NOT NULL REFERENCES people.persons(party_id) ON DELETE CASCADE,
  country_code char(2) NOT NULL, is_primary boolean NOT NULL DEFAULT false, valid_from date, valid_until date,
  CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS people.person_languages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), person_id uuid NOT NULL REFERENCES people.persons(party_id) ON DELETE CASCADE,
  language_code varchar(10) NOT NULL, is_mother_tongue boolean NOT NULL DEFAULT false, understands boolean NOT NULL DEFAULT false,
  speaks boolean, reads boolean, writes boolean, UNIQUE (person_id, language_code)
);
CREATE TABLE IF NOT EXISTS people.contact_methods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE CASCADE,
  method_type varchar(20) NOT NULL REFERENCES people.contact_method_types(code), value varchar(320) NOT NULL,
  normalized_value varchar(320) NOT NULL, label varchar(40) REFERENCES people.contact_labels(code), is_primary boolean NOT NULL DEFAULT false,
  verified_at timestamptz, active boolean NOT NULL DEFAULT true, notes text, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (party_id, method_type, normalized_value)
);
CREATE TABLE IF NOT EXISTS people.addresses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), street_type varchar(30) REFERENCES people.street_types(code), street_name varchar(200) NOT NULL,
  street_number varchar(30), block varchar(30), staircase varchar(30), floor varchar(30), door varchar(30), additional_details varchar(500),
  locality varchar(120), municipality varchar(120) NOT NULL, province varchar(120), postal_code varchar(20), country_code char(2) NOT NULL,
  normalized_hash char(64) NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS people.party_addresses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE CASCADE,
  address_id uuid NOT NULL REFERENCES people.addresses(id) ON DELETE RESTRICT, address_type varchar(30) NOT NULL REFERENCES people.address_types(code),
  is_primary boolean NOT NULL DEFAULT false, valid_from date NOT NULL, valid_until date, CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS people.student_relationships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_person_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE CASCADE,
  related_party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE RESTRICT, relationship_type varchar(30) NOT NULL REFERENCES people.relationship_types(code),
  is_legal_guardian boolean NOT NULL DEFAULT false, receives_notifications boolean, contact_position smallint, notification_priority smallint,
  emergency_priority smallint, valid_from date NOT NULL, valid_until date, notes text, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (student_person_id <> related_party_id), CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS people.student_legal_statuses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_person_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE CASCADE,
  status_type varchar(40) NOT NULL REFERENCES people.legal_status_types(code), status_value boolean NOT NULL, valid_from date, valid_until date,
  details text, recorded_at timestamptz NOT NULL DEFAULT now(), recorded_by uuid NOT NULL,
  CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS people.external_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE CASCADE,
  provider varchar(30) NOT NULL, external_id varchar(250), username citext,
  status varchar(20) NOT NULL CHECK (status IN ('pending','active','suspended','deleted','error')),
  provisioned_at timestamptz, disabled_at timestamptz, last_synced_at timestamptz, last_error_code varchar(100), last_error_message text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR username IS NOT NULL)
);
CREATE TABLE IF NOT EXISTS people.party_files (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE RESTRICT,
  file_type varchar(40) NOT NULL REFERENCES people.file_types(code), storage_provider varchar(30) NOT NULL, storage_key varchar(500) NOT NULL,
  original_filename varchar(255) NOT NULL, content_type varchar(120) NOT NULL, size_bytes bigint NOT NULL CHECK (size_bytes >= 0),
  sha256 char(64) NOT NULL, is_current boolean NOT NULL DEFAULT true, uploaded_at timestamptz NOT NULL DEFAULT now(), uploaded_by uuid NOT NULL, archived_at timestamptz
);
CREATE TABLE IF NOT EXISTS people.party_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), party_id uuid NOT NULL REFERENCES people.parties(id) ON DELETE RESTRICT,
  category varchar(50) NOT NULL REFERENCES people.note_categories(code), content text NOT NULL,
  sensitivity varchar(20) NOT NULL CHECK (sensitivity IN ('normal','restricted','highly_restricted')),
  valid_from date, valid_until date, created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS people.student_additional_official_data (
  student_person_id uuid PRIMARY KEY REFERENCES people.students(person_id) ON DELETE RESTRICT,
  nuss_encrypted bytea, nuss_last4 varchar(4), nuss_key_version smallint,
  mutual_insurer varchar(250), insurance_number_encrypted bytea, insurance_number_last4 varchar(4), insurance_number_key_version smallint,
  insurance_date date, family_reported_situation text, family_agreed_action text, family_situation_date date,
  school_relevant_situation text, school_agreed_action text, school_situation_date date,
  official_updated_at timestamptz, imported_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((nuss_encrypted IS NULL) = (nuss_key_version IS NULL)),
  CHECK ((insurance_number_encrypted IS NULL) = (insurance_number_key_version IS NULL))
);

-- Teacher catalogues and records
CREATE TABLE IF NOT EXISTS teachers.specialties (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(50) NOT NULL UNIQUE, name varchar(150) NOT NULL UNIQUE,
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS teachers.appointment_types (
  code varchar(40) PRIMARY KEY, name varchar(150) NOT NULL, description text, is_permanent boolean NOT NULL DEFAULT false,
  requires_end_date boolean NOT NULL DEFAULT false, official_code varchar(80), active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS teachers.leave_types (
  code varchar(50) PRIMARY KEY, name varchar(150) NOT NULL, description text, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS teachers.teachers (
  person_id uuid PRIMARY KEY REFERENCES people.persons(party_id) ON DELETE RESTRICT, teacher_code varchar(50) NOT NULL UNIQUE,
  institutional_email citext NOT NULL UNIQUE, xtec_email citext UNIQUE, photo_url text, teaching_started_on date, joined_school_on date,
  experience_notes text, interests text, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  archived_at timestamptz, version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (xtec_email IS NULL OR xtec_email <> institutional_email)
);
CREATE TABLE IF NOT EXISTS teachers.teacher_specialties (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  specialty_id uuid NOT NULL REFERENCES teachers.specialties(id) ON DELETE RESTRICT, is_primary boolean NOT NULL DEFAULT false,
  valid_from date NOT NULL, valid_until date, notes text, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS teachers.employment_periods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  appointment_type varchar(40) NOT NULL REFERENCES teachers.appointment_types(code), status varchar(20) NOT NULL CHECK (status IN ('planned','active','ended','cancelled')),
  starts_on date NOT NULL, ends_on date, work_fraction numeric(5,4), weekly_hours numeric(6,2), is_primary boolean NOT NULL DEFAULT true, notes text,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on IS NULL OR ends_on >= starts_on),
  CHECK (work_fraction IS NULL OR (work_fraction > 0 AND work_fraction <= 1)), CHECK (weekly_hours IS NULL OR weekly_hours >= 0),
  CHECK (status <> 'ended' OR ends_on IS NOT NULL)
);
CREATE TABLE IF NOT EXISTS teachers.leave_periods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  leave_type varchar(50) REFERENCES teachers.leave_types(code), status varchar(20) NOT NULL CHECK (status IN ('planned','active','ended','cancelled')),
  starts_on date NOT NULL, ends_on date, reason text, administrative_notes text, created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, closed_at timestamptz, closed_by uuid,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on IS NULL OR ends_on >= starts_on),
  CHECK (status <> 'ended' OR (ends_on IS NOT NULL AND closed_at IS NOT NULL AND closed_by IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS teachers.substitution_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), leave_period_id uuid NOT NULL REFERENCES teachers.leave_periods(id) ON DELETE RESTRICT,
  substitute_teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('planned','active','ended','cancelled')), starts_on date NOT NULL, ends_on date, notes text,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on IS NULL OR ends_on >= starts_on)
);
CREATE TABLE IF NOT EXISTS teachers.onboarding_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), person_id uuid NOT NULL REFERENCES people.persons(party_id) ON DELETE RESTRICT,
  teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT, status varchar(20) NOT NULL CHECK (status IN ('submitted','completed','rejected','error','archived')),
  requested_teacher_code varchar(50), requested_institutional_email citext, requested_specialty_id uuid REFERENCES teachers.specialties(id),
  requested_appointment_type varchar(40) REFERENCES teachers.appointment_types(code), requested_work_fraction numeric(5,4),
  reduction_requested boolean NOT NULL DEFAULT false, reduction_reason text, reduction_supporting_file_id uuid REFERENCES people.party_files(id),
  submitted_at timestamptz NOT NULL, submitted_by uuid NOT NULL, processed_at timestamptz, processed_by uuid, rejected_at timestamptz,
  rejection_reason text, processing_error text, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (requested_work_fraction IS NULL OR (requested_work_fraction > 0 AND requested_work_fraction <= 1)),
  CHECK (reduction_requested OR (reduction_reason IS NULL AND reduction_supporting_file_id IS NULL)),
  CHECK (status <> 'completed' OR (teacher_id IS NOT NULL AND processed_at IS NOT NULL AND processed_by IS NOT NULL)),
  CHECK (status <> 'rejected' OR (rejected_at IS NOT NULL AND rejection_reason IS NOT NULL AND processed_by IS NOT NULL))
);

-- Authentication
CREATE TABLE IF NOT EXISTS auth.users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), person_id uuid NOT NULL UNIQUE REFERENCES people.persons(party_id) ON DELETE RESTRICT,
  account_type varchar(20) NOT NULL CHECK (account_type IN ('teacher','student','parent')),
  status varchar(20) NOT NULL CHECK (status IN ('pending','active','locked','disabled')),
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), last_login_at timestamptz,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0)
);
CREATE TABLE IF NOT EXISTS auth.google_identities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  google_subject varchar(255) NOT NULL UNIQUE, email citext NOT NULL UNIQUE, hosted_domain citext NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(), last_login_at timestamptz
);
CREATE TABLE IF NOT EXISTS auth.local_credentials (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE, login_name citext NOT NULL UNIQUE, password_hash text NOT NULL,
  algorithm varchar(40) NOT NULL, algorithm_parameters jsonb NOT NULL DEFAULT '{}'::jsonb, password_changed_at timestamptz NOT NULL,
  must_change_password boolean NOT NULL DEFAULT false, failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts >= 0),
  locked_until timestamptz, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS auth.sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  refresh_token_hash text NOT NULL UNIQUE, created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL,
  last_used_at timestamptz, revoked_at timestamptz, device_name varchar(200), ip_address inet, user_agent text,
  CHECK (expires_at > created_at)
);
CREATE TABLE IF NOT EXISTS auth.one_time_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  purpose varchar(30) NOT NULL CHECK (purpose IN ('activation','verify_email','password_reset')), token_hash text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL, used_at timestamptz, revoked_at timestamptz,
  CHECK (expires_at > created_at)
);
CREATE TABLE IF NOT EXISTS auth.service_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL, description text,
  status varchar(20) NOT NULL CHECK (status IN ('active','disabled','retired')), created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(), last_authenticated_at timestamptz
);
CREATE TABLE IF NOT EXISTS auth.security_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  service_account_id uuid REFERENCES auth.service_accounts(id) ON DELETE SET NULL, event_type varchar(50) NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT now(), ip_address inet, user_agent text, details jsonb NOT NULL DEFAULT '{}'::jsonb,
  CHECK (num_nonnulls(user_id, service_account_id) <= 1)
);
