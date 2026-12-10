# A.L.F.R.E.D. Database Structure

This directory contains the canonical database specifications for A.L.F.R.E.D.

Each business area is documented independently so its ownership, relationships, constants, and business rules remain explicit.

## Agreed specifications

- [Configuration and catalogues](configuration.md): cross-domain rules for editable catalogues, versioned business configuration, workflows, school settings, capabilities, and fixed system invariants.
- [People and parties](people-parties.md): natural persons, organizations, student identity, identifiers, contact methods, addresses, relationships, legal statuses, external accounts, files, notes, and store-only official data.
- [Teachers](teachers.md): teacher roles, professional specialties, employment periods, leave, substitution assignments, and lightweight onboarding requests.
- [School organization](organization.md): the organizational chart, reusable position types, annual scoped positions, position holders, workload, and security-profile origins.
- [Academic structure](academic.md): academic years and shared periods, programmes, levels, class groups, subjects, curricula, option subjects, enrolments, teaching groups, teacher assignments, departments, student tutoring meetings, and external identifier mappings.
- [Evaluation](evaluation.md): evaluation periods, configurable final-result forms, immutable grade history, pending-subject recovery, tutor comments, board sessions and on-demand reports and bulletins.
- [Integrations and correspondences](integrations.md): providers and explicit mappings for subjects, non-class activities, school positions, levels, groups, teachers, students, rooms, and incidents.
- [Authentication](authentication.md): implemented Google-only teacher login, Argon2id parent/student credentials, access JWTs, rotating refresh-token history, CSRF binding, database-backed throttling, Google login challenges, migration tracking, and the remaining authorization/operations gaps.
- [Student creation](student-creation.md): pending creation requests, relatives, option-subject selections, definitive-record creation, and retryable provisioning steps.
- [Student authorizations](student-authorizations.md): annual authorization answers, authenticated parent/student acceptances, and authorized pickup people.
- [Student attendance](student-attendance.md): attendance sessions, canonical group links, student absence/justification/late entries, and derived summaries.
- [Timetables and teaching workload](scheduling-workload.md): current GPU001 timetable, teacher/group/classroom/student views, date-aware substitutions, and derived academic workload.
- [Teacher absence and guards](teacher-absence-guards.md): short-term absence requests, configurable non-class activity behaviour, recovery commitments, guard assignments, annual fairness, and assignment history.
- [Coexistence and disciplinary management](convivencia.md): incidents and points, review meetings, restorative measures, Tuesday and Team 3R sessions, expulsions, documents, and notifications.
- [Modular authorization and access control](access-control.md): module-owned profiles, Odoo-style access rights, structured record rules, field restrictions, position-derived access, service principals, and audit.

Data migration and `Arxiu digital` are outside the current database-design scope.

## Implementation alignment

The authentication specification is aligned with the local implementation and migration state on 2026-12-10. Migration `0001_api_authentication.sql` has been applied only to local development; production was not modified. The other documents remain approved database designs and must not be read as proof that every corresponding API workflow or authorization rule has already been implemented.
