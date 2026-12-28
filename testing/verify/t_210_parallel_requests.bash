#!/bin/bash
# t_210 - many requests at once, more than there are database connections: a request
# holds one connection at a time, so they queue instead of waiting for each other.

source "$(dirname "$0")/verify-lib.bash"
require_app

echo "== t_210: parallel requests =="

REQUESTS=40
FORM=/run/-20000/-21100

cleanup() { sql "delete from application where name like 'ZZ parallel %'" >/dev/null; }
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

# Usage: parallel_codes <path> [curl args...]; NUM in an argument is replaced by a different number for every request.
# Prints how often each status was returned.
parallel_codes() {
  local path="$1"; shift
  seq "${REQUESTS}" | xargs -P "${REQUESTS}" -I NUM \
    curl -s -o /dev/null -m 60 -w '%{http_code}\n' -b "${_COOKIE_JAR}" "$@" "${SUMMIT_URL}${path}" | sort | uniq -c | xargs
}

http_get "${FORM}?id=0"
assert_http_ok "application form"

assert_eq "forms are rendered" "${REQUESTS} 200" "$(parallel_codes "${FORM}?id=-20000")"
assert_eq "report data is returned" "${REQUESTS} 200" "$(parallel_codes "/api/filter/json/-21000?searchText=a")"
assert_eq "submits are saved" "${REQUESTS} 302" "$(parallel_codes "${FORM}" \
  --data-urlencode "_csrf=$(csrf_token)" --data-urlencode "__SUMMIT_FORM_ID__=form--21100" --data-urlencode "id=0" \
  --data-urlencode "application_num=99021NUM" --data-urlencode "name=ZZ parallel NUM" --data-urlencode "Save=Save")"
assert_sql "every one of them" "${REQUESTS}" "select count(*) from application where name like 'ZZ parallel %'"

verify_summary
