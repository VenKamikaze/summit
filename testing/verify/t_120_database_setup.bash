#!/bin/bash
# Verifies the database setup script (sql/postgres/create.bash) on scratch databases:
#   - install creates a complete database, and never touches one that has tables
#   - running every dated delta on a fresh database changes nothing (ddl.sql and the setup
#     files must contain them), and brings an old database up to date
#   - a delta runs once, unless it or an earlier one changes
#   - a failing file is named, rolled back, and stops the run; an install that did not
#     finish is not taken for an installed database, nor for an old one
#   - dropping needs --drop plus confirmation
#
# Needs to create databases: SUMMIT_ADMIN_PASSWORD, the postgres OS user or passwordless
# sudo to it. Skipped otherwise. The application itself is not used.

source "$(dirname "$0")/verify-lib.bash"
require_db

SQL_SOURCE="$(cd "$(dirname "$0")/../../src/main/resources/sql/postgres" && pwd)"
export SUMMIT_DB_HOST SUMMIT_DB_PORT SUMMIT_DB_USER
export SUMMIT_DB_PASSWORD="${SUMMIT_DB_PASSWORD:-${PGPASSWORD:-}}"

if [ -z "${SUMMIT_ADMIN_PASSWORD:-}" ] && [ "$(id -un)" != postgres ] \
   && ! sudo -n -u postgres true 2> /dev/null; then
  echo "  SKIP: no way to create databases without a password prompt (set SUMMIT_ADMIN_PASSWORD)"
  exit 0
fi

WORK="$(mktemp -d /tmp/summit-verify-setup.XXXXXX)"
export SUMMIT_DB_NAME="${SUMMIT_DB_NAME}_setup_$$"

drop_scratch() {
  # The application role owns the database, so it may drop it.
  psql -X -w -q -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d postgres \
    -c "set client_min_messages = warning" -c "drop database if exists \"${1:-${SUMMIT_DB_NAME}}\""
}
trap 'drop_scratch; rm -rf "${WORK}"; rm -f "${_COOKIE_JAR}"' EXIT

# Run create.bash (from SQL_SOURCE unless SETUP_DIR is set) without a terminal to ask on.
setup() {
  RESPONSE_BODY="$("${SETUP_DIR:-${SQL_SOURCE}}/create.bash" "$@" 2>&1 < /dev/null)"
  SETUP_RC=$?
}

# Schema and data in a stable order. Sequence positions are left out: the deltas move them.
snapshot() {
  pg_dump -w -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -T summit_sql_file \
    -f "${WORK}/dump" "${SUMMIT_DB_NAME}"
  assert_eq "pg_dump succeeds ($1)" "0" "$?"
  grep -v -e '^\\\(un\)\?restrict ' -e 'pg_catalog.setval' "${WORK}/dump" | LC_ALL=C sort > "${WORK}/$1"
  assert_eq "the dump has the schema and the IDE's pages ($1)" "2" \
    "$(grep -c -e '^CREATE TABLE public.application_page (' -e '^-21000	-100	' "${WORK}/$1")"
}

assert_state() { # <description> <state>
  setup status
  assert_eq "$1" "$2" "${RESPONSE_BODY}"
}

# As if created before SUMMIT_SQL_FILE existed.
forget_files() { sql "drop table summit_sql_file" > /dev/null; }

echo "Install into a new database"
assert_state "status before" "missing"
setup install
assert_eq "install succeeds" "0" "${SETUP_RC}"
[ "${SETUP_RC}" -eq 0 ] || { echo "${RESPONSE_BODY}" >&2; verify_summary; exit 1; }
assert_sql "session tables exist" "t" "select to_regclass('spring_session_attributes') is not null"
assert_sql "IDE applications page is loaded" "1" "select count(*) from page where id = -21000"
assert_sql "demo application is loaded" "1" "select count(*) from application where id = -10000"
while read -r file; do
  assert_contains "loaded ${file}" "  ${file}"
done < <(cd "${SQL_SOURCE}" && ls summitdev/summitdev-2*.sql)
assert_state "status after" "current"

echo "New rows cannot collide with installed ones"
colliding=""
while read -r table; do
  [ "$(sql "select s.last_value + s.is_called::int > (select coalesce(max(id), 0) from ${table}) from ${table}_seq s")" = t ] \
    || colliding="${colliding} ${table}"
done < <(sql "select t.relname from pg_class t join pg_class s on s.relname = t.relname || '_seq' and s.relkind = 'S' where t.relkind = 'r' order by 1")
assert_eq "every sequence is past the ids in its table" "" "${colliding}"

echo "A database with tables is left alone"
sql "insert into application (id, application_num, name) values (999120, 999120, 'ZZ Mine')" > /dev/null
setup install
assert_eq "second install is refused" "1" "${SETUP_RC}"
assert_contains "and says how to go on" "create.bash upgrade"
setup install --drop
assert_eq "--drop without confirmation is refused" "1" "${SETUP_RC}"
assert_sql "users, access and region types are back" "7" "select count(*) from information_schema.columns where table_schema = 'public' and (table_name, column_name) in (('application', 'access_code'),
  ('application_page', 'access_code'), ('application_page', 'access_role'), ('application_user', 'password_hash'), ('region', 'content'), ('region', 'chart_type'), ('page_region', 'width'))"
assert_sql "and used by the IDE" "1" "select count(*) from field where template_id = -122"
assert_sql "the user's application is still there" "ZZ Mine" "select name from application where id = 999120"

echo "Every delta is part of a fresh install: running them all changes nothing"
snapshot before
forget_files
assert_state "a database without records is behind" "behind"
setup upgrade
assert_eq "upgrade succeeds" "0" "${SETUP_RC}"
[ "${SETUP_RC}" -eq 0 ] || echo "${RESPONSE_BODY}" >&2
while read -r file; do
  assert_contains "ran ${file}" "  ${file}"
done < <(cd "${SQL_SOURCE}" && ls ddl-*-[0-9]*.sql)
snapshot after
assert_eq "schema and data are unchanged" "" "$(diff "${WORK}/before" "${WORK}/after" | cut -c1-200 | head -20)"
assert_state "status after" "current"

echo "Deltas run once"
sql "update template set source = source || ' <!-- mine -->' where id = -100; update page set name = 'changed' where id = -21000" > /dev/null
setup upgrade
assert_eq "upgrade succeeds" "0" "${SETUP_RC}"
assert_not_contains "no delta runs again" "ddl-"
assert_sql "an edited template is kept" "t" "select source like '%<!-- mine -->' from template where id = -100"
assert_sql "the IDE is reloaded" "t" "select name <> 'changed' from page where id = -21000"

echo "Reload restores the IDE pages"
sql "update page set name = 'changed' where id = -21000" > /dev/null
setup reload
assert_eq "reload succeeds" "0" "${SETUP_RC}"
assert_not_contains "reload applies no schema changes" "ddl-"
assert_sql "page is restored" "t" "select name <> 'changed' from page where id = -21000"

echo "Upgrading an old database"
forget_files
sql "drop table validation_conditional, validation, code_validation_type; alter table page_processing drop column success_message; drop sequence validation_seq, source_seq; update template set source = replace(source, '##__NOTIFICATION__##', '') where id = -100;
  drop table application_user_role, application_user; alter table application drop column access_code; alter table application_page drop column access_code, drop column access_role;
  alter table region drop column content, drop column chart_type; alter table page_region drop column width; delete from template where id = -122" > /dev/null
setup reload
assert_eq "reload is refused" "1" "${SETUP_RC}"
setup upgrade
assert_eq "upgrade succeeds" "0" "${SETUP_RC}"
assert_sql "validations are back" "t" "select count(*) >= 4 from code_validation_type"
assert_sql "IDE validations are loaded" "t" "select count(*) > 0 from validation"
assert_sql "missing sequence is created" "t" "select to_regclass('source_seq') is not null"
assert_sql "the user's application is still there" "ZZ Mine" "select name from application where id = 999120"

echo "Files are found by name, run in date order, and one failure stops the run"
cp -r "${SQL_SOURCE}" "${WORK}/sql"
SETUP_DIR="${WORK}/sql"
echo "create table if not exists zz_order (n int); -- sorts last by name, runs first by date" > "${SETUP_DIR}/ddl-zz-19990101.sql"
printf 'START TRANSACTION;\ninsert into zz_order values (1);\ncommit;\nselect broken;\n' > "${SETUP_DIR}/ddl-aa-19990102.sql"
echo "insert into zz_order values (2);" > "${SETUP_DIR}/ddl-bb-19990103.sql"
assert_state "new files put the database behind" "behind"
setup upgrade
assert_eq "upgrade fails" "1" "${SETUP_RC}"
assert_contains "the failing file is named" "ERROR: ddl-aa-19990102.sql failed"
assert_contains "with the line number" ":4: ERROR:"
assert_sql "earlier date ran; failing file rolled back; later file not run" "0" "select count(*) from zz_order"
assert_state "an interrupted upgrade can go on" "behind"
echo "insert into zz_order values (1);" > "${SETUP_DIR}/ddl-aa-19990102.sql"
setup upgrade
assert_eq "it goes on" "0" "${SETUP_RC}"
assert_not_contains "without the file that was done" "ddl-zz-19990101.sql"
assert_sql "in date order" "1,2" "select string_agg(n::text, ',') from zz_order"
echo "-- changed" >> "${SETUP_DIR}/ddl-bb-19990103.sql"
setup upgrade
assert_not_contains "files before a changed one do not run" "ddl-aa-19990102.sql"
assert_contains "the changed one runs" "ddl-bb-19990103.sql"
assert_contains "and all after it, which may build on it" "ddl-validations-20260711.sql"

echo "An install that did not finish"
echo "select broken;" >> "${SETUP_DIR}/setup-backend.sql"
setup install --drop --yes
assert_eq "install fails" "1" "${SETUP_RC}"
unset SETUP_DIR
assert_state "status" "incomplete"
for command in install upgrade reload; do
  setup "${command}"
  assert_eq "${command} is refused" "1" "${SETUP_RC}"
  assert_contains "${command} says why" "did not finish"
  assert_contains "${command} says how to go on" "install --drop"
done
forget_files
assert_state "the same from before files were recorded" "incomplete"

echo "Databases that are not Summit's"
sql "set client_min_messages = warning; drop schema public cascade; create schema public" > /dev/null
assert_state "nothing in it" "empty"
sql "create table zz_other (n int)" > /dev/null
assert_state "somebody else's tables" "foreign"
for command in install upgrade reload; do
  setup "${command}"
  assert_eq "${command} is refused" "1" "${SETUP_RC}"
done
assert_sql "and nothing is added" "1" "select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public' where relkind = 'r'"

echo "Settings that cannot work are refused before anything is created"
setup install -d "dbname=postgres"
assert_eq "connection string as a name" "1" "${SETUP_RC}"
assert_contains "says so" "unusable database name"
before="$(sql "select count(*) from pg_database")"
SUMMIT_DB_PASSWORD="wrong" setup install -d "${SUMMIT_DB_NAME}_2"
if [ "${SETUP_RC}" -eq 0 ]; then
  drop_scratch "${SUMMIT_DB_NAME}_2" # a server that trusts everybody
else
  assert_contains "wrong password of an existing role" "cannot log in with this password; nothing was changed"
  assert_sql "no database is left behind" "${before}" "select count(*) from pg_database"
fi

echo "--drop --yes starts from nothing"
setup install --drop --yes --no-demo
assert_eq "install succeeds" "0" "${SETUP_RC}"
assert_sql "nothing of the old database is left" "0" "select count(*) from application where id in (999120, -10000)"

assert_sql "the wizard offers none of Summit's own tables" "" "select string_agg(table_name, ', ') from summit_ide_tables()"

verify_summary
