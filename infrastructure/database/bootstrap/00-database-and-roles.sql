\getenv admin_password ALFRED_ADMIN_PASSWORD
\getenv app_password ALFRED_APP_PASSWORD
\getenv viewer_password ALFRED_VIEWER_PASSWORD

CREATE ROLE alfred_owner NOLOGIN;
CREATE ROLE alfred_admin LOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD :'admin_password';
CREATE ROLE alfred_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD :'app_password';
CREATE ROLE alfred_viewer LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD :'viewer_password';
GRANT alfred_owner TO alfred_admin;
ALTER ROLE alfred_viewer SET default_transaction_read_only = on;

CREATE DATABASE alfred OWNER alfred_owner ENCODING 'UTF8';
REVOKE ALL ON DATABASE alfred FROM PUBLIC;
GRANT CONNECT ON DATABASE alfred TO alfred_admin, alfred_app, alfred_viewer;
