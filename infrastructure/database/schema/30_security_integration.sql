-- Odoo-inspired modular authorization
CREATE TABLE IF NOT EXISTS security.modules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(60) NOT NULL UNIQUE, name varchar(150) NOT NULL,
  description text, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS security.resources (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), module_id uuid NOT NULL REFERENCES security.modules(id) ON DELETE CASCADE,
  code varchar(100) NOT NULL, name varchar(180) NOT NULL, requires_scoped_rule boolean NOT NULL DEFAULT true,
  active boolean NOT NULL DEFAULT true, UNIQUE (module_id, code)
);
CREATE TABLE IF NOT EXISTS security.resource_fields (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), resource_id uuid NOT NULL REFERENCES security.resources(id) ON DELETE CASCADE,
  code varchar(100) NOT NULL, name varchar(180) NOT NULL,
  sensitivity varchar(20) NOT NULL CHECK (sensitivity IN ('ordinary','restricted','sensitive','encrypted')),
  masking_strategy varchar(50), active boolean NOT NULL DEFAULT true, UNIQUE (resource_id, code)
);
CREATE TABLE IF NOT EXISTS security.module_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), module_id uuid NOT NULL REFERENCES security.modules(id) ON DELETE CASCADE,
  code varchar(80) NOT NULL, name varchar(180) NOT NULL, description text, active boolean NOT NULL DEFAULT true,
  display_order integer NOT NULL DEFAULT 0, UNIQUE (module_id, code)
);
CREATE TABLE IF NOT EXISTS security.profile_inheritance (
  profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE,
  implied_profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE,
  PRIMARY KEY (profile_id, implied_profile_id), CHECK (profile_id <> implied_profile_id)
);
CREATE TABLE IF NOT EXISTS security.profile_access_rights (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE,
  resource_id uuid NOT NULL REFERENCES security.resources(id) ON DELETE CASCADE, can_read boolean NOT NULL DEFAULT false,
  can_create boolean NOT NULL DEFAULT false, can_update boolean NOT NULL DEFAULT false, can_delete boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (profile_id, resource_id)
);
CREATE TABLE IF NOT EXISTS security.capabilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), module_id uuid NOT NULL REFERENCES security.modules(id) ON DELETE CASCADE,
  code varchar(100) NOT NULL, name varchar(180) NOT NULL, description text,
  sensitivity varchar(20) NOT NULL CHECK (sensitivity IN ('ordinary','restricted','critical')),
  active boolean NOT NULL DEFAULT true, UNIQUE (module_id, code)
);
CREATE TABLE IF NOT EXISTS security.profile_capabilities (
  profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE,
  capability_id uuid NOT NULL REFERENCES security.capabilities(id) ON DELETE CASCADE, PRIMARY KEY (profile_id, capability_id)
);
CREATE TABLE IF NOT EXISTS security.record_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), resource_id uuid NOT NULL REFERENCES security.resources(id) ON DELETE CASCADE,
  code varchar(100) NOT NULL, name varchar(200) NOT NULL, rule_scope varchar(20) NOT NULL CHECK (rule_scope IN ('global','profile')),
  rule_type varchar(60) NOT NULL, parameters jsonb NOT NULL DEFAULT '{}'::jsonb,
  applies_read boolean NOT NULL DEFAULT true, applies_create boolean NOT NULL DEFAULT true,
  applies_update boolean NOT NULL DEFAULT true, applies_delete boolean NOT NULL DEFAULT true,
  active boolean NOT NULL DEFAULT true, UNIQUE (resource_id, code), CHECK (jsonb_typeof(parameters) = 'object')
);
CREATE TABLE IF NOT EXISTS security.record_rule_profiles (
  record_rule_id uuid NOT NULL REFERENCES security.record_rules(id) ON DELETE CASCADE,
  profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE, PRIMARY KEY (record_rule_id, profile_id)
);
CREATE TABLE IF NOT EXISTS security.field_access_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE,
  resource_field_id uuid NOT NULL REFERENCES security.resource_fields(id) ON DELETE CASCADE,
  read_mode varchar(20) NOT NULL CHECK (read_mode IN ('hidden','masked','full')),
  can_update boolean NOT NULL DEFAULT false, can_decrypt boolean NOT NULL DEFAULT false,
  UNIQUE (profile_id, resource_field_id), CHECK (NOT can_decrypt OR read_mode = 'full')
);
CREATE TABLE IF NOT EXISTS security.principals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), principal_type varchar(20) NOT NULL CHECK (principal_type IN ('user','service')),
  user_id uuid UNIQUE REFERENCES auth.users(id) ON DELETE RESTRICT,
  service_account_id uuid UNIQUE REFERENCES auth.service_accounts(id) ON DELETE RESTRICT,
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((principal_type = 'user' AND user_id IS NOT NULL AND service_account_id IS NULL) OR
         (principal_type = 'service' AND service_account_id IS NOT NULL AND user_id IS NULL))
);
CREATE TABLE IF NOT EXISTS security.position_profile_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), position_type_id uuid NOT NULL REFERENCES organization.position_types(id) ON DELETE CASCADE,
  profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (position_type_id, profile_id)
);
CREATE TABLE IF NOT EXISTS security.account_type_profile_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), account_type varchar(20) NOT NULL CHECK (account_type IN ('student','parent')),
  profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE CASCADE, active boolean NOT NULL DEFAULT true,
  UNIQUE (account_type, profile_id)
);
CREATE TABLE IF NOT EXISTS security.direct_profile_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), principal_id uuid NOT NULL REFERENCES security.principals(id) ON DELETE RESTRICT,
  profile_id uuid NOT NULL REFERENCES security.module_profiles(id) ON DELETE RESTRICT,
  academic_year_id uuid REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  starts_at timestamptz NOT NULL, ends_at timestamptz, reason text NOT NULL,
  created_by_principal_id uuid NOT NULL REFERENCES security.principals(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(), revoked_at timestamptz,
  revoked_by_principal_id uuid REFERENCES security.principals(id) ON DELETE RESTRICT,
  CHECK (ends_at IS NULL OR ends_at > starts_at), CHECK ((revoked_at IS NULL) = (revoked_by_principal_id IS NULL))
);
CREATE TABLE IF NOT EXISTS security.direct_assignment_scopes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), direct_assignment_id uuid NOT NULL REFERENCES security.direct_profile_assignments(id) ON DELETE CASCADE,
  scope_kind varchar(30) NOT NULL CHECK (scope_kind IN ('academic_year','annual_level','class_group','teaching_group','department','evaluation_period','student')),
  academic_year_id uuid REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  academic_year_level_id uuid REFERENCES academic.academic_year_levels(id) ON DELETE RESTRICT,
  class_group_id uuid REFERENCES academic.class_groups(id) ON DELETE RESTRICT,
  teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  department_id uuid REFERENCES academic.departments(id) ON DELETE RESTRICT,
  evaluation_period_id uuid,
  student_id uuid REFERENCES people.students(person_id) ON DELETE RESTRICT,
  CHECK (num_nonnulls(academic_year_id, academic_year_level_id, class_group_id, teaching_group_id, department_id, evaluation_period_id, student_id) = 1)
);
CREATE TABLE IF NOT EXISTS security.access_audit_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), principal_id uuid REFERENCES security.principals(id) ON DELETE RESTRICT,
  module_id uuid NOT NULL REFERENCES security.modules(id) ON DELETE RESTRICT,
  resource_id uuid REFERENCES security.resources(id) ON DELETE RESTRICT,
  capability_id uuid REFERENCES security.capabilities(id) ON DELETE RESTRICT, operation varchar(30) NOT NULL,
  decision varchar(10) NOT NULL CHECK (decision IN ('allow','deny')), reason_code varchar(80) NOT NULL,
  resource_identity_masked varchar(300), purpose varchar(300), request_correlation_id uuid, ip_address inet, user_agent text,
  occurred_at timestamptz NOT NULL DEFAULT now(), details jsonb NOT NULL DEFAULT '{}'::jsonb, CHECK (jsonb_typeof(details) = 'object')
);

-- External-system correspondences. Secrets remain outside the database.
CREATE TABLE IF NOT EXISTS integration.providers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(50) NOT NULL UNIQUE, name varchar(150) NOT NULL,
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_external_accounts_provider' AND conrelid = 'people.external_accounts'::regclass) THEN
    ALTER TABLE people.external_accounts
      ADD CONSTRAINT fk_external_accounts_provider FOREIGN KEY (provider) REFERENCES integration.providers(code) ON DELETE RESTRICT;
  END IF;
END
$do$;

CREATE TABLE IF NOT EXISTS integration.subject_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  subject_id uuid NOT NULL REFERENCES academic.subjects(id) ON DELETE RESTRICT, level_id uuid REFERENCES academic.levels(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.level_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  level_id uuid NOT NULL REFERENCES academic.levels(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.class_group_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  class_group_id uuid NOT NULL REFERENCES academic.class_groups(id) ON DELETE RESTRICT, academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.teaching_group_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  teaching_group_id uuid NOT NULL REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT, academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.teacher_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.student_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.room_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  room_id uuid NOT NULL REFERENCES scheduling.rooms(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.activity_type_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  activity_type_id uuid NOT NULL REFERENCES scheduling.activity_types(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS integration.position_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  position_id uuid NOT NULL REFERENCES organization.positions(id) ON DELETE RESTRICT, academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
