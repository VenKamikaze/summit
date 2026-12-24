#!/bin/bash
# run-ide.bash - from a fresh clone to a running Summit IDE: creates the database if it is
# missing, builds if the sources changed, then runs Summit in the foreground.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: ./run-ide.bash [options]

  --container   use a PostgreSQL container (docker or podman) instead of a local server
  --upgrade     bring an existing database up to date first (do this after a git pull)
  --port PORT   web port (SUMMIT_PORT, 8080)
  --help

Database settings come from SUMMIT_DB_HOST, SUMMIT_DB_PORT, SUMMIT_DB_NAME, SUMMIT_DB_USER,
SUMMIT_DB_PASSWORD and SUMMIT_ADMIN_PASSWORD; the defaults suit a local server.
See src/main/resources/sql/postgres/create.bash --help.
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }
need() { command -v "$1" > /dev/null || die "$1 is not on your PATH. $2"; }

CONTAINER=0
UPGRADE=0
PORT="${SUMMIT_PORT:-8080}"
while [ $# -gt 0 ]; do
  case "$1" in
    --container) CONTAINER=1 ;;
    --upgrade)   UPGRADE=1 ;;
    --port)      PORT="${2:-}"; [[ "${PORT}" =~ ^[0-9]+$ ]] || die "--port needs a number"; shift ;;
    --help|-h)   usage; exit 0 ;;
    *)           die "unknown argument: $1 (see --help)" ;;
  esac
  shift
done

# Summit reads application.yaml from the directory it is started in.
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
CREATE=src/main/resources/sql/postgres/create.bash
export SUMMIT_DB_HOST="${SUMMIT_DB_HOST:-localhost}" SUMMIT_DB_PORT="${SUMMIT_DB_PORT:-5432}"
export SUMMIT_DB_NAME="${SUMMIT_DB_NAME:-summit}" SUMMIT_DB_USER="${SUMMIT_DB_USER:-summit}"
export SUMMIT_DB_PASSWORD="${SUMMIT_DB_PASSWORD:-summit_dev}"

need java "Install a JDK, version 17 or later (Arch: pacman -S jdk17-openjdk)."
need curl "Install curl."
need psql "Install the PostgreSQL client (Arch: pacman -S postgresql)."
if (exec 3<> "/dev/tcp/127.0.0.1/${PORT}") 2> /dev/null; then
  die "port ${PORT} is in use, perhaps by a Summit that is still running. Stop it, or pass --port."
fi

compose() {
  if docker compose version > /dev/null 2>&1; then docker compose "$@"
  elif podman compose version > /dev/null 2>&1; then podman compose "$@"
  else die "--container needs docker with the compose plugin, or podman with podman-compose"
  fi
}

if [ "${CONTAINER}" -eq 1 ]; then
  [[ "${SUMMIT_DB_HOST}" =~ ^(localhost|127\..*)$ ]] || die "--container and SUMMIT_DB_HOST=${SUMMIT_DB_HOST} contradict each other"
  export SUMMIT_ADMIN_PASSWORD="${SUMMIT_ADMIN_PASSWORD:-postgres}"
  compose up -d || die "could not start the database container"
  echo "Waiting for the database"
  ready=0
  for _ in $(seq 60); do
    # A real login: the image runs a temporary server first that is not reachable over TCP.
    if PGPASSWORD="${SUMMIT_ADMIN_PASSWORD}" psql -X -w -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" \
         -U postgres -d postgres -c "select 1" > /dev/null 2>&1; then ready=1; break; fi
    sleep 1
  done
  [ "${ready}" -eq 1 ] || die "cannot log in to the database container on port ${SUMMIT_DB_PORT}. See: docker compose logs db
The admin password is fixed when the container's volume is first created."
fi

state="$("./${CREATE}" status)" || exit 1
case "${state}" in
  current) ;;
  behind)
    # The new application does not work on an old schema: every page would fail.
    [ "${UPGRADE}" -eq 1 ] || die "database ${SUMMIT_DB_NAME} is older than this source.
Make a backup, then run: ./run-ide.bash --upgrade"
    "./${CREATE}" upgrade || exit 1 ;;
  *) "./${CREATE}" install || exit 1 ;; # explains itself if the database is not usable
esac

find_jar() { ls -t target/summit-sb-*.jar 2> /dev/null | head -1; }
JAR="$(find_jar)"
if [ -z "${JAR}" ] || [ -n "$(find pom.xml src/main -path src/main/resources/sql -prune -o -newer "${JAR}" -print -quit)" ]; then
  need mvn "Install Maven (Arch: pacman -S maven)."
  echo "Building Summit (the first build downloads its dependencies)"
  mvn -q -DskipTests package || die "the build failed"
  JAR="$(find_jar)"
fi

export SPRING_DATASOURCE_URL="jdbc:postgresql://${SUMMIT_DB_HOST}:${SUMMIT_DB_PORT}/${SUMMIT_DB_NAME}"
export SPRING_DATASOURCE_USERNAME="${SUMMIT_DB_USER}" SPRING_DATASOURCE_PASSWORD="${SUMMIT_DB_PASSWORD}"
IDE_URL="http://localhost:${PORT}/run/-20000/-21000"
(
  while kill -0 $$ 2> /dev/null; do
    status="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "${IDE_URL}")"
    if [[ "${status}" == 2* ]]; then
      printf '\n  The Summit IDE is running: %s\n  Stop it with Ctrl-C.\n\n' "${IDE_URL}"
      exit
    elif [ "${status}" = 302 ]; then
      printf '\n  The Summit IDE is running and asks for a login: %s\n  Stop it with Ctrl-C.\n\n' "${IDE_URL}"
      exit
    elif [ "${status}" = 404 ]; then
      printf '\n  Summit is running on port %s, but without the IDE (see "Access to the Summit IDE" in the log above).\n  Stop it with Ctrl-C.\n\n' "${PORT}"
      exit
    elif [ "${status}" != 000 ]; then
      printf '\n  Summit is running, but %s answers with HTTP status %s.\n  Open it, or see the log above, for the reason.\n\n' "${IDE_URL}" "${status}"
      exit
    fi
    sleep 1
  done
) &
exec java -jar "${JAR}" "--server.port=${PORT}"
