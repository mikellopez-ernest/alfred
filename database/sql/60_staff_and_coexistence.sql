-- Teacher absence and guard-duty catalogues
CREATE TABLE IF NOT EXISTS staff_attendance.absence_reason_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL,
  processing_route varchar(20) NOT NULL CHECK (processing_route IN ('ordinary','recoverable')),
  documentation_policy varchar(20) NOT NULL CHECK (documentation_policy IN ('not_allowed','optional','required')),
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS staff_attendance.permit_license_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL,
  is_ordinary_absence boolean NOT NULL DEFAULT false, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS staff_attendance.guard_posts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL,
  panel_priority integer NOT NULL DEFAULT 0, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS staff_attendance.absence_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  submitted_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, absence_date date NOT NULL,
  is_multi_day boolean NOT NULL DEFAULT false, reincorporation_date date, full_day boolean, starts_at time, returns_at time,
  accompanying_teacher boolean NOT NULL DEFAULT false,
  reason_type_id uuid NOT NULL REFERENCES staff_attendance.absence_reason_types(id) ON DELETE RESTRICT,
  permit_license_type_id uuid REFERENCES staff_attendance.permit_license_types(id) ON DELETE RESTRICT,
  confidential_context text, multi_day_student_work text, supporting_file_id uuid REFERENCES people.party_files(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('pending','managed','cancelled')),
  managed_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, managed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK ((is_multi_day AND reincorporation_date IS NOT NULL AND reincorporation_date > absence_date AND full_day IS NULL AND starts_at IS NULL AND returns_at IS NULL)
      OR (NOT is_multi_day AND reincorporation_date IS NULL AND full_day IS NOT NULL AND
          ((full_day AND starts_at IS NULL AND returns_at IS NULL) OR (NOT full_day AND starts_at IS NOT NULL AND returns_at > starts_at)))),
  CHECK (status <> 'managed' OR (managed_by_user_id IS NOT NULL AND managed_at IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS staff_attendance.absence_affected_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), absence_request_id uuid NOT NULL REFERENCES staff_attendance.absence_requests(id) ON DELETE CASCADE,
  item_index integer NOT NULL CHECK (item_index > 0), session_date date NOT NULL,
  time_slot_id uuid NOT NULL REFERENCES scheduling.time_slots(id) ON DELETE RESTRICT,
  subject_id uuid REFERENCES academic.subjects(id) ON DELETE RESTRICT,
  activity_type_id uuid REFERENCES scheduling.activity_types(id) ON DELETE RESTRICT,
  subject_or_activity_name_snapshot varchar(250) NOT NULL, groups_snapshot text, rooms_snapshot text, student_work text,
  no_cover_required boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (absence_request_id, item_index), CHECK (num_nonnulls(subject_id, activity_type_id) <= 1)
);
CREATE TABLE IF NOT EXISTS staff_attendance.absence_session_sources (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), affected_session_id uuid NOT NULL REFERENCES staff_attendance.absence_affected_sessions(id) ON DELETE CASCADE,
  timetable_session_id uuid NOT NULL REFERENCES scheduling.timetable_sessions(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(), UNIQUE (affected_session_id, timetable_session_id)
);
CREATE TABLE IF NOT EXISTS staff_attendance.recovery_commitments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), absence_request_id uuid NOT NULL REFERENCES staff_attendance.absence_requests(id) ON DELETE CASCADE,
  item_index integer NOT NULL CHECK (item_index > 0), recovery_date date NOT NULL,
  time_slot_id uuid REFERENCES scheduling.time_slots(id) ON DELETE RESTRICT, starts_at time,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (absence_request_id, item_index), CHECK (num_nonnulls(time_slot_id, starts_at) = 1)
);
CREATE TABLE IF NOT EXISTS staff_attendance.guard_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  assignment_date date NOT NULL, time_slot_id uuid NOT NULL REFERENCES scheduling.time_slots(id) ON DELETE RESTRICT,
  assignment_type varchar(20) NOT NULL CHECK (assignment_type IN ('absence','post','manual')),
  affected_session_id uuid REFERENCES staff_attendance.absence_affected_sessions(id) ON DELETE RESTRICT,
  guard_post_id uuid REFERENCES staff_attendance.guard_posts(id) ON DELETE RESTRICT,
  manual_absent_teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  manual_subject_id uuid REFERENCES academic.subjects(id) ON DELETE RESTRICT,
  assigned_teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  assignment_state varchar(30) NOT NULL CHECK (assignment_state IN ('assigned','unassigned','no_cover_required')),
  fairness_source_teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  effective_candidate_teacher_id uuid REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  created_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK ((assignment_type = 'absence' AND affected_session_id IS NOT NULL AND guard_post_id IS NULL AND manual_absent_teacher_id IS NULL AND manual_subject_id IS NULL)
      OR (assignment_type = 'post' AND guard_post_id IS NOT NULL AND affected_session_id IS NULL AND manual_absent_teacher_id IS NULL AND manual_subject_id IS NULL)
      OR (assignment_type = 'manual' AND manual_absent_teacher_id IS NOT NULL AND manual_subject_id IS NOT NULL AND affected_session_id IS NULL AND guard_post_id IS NULL)),
  CHECK ((assignment_state = 'assigned' AND assigned_teacher_id IS NOT NULL) OR (assignment_state <> 'assigned' AND assigned_teacher_id IS NULL)),
  CHECK (assigned_teacher_id IS NULL OR assigned_teacher_id <> manual_absent_teacher_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_guard_teacher_slot
  ON staff_attendance.guard_assignments(assignment_date, time_slot_id, assigned_teacher_id)
  WHERE assignment_state = 'assigned';
CREATE TABLE IF NOT EXISTS staff_attendance.guard_assignment_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), guard_assignment_id uuid REFERENCES staff_attendance.guard_assignments(id) ON DELETE SET NULL,
  academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT, assignment_date date NOT NULL,
  time_slot_id uuid NOT NULL REFERENCES scheduling.time_slots(id) ON DELETE RESTRICT,
  event_type varchar(30) NOT NULL CHECK (event_type IN ('created','changed','swapped','unassigned','no_cover_required','removed')),
  previous_state jsonb, new_state jsonb, actor_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  occurred_at timestamptz NOT NULL DEFAULT now(),
  CHECK (previous_state IS NULL OR jsonb_typeof(previous_state) = 'object'), CHECK (new_state IS NULL OR jsonb_typeof(new_state) = 'object')
);

-- Coexistence and disciplinary management
CREATE TABLE IF NOT EXISTS coexistence.incident_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL,
  category varchar(20) NOT NULL CHECK (category IN ('positive','negative','compensatory','neutral')),
  default_points numeric(8,2) NOT NULL, family_message_expected boolean NOT NULL DEFAULT false,
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS coexistence.measure_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL,
  requires_sessions boolean NOT NULL DEFAULT false, requires_expulsion_record boolean NOT NULL DEFAULT false,
  supports_outcomes boolean NOT NULL DEFAULT false, default_session_capacity smallint CHECK (default_session_capacity IS NULL OR default_session_capacity > 0),
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS coexistence.measure_outcome_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), measure_type_id uuid NOT NULL REFERENCES coexistence.measure_types(id) ON DELETE RESTRICT,
  code varchar(80) NOT NULL, name varchar(200) NOT NULL, outcome_category varchar(30) NOT NULL,
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0, UNIQUE (measure_type_id, code)
);
CREATE TABLE IF NOT EXISTS coexistence.incidents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  incident_type_id uuid NOT NULL REFERENCES coexistence.incident_types(id) ON DELETE RESTRICT,
  origin varchar(20) NOT NULL CHECK (origin IN ('dinantia_import','manual')),
  teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT, subject_id uuid REFERENCES academic.subjects(id) ON DELETE RESTRICT,
  points numeric(8,2) NOT NULL, occurred_at timestamptz NOT NULL,
  reported_by_teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  family_message text, family_message_already_sent boolean NOT NULL DEFAULT false, internal_note text,
  created_by_principal_id uuid NOT NULL REFERENCES security.principals(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(), updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  updated_at timestamptz NOT NULL DEFAULT now(), voided_at timestamptz, voided_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
  void_reason text, version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK ((voided_at IS NULL AND voided_by_user_id IS NULL AND void_reason IS NULL) OR
         (voided_at IS NOT NULL AND voided_by_user_id IS NOT NULL AND void_reason IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS coexistence.review_meetings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  calendar_period_id uuid REFERENCES academic.calendar_periods(id) ON DELETE RESTRICT,
  student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT, meeting_date date NOT NULL,
  points_snapshot numeric(8,2) NOT NULL, internal_comment text,
  status varchar(20) NOT NULL CHECK (status IN ('active','cancelled')), cancelled_at timestamptz,
  cancelled_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, cancellation_reason text,
  created_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK (status <> 'cancelled' OR (cancelled_at IS NOT NULL AND cancelled_by_user_id IS NOT NULL AND cancellation_reason IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS coexistence.student_measures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  measure_type_id uuid NOT NULL REFERENCES coexistence.measure_types(id) ON DELETE RESTRICT,
  review_meeting_id uuid UNIQUE REFERENCES coexistence.review_meetings(id) ON DELETE RESTRICT, assigned_on date NOT NULL, internal_comment text,
  status varchar(20) NOT NULL CHECK (status IN ('planned','active','completed','cancelled')), cancelled_at timestamptz,
  cancelled_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, cancellation_reason text,
  created_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  CHECK (status <> 'cancelled' OR (cancelled_at IS NOT NULL AND cancelled_by_user_id IS NOT NULL AND cancellation_reason IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS coexistence.measure_schedule_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  measure_type_id uuid NOT NULL REFERENCES coexistence.measure_types(id) ON DELETE RESTRICT, weekday smallint NOT NULL CHECK (weekday BETWEEN 1 AND 7),
  capacity smallint CHECK (capacity IS NULL OR capacity > 0), active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (academic_year_id, measure_type_id, weekday)
);
CREATE TABLE IF NOT EXISTS coexistence.measure_schedule_rule_teachers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), schedule_rule_id uuid NOT NULL REFERENCES coexistence.measure_schedule_rules(id) ON DELETE CASCADE,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(), UNIQUE (schedule_rule_id, teacher_id)
);
CREATE TABLE IF NOT EXISTS coexistence.measure_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_measure_id uuid NOT NULL REFERENCES coexistence.student_measures(id) ON DELETE RESTRICT,
  session_date date NOT NULL, comment text, outcome_type_id uuid REFERENCES coexistence.measure_outcome_types(id) ON DELETE RESTRICT,
  outcome_recorded_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, outcome_recorded_at timestamptz,
  status varchar(20) NOT NULL CHECK (status IN ('scheduled','completed','cancelled')), cancelled_at timestamptz,
  cancelled_by_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT, cancellation_reason text,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  UNIQUE (student_measure_id, session_date),
  CHECK (status <> 'cancelled' OR (cancelled_at IS NOT NULL AND cancelled_by_user_id IS NOT NULL AND cancellation_reason IS NOT NULL)),
  CHECK ((outcome_type_id IS NULL AND outcome_recorded_by_user_id IS NULL AND outcome_recorded_at IS NULL) OR
         (outcome_type_id IS NOT NULL AND outcome_recorded_by_user_id IS NOT NULL AND outcome_recorded_at IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS coexistence.session_staffing (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  measure_type_id uuid NOT NULL REFERENCES coexistence.measure_types(id) ON DELETE RESTRICT, session_date date NOT NULL,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT, notes text,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (measure_type_id, session_date, teacher_id)
);
CREATE TABLE IF NOT EXISTS coexistence.expulsion_document_templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  code varchar(80) NOT NULL, name varchar(200) NOT NULL, storage_provider varchar(40) NOT NULL,
  master_document_external_id varchar(500) NOT NULL, destination_folder_external_id varchar(500) NOT NULL,
  version_number integer NOT NULL CHECK (version_number > 0), valid_from date, valid_until date, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (code, version_number),
  CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS coexistence.expulsion_document_creator_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), template_id uuid NOT NULL REFERENCES coexistence.expulsion_document_templates(id) ON DELETE CASCADE,
  code varchar(80) NOT NULL, label varchar(200) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  UNIQUE (template_id, code)
);
CREATE TABLE IF NOT EXISTS coexistence.expulsion_template_recipients (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), template_id uuid NOT NULL REFERENCES coexistence.expulsion_document_templates(id) ON DELETE CASCADE,
  recipient_email citext NOT NULL, active boolean NOT NULL DEFAULT true, UNIQUE (template_id, recipient_email)
);
CREATE TABLE IF NOT EXISTS coexistence.expulsions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_measure_id uuid NOT NULL UNIQUE REFERENCES coexistence.student_measures(id) ON DELETE RESTRICT,
  template_id uuid NOT NULL REFERENCES coexistence.expulsion_document_templates(id) ON DELETE RESTRICT,
  document_creator_name varchar(200) NOT NULL,
  document_creator_role_id uuid NOT NULL REFERENCES coexistence.expulsion_document_creator_roles(id) ON DELETE RESTRICT,
  class_group_id uuid REFERENCES academic.class_groups(id) ON DELETE RESTRICT, class_name_snapshot varchar(160) NOT NULL,
  starts_on date NOT NULL, returns_on date NOT NULL, incident_description text NOT NULL,
  generated_file_id uuid REFERENCES people.party_files(id) ON DELETE RESTRICT, generated_document_external_id varchar(500),
  generated_document_url text, generation_status varchar(20) NOT NULL CHECK (generation_status IN ('pending','generated','failed')),
  generation_error text, generated_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (returns_on > starts_on)
);
CREATE TABLE IF NOT EXISTS coexistence.expulsion_notification_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), expulsion_id uuid NOT NULL REFERENCES coexistence.expulsions(id) ON DELETE RESTRICT,
  recipient_email citext NOT NULL, status varchar(20) NOT NULL CHECK (status IN ('pending','sent','failed')),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0), last_attempt_at timestamptz, sent_at timestamptz,
  last_error text, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE (expulsion_id, recipient_email)
);

-- Idempotent imported-incident identity; created here because coexistence.incidents now exists.
CREATE TABLE IF NOT EXISTS integration.incident_mappings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id uuid NOT NULL REFERENCES integration.providers(id) ON DELETE RESTRICT,
  incident_id uuid NOT NULL REFERENCES coexistence.incidents(id) ON DELETE RESTRICT,
  academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  external_id varchar(250), external_code varchar(250), external_name varchar(500), valid_from date, valid_until date,
  active boolean NOT NULL DEFAULT true, verified_at timestamptz, verified_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (external_id IS NOT NULL OR external_code IS NOT NULL), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
