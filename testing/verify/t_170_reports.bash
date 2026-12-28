#!/bin/bash
# Verifies what every report offers through the filter API: sorting, searching and CSV download.
# summit-report.js, which uses it, is covered by testing/browser/b_060_report_features.js.
#
# Application -17000: page -17001 with report -17010, :max limits its rows, and -17011, with
# a type that has no order and a key that is not shown.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/reports-fixture.bash"
require_app
trap 'reports_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT
reports_fixture_load

API="/api/filter/json/-17010"
CSV="/api/filter/csv/-17010"
ids() { assert_json "$1" '[.body[].cells[0].value] | join(",")' "$2"; }

echo "Columns"
http_get "${API}?page=1&rows=1&max=9"
assert_http_ok "GET report"
assert_json "types" '[.columnInfo[].type] | join(",")' "number,text,number,date,boolean,other,text"
assert_json "all but json can be sorted" '[.columnInfo[] | select(.sortable | not) | .name] | join(",")' "Data"
assert_json "nothing is hidden with the alias id" '[.columnInfo[].hidden] | any' "false"
assert_json "values are as they were" '[.body[0].cells[].value] | join("|")' '1|b 10%|10|2026-01-10|t|{"a": 1}|=1+1'

echo "Sorting"
http_get "${API}?max=9"
ids "the report's own order is the default" "1,2,3,4,5,6"
http_get "${API}?max=9&_sortColumn=Amount"
ids "numbers by value, blank ones last" "6,2,3,1,4,5"
http_get "${API}?max=9&_sortColumn=Amount&_sortDirection=desc"
ids "descending, blank ones last too, equal ones in the report's order" "4,1,2,3,6,5"
http_get "${API}?max=9&_sortColumn=Due"
ids "dates by value" "3,2,1,4,5,6"
http_get "${API}?max=9&_sortColumn=Name"
ids "text without regard to capitals" "3,2,1,4,6,5"
http_get "${API}?max=9&_sortColumn=Active&_sortDirection=desc"
ids "booleans" "1,3,2,4,5,6"
http_get "${API}?max=9&_sortColumn=Amount&page=2&rows=2"
ids "second page of the sorted rows" "3,1"
http_get "${API}?max=3&_sortColumn=Amount&_sortDirection=desc&page=1&rows=5&search=0&filterType=contains"
ids "with a search and a page parameter" "1,2,3"
http_get "${API}?max=9&_sortColumn=Data"
assert_eq "a type without an order" "400" "${RESPONSE_CODE}"
assert_json "is explained" '.message' "This report cannot be sorted by 'Data': values of type json have no order."
http_get "${API}?max=9&_sortColumn=c1%3B%20drop%20table%20x"
assert_eq "an unknown column" "400" "${RESPONSE_CODE}"
http_get "${API}?max=9&_sortColumn=Name&_sortDirection=up"
assert_eq "an unknown direction" "400" "${RESPONSE_CODE}"

echo "Searching"
http_get "${API}?max=9&page=1&rows=5&search=10%25&filterType=contains"
ids "% is just a character" "1"
assert_json "and so in the count" '.totalCount' "1"
http_get "${API}?max=9&search=a_c&filterType=startsWith"
ids "_ is just a character" "3"
http_get "${API}?max=9&search=!&filterType=endsWith"
ids "and so is the escape character" "4"
http_get "${API}?max=9&search=ABC&filterType=contains"
ids "case matters as before" ""
http_get "${API}?max=9&search=ABC&filterType=contains&_ignoreCase=true"
ids "unless told otherwise" "2"
http_get "${API}?max=9&search=yes&filterType=exact&_ignoreCase=true"
ids "booleans are then found as they are shown" "1,3"

echo "CSV"
http_get "${CSV}?max=2&page=1&rows=1"
assert_http_ok "GET as CSV"
assert_eq "every page, with formulas and quotes made safe" \
  $'\xEF\xBB\xBFid,Name,Amount,Due,Active,Data,Note\r\n1,b 10%,10,2026-01-10,Yes,"{""a"": 1}",\'=1+1\r\n2,abc,-2.5,2026-01-09,No,,"two\nlines"\r\n' "${RESPONSE_BODY}"
http_get "${CSV}?max=9&_sortColumn=Amount&_sortDirection=desc&search=2026&filterType=contains"
assert_eq "same rows in the same order as the report" "4,1,2," "$(sed 1d <<< "${RESPONSE_BODY}" | grep -oE '^[0-9]+,' | tr -d '\n')"
assert_eq "file name and type" 'content-disposition: attachment; filename="=?UTF-8?Q?ZZ_Gr=C3=B6=C3=9Fe_A_B.csv?="; filename*=UTF-8'"''"'ZZ%20Gr%C3%B6%C3%9Fe%20A%20B.csv|content-type: text/csv;charset=UTF-8' \
  "$(curl -s -o /dev/null -D - "${SUMMIT_URL}${CSV}?max=1" | tr -d '\r' | grep -iE '^content-(type|disposition)' | sed -E 's/^([^:]*)/\L\1/' | sort | paste -sd'|')"
http_get "/api/filter/csv/-17011"
assert_eq "the hidden key is left out" $'\xEF\xBB\xBFName\r' "$(head -1 <<< "${RESPONSE_BODY}")"
assert_eq "more rows than the limit are cut" "10000" "$(grep -c '^row ' <<< "${RESPONSE_BODY}")"
assert_eq "and the file says so" $'Only the first 10000 rows are included.\r' "$(printf '%s' "${RESPONSE_BODY}" | tail -1)"
http_get "/api/filter/json/-17011?page=1&rows=1"
assert_json "the page can say so as well" '[.totalCount, .csvMaxRows] | join("/")' "10001/10000"

echo "CSV errors are those of the JSON API"
http_get "/api/filter/csv/-99999"
assert_eq "unknown region" "404" "${RESPONSE_CODE}"
assert_json "as JSON" '.message' "Region -99999 does not exist."
http_get "${CSV}?max=x"
assert_eq "malformed page parameter" "400" "${RESPONSE_CODE}"
http_get "/api/filter/csv/-17012?bad=0"
assert_eq "failing query" "500" "${RESPONSE_CODE}"
assert_json "names the region" '.location' "region 'ZZ Fails late' (id -17012)"
http_get "/api/filter/csv/-17012?bad=9000"
assert_eq "also if it fails halfway" "500|division by zero" "${RESPONSE_CODE}|$(jq -r .message <<< "${RESPONSE_BODY}" 2>&1 | grep -o 'division by zero')"

echo "Values out of range"
for query in "page=1&rows=-1" "page=-1&rows=5" "page=1&rows=99999999999" "page=99999999999&rows=5" "search=a%00b" "max=%00"; do
  http_get "${API}?max=9&${query}"
  assert_eq "${query}" "400" "${RESPONSE_CODE}"
  assert_json "is explained" '.message | length > 0' "true"
done
http_get "${API}?max=9&page=2147483647&rows=2147483647"
assert_http_ok "a page far beyond the end is just empty"

echo "Values look the same however often they are requested"
first=""; different=0
for i in {1..40}; do
  http_get "/api/filter/json/-17013?page=1&rows=1"
  values="$(jq -c '[.body[0].cells[1:6][].value]' <<< "${RESPONSE_BODY}")"
  first="${first:-${values}}"
  [ "${values}" = "${first}" ] || different=$((different + 1))
done
assert_eq "as the database prints them" '["1e+20","\\xdead","(1,2)","{1.5,NULL}","1 day 02:00:00"]' "${first}"
assert_eq "all 40 times" "0" "${different}"

echo "Downloads do not block the application"
export_files() { ls "${TMPDIR:-/tmp}"/summit-report-*.csv 2> /dev/null | wc -l; }
FILES="$(export_files)"
WORK="$(mktemp -d)"
PIDS=()
for i in {1..12}; do
  curl -s --limit-rate 1K -o "${WORK}/$i" "${SUMMIT_URL}/api/filter/csv/-17013" & PIDS+=($!)
  for wait in {1..100}; do [ -s "${WORK}/$i" ] && break; sleep 0.1; done
done
assert_eq "12 slow downloads have started" "12" "$(find "${WORK}" -type f -size +0 | wc -l)"
assert_eq "and are not finished" "12" "$(jobs -r | wc -l)"
assert_eq "a page still renders" "200" "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "${SUMMIT_URL}/run/-17000/-17001")"
assert_eq "their database connections are free again" "0" \
  "$(sql "select count(*) from pg_stat_activity where datname = current_database() and state like 'idle in transaction%'")"
kill "${PIDS[@]}"; wait "${PIDS[@]}" 2> /dev/null

PIDS=()
for i in 1 2 3; do curl -s -o "${WORK}/slow$i" -w '%{http_code}' "${SUMMIT_URL}/api/filter/csv/-17014" > "${WORK}/code$i" & PIDS+=($!); done
sleep 1
http_get "/api/filter/csv/-17010?max=9"
assert_eq "one more than can be prepared at a time" "503" "${RESPONSE_CODE}"
assert_json "is told to wait" '.message' "Other downloads are being prepared. Please try again in a moment."
wait "${PIDS[@]}"
assert_eq "the others arrive" "200200200" "$(cat "${WORK}"/code[123])"
http_get "/api/filter/csv/-17010?max=9"
assert_eq "and then it works" "200" "${RESPONSE_CODE}"
assert_eq "no files are left behind" "${FILES}" "$(export_files)"
rm -rf "${WORK}"

verify_summary
