-- Core uniqueness and lookup paths
CREATE UNIQUE INDEX IF NOT EXISTS uq_academic_year_current ON academic.academic_years(is_current) WHERE is_current;
CREATE UNIQUE INDEX IF NOT EXISTS uq_identifiers_hash ON people.identifiers(identifier_type, value_hash, (COALESCE(issuing_country_code, '')));
CREATE UNIQUE INDEX IF NOT EXISTS uq_people_primary_contact ON people.contact_methods(party_id, method_type) WHERE is_primary AND active;
CREATE UNIQUE INDEX IF NOT EXISTS uq_teacher_primary_specialty ON teachers.teacher_specialties(teacher_id) WHERE is_primary AND valid_until IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_teacher_primary_employment ON teachers.employment_periods(teacher_id) WHERE is_primary AND status = 'active';

CREATE INDEX IF NOT EXISTS ix_people_display_name ON people.persons(display_name);
CREATE INDEX IF NOT EXISTS ix_people_contact_normalized ON people.contact_methods(method_type, normalized_value) WHERE active;
CREATE INDEX IF NOT EXISTS ix_student_relationships_student_validity ON people.student_relationships(student_person_id, valid_from, valid_until);
CREATE INDEX IF NOT EXISTS ix_student_relationships_related_party ON people.student_relationships(related_party_id, valid_from, valid_until);
CREATE INDEX IF NOT EXISTS ix_party_files_party_type ON people.party_files(party_id, file_type) WHERE is_current;
CREATE INDEX IF NOT EXISTS ix_teacher_employment_dates ON teachers.employment_periods(teacher_id, starts_on, ends_on);
CREATE INDEX IF NOT EXISTS ix_teacher_leave_dates ON teachers.leave_periods(teacher_id, starts_on, ends_on);
CREATE INDEX IF NOT EXISTS ix_auth_sessions_user_expiry ON auth.sessions(user_id, expires_at) WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_auth_tokens_user_purpose ON auth.one_time_tokens(user_id, purpose, expires_at) WHERE used_at IS NULL AND revoked_at IS NULL;

CREATE INDEX IF NOT EXISTS ix_class_groups_level_status ON academic.class_groups(academic_year_level_id, status);
CREATE INDEX IF NOT EXISTS ix_enrolments_student_status ON academic.enrolments(student_id, status, starts_on, ends_on);
CREATE INDEX IF NOT EXISTS ix_enrolments_class_status ON academic.enrolments(class_group_id, status);
CREATE INDEX IF NOT EXISTS ix_student_subjects_enrolment_status ON academic.student_subject_enrolments(enrolment_id, status);
CREATE INDEX IF NOT EXISTS ix_student_subjects_teaching_group ON academic.student_subject_enrolments(teaching_group_id, status);
CREATE INDEX IF NOT EXISTS ix_teaching_assignments_teacher_dates ON academic.teaching_assignments(teacher_id, starts_on, ends_on);
CREATE INDEX IF NOT EXISTS ix_department_members_teacher_dates ON academic.department_memberships(teacher_id, valid_from, valid_until);
CREATE INDEX IF NOT EXISTS ix_timetable_weekday_slot ON scheduling.timetable_sessions(weekday, time_slot_id);
CREATE INDEX IF NOT EXISTS ix_timetable_teaching_group ON scheduling.timetable_sessions(teaching_group_id);
CREATE INDEX IF NOT EXISTS ix_session_teachers_teacher ON scheduling.session_teachers(teacher_id, session_id);
CREATE INDEX IF NOT EXISTS ix_position_holders_teacher_dates ON organization.position_holders(teacher_id, starts_on, ends_on);
CREATE INDEX IF NOT EXISTS ix_position_holders_position_dates ON organization.position_holders(position_id, starts_on, ends_on);

CREATE INDEX IF NOT EXISTS ix_security_profiles_module_active ON security.module_profiles(module_id, active);
CREATE INDEX IF NOT EXISTS ix_security_rights_resource ON security.profile_access_rights(resource_id, profile_id);
CREATE INDEX IF NOT EXISTS ix_security_rules_resource_active ON security.record_rules(resource_id, active, rule_scope);
CREATE INDEX IF NOT EXISTS ix_security_direct_assignments_principal ON security.direct_profile_assignments(principal_id, starts_at, ends_at) WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_security_audit_principal_time ON security.access_audit_events(principal_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS ix_security_audit_module_decision_time ON security.access_audit_events(module_id, decision, occurred_at DESC);

-- External mapping resolution
CREATE INDEX IF NOT EXISTS ix_subject_mapping_external_id ON integration.subject_mappings(provider_id, external_id) WHERE active AND external_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_subject_mapping_external_code ON integration.subject_mappings(provider_id, external_code, level_id) WHERE active AND external_code IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_level_mapping_external ON integration.level_mappings(provider_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_class_mapping_external ON integration.class_group_mappings(provider_id, academic_year_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_teaching_mapping_external ON integration.teaching_group_mappings(provider_id, academic_year_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_teacher_mapping_external ON integration.teacher_mappings(provider_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_student_mapping_external ON integration.student_mappings(provider_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_room_mapping_external ON integration.room_mappings(provider_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_activity_mapping_external ON integration.activity_type_mappings(provider_id, external_id, external_code) WHERE active;
CREATE INDEX IF NOT EXISTS ix_position_mapping_external ON integration.position_mappings(provider_id, academic_year_id, external_id, external_code) WHERE active;
CREATE UNIQUE INDEX IF NOT EXISTS uq_incident_mapping_external_id ON integration.incident_mappings(provider_id, external_id) WHERE active AND external_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_incident_mapping_external_code ON integration.incident_mappings(provider_id, academic_year_id, external_code) WHERE active AND external_code IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_evaluation_period_year_status ON evaluation.evaluation_periods(academic_year_id, status);
CREATE INDEX IF NOT EXISTS ix_evaluation_results_period ON evaluation.results(evaluation_period_id, student_subject_enrolment_id);
CREATE INDEX IF NOT EXISTS ix_result_revisions_result_latest ON evaluation.result_revisions(result_id, revision_number DESC);
CREATE INDEX IF NOT EXISTS ix_pending_config_department ON evaluation.pending_subject_configurations(department_id, pending_process_id, status);
CREATE INDEX IF NOT EXISTS ix_pending_student_student ON evaluation.student_pending_subjects(student_id, status);
CREATE INDEX IF NOT EXISTS ix_board_sessions_period_status ON evaluation.board_sessions(evaluation_period_id, status);

CREATE INDEX IF NOT EXISTS ix_creation_requests_status_level ON student_lifecycle.creation_requests(status, academic_year_level_id, submitted_at);
CREATE INDEX IF NOT EXISTS ix_creation_steps_request_status ON student_lifecycle.creation_provisioning_steps(creation_request_id, status);
CREATE INDEX IF NOT EXISTS ix_authorizations_student_year_status ON student_services.authorizations(student_id, academic_year_id, status);
CREATE INDEX IF NOT EXISTS ix_attendance_sessions_occurred ON attendance.sessions(occurred_at);
CREATE INDEX IF NOT EXISTS ix_attendance_entries_student_status ON attendance.entries(student_id, status, session_id);
CREATE INDEX IF NOT EXISTS ix_attendance_groups_class ON attendance.session_groups(class_group_id) WHERE class_group_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_attendance_groups_teaching ON attendance.session_groups(teaching_group_id) WHERE teaching_group_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_absence_teacher_date_status ON staff_attendance.absence_requests(teacher_id, absence_date, status);
CREATE INDEX IF NOT EXISTS ix_absence_sessions_date_slot ON staff_attendance.absence_affected_sessions(session_date, time_slot_id);
CREATE INDEX IF NOT EXISTS ix_recovery_date_slot ON staff_attendance.recovery_commitments(recovery_date, time_slot_id);
CREATE INDEX IF NOT EXISTS ix_guard_assignments_panel ON staff_attendance.guard_assignments(academic_year_id, assignment_date, time_slot_id);
CREATE INDEX IF NOT EXISTS ix_guard_assignments_fairness ON staff_attendance.guard_assignments(academic_year_id, time_slot_id, fairness_source_teacher_id, effective_candidate_teacher_id, assignment_date);
CREATE INDEX IF NOT EXISTS ix_guard_events_assignment_time ON staff_attendance.guard_assignment_events(guard_assignment_id, occurred_at DESC);

CREATE INDEX IF NOT EXISTS ix_incidents_student_time ON coexistence.incidents(academic_year_id, student_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS ix_incidents_points ON coexistence.incidents(academic_year_id, student_id, occurred_at) WHERE voided_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_review_meetings_student ON coexistence.review_meetings(student_id, academic_year_id, meeting_date DESC);
CREATE INDEX IF NOT EXISTS ix_student_measures_student ON coexistence.student_measures(student_id, academic_year_id, measure_type_id, status);
CREATE INDEX IF NOT EXISTS ix_measure_sessions_date_status ON coexistence.measure_sessions(session_date, status, student_measure_id);
CREATE INDEX IF NOT EXISTS ix_expulsions_generation ON coexistence.expulsions(generation_status, starts_on, returns_on);
CREATE INDEX IF NOT EXISTS ix_expulsion_delivery_retry ON coexistence.expulsion_notification_deliveries(status, last_attempt_at);

-- Keep updated_at columns consistent without repeating trigger definitions manually.
DO $do$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT n.nspname AS schema_name, c.relname AS table_name
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'updated_at' AND NOT a.attisdropped
    WHERE c.relkind = 'r'
      AND n.nspname IN ('people','teachers','auth','academic','scheduling','organization','security','integration','evaluation',
                       'student_lifecycle','student_services','attendance','staff_attendance','coexistence','config')
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_set_updated_at ON %I.%I', r.schema_name, r.table_name);
    EXECUTE format('CREATE TRIGGER trg_set_updated_at BEFORE UPDATE ON %I.%I FOR EACH ROW EXECUTE FUNCTION public.set_updated_at()', r.schema_name, r.table_name);
  END LOOP;
END
$do$;

-- Append-only evidence and immutable snapshots.
DO $do$
DECLARE target text;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'auth.security_events', 'security.access_audit_events', 'student_services.authorization_acceptances',
    'evaluation.result_values', 'evaluation.pending_result_revisions', 'staff_attendance.guard_assignment_events'
  ]
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_prevent_mutation ON %s', target);
    EXECUTE format('CREATE TRIGGER trg_prevent_mutation BEFORE UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION public.prevent_mutation()', target);
  END LOOP;
END
$do$;
