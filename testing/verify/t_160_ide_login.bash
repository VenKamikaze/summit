#!/bin/bash
# Verifies summit.ide.access=login end to end, with a server of its own on a free port (the jar in target/):
# start-up without a password, login, expired logins, logout. IdeLoginTest and IdeDisabledTest check every route.
# The part in a browser needs node with playwright. Set SUMMIT_SCREENSHOT_DIR to keep screenshots.

source "$(dirname "$0")/verify-lib.bash"
JAR="$(ls "$(dirname "$0")"/../../target/summit-sb-*.jar 2> /dev/null | head -1)"
if [ -z "${JAR}" ]; then
  echo "ERROR: no target/summit-sb-*.jar. Build it with: mvn package" >&2
  exit 2
fi
require_app

LOG="$(mktemp /tmp/summit-verify-login.XXXXXX)"
IDE_USER="zz_verify"
IDE_PASSWORD="$(head -c 18 /dev/urandom | base64)"
SERVER=""
cleanup() {
  [ -n "${SERVER}" ] && kill "${SERVER}" 2> /dev/null && wait "${SERVER}" 2> /dev/null
  sql "delete from application where application_num = -30060; delete from spring_session where principal_name = '${IDE_USER}'" > /dev/null
  rm -f "${LOG}" "${_COOKIE_JAR}"
}
trap cleanup EXIT

export SPRING_DATASOURCE_URL="jdbc:postgresql://${SUMMIT_DB_HOST}:${SUMMIT_DB_PORT}/${SUMMIT_DB_NAME}"
export SUMMIT_DB_HOST SUMMIT_DB_PORT SUMMIT_DB_USER SUMMIT_DB_NAME
export SUMMIT_IDE_ACCESS=login SUMMIT_IDE_USERNAME="${IDE_USER}"

echo "Login mode needs a password"
timeout 60 java -Xmx400m -jar "${JAR}" --server.port=0 --server.address=127.0.0.1 > "${LOG}" 2>&1
assert_eq "the server does not start without one" "1" "$?"
RESPONSE_BODY="$(cat "${LOG}")"
assert_contains "it says which property is missing" "summit.ide.password is required"
assert_contains "it says why" "when summit.ide.access is login."

echo "Misspelled settings do not leave the IDE open"
SUMMIT_IDE_ACESS=disabled timeout 60 java -Xmx400m -jar "${JAR}" --server.port=0 --server.address=127.0.0.1 --summit.ide.pasword=zz-not-shown > "${LOG}" 2>&1
assert_eq "the server does not start" "1" "$?"
RESPONSE_BODY="$(cat "${LOG}")"
assert_contains "it names them" "Unknown setting: SUMMIT_IDE_ACESS, summit.ide.pasword."
assert_not_contains "it does not show their values" "zz-not-shown"

echo "Log in"
SUMMIT_IDE_PASSWORD="${IDE_PASSWORD}" java -Xmx400m -jar "${JAR}" --server.port=0 --server.address=127.0.0.1 > "${LOG}" 2>&1 &
SERVER=$!
for _ in $(seq 120); do
  PORT="$(sed -n 's/.*Tomcat started on port \([0-9]*\).*/\1/p' "${LOG}")"
  [ -n "${PORT}" ] && break
  kill -0 "${SERVER}" 2> /dev/null || break
  sleep 0.5
done
if [ -z "${PORT}" ]; then
  _fail "the server starts with a password ($(grep -m1 -A3 Description "${LOG}" | tr '\n' ' '))"
  verify_summary
  exit
fi
SUMMIT_URL="http://localhost:${PORT}"
sleep 1 # the port is open just before the last start-up messages
RESPONSE_BODY="$(cat "${LOG}")"
assert_contains "the log says who may use the IDE, also on 127.0.0.1" "Access to the Summit IDE: login"

http_get "/run/-20000/-21100?pageParams=id:0"
assert_eq "an IDE page redirects" "302" "${RESPONSE_CODE}"
http_get "/api/filter/json/-21000"
assert_eq "report data does not" "401" "${RESPONSE_CODE}"
assert_json "but explains itself" '.message' "You are not logged in, or your login has expired. Reload this page to log in."
http_get "/run/-20000;x/-21000"
assert_eq "path parameters are refused" "400" "${RESPONSE_CODE}"
http_get "/login"
TOKEN="$(csrf_token)"
http_post_form "/login" "username=${IDE_USER}" "password=${IDE_PASSWORD}"
assert_eq "the login leads to the requested page" "${SUMMIT_URL}/run/-20000/-21100?pageParams=id:0" "${REDIRECT_URL}"
assert_eq "the CSRF token of open forms stays valid" "${TOKEN}" "$(csrf_token)"
assert_sql "the login is kept in the database" "1" "select count(*) from spring_session where principal_name = '${IDE_USER}'"
http_get "/run/-20000/-21100?pageParams=id:0"
assert_http_ok "the page is shown"
assert_contains "with a way to log out" "Log out"
sql "delete from spring_session where principal_name = '${IDE_USER}'" > /dev/null

if node -e "require('playwright')" 2> /dev/null; then
  echo "In a browser"
  while IFS= read -r line; do
    case "${line}" in
      PASS*) _pass "${line#PASS }" ;;
      *)     _fail "${line#FAIL }" ;;
    esac
  done < <(node "$(dirname "$0")/fixtures/t_160.js" "${SUMMIT_URL}" "${IDE_USER}" "${IDE_PASSWORD}" "${SUMMIT_SCREENSHOT_DIR:-}" 2>&1)
else
  echo "SKIPPED: node with playwright is not available"
fi

verify_summary
