#!/bin/bash
# Verifies what an application of a developer needs at run time: the page shows what a button
# changed, queries for conditions can find several rows, blank filters are null, and
# /run/<application> opens the start page. Uses the application of fixtures/lending-fixture.bash.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/lending-fixture.bash"
require_app
trap 'lending_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT
lending_fixture_load

FORM="/run/-17500/-17501"
submit() { http_get "${FORM}?id=$1"; http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=$1" "person=Ann" "status=lent" "remark=typed" "Return=Return"; }
value() { grep -oE "<input[^>]*name=\"$1\"[^>]*>" <<< "${RESPONSE_BODY}" | grep -oE 'value="[^"]*"'; }

echo "Conditions that find several rows"
http_get "${FORM}?id=1"
assert_http_ok "GET form"
assert_contains "the button is shown" 'name="Return"'
http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=99" "person=" "status=" "remark=" "Return=Return"
assert_contains "a validation shows its message" 'There are others.'

echo "After a submit without a branch"
submit 1
assert_eq "back to the page, without the value that is outdated, but with input that is not saved" "302 ${SUMMIT_URL}${FORM}?id=1&person=Ann&remark=typed" "${RESPONSE_CODE} ${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "the message is shown" 'Item returned.'
assert_eq "and the value that the button wrote" 'value="returned"' "$(value status)"
assert_eq "next to the input" 'value="typed"' "$(value remark)"
http_get "${FORM}?id=0"
http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=0" "person=New" "status=lent" "remark=" "Return=Return"
assert_eq "without a row to load the input stays" "302 ${SUMMIT_URL}${FORM}?id=0&person=New&status=lent&remark=" "${RESPONSE_CODE} ${REDIRECT_URL}"
sql "update zz_lending set status = 'lent' where id = 1; update page_processing_source set source_type_code = 'dml_selcel' where id = -17502;
     update source set source = 'with u as (update zz_lending set status = ''returned'' where CAST(id as VARCHAR) = :id returning id) select count(*) from u' where id = -17502" > /dev/null
submit 1
assert_eq "the same if a query makes the change" "302 ${SUMMIT_URL}${FORM}?id=1&person=Ann&remark=typed" "${RESPONSE_CODE} ${REDIRECT_URL}"
sql "insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values (-17505, -17502, 0, 'status'); update zz_lending set status = 'lent'" > /dev/null
submit 1
assert_eq "what the processing returns into an item wins" "302 ${SUMMIT_URL}${FORM}?id=1&person=Ann&status=1&remark=typed" "${RESPONSE_CODE} ${REDIRECT_URL}"

echo "After a refused submit"
refused() { http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=$1" "person=Typed" "status=lent" "remark=too" "Return=Return"; }
refused 99
assert_eq "by a validation all input stays" 'value="Typed" value="too"' "$(value person) $(value remark)"
sql "update zz_lending set status = 'lent'; alter table zz_lending add constraint zz_never_returned check (status <> 'returned')" > /dev/null
refused 1
assert_contains "a failed processing shows its error" 'summit-error'
assert_eq "and all input stays" 'value="Typed" value="lent" value="too"' "$(value person) $(value status) $(value remark)"
sql "alter table zz_lending drop constraint zz_never_returned; update source set source = 'select 1 / 0, :id' where id = -17501" > /dev/null
submit 1
assert_eq "a page that cannot load its values still saves" "302 returned" "${RESPONSE_CODE} $(sql "select status from zz_lending where id = 1")"

echo "Filters of a report"
sql "update zz_lending set status = case id when 2 then 'lent' else 'returned' end" > /dev/null
ids() { http_get "/api/filter/json/-17502${1}"; assert_json "$2" '[.body[].cells[0].value] | join(",")' "$3"; }
ids "" "without a value they are null" "1,2,3"
ids "?status=lent" "a drop-down has the chosen option" "2"
ids "?status=returned&person=Ann" "with a text field" "1,3"
ids "?status=&person=&since=" "empty ones are null as well" "1,2,3"
ids "?since=2026-02-01" "a date" "2,3"
ids "?since=2026-02-01&status=lent&person=" "together" "2"
http_get "/run/-17500/-17502"
assert_not_contains "the page has no error" 'summit-error'

echo "Start page"
http_get "/run/-17500"
assert_eq "leads to the first page of the navigation" "302" "${RESPONSE_CODE}"
assert_eq "at its address" "${SUMMIT_URL}/run/-17500/-17502" "$(curl -s -o /dev/null -w '%{redirect_url}' "${SUMMIT_URL}/run/-17500")"
http_get "/run/-17599"
assert_eq "an unknown application has none" "404" "${RESPONSE_CODE}"
http_get "/run/abc"
assert_eq "nor has a text" "404" "${RESPONSE_CODE}"

verify_summary
