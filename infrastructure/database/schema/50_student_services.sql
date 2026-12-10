-- Student creation workflow
CREATE TABLE IF NOT EXISTS student_lifecycle.creation_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), official_student_id varchar(50) NOT NULL, given_name varchar(120) NOT NULL,
  surname_1 varchar(120) NOT NULL, surname_2 varchar(120), birth_date date NOT NULL CHECK (birth_date <= CURRENT_DATE),
  academic_year_level_id uuid NOT NULL REFERENCES academic.academic_year_levels(id) ON DELETE RESTRICT,
  requested_class_group_id uuid REFERENCES academic.class_groups(id) ON DELETE RESTRICT, proposed_student_email citext,
  comment text, status varchar(30) NOT NULL CHECK (status IN ('submitted','under_review','ready','processing','partially_completed','completed','rejected','archived')),
  created_student_id uuid UNIQUE REFERENCES people.students(person_id) ON DELETE RESTRICT,
  submitted_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, submitted_at timestamptz NOT NULL DEFAULT now(),
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE RESTRICT, reviewed_at timestamptz, completed_at timestamptz, archived_at timestamptz,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0)
);
CREATE TABLE IF NOT EXISTS student_lifecycle.creation_request_contacts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), creation_request_id uuid NOT NULL REFERENCES student_lifecycle.creation_requests(id) ON DELETE CASCADE,
  full_name varchar(250) NOT NULL, email citext NOT NULL, phone_e164 varchar(32) NOT NULL CHECK (phone_e164 ~ '^\+[1-9][0-9]{7,14}$'),
  relationship_type varchar(30) NOT NULL REFERENCES people.relationship_types(code) ON DELETE RESTRICT,
  display_order integer NOT NULL CHECK (display_order >= 0), matched_person_id uuid REFERENCES people.persons(party_id) ON DELETE RESTRICT,
  created_relationship_id uuid REFERENCES people.student_relationships(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (creation_request_id, display_order)
);
CREATE TABLE IF NOT EXISTS student_lifecycle.creation_request_subject_selections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), creation_request_id uuid NOT NULL REFERENCES student_lifecycle.creation_requests(id) ON DELETE CASCADE,
  subject_option_id uuid NOT NULL REFERENCES academic.subject_options(id) ON DELETE RESTRICT,
  curriculum_subject_id uuid NOT NULL REFERENCES academic.curriculum_subjects(id) ON DELETE RESTRICT,
  teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  selected_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, selected_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (creation_request_id, subject_option_id, curriculum_subject_id)
);
CREATE TABLE IF NOT EXISTS student_lifecycle.creation_provisioning_steps (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), creation_request_id uuid NOT NULL REFERENCES student_lifecycle.creation_requests(id) ON DELETE CASCADE,
  step_code varchar(60) NOT NULL, provider_id uuid REFERENCES integration.providers(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('pending','running','completed','failed','skipped')),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0), idempotency_key uuid NOT NULL UNIQUE,
  external_identifier varchar(250), started_at timestamptz, completed_at timestamptz, last_error text,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (creation_request_id, step_code)
);

-- Family/student authorizations and pickup people
CREATE TABLE IF NOT EXISTS student_services.authorizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('draft','submitted','invalidated')),
  leave_school_alone boolean, leave_during_recess boolean, unforeseen_schedule_exit boolean, academic_communication_allowed boolean,
  municipal_trips_allowed boolean, image_intranet_allowed boolean, image_web_allowed boolean, image_external_allowed boolean,
  external_platforms_text text, work_open_publication_allowed boolean, work_school_publication_allowed boolean,
  work_library_preservation_allowed boolean, work_repository_preservation_allowed boolean,
  external_platform_declaration_accepted boolean, health_communication_allowed boolean, medication_administration_allowed boolean,
  paracetamol_allowed boolean, commitment_letter_accepted boolean, mobile_phone_consent boolean,
  academic_contact_relationship_id uuid REFERENCES people.student_relationships(id) ON DELETE RESTRICT,
  emergency_contact_relationship_id uuid REFERENCES people.student_relationships(id) ON DELETE RESTRICT,
  health_problems_encrypted bytea, other_health_information_encrypted bytea, medication_name_encrypted bytea,
  medication_posology_encrypted bytea, medication_dose_encrypted bytea,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  submitted_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, submitted_at timestamptz,
  invalidated_by uuid REFERENCES auth.users(id) ON DELETE RESTRICT, invalidated_at timestamptz, invalidation_reason text,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK (status <> 'submitted' OR (submitted_by_user_id IS NOT NULL AND submitted_at IS NOT NULL)),
  CHECK (status <> 'invalidated' OR (invalidated_by IS NOT NULL AND invalidated_at IS NOT NULL AND invalidation_reason IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_authorizations_current
  ON student_services.authorizations(student_id, academic_year_id) WHERE status <> 'invalidated';
CREATE TABLE IF NOT EXISTS student_services.authorization_acceptances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), authorization_id uuid NOT NULL REFERENCES student_services.authorizations(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  acceptance_role varchar(30) NOT NULL CHECK (acceptance_role IN ('parent','student','legal_guardian')),
  accepted_at timestamptz NOT NULL DEFAULT now(), UNIQUE (authorization_id, user_id, acceptance_role)
);
CREATE TABLE IF NOT EXISTS student_services.authorized_pickup_people (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), authorization_id uuid NOT NULL REFERENCES student_services.authorizations(id) ON DELETE CASCADE,
  person_id uuid REFERENCES people.persons(party_id) ON DELETE RESTRICT, full_name varchar(250) NOT NULL,
  relationship_text varchar(150), display_order integer NOT NULL CHECK (display_order >= 0), created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (authorization_id, display_order)
);

-- Imported student attendance registers
CREATE TABLE IF NOT EXISTS attendance.sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  external_session_id varchar(250) NOT NULL, registered_by_teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  occurred_at timestamptz NOT NULL, timetable_session_id uuid REFERENCES scheduling.timetable_sessions(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), last_synchronized_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider_id, external_session_id)
);
CREATE TABLE IF NOT EXISTS attendance.session_groups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), session_id uuid NOT NULL REFERENCES attendance.sessions(id) ON DELETE CASCADE,
  class_group_id uuid REFERENCES academic.class_groups(id) ON DELETE RESTRICT,
  teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(), CHECK (num_nonnulls(class_group_id, teaching_group_id) = 1)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_attendance_session_class_group
  ON attendance.session_groups(session_id, class_group_id) WHERE class_group_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_attendance_session_teaching_group
  ON attendance.session_groups(session_id, teaching_group_id) WHERE teaching_group_id IS NOT NULL;
CREATE TABLE IF NOT EXISTS attendance.entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), session_id uuid NOT NULL REFERENCES attendance.sessions(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('absent','justified','late')),
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (session_id, student_id)
);
