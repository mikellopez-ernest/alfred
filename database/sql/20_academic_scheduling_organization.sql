-- Academic catalogues
CREATE TABLE IF NOT EXISTS academic.programme_types (
  code varchar(50) PRIMARY KEY, name varchar(150) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS academic.curricula (
  code varchar(80) PRIMARY KEY, name varchar(180) NOT NULL, valid_from date, valid_until date, legal_reference text,
  active boolean NOT NULL DEFAULT true, CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS academic.subject_types (
  code varchar(40) PRIMARY KEY, name varchar(150) NOT NULL, is_optional boolean NOT NULL DEFAULT false,
  requires_student_selection boolean NOT NULL DEFAULT false, allows_option_slot boolean NOT NULL DEFAULT false,
  included_in_ordinary_evaluation boolean NOT NULL DEFAULT true, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS academic.teaching_group_types (
  code varchar(40) PRIMARY KEY, name varchar(150) NOT NULL, allows_multiple_base_classes boolean NOT NULL DEFAULT false,
  allows_multiple_levels boolean NOT NULL DEFAULT false, requires_curriculum_subject boolean NOT NULL DEFAULT true, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS academic.department_types (
  code varchar(40) PRIMARY KEY, name varchar(150) NOT NULL, active boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS academic.department_roles (
  code varchar(30) PRIMARY KEY, name varchar(120) NOT NULL, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS academic.teaching_assignment_roles (
  code varchar(30) PRIMARY KEY, name varchar(120) NOT NULL, is_primary boolean NOT NULL DEFAULT false,
  represents_substitution boolean NOT NULL DEFAULT false, active boolean NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS academic.academic_years (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(20) NOT NULL UNIQUE, name varchar(100) NOT NULL,
  starts_on date NOT NULL, ends_on date NOT NULL, status varchar(20) NOT NULL CHECK (status IN ('planned','active','closed','archived')),
  is_current boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on > starts_on), CHECK (NOT is_current OR status = 'active')
);
CREATE TABLE IF NOT EXISTS academic.programmes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(50) NOT NULL UNIQUE, name varchar(200) NOT NULL, short_name varchar(80) NOT NULL,
  programme_type varchar(50) NOT NULL REFERENCES academic.programme_types(code), duration_years smallint CHECK (duration_years IS NULL OR duration_years > 0),
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS academic.levels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), programme_id uuid NOT NULL REFERENCES academic.programmes(id) ON DELETE RESTRICT,
  code varchar(50) NOT NULL UNIQUE, name varchar(120) NOT NULL, year_number smallint CHECK (year_number IS NULL OR year_number > 0),
  display_order integer NOT NULL DEFAULT 0, active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_levels_programme_year ON academic.levels(programme_id, year_number) WHERE year_number IS NOT NULL;
CREATE TABLE IF NOT EXISTS academic.academic_year_programmes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  programme_id uuid NOT NULL REFERENCES academic.programmes(id) ON DELETE RESTRICT, status varchar(20) NOT NULL CHECK (status IN ('planned','active','closed','cancelled')),
  starts_on date, ends_on date, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (academic_year_id, programme_id), CHECK (ends_on IS NULL OR starts_on IS NULL OR ends_on >= starts_on)
);
CREATE TABLE IF NOT EXISTS academic.academic_year_levels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_programme_id uuid NOT NULL REFERENCES academic.academic_year_programmes(id) ON DELETE RESTRICT,
  level_id uuid NOT NULL REFERENCES academic.levels(id) ON DELETE RESTRICT, status varchar(20) NOT NULL CHECK (status IN ('planned','active','closed','cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE (academic_year_programme_id, level_id)
);
CREATE TABLE IF NOT EXISTS academic.class_groups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_level_id uuid NOT NULL REFERENCES academic.academic_year_levels(id) ON DELETE RESTRICT,
  code varchar(80) NOT NULL, name varchar(120) NOT NULL, capacity smallint CHECK (capacity IS NULL OR capacity >= 0),
  status varchar(20) NOT NULL CHECK (status IN ('planned','active','closed','cancelled')), created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(), version integer NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (academic_year_level_id, code)
);
CREATE TABLE IF NOT EXISTS academic.subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL, short_name varchar(80),
  subject_kind varchar(30) NOT NULL CHECK (subject_kind IN ('subject','module','project','tutorial','other')),
  active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS academic.curriculum_subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), level_id uuid NOT NULL REFERENCES academic.levels(id) ON DELETE RESTRICT,
  subject_id uuid NOT NULL REFERENCES academic.subjects(id) ON DELETE RESTRICT, curriculum_version varchar(80) NOT NULL REFERENCES academic.curricula(code),
  subject_type varchar(40) NOT NULL REFERENCES academic.subject_types(code), weekly_hours numeric(5,2) CHECK (weekly_hours IS NULL OR weekly_hours >= 0),
  valid_from date, valid_until date, active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_id, subject_id, curriculum_version), CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS academic.subject_options (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), level_id uuid NOT NULL REFERENCES academic.levels(id) ON DELETE RESTRICT,
  code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL, selection_min smallint NOT NULL DEFAULT 1 CHECK (selection_min >= 0),
  selection_max smallint NOT NULL DEFAULT 1 CHECK (selection_max >= selection_min), display_order integer NOT NULL DEFAULT 0,
  valid_from date, valid_until date, active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS academic.subject_option_choices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), subject_option_id uuid NOT NULL REFERENCES academic.subject_options(id) ON DELETE CASCADE,
  curriculum_subject_id uuid NOT NULL REFERENCES academic.curriculum_subjects(id) ON DELETE RESTRICT, display_order integer NOT NULL DEFAULT 0,
  valid_from date, valid_until date, active boolean NOT NULL DEFAULT true, UNIQUE (subject_option_id, curriculum_subject_id),
  CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS academic.enrolments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), student_id uuid NOT NULL REFERENCES people.students(person_id) ON DELETE RESTRICT,
  academic_year_level_id uuid NOT NULL REFERENCES academic.academic_year_levels(id) ON DELETE RESTRICT,
  class_group_id uuid REFERENCES academic.class_groups(id) ON DELETE RESTRICT, status varchar(20) NOT NULL CHECK (status IN ('planned','active','withdrawn','completed','cancelled')),
  starts_on date NOT NULL, ends_on date, withdrawal_date date, withdrawal_reason text, administrative_notes text,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on IS NULL OR ends_on >= starts_on),
  CHECK (withdrawal_date IS NULL OR withdrawal_date >= starts_on)
);
CREATE TABLE IF NOT EXISTS academic.teaching_groups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_level_id uuid NOT NULL REFERENCES academic.academic_year_levels(id) ON DELETE RESTRICT,
  curriculum_subject_id uuid REFERENCES academic.curriculum_subjects(id) ON DELETE RESTRICT,
  group_type varchar(40) NOT NULL REFERENCES academic.teaching_group_types(code), code varchar(100) NOT NULL, name varchar(180) NOT NULL,
  status varchar(20) NOT NULL CHECK (status IN ('planned','active','closed','cancelled')), capacity smallint CHECK (capacity IS NULL OR capacity >= 0),
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  UNIQUE (academic_year_level_id, code)
);
CREATE TABLE IF NOT EXISTS academic.teaching_group_class_groups (
  teaching_group_id uuid NOT NULL REFERENCES academic.teaching_groups(id) ON DELETE CASCADE,
  class_group_id uuid NOT NULL REFERENCES academic.class_groups(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (teaching_group_id, class_group_id)
);
CREATE TABLE IF NOT EXISTS academic.student_subject_enrolments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), enrolment_id uuid NOT NULL REFERENCES academic.enrolments(id) ON DELETE RESTRICT,
  curriculum_subject_id uuid NOT NULL REFERENCES academic.curriculum_subjects(id) ON DELETE RESTRICT,
  subject_option_id uuid REFERENCES academic.subject_options(id) ON DELETE RESTRICT, teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('planned','active','withdrawn','completed','cancelled')), starts_on date, ends_on date,
  created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on IS NULL OR starts_on IS NULL OR ends_on >= starts_on)
);
CREATE TABLE IF NOT EXISTS academic.teaching_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), teaching_group_id uuid NOT NULL REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  assignment_role varchar(30) NOT NULL REFERENCES academic.teaching_assignment_roles(code), starts_on date NOT NULL, ends_on date,
  weekly_hours numeric(5,2) CHECK (weekly_hours IS NULL OR weekly_hours >= 0), created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), CHECK (ends_on IS NULL OR ends_on >= starts_on)
);
CREATE TABLE IF NOT EXISTS academic.departments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(180) NOT NULL,
  department_type varchar(40) NOT NULL REFERENCES academic.department_types(code), active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS academic.department_subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), department_id uuid NOT NULL REFERENCES academic.departments(id) ON DELETE RESTRICT,
  subject_id uuid NOT NULL REFERENCES academic.subjects(id) ON DELETE RESTRICT, is_primary boolean NOT NULL DEFAULT true,
  valid_from date NOT NULL, valid_until date, created_at timestamptz NOT NULL DEFAULT now(), CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS academic.department_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), department_id uuid NOT NULL REFERENCES academic.departments(id) ON DELETE RESTRICT,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  membership_role varchar(30) NOT NULL REFERENCES academic.department_roles(code), is_primary boolean NOT NULL DEFAULT false,
  valid_from date NOT NULL, valid_until date, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (valid_until IS NULL OR valid_until >= valid_from)
);
CREATE TABLE IF NOT EXISTS academic.student_tutoring_meetings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), enrolment_id uuid NOT NULL REFERENCES academic.enrolments(id) ON DELETE RESTRICT,
  meeting_date date NOT NULL, attendees text, reason text, development_notes text, agreements text,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0)
);
CREATE TABLE IF NOT EXISTS academic.calendar_period_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(60) NOT NULL UNIQUE, name varchar(150) NOT NULL,
  allows_overlap boolean NOT NULL DEFAULT false, active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS academic.calendar_periods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  code varchar(60) NOT NULL, name varchar(150) NOT NULL, period_type_id uuid NOT NULL REFERENCES academic.calendar_period_types(id) ON DELETE RESTRICT,
  starts_on date NOT NULL, ends_on date NOT NULL, display_order integer NOT NULL DEFAULT 0, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (academic_year_id, code), CHECK (ends_on >= starts_on)
);

-- Scheduling
CREATE TABLE IF NOT EXISTS scheduling.time_slots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(40) NOT NULL UNIQUE, name varchar(80) NOT NULL,
  starts_at time NOT NULL, ends_at time NOT NULL, display_order integer NOT NULL DEFAULT 0, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), CHECK (ends_at > starts_at)
);
CREATE TABLE IF NOT EXISTS scheduling.rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(120) NOT NULL,
  location varchar(200), capacity smallint CHECK (capacity IS NULL OR capacity >= 0), active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS scheduling.activity_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(160) NOT NULL,
  show_in_teacher_absence_panel boolean NOT NULL DEFAULT false, creates_cover_requirement boolean NOT NULL DEFAULT false,
  provides_guard_candidate boolean NOT NULL DEFAULT false, display_order integer NOT NULL DEFAULT 0, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS scheduling.untis_gpu001_rows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), source_line_number integer NOT NULL CHECK (source_line_number > 0), untis_activity_id varchar(120),
  group_code varchar(120), teacher_code varchar(120), subject_code varchar(120), room_code varchar(120),
  weekday smallint NOT NULL CHECK (weekday BETWEEN 1 AND 7), slot_number smallint NOT NULL CHECK (slot_number > 0), loaded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS scheduling.timetable_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), untis_activity_id varchar(120), teaching_group_id uuid REFERENCES academic.teaching_groups(id) ON DELETE RESTRICT,
  activity_type_id uuid REFERENCES scheduling.activity_types(id) ON DELETE RESTRICT, weekday smallint NOT NULL CHECK (weekday BETWEEN 1 AND 7),
  time_slot_id uuid NOT NULL REFERENCES scheduling.time_slots(id) ON DELETE RESTRICT, room_id uuid REFERENCES scheduling.rooms(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (num_nonnulls(teaching_group_id, activity_type_id) = 1)
);
CREATE TABLE IF NOT EXISTS scheduling.session_teachers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), session_id uuid NOT NULL REFERENCES scheduling.timetable_sessions(id) ON DELETE CASCADE,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT,
  teaching_assignment_id uuid REFERENCES academic.teaching_assignments(id) ON DELETE SET NULL,
  source_gpu001_row_id uuid REFERENCES scheduling.untis_gpu001_rows(id) ON DELETE SET NULL, created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (session_id, teacher_id)
);

-- School organization
CREATE TABLE IF NOT EXISTS organization.unit_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(60) NOT NULL UNIQUE, name varchar(150) NOT NULL,
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS organization.organization_units (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL,
  unit_type_id uuid NOT NULL REFERENCES organization.unit_types(id) ON DELETE RESTRICT,
  parent_unit_id uuid REFERENCES organization.organization_units(id) ON DELETE RESTRICT,
  department_id uuid UNIQUE REFERENCES academic.departments(id) ON DELETE RESTRICT, active boolean NOT NULL DEFAULT true,
  display_order integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (parent_unit_id IS NULL OR parent_unit_id <> id)
);
CREATE TABLE IF NOT EXISTS organization.position_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(80) NOT NULL UNIQUE, name varchar(200) NOT NULL, description text,
  scope_kind varchar(30) NOT NULL CHECK (scope_kind IN ('whole_school','unit','annual_level','class_group','department')),
  is_structural boolean NOT NULL DEFAULT true, allows_multiple_holders boolean NOT NULL DEFAULT false,
  default_weekly_hours numeric(5,2) CHECK (default_weekly_hours IS NULL OR default_weekly_hours >= 0),
  default_counts_as_teaching_time boolean NOT NULL DEFAULT false,
  default_activity_type_id uuid REFERENCES scheduling.activity_types(id) ON DELETE RESTRICT,
  active boolean NOT NULL DEFAULT true, display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS organization.positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), academic_year_id uuid NOT NULL REFERENCES academic.academic_years(id) ON DELETE RESTRICT,
  position_type_id uuid NOT NULL REFERENCES organization.position_types(id) ON DELETE RESTRICT, code varchar(100) NOT NULL, name varchar(220) NOT NULL,
  owner_unit_id uuid REFERENCES organization.organization_units(id) ON DELETE RESTRICT,
  scope_organization_unit_id uuid REFERENCES organization.organization_units(id) ON DELETE RESTRICT,
  academic_year_level_id uuid REFERENCES academic.academic_year_levels(id) ON DELETE RESTRICT,
  class_group_id uuid REFERENCES academic.class_groups(id) ON DELETE RESTRICT, department_id uuid REFERENCES academic.departments(id) ON DELETE RESTRICT,
  weekly_hours numeric(5,2) CHECK (weekly_hours IS NULL OR weekly_hours >= 0), counts_as_teaching_time boolean NOT NULL DEFAULT false,
  activity_type_id uuid REFERENCES scheduling.activity_types(id) ON DELETE RESTRICT,
  status varchar(20) NOT NULL CHECK (status IN ('planned','active','closed','cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  UNIQUE (academic_year_id, code)
);
CREATE TABLE IF NOT EXISTS organization.position_holders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), position_id uuid NOT NULL REFERENCES organization.positions(id) ON DELETE RESTRICT,
  teacher_id uuid NOT NULL REFERENCES teachers.teachers(person_id) ON DELETE RESTRICT, starts_on date NOT NULL, ends_on date, notes text,
  created_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
  updated_by_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT, updated_at timestamptz NOT NULL DEFAULT now(),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0), CHECK (ends_on IS NULL OR ends_on >= starts_on)
);
