#!/bin/bash
# Verifies that the IDE's start page (the applications list, -21000) puts the developer's own applications first,
# and explains how to start as long as there are none.

source "$(dirname "$0")/verify-lib.bash"
require_app
NUM=-19990 # and the next one
remove() { sql "delete from application where application_num in (${NUM}, ${NUM} + 1)" > /dev/null; }
remove
trap 'remove; rm -f "${_COOKIE_JAR}"' EXIT

INTRO="To make your first one:"
OWN="select count(*) from application where id not in (-1, -10000, -20000) and name <> 'Test Application'"

if [ "$(sql "${OWN}")" = "0" ]; then
  echo "Without own applications"
  http_get "/run/-20000/-21000"
  assert_contains "the start page says how to start" "${INTRO}"
  assert_contains "also without a table" "From a Spreadsheet to paste cells"
else
  echo "SKIPPED: the introduction, because this database has applications"
fi

echo "With own applications"
sql "insert into application (id, application_num, name) values (nextval('application_seq'), ${NUM}, 'zzz own'), (nextval('application_seq'), ${NUM} + 1, 'zzz own too')" > /dev/null
http_get "/run/-20000/-21000"
assert_not_contains "there is no introduction" "${INTRO}"
assert_contains "but the report" 'id="mustacheReportRegion--21000"'
http_get "/api/filter/json/-21000?page=1&rows=0"
KINDS='[.body[].cells[-1].value | if . == "" then "own" else . end]'
assert_json "own applications come first, Summit's last" "${KINDS} | . == (sort_by({\"own\": 0, \"Example\": 1, \"Part of Summit\": 2}[.]))" "true"
assert_json "the new one is an own one" '.body[].cells | select(.[2].value == "zzz own") | .[3].value' ""
assert_json "three are part of Summit" "${KINDS} | map(select(. == \"Part of Summit\")) | length" "3"

verify_summary
