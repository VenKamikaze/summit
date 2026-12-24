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
value() { grep -oE "<input[^>]*name=\"$1\"[^>]*>" <<< "${RESPONSE_BODY}" | grep -oE 'value="[^"]*"'; }

echo "Conditions that find several rows"
http_get "${FORM}?id=1"
assert_http_ok "GET form"
assert_contains "the button is shown" 'name="Return"'
http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=99" "person=" "status=" "remark=" "Return=Return"
assert_contains "a validation shows its message" 'There are others.'

echo "After a submit without a branch"
http_get "${FORM}?id=1"
http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=1" "person=Ann" "status=lent" "remark=old" "Return=Return"
assert_eq "back to the page, without the value that is outdated" "302 ${SUMMIT_URL}${FORM}?id=1&person=Ann&remark=old" "${RESPONSE_CODE} ${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "the message is shown" 'Item returned.'
assert_eq "and the value that the button wrote" 'value="returned"' "$(value status)"
http_get "${FORM}?id=0"
http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form--17501" "id=0" "person=New" "status=lent" "remark=" "Return=Return"
assert_eq "without a row to load the input stays" "302 ${SUMMIT_URL}${FORM}?id=0&person=New&status=lent&remark=" "${RESPONSE_CODE} ${REDIRECT_URL}"

echo "Filters of a report"
ids() { http_get "/api/filter/json/-17502${1}"; assert_json "$2" '[.body[].cells[0].value] | join(",")' "$3"; }
ids "" "without a value they are null" "1,2,3"
ids "?status=lent" "a drop-down has the chosen option" "2"
ids "?status=returned&person=Ann" "with a text field" "1,3"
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
