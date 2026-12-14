#!/bin/bash
# Runs once, on the first start of the database (docker-entrypoint-initdb.d).
set -euo pipefail
: "${APP_DB_PASSWORD:?APP_DB_PASSWORD is not set}"
: "${POSTGRES_DB:?POSTGRES_DB is not set}"

psql -v ON_ERROR_STOP=1 -v db="$POSTGRES_DB" --username "$POSTGRES_USER" --dbname postgres <<'SQL'
SET log_min_error_statement = panic;
\getenv pw APP_DB_PASSWORD
CREATE ROLE app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD :'pw';
ALTER DATABASE :"db" OWNER TO app;
SQL
