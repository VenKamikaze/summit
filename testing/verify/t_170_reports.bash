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
http_get "${API}?max=9&sortColumn=Amount"
ids "numbers by value, blank ones last" "6,2,3,1,4,5"
http_get "${API}?max=9&sortColumn=Amount&sortDirection=desc"
ids "descending, blank ones last too, equal ones in the report's order" "4,1,2,3,6,5"
http_get "${API}?max=9&sortColumn=Due"
ids "dates by value" "3,2,1,4,5,6"
http_get "${API}?max=9&sortColumn=Name"
ids "text without regard to capitals" "3,2,1,4,6,5"
http_get "${API}?max=9&sortColumn=Active&sortDirection=desc"
ids "booleans" "1,3,2,4,5,6"
http_get "${API}?max=9&sortColumn=Amount&page=2&rows=2"
ids "second page of the sorted rows" "3,1"
http_get "${API}?max=3&sortColumn=Amount&sortDirection=desc&page=1&rows=5&search=0&filterType=contains"
ids "with a search and a page parameter" "1,2,3"
http_get "${API}?max=9&sortColumn=Data"
assert_eq "a type without an order" "400" "${RESPONSE_CODE}"
assert_json "is explained" '.message' "This report cannot be sorted by 'Data': values of type json have no order."
http_get "${API}?max=9&sortColumn=c1%3B%20drop%20table%20x"
assert_eq "an unknown column" "400" "${RESPONSE_CODE}"
http_get "${API}?max=9&sortColumn=Name&sortDirection=up"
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
http_get "${API}?max=9&search=ABC&filterType=contains&ignoreCase=true"
ids "unless told otherwise" "2"
http_get "${API}?max=9&search=yes&filterType=exact&ignoreCase=true"
ids "booleans are then found as they are shown" "1,3"

echo "CSV"
http_get "${CSV}?max=2&page=1&rows=1"
assert_http_ok "GET as CSV"
assert_eq "every page, with formulas and quotes made safe" \
  $'\xEF\xBB\xBFid,Name,Amount,Due,Active,Data,Note\r\n1,b 10%,10,2026-01-10,Yes,"{""a"": 1}",\'=1+1\r\n2,abc,-2.5,2026-01-09,No,,"two\nlines"\r\n' "${RESPONSE_BODY}"
http_get "${CSV}?max=9&sortColumn=Amount&sortDirection=desc&search=2026&filterType=contains"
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
curl -s -o /dev/null "${SUMMIT_URL}/api/filter/csv/-17012?bad=9000"
assert_eq "a failure halfway breaks the download off (curl exit code)" "18" "$?"
CODE="$(curl -s -D "${_COOKIE_JAR}.h" -o "${_COOKIE_JAR}.b" -w '%{http_code}' "${SUMMIT_URL}/api/filter/csv/-17012?bad=600")"
assert_eq "a failure before anything is sent is a normal error" "500|0|division by zero" \
  "${CODE}|$(grep -ci '^content-disposition' "${_COOKIE_JAR}.h")|$(jq -r .message "${_COOKIE_JAR}.b" 2>&1 | grep -o 'division by zero')"
rm -f "${_COOKIE_JAR}.h" "${_COOKIE_JAR}.b"

verify_summary
