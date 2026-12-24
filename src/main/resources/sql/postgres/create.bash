#!/bin/bash
# create.bash - create, upgrade or reload a Summit database. See --help.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: create.bash [command] [options]

Commands
  install   (default) create the role, the database and everything in it: schema,
            session tables, code tables, templates, the Summit IDE and demo data.
            Refuses to touch a database that already has tables, unless --drop is given.
  upgrade   bring an existing database up to date: apply the dated ddl-*-YYYYMMDD.sql
            files in date order, then reload the IDE. Safe to repeat.
  reload    reload the IDE pages only (summitdev/summitdev-YYYYMMDD*.sql, in name order).

Options
  -h, --host HOST       database server               (SUMMIT_DB_HOST, localhost)
  -p, --port PORT       its port                      (SUMMIT_DB_PORT, 5432)
  -d, --dbname NAME     database                      (SUMMIT_DB_NAME, summit)
  -U, --user NAME       role that owns the database   (SUMMIT_DB_USER, summit)
      --admin-user NAME role allowed to create roles and databases
                                                      (SUMMIT_ADMIN_USER, postgres)
      --no-demo         install without the demo applications
                        (some of testing/verify needs the demo applications)
      --if-missing      install: succeed without changes if Summit is installed already
      --drop            install: drop the database first. Asks you to type its name.
      --yes             do not ask
      --tablespace NAME create the database in this tablespace
      --tablespace-dir DIR  create that tablespace here if it is missing. DIR is a path on
                        the database server, and must belong to its postgres OS user.
      --help

Passwords come from the environment only:
  SUMMIT_DB_PASSWORD    password of --user            (summit_dev)
  SUMMIT_ADMIN_PASSWORD password of --admin-user

Only creating or dropping the role, database or tablespace needs the admin connection:
  - with SUMMIT_ADMIN_PASSWORD: over the network, for remote and containerised servers
  - as the postgres OS user, or for a server on this machine via "sudo -u postgres":
    over the local socket
  - otherwise over the network, using ~/.pgpass or a trusting server
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }

COMMAND=install
DB_HOST="${SUMMIT_DB_HOST:-localhost}"
DB_PORT="${SUMMIT_DB_PORT:-5432}"
DB_NAME="${SUMMIT_DB_NAME:-summit}"
DB_USER="${SUMMIT_DB_USER:-summit}"
DB_PASSWORD="${SUMMIT_DB_PASSWORD:-summit_dev}"
ADMIN_USER="${SUMMIT_ADMIN_USER:-postgres}"
DEMO=1
DROP=0
IF_MISSING=0
ASSUME_YES=0
TABLESPACE=""
TABLESPACE_DIR=""

need_value() { [ $# -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }
case "${1:-}" in
  install|upgrade|reload) COMMAND="$1"; shift ;;
esac
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--host)        need_value "$@"; DB_HOST="$2"; shift ;;
    -p|--port)        need_value "$@"; DB_PORT="$2"; shift ;;
    -d|--dbname)      need_value "$@"; DB_NAME="$2"; shift ;;
    -U|--user)        need_value "$@"; DB_USER="$2"; shift ;;
    --admin-user)     need_value "$@"; ADMIN_USER="$2"; shift ;;
    --tablespace)     need_value "$@"; TABLESPACE="$2"; shift ;;
    --tablespace-dir) need_value "$@"; TABLESPACE_DIR="$2"; shift ;;
    --no-demo)        DEMO=0 ;;
    --if-missing)     IF_MISSING=1 ;;
    --drop)           DROP=1 ;;
    --yes)            ASSUME_YES=1 ;;
    --help)           usage; exit 0 ;;
    *)                die "unknown argument: $1 (see --help)" ;;
  esac
  shift
done
[ "${COMMAND}" = install ] || [ $((DROP + IF_MISSING)) -eq 0 ] || die "--drop and --if-missing only go with install"
[ $((DROP + IF_MISSING)) -lt 2 ] || die "--drop and --if-missing exclude each other"
[ -z "${TABLESPACE_DIR}" ] || [ -n "${TABLESPACE}" ] || die "--tablespace-dir needs --tablespace"

command -v psql > /dev/null || die "psql is not on your PATH. Install the PostgreSQL client (Arch: pacman -S postgresql)."
cd "$(dirname "${BASH_SOURCE[0]}")" || die "cannot enter the script's directory"
SQL_DIR="${PWD}"
export PGCLIENTENCODING=UTF8 PGOPTIONS="${PGOPTIONS:-} -c client_min_messages=warning"

# ------------------------------------------------------------ connections ---

# Never prompts: -w makes a missing or wrong password an error.
app_psql() {
  PGPASSWORD="${DB_PASSWORD}" psql -X -w -q -v ON_ERROR_STOP=1 \
    -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" "$@"
}

is_local() { [[ "${DB_HOST}" =~ ^(localhost|127\..*|::1|/.*)$ ]]; }

# Runs SQL from stdin, so the postgres OS user needs no access to this directory.
admin_psql() {
  local args=(-X -q -tA -v ON_ERROR_STOP=1 -v db="${DB_NAME}" -v role="${DB_USER}"
              -v tblspc="${TABLESPACE}" -v tblspc_dir="${TABLESPACE_DIR}"
              -p "${DB_PORT}" -U "${ADMIN_USER}" -d postgres)
  case "${ADMIN_MODE}" in
    network) if [ -n "${SUMMIT_ADMIN_PASSWORD:-}" ]; then local -x PGPASSWORD="${SUMMIT_ADMIN_PASSWORD}"; fi
             psql -w -h "${DB_HOST}" "${args[@]}" ;;
    socket)  psql -w "${args[@]}" ;;
    sudo)    (cd / && sudo -u postgres psql -w "${args[@]}") ;;
  esac
}

connect_admin() {
  if [ -n "${SUMMIT_ADMIN_PASSWORD:-}" ]; then ADMIN_MODE=network
  elif is_local && [ "$(id -un)" = postgres ]; then ADMIN_MODE=socket
  else
    ADMIN_MODE=network
    if is_local && ! admin_psql <<< "select 1" > /dev/null 2>&1 && command -v sudo > /dev/null; then
      ADMIN_MODE=sudo
      echo "Using sudo to run psql as the postgres OS user"
    fi
  fi
  admin_psql <<< "select 1" > /dev/null || die "no admin connection as ${ADMIN_USER} to ${DB_HOST}:${DB_PORT}.
Is the server running? For a remote or containerised server set SUMMIT_ADMIN_PASSWORD."
}

# --------------------------------------------------------------- loading ----

# Runs one file as the application role, in one transaction. The files' own transaction
# statements are blanked (keeping line numbers) as they would commit half a file.
run_file() {
  echo "  $1"
  sed -E 's/^[[:space:]]*(start[[:space:]]+transaction|begin|commit)[[:space:]]*;[[:space:]]*\r?$//I' "$1" \
    | app_psql -1 -f - -o /dev/null \
    || die "$1 failed and was rolled back (the line number above refers to this file); nothing after it ran."
}

# Dated deltas by date, then name. New files are picked up by their name alone.
dated_deltas() {
  local f
  for f in ddl-*-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].sql; do
    [ -f "$f" ] && echo "${f: -12:8} ${f}"
  done | LC_ALL=C sort | cut -d' ' -f2-
}

# summitdev-1.sql is an old draft that never loaded; the date in the pattern leaves it out.
ide_files() { ls summitdev/summitdev-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]*.sql | LC_ALL=C sort; }

run_files() {
  local f
  for f in "$@"; do run_file "$f"; done
}

load_deltas() { echo "Applying schema and template changes"; run_files $(dated_deltas); }
load_ide() { echo "Loading the IDE"; run_files $(ide_files); }

table_count() {
  app_psql -tA -c "select count(*) from information_schema.tables where table_schema not in ('pg_catalog', 'information_schema')"
}

# --------------------------------------------------------------- commands ---

drop_database() {
  local answer
  if [ "$(admin_psql <<< "select 1 from pg_database where datname = :'db'")" != 1 ]; then
    echo "Database ${DB_NAME} does not exist, nothing to drop"
    return
  fi
  if [ "${ASSUME_YES}" -eq 0 ]; then
    echo "This deletes database ${DB_NAME} on ${DB_HOST}:${DB_PORT} and every application in it."
    read -r -p "Type the database name to go on: " answer || answer=""
    [ "${answer}" = "${DB_NAME}" ] || die "not confirmed, nothing was changed"
  fi
  admin_psql <<< 'drop database :"db";' || die "could not drop ${DB_NAME}. If it is in use, stop the application first."
  echo "Dropped database ${DB_NAME}"
}

create_role_and_database() {
  local clause=""
  if [ "$(admin_psql <<< "select 1 from pg_roles where rolname = :'role'")" != 1 ]; then
    # \getenv would need psql 14; the password goes through stdin rather than the process list.
    admin_psql <<< "\\set password '$(sed "s/\\\\/\\\\\\\\/g; s/'/\\\\'/g" <<< "${DB_PASSWORD}")'
create role :\"role\" with login password :'password';" || die "could not create role ${DB_USER}"
    echo "Created role ${DB_USER}"
  fi
  # Lets an admin that is not a superuser (managed servers) create objects owned by the role.
  admin_psql <<< 'select 1 from pg_roles where rolname = current_user and rolsuper' | grep -q 1 \
    || admin_psql <<< 'grant :"role" to current_user;' || die "could not grant ${DB_USER} to ${ADMIN_USER}"
  if [ -n "${TABLESPACE}" ]; then
    clause='tablespace :"tblspc"'
    if [ "$(admin_psql <<< "select 1 from pg_tablespace where spcname = :'tblspc'")" != 1 ]; then
      [ -n "${TABLESPACE_DIR}" ] || die "tablespace ${TABLESPACE} does not exist; pass --tablespace-dir to create it"
      admin_psql <<< "create tablespace :\"tblspc\" owner :\"role\" location :'tblspc_dir';" \
        || die "could not create the tablespace. On the database server, as root: install -d -o postgres -m 0700 ${TABLESPACE_DIR}"
      echo "Created tablespace ${TABLESPACE}"
    fi
  fi
  if [ "$(admin_psql <<< "select 1 from pg_database where datname = :'db'")" != 1 ]; then
    admin_psql <<< "create database :\"db\" owner :\"role\" encoding 'UTF8' template template0 ${clause};" \
      || die "could not create database ${DB_NAME}"
    echo "Created database ${DB_NAME}"
  fi
}

require_app_connection() {
  app_psql -c "select 1" -o /dev/null || die "cannot connect to ${DB_NAME} on ${DB_HOST}:${DB_PORT} as ${DB_USER}.
If the role has another password, set SUMMIT_DB_PASSWORD, or change it as an admin: alter role ${DB_USER} password '...'"
}

install() {
  local tables
  if [ "${DROP}" -eq 1 ]; then
    connect_admin
    drop_database
    create_role_and_database
  elif ! app_psql -c "select 1" -o /dev/null 2> /dev/null; then
    connect_admin
    create_role_and_database
  fi
  require_app_connection
  if [ "${IF_MISSING}" -eq 1 ] && is_summit_database; then
    echo "Already installed, left as it is (use the upgrade command after updating the source)"
    exit 0
  fi
  tables="$(table_count)" || die "could not look at ${DB_NAME}"
  [ "${tables}" -eq 0 ] || die "database ${DB_NAME} already has tables, nothing was changed.
To update it: $0 upgrade
To start again from nothing, losing every application in it: $0 install --drop"

  echo "Loading the schema into ${DB_NAME}"
  run_files ddl.sql ddl-session-table-*.sql setup-codetables.sql setup-backend.sql
  load_ide
  if [ "${DEMO}" -eq 1 ]; then
    echo "Loading the demo applications"
    run_files test_dml.sql test_form_dml.sql
  fi
}

is_summit_database() {
  [ "$(app_psql -tA -c "select to_regclass('application_page') is not null")" = t ]
}

require_summit_database() {
  require_app_connection
  is_summit_database \
    || die "${DB_NAME} is not a Summit database; use: $0 install"
}

echo "Summit ${COMMAND}: database ${DB_NAME} on ${DB_HOST}:${DB_PORT} (SQL from ${SQL_DIR})"
case "${COMMAND}" in
  install) install ;;
  upgrade) require_summit_database; load_deltas; load_ide ;;
  reload)  require_summit_database; load_ide ;;
esac
echo "Done: ${DB_NAME} is ready"
