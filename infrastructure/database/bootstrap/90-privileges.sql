DO $grants$
DECLARE schema_name text;
BEGIN
  FOR schema_name IN
    SELECT nspname FROM pg_namespace
    WHERE nspowner = (SELECT oid FROM pg_roles WHERE rolname = 'alfred_owner')
       OR nspname = 'public'
  LOOP
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO alfred_app, alfred_viewer', schema_name);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA %I TO alfred_app', schema_name);
    EXECUTE format('GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA %I TO alfred_app', schema_name);
    EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO alfred_viewer', schema_name);
    EXECUTE format('GRANT SELECT ON ALL SEQUENCES IN SCHEMA %I TO alfred_viewer', schema_name);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE alfred_owner IN SCHEMA %I GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO alfred_app', schema_name);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE alfred_owner IN SCHEMA %I GRANT USAGE, SELECT ON SEQUENCES TO alfred_app', schema_name);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE alfred_owner IN SCHEMA %I GRANT SELECT ON TABLES TO alfred_viewer', schema_name);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE alfred_owner IN SCHEMA %I GRANT SELECT ON SEQUENCES TO alfred_viewer', schema_name);
  END LOOP;
END
$grants$;
