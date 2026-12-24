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
            files it does not have yet, in date order, then reload the IDE. Safe to repeat.
            Such a file may replace the default templates (ids below 0), and with them your
            edits: put your own version of a template under an id of your own.
  reload    reload the IDE pages only (summitdev/summitdev-YYYYMMDD*.sql, in name order).
  status    print one word about the database: missing (or not reachable as --user), empty,
            incomplete (an install did not finish), foreign (not Summit's), behind (needs
            upgrade) or current.

Options
  -h, --host HOST       database server               (SUMMIT_DB_HOST, localhost)
  -p, --port PORT       its port                      (SUMMIT_DB_PORT, 5432)
  -d, --dbname NAME     database                      (SUMMIT_DB_NAME, summit)
  -U, --user NAME       role that owns the database   (SUMMIT_DB_USER, summit)
      --admin-user NAME role allowed to create roles and databases
                                                      (SUMMIT_ADMIN_USER, postgres)
      --no-demo         install without the demo applications
                        (some of testing/verify needs the demo applications)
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
ASSUME_YES=0
TABLESPACE=""
TABLESPACE_DIR=""

need_value() { [ $# -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }
case "${1:-}" in
  install|upgrade|reload|status) COMMAND="$1"; shift ;;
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
    --drop)           DROP=1 ;;
    --yes)            ASSUME_YES=1 ;;
    --help)           usage; exit 0 ;;
    *)                die "unknown argument: $1 (see --help)" ;;
  esac
  shift
done
[ "${COMMAND}" = install ] || [ "${DROP}" -eq 0 ] || die "--drop only goes with install"
# psql would read some other names as a connection string, and JDBC as part of its URL.
[[ "${DB_NAME}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] \
  || die "unusable database name '${DB_NAME}': use letters, digits, '_', '-' and '.' only"
[ -z "${TABLESPACE_DIR}" ] || [ -n "${TABLESPACE}" ] || die "--tablespace-dir needs --tablespace"

command -v psql > /dev/null || die "psql is not on your PATH. Install the PostgreSQL client (Arch: pacman -S postgresql)."
cd "$(dirname "${BASH_SOURCE[0]}")" || die "cannot enter the script's directory"
SQL_DIR="${PWD}"
export PGCLIENTENCODING=UTF8 PGOPTIONS="${PGOPTIONS:-} -c client_min_messages=warning"

# ------------------------------------------------------------ connections ---

# Never prompts: -w makes a missing or wrong password an error.
app_psql() {
  PGPASSWORD="${DB_PASSWORD}" psql -X -w -q -v ON_ERROR_STOP=1 \
    -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${CONNECT_TO:-${DB_NAME}}" "$@"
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
Is the server running? For a remote or containerised server set SUMMIT_ADMIN_PASSWORD.
After installing PostgreSQL on Arch Linux it has to be initialised and started once:
  sudo -iu postgres initdb --locale=C.UTF-8 --encoding=UTF8 -D /var/lib/postgres/data
  sudo systemctl enable --now postgresql"
}

# --------------------------------------------------------------- loading ----

# SUMMIT_SQL_FILE lists the files a database has, with their checksums. It is created by this
# script alone, before anything else in an install; the row INSTALLED is written last. So:
#   tables but no SUMMIT_SQL_FILE           -> older than this mechanism; every delta is due
#   SUMMIT_SQL_FILE without the INSTALLED row -> an install that did not finish
INSTALLED="(installed)"
RECORD_TABLE="create table if not exists summit_sql_file (name varchar(200) primary key, checksum varchar(64) not null, applied timestamptz not null);"

checksum() { sha256sum < "$1" | cut -d' ' -f1; }

record_sql() { # <name> <checksum>
  echo "insert into summit_sql_file values ('$1', '$2', now()) on conflict (name) do update set checksum = excluded.checksum, applied = excluded.applied;"
}

# Runs one file as the application role, and records it, in one transaction. The files' own
# transaction statements are blanked (keeping line numbers) as they would commit half a file.
run_file() {
  echo "  $1"
  { sed -E 's/^[[:space:]]*(start[[:space:]]+transaction|begin|commit)[[:space:]]*;[[:space:]]*\r?$//I' "$1"
    printf "\n;\n"; record_sql "$1" "$(checksum "$1")"
  } | app_psql -1 -f - -o /dev/null \
    || die "$1 failed and was rolled back (the line number above refers to this file); nothing after it ran."
}

# Prints those of the given files that the database does not have in their current version.
missing_files() {
  local recorded f
  recorded="$(app_psql -tA -F ' ' -c "select name, checksum from summit_sql_file")" || return 1
  for f in "$@"; do
    grep -qxF "$f $(checksum "$f")" <<< "${recorded}" || echo "$f"
  done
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

# Runs the first delta the database lacks and everything dated after it: later deltas may patch
# what an earlier one replaces, so a changed or inserted file cannot run on its own.
load_deltas() {
  local missing f due=0
  missing="$(missing_files $(dated_deltas))" || die "could not read which files ${DB_NAME} has"
  if [ -z "${missing}" ]; then
    echo "Schema and templates are up to date"
    return
  fi
  echo "Applying schema and template changes"
  for f in $(dated_deltas); do
    [ "$f" = "${missing%%$'\n'*}" ] && due=1
    [ "${due}" -eq 0 ] || run_file "$f"
  done
}

load_ide() { echo "Loading the IDE"; run_files $(ide_files); }

# One word, see --help. Needs a working app_psql.
database_state() {
  local found missing
  # information_schema would hide tables that belong to somebody else.
  found="$(app_psql -tA -c "select case
      when not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
        where c.relkind in ('r', 'p', 'v', 'm', 'f') and n.nspname <> 'information_schema' and n.nspname !~ '^pg_') then 'empty'
      when to_regclass('summit_sql_file') is not null then 'recorded'
      when to_regclass('application_page') is null or to_regclass('template') is null then 'foreign'
      else 'unrecorded' end")" || return 1
  case "${found}" in
    recorded)
      if [ "$(app_psql -tA -c "select count(*) from summit_sql_file where name = '${INSTALLED}'")" != 1 ]; then found=incomplete
      else
        missing="$(missing_files $(dated_deltas) $(ide_files))" || return 1
        found=current
        [ -z "${missing}" ] || found=behind
      fi ;;
    unrecorded)
      # Every finished install has the default page template; setup-backend.sql is the last file
      # that the old create.bash and the instructions before it had in common.
      if [ "$(app_psql -tA -c "select count(*) from template where id = -100")" = 1 ]; then found=behind
      else found=incomplete; fi ;;
  esac
  echo "${found}"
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
  if [ "$(admin_psql <<< "select has_database_privilege(oid, 'postgres', 'connect') and rolcanlogin from pg_roles where rolname = :'role'")" = t ] \
     && ! CONNECT_TO=postgres app_psql -c "select 1" -o /dev/null; then
    die "role ${DB_USER} exists, but cannot log in with this password; nothing was changed.
${PASSWORD_HINT}"
  fi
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

PASSWORD_HINT="Set SUMMIT_DB_PASSWORD to its password, or change it as an admin: alter role ${DB_USER} password '...'"

require_app_connection() {
  app_psql -c "select 1" -o /dev/null || die "cannot connect to ${DB_NAME} on ${DB_HOST}:${DB_PORT} as ${DB_USER}.
If the role has another password: ${PASSWORD_HINT}"
}

start_again() { echo "To start again from nothing, losing everything in this database: $0 install --drop"; }

install() {
  local state
  if [ "${DROP}" -eq 1 ]; then
    connect_admin
    drop_database
    create_role_and_database
  elif ! app_psql -c "select 1" -o /dev/null 2> /dev/null; then
    connect_admin
    create_role_and_database
  fi
  require_app_connection
  state="$(database_state)" || die "could not look at ${DB_NAME}"
  case "${state}" in
    empty) ;;
    incomplete) die "an earlier install into ${DB_NAME} did not finish; nothing was changed.
$(start_again)" ;;
    foreign) die "database ${DB_NAME} has tables, but not Summit's; nothing was changed. Use another database name." ;;
    *) die "Summit is installed in ${DB_NAME} already; nothing was changed.
To update it: $0 upgrade
$(start_again)" ;;
  esac

  echo "Loading the schema into ${DB_NAME}"
  app_psql -c "${RECORD_TABLE}" || die "could not create a table in ${DB_NAME}"
  run_files ddl.sql ddl-session-table-*.sql setup-codetables.sql setup-backend.sql
  load_ide
  if [ "${DEMO}" -eq 1 ]; then
    echo "Loading the demo applications"
    run_files test_dml.sql test_form_dml.sql
  fi
  # The files above contain every delta.
  { local f; for f in $(dated_deltas); do record_sql "$f" "$(checksum "$f")"; done; record_sql "${INSTALLED}" ""
  } | app_psql -1 -f - || die "could not record the installation"
}

require_installed() {
  local state
  require_app_connection
  state="$(database_state)" || die "could not look at ${DB_NAME}"
  case "${state}" in
    empty|foreign) die "${DB_NAME} is not a Summit database; use: $0 install" ;;
    incomplete) die "the install into ${DB_NAME} did not finish; nothing was changed.
$(start_again)" ;;
  esac
}

upgrade() {
  require_installed
  # In one transaction, or an interruption in between would look like an unfinished install.
  { echo "${RECORD_TABLE}"; echo "insert into summit_sql_file values ('${INSTALLED}', '', now()) on conflict do nothing;"
  } | app_psql -1 -f - || die "could not record the upgrade"
  load_deltas
  load_ide
}

reload() {
  require_installed
  [ "$(app_psql -tA -c "select to_regclass('summit_sql_file') is not null")" = t ] || die "this database is older than the source; use: $0 upgrade"
  [ -z "$(missing_files $(dated_deltas))" ] || die "this database lacks schema changes that the IDE needs; use: $0 upgrade"
  load_ide
}

if [ "${COMMAND}" = status ]; then
  if app_psql -c "select 1" -o /dev/null 2> /dev/null; then database_state; else echo missing; fi
  exit
fi

echo "Summit ${COMMAND}: database ${DB_NAME} on ${DB_HOST}:${DB_PORT} (SQL from ${SQL_DIR})"
"${COMMAND}"
echo "Done: ${DB_NAME} is ready"
