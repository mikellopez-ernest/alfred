INSERT INTO security.modules (code, name, description, display_order)
VALUES
  ('STUDENTS', 'Students', 'Student identity, profile, creation, family and enrolment operations.', 10),
  ('TEACHERS', 'Teachers', 'Teacher identity, employment and onboarding operations.', 20),
  ('ACADEMIC', 'Academic', 'Programmes, levels, subjects, groups, enrolments and teaching assignments.', 30),
  ('EVALUATION', 'Evaluation', 'Evaluation configuration, final results, boards and pending subjects.', 40),
  ('AUTHENTICATION', 'Authentication', 'Accounts, credentials, sessions and identity-provider links.', 50),
  ('SCHEDULING', 'Scheduling', 'Timetables, rooms and teaching workload.', 60),
  ('STUDENT_ATTENDANCE', 'Student attendance', 'Imported attendance sessions and student entries.', 70),
  ('STAFF_ATTENDANCE', 'Teacher absences and guards', 'Teacher absence requests, guard panels and assignments.', 80),
  ('COEXISTENCE', 'Coexistence', 'Incidents, review meetings, measures and expulsions.', 90),
  ('INTEGRATIONS', 'Integrations', 'Mappings and operations for external systems.', 100),
  ('CONFIGURATION', 'Configuration', 'School settings and configurable catalogues.', 110),
  ('ORGANIZATION', 'Organization', 'School units, structural positions and annual holders.', 120)
ON CONFLICT (code) DO UPDATE
SET name = EXCLUDED.name,
    description = EXCLUDED.description,
    display_order = EXCLUDED.display_order;

INSERT INTO integration.providers (code, name)
VALUES
  ('DINANTIA', 'Dinantia'),
  ('UNTIS', 'Untis'),
  ('ESFERA', 'Esfera'),
  ('GOOGLE_WORKSPACE', 'Google Workspace')
ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name;
