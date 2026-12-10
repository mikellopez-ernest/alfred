-- Fail installation if a required schema or cornerstone table is absent.
DO $do$
DECLARE missing text;
BEGIN
  SELECT string_agg(required_name, ', ' ORDER BY required_name)
  INTO missing
  FROM (VALUES
    ('people.parties'), ('people.students'), ('teachers.teachers'), ('auth.users'),
    ('academic.academic_years'), ('academic.enrolments'), ('scheduling.timetable_sessions'),
    ('organization.positions'), ('security.principals'), ('integration.providers'),
    ('evaluation.evaluation_periods'), ('evaluation.results'), ('student_lifecycle.creation_requests'),
    ('student_services.authorizations'), ('attendance.entries'), ('staff_attendance.absence_requests'),
    ('coexistence.incidents'), ('config.school_settings')
  ) AS required(required_name)
  WHERE to_regclass(required_name) IS NULL;

  IF missing IS NOT NULL THEN
    RAISE EXCEPTION 'Database bootstrap incomplete; missing: %', missing;
  END IF;

  IF (SELECT count(*) FROM security.modules) < 12 THEN
    RAISE EXCEPTION 'Security module registry is incomplete';
  END IF;
END
$do$;
