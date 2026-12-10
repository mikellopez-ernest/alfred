-- Configurable evaluation workflows
CREATE TABLE IF NOT EXISTS evaluation.period_types (
  code varchar(30) PRIMARY KEY, name varchar(150) NOT NULL, description text,
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS evaluation.workflows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL,
  description text, active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS evaluation.workflow_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), workflow_id uuid NOT NULL REFERENCES evaluation.workflows(id) ON DELETE RESTRICT,
  version_number integer NOT NULL CHECK (version_number > 0), status varchar(20) NOT NULL CHECK (status IN ('draft','published','retired')),
  created_from_version_id uuid REFERENCES evaluation.workflow_versions(id) ON DELETE RESTRICT,
  published_at timestamptz, published_by uuid, retired_at timestamptz, retired_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  UNIQUE (workflow_id, version_number),
  CHECK ((status = 'draft') OR (published_at IS NOT NULL AND published_by IS NOT NULL)),
  CHECK ((status <> 'retired') OR (retired_at IS NOT NULL AND retired_by IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS evaluation.workflow_stages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), workflow_version_id uuid NOT NULL REFERENCES evaluation.workflow_versions(id) ON DELETE CASCADE,
  code varchar(80) NOT NULL, name varchar(180) NOT NULL, display_order integer NOT NULL DEFAULT 0,
  teachers_can_edit boolean NOT NULL DEFAULT false, tutors_can_edit boolean NOT NULL DEFAULT false,
  coordinators_can_edit boolean NOT NULL DEFAULT false, evaluation_board_can_edit boolean NOT NULL DEFAULT false,
  management_can_edit boolean NOT NULL DEFAULT false, results_visible boolean NOT NULL DEFAULT false,
  is_closed_stage boolean NOT NULL DEFAULT false, UNIQUE (workflow_version_id, code)
);
CREATE TABLE IF NOT EXISTS evaluation.evaluation_periods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  calendar_period_id uuid REFERENCES academic.calendar_periods(id) ON DELETE RESTRICT, code varchar(60) NOT NULL, name varchar(150) NOT NULL,
  period_type varchar(30) NOT NULL REFERENCES evaluation.period_types(code) ON DELETE RESTRICT,
  starts_on date, ends_on date, entry_opens_at timestamptz, entry_closes_at timestamptz,
  status varchar(20) NOT NULL CHECK (status IN ('planned','open','closed','published','archived')),
  workflow_version_id uuid NOT NULL REFERENCES evaluation.workflow_versions(id) ON DELETE RESTRICT, workflow_stage varchar(80) NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (academic_year_id, code),
  CHECK (ends_on IS NULL OR starts_on IS NULL OR ends_on >= starts_on),
  CHECK (entry_closes_at IS NULL OR entry_opens_at IS NULL OR entry_closes_at >= entry_opens_at)
);
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_direct_scope_evaluation_period' AND conrelid = 'security.direct_assignment_scopes'::regclass) THEN
    ALTER TABLE security.direct_assignment_scopes
      ADD CONSTRAINT fk_direct_scope_evaluation_period FOREIGN KEY (evaluation_period_id) REFERENCES evaluation.evaluation_periods(id) ON DELETE RESTRICT;
  END IF;
END
$do$;

-- Versioned forms and choice sets
CREATE TABLE IF NOT EXISTS evaluation.forms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL, description text,
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS evaluation.form_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), form_id uuid NOT NULL REFERENCES evaluation.forms(id) ON DELETE RESTRICT,
  version_number integer NOT NULL CHECK (version_number > 0), status varchar(20) NOT NULL CHECK (status IN ('draft','published','retired')),
  created_from_version_id uuid REFERENCES evaluation.form_versions(id) ON DELETE RESTRICT, published_at timestamptz, published_by uuid,
  retired_at timestamptz, retired_by uuid, created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, UNIQUE (form_id, version_number),
  CHECK ((status = 'draft') OR (published_at IS NOT NULL AND published_by IS NOT NULL)),
  CHECK ((status <> 'retired') OR (retired_at IS NOT NULL AND retired_by IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS evaluation.fields (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, default_name varchar(180) NOT NULL, description text,
  value_type varchar(20) NOT NULL CHECK (value_type IN ('choice','short_text','long_text','boolean','integer','decimal','date')),
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS evaluation.choice_sets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL, description text,
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS evaluation.choice_options (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), choice_set_id uuid NOT NULL REFERENCES evaluation.choice_sets(id) ON DELETE RESTRICT,
  code varchar(80) NOT NULL, semantic_description text, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (choice_set_id, code)
);
CREATE TABLE IF NOT EXISTS evaluation.choice_set_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), choice_set_id uuid NOT NULL REFERENCES evaluation.choice_sets(id) ON DELETE RESTRICT,
  version_number integer NOT NULL CHECK (version_number > 0), status varchar(20) NOT NULL CHECK (status IN ('draft','published','retired')),
  created_from_version_id uuid REFERENCES evaluation.choice_set_versions(id) ON DELETE RESTRICT,
  published_at timestamptz, published_by uuid, retired_at timestamptz, retired_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  UNIQUE (choice_set_id, version_number),
  CHECK ((status = 'draft') OR (published_at IS NOT NULL AND published_by IS NOT NULL)),
  CHECK ((status <> 'retired') OR (retired_at IS NOT NULL AND retired_by IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS evaluation.choice_set_version_options (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), choice_set_version_id uuid NOT NULL REFERENCES evaluation.choice_set_versions(id) ON DELETE CASCADE,
  choice_option_id uuid NOT NULL REFERENCES evaluation.choice_options(id) ON DELETE RESTRICT, label varchar(500) NOT NULL,
  short_label varchar(80), color char(7), outcome_code varchar(30) CHECK (outcome_code IN ('recovered','not_recovered','not_graded','not_applicable')),
  display_order integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (choice_set_version_id, choice_option_id), CHECK (color IS NULL OR color ~ '^#[0-9A-F]{6}$')
);
CREATE TABLE IF NOT EXISTS evaluation.form_fields (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), form_version_id uuid NOT NULL REFERENCES evaluation.form_versions(id) ON DELETE CASCADE,
  field_id uuid NOT NULL REFERENCES evaluation.fields(id) ON DELETE RESTRICT,
  choice_set_version_id uuid REFERENCES evaluation.choice_set_versions(id) ON DELETE RESTRICT,
  label varchar(180) NOT NULL, help_text text, required boolean NOT NULL DEFAULT false, display_order integer NOT NULL DEFAULT 0,
  minimum_numeric_value numeric(14,4), maximum_numeric_value numeric(14,4), maximum_text_length integer,
  ui_config jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (form_version_id, field_id), CHECK (maximum_numeric_value IS NULL OR minimum_numeric_value IS NULL OR maximum_numeric_value >= minimum_numeric_value),
  CHECK (maximum_text_length IS NULL OR maximum_text_length > 0), CHECK (jsonb_typeof(ui_config) = 'object')
);
CREATE TABLE IF NOT EXISTS evaluation.configurations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), evaluation_period_id uuid NOT NULL REFERENCES evaluation.evaluation_periods(id) ON DELETE RESTRICT,
  curriculum_subject_id uuid NOT NULL REFERENCES academic.curriculum_subjects(id) ON DELETE RESTRICT,
  teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  form_version_id uuid NOT NULL REFERENCES evaluation.form_versions(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('draft','open','locked','closed')),
  opened_at timestamptz, opened_by uuid, locked_at timestamptz, locked_by uuid, closed_at timestamptz, closed_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_evaluation_configuration_base
  ON evaluation.configurations(evaluation_period_id, curriculum_subject_id) WHERE teaching_group_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_evaluation_configuration_group
  ON evaluation.configurations(evaluation_period_id, curriculum_subject_id, teaching_group_id) WHERE teaching_group_id IS NOT NULL;

-- Evaluation boards and versioned final results
CREATE TABLE IF NOT EXISTS evaluation.board_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), evaluation_period_id uuid NOT NULL REFERENCES evaluation.evaluation_periods(id) ON DELETE RESTRICT,
  class_group_id uuid NOT NULL REFERENCES academic.class_groups(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('planned','open','completed','cancelled')),
  scheduled_at timestamptz, started_at timestamptz, completed_at timestamptz,
  chair_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, secretary_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
  agreement_text text, agreement_updated_by uuid REFERENCES auth.users(id) ON DELETE RESTRICT, agreement_updated_at timestamptz,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (evaluation_period_id, class_group_id),
  CHECK (status <> 'completed' OR (started_at IS NOT NULL AND completed_at IS NOT NULL)),
  CHECK (completed_at IS NULL OR started_at IS NULL OR completed_at >= started_at)
);
CREATE TABLE IF NOT EXISTS evaluation.results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_subject_enrolment_id uuid NOT NULL REFERENCES academic.student_subject_enrolments(id) ON DELETE RESTRICT,
  evaluation_period_id uuid NOT NULL REFERENCES evaluation.evaluation_periods(id) ON DELETE RESTRICT, current_revision_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (student_subject_enrolment_id, evaluation_period_id)
);
CREATE TABLE IF NOT EXISTS evaluation.result_revisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), result_id uuid NOT NULL REFERENCES evaluation.results(id) ON DELETE RESTRICT,
  revision_number integer NOT NULL CHECK (revision_number > 0), previous_revision_id uuid REFERENCES evaluation.result_revisions(id) ON DELETE RESTRICT,
  configuration_id uuid NOT NULL REFERENCES evaluation.configurations(id) ON DELETE RESTRICT,
  form_version_id uuid NOT NULL REFERENCES evaluation.form_versions(id) ON DELETE RESTRICT,
  board_session_id uuid REFERENCES evaluation.board_sessions(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('draft','confirmed','published','superseded')), correction_reason text,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, confirmed_at timestamptz, confirmed_by uuid,
  published_at timestamptz, published_by uuid, UNIQUE (result_id, revision_number)
);
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_results_current_revision' AND conrelid = 'evaluation.results'::regclass) THEN
    ALTER TABLE evaluation.results
      ADD CONSTRAINT fk_results_current_revision FOREIGN KEY (current_revision_id) REFERENCES evaluation.result_revisions(id) ON DELETE RESTRICT;
  END IF;
END
$do$;
CREATE TABLE IF NOT EXISTS evaluation.result_values (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), result_revision_id uuid NOT NULL REFERENCES evaluation.result_revisions(id) ON DELETE RESTRICT,
  form_field_id uuid NOT NULL REFERENCES evaluation.form_fields(id) ON DELETE RESTRICT,
  choice_set_version_option_id uuid REFERENCES evaluation.choice_set_version_options(id) ON DELETE RESTRICT,
  short_text_value varchar(500), long_text_value text, boolean_value boolean, integer_value bigint,
  decimal_value numeric(14,4), date_value date, created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  UNIQUE (result_revision_id, form_field_id),
  CHECK (num_nonnulls(choice_set_version_option_id, short_text_value, long_text_value, boolean_value, integer_value, decimal_value, date_value) = 1)
);
CREATE TABLE IF NOT EXISTS evaluation.tutor_comments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), evaluation_period_id uuid NOT NULL REFERENCES evaluation.evaluation_periods(id) ON DELETE RESTRICT,
  enrolment_id uuid NOT NULL REFERENCES academic.enrolments(id) ON DELETE RESTRICT, comment text, updated_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), version integer NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (evaluation_period_id, enrolment_id)
);

-- Annual pending-subject recovery
CREATE TABLE IF NOT EXISTS evaluation.pending_processes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL UNIQUE REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL,
  choice_set_version_id uuid NOT NULL REFERENCES evaluation.choice_set_versions(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('planned','open','closed','archived')), opens_at timestamptz, closes_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (closes_at IS NULL OR opens_at IS NULL OR closes_at >= opens_at)
);
CREATE TABLE IF NOT EXISTS evaluation.pending_subject_configurations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), pending_process_id uuid NOT NULL REFERENCES evaluation.pending_processes(id) ON DELETE RESTRICT,
  subject_id uuid NOT NULL REFERENCES academic.subjects(id) ON DELETE RESTRICT, origin_level_id uuid NOT NULL REFERENCES academic.levels(id) ON DELETE RESTRICT,
  origin_curriculum_subject_id uuid REFERENCES academic.curriculum_subjects(id) ON DELETE RESTRICT,
  department_id uuid NOT NULL REFERENCES academic.departments(id) ON DELETE RESTRICT, recovery_criteria text,
  status varchar(20) NOT NULL CHECK (status IN ('active','closed','cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (pending_process_id, subject_id, origin_level_id)
);
CREATE TABLE IF NOT EXISTS evaluation.student_pending_subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  pending_subject_configuration_id uuid NOT NULL REFERENCES evaluation.pending_subject_configurations(id) ON DELETE RESTRICT,
  origin_academic_year_id uuid REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  assignment_method varchar(20) NOT NULL CHECK (assignment_method IN ('official_import','manual','migration')),
  status varchar(20) NOT NULL CHECK (status IN ('active','cancelled','closed')), assigned_at timestamptz NOT NULL DEFAULT now(), assigned_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  UNIQUE (student_id, pending_subject_configuration_id)
);
CREATE TABLE IF NOT EXISTS evaluation.pending_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_pending_subject_id uuid NOT NULL UNIQUE REFERENCES evaluation.student_pending_subjects(id) ON DELETE RESTRICT,
  current_revision_id uuid, created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, version integer NOT NULL DEFAULT 1 CHECK (version > 0)
);
CREATE TABLE IF NOT EXISTS evaluation.pending_result_revisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), pending_result_id uuid NOT NULL REFERENCES evaluation.pending_results(id) ON DELETE RESTRICT,
  revision_number integer NOT NULL CHECK (revision_number > 0), previous_revision_id uuid REFERENCES evaluation.pending_result_revisions(id) ON DELETE RESTRICT,
  choice_set_version_option_id uuid NOT NULL REFERENCES evaluation.choice_set_version_options(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('current','superseded')), change_reason text,
  recorded_at timestamptz NOT NULL DEFAULT now(), recorded_by uuid NOT NULL,
  recorded_by_teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT, UNIQUE (pending_result_id, revision_number)
);
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_pending_results_current_revision' AND conrelid = 'evaluation.pending_results'::regclass) THEN
    ALTER TABLE evaluation.pending_results
      ADD CONSTRAINT fk_pending_results_current_revision FOREIGN KEY (current_revision_id) REFERENCES evaluation.pending_result_revisions(id) ON DELETE RESTRICT;
  END IF;
END
$do$;
