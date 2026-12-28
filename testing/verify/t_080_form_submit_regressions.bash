#!/bin/bash
# Verifies the generic page/form request handling, using the IDE application form
# (-21100), its report regions and the branch-less test form (app -10000):
#   - data shown in a form is escaped and round-trips unchanged
#   - what the user submits wins over what an earlier request left in the URL
#   - the CSRF token survives rendering other pages, and never reaches a URL
#   - report regions accept plain query parameters (post-submit branch targets)

source "$(dirname "$0")/verify-lib.bash"
require_app

APP_FORM="/run/-20000/-21100"
REGION_FORM="/run/-20000/-23100"
TEST_FORM="/run/-10000/-10000"
TEST_CODE="zz_submit"
TEST_NUM=999080

cleanup() {
  sql "delete from application where application_num = ${TEST_NUM}" > /dev/null
  sql "delete from code_source_type where code = '${TEST_CODE}'" > /dev/null
  sql "delete from validation where page_id in (select id from page where name = 'ZZ Verify Validation Page')" > /dev/null
  sql "delete from application_page where page_id in (select id from page where name = 'ZZ Verify Validation Page')" > /dev/null
  sql "delete from page where name = 'ZZ Verify Validation Page'" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

echo "Field data is escaped, and replacement variables in it are not substituted"
http_get "${APP_FORM}?id=0&name=%22%3E%3Cscript%3Ealert(1)%3C%2Fscript%3E"
assert_http_ok "GET form with markup in a page parameter"
assert_contains "markup is escaped" 'value="&quot;&gt;&lt;script&gt;alert(1)&lt;/script&gt;"'
http_get "${APP_FORM}?id=0&name=%23%23__APIPATH__%23%23"
assert_contains "replacement variable in data is left alone" 'value="&#35;&#35;__APIPATH__##"'
http_get "${APP_FORM}?id=-20000&Pages=alert(1)"
assert_not_contains "a page parameter cannot replace a button's script" 'alert(1)'

echo "pageParams accepts empty values"
http_get "${APP_FORM}?pageParams=id:0,name:"
assert_http_ok "GET with an empty pageParams value"

echo "The CSRF token is kept while the browser has one"
http_get "${APP_FORM}?pageParams=id:0"
FIRST_TOKEN="$(csrf_token)"
http_get "${REGION_FORM}?pageParams=id:0,pageId:-21000"
assert_eq "token unchanged after rendering another form" "${FIRST_TOKEN}" "$(csrf_token)"
assert_contains "form carries the browser's token" "name=\"_csrf\" value=\"${FIRST_TOKEN}\""

echo "Submitted values win over the URL's"
http_post_form "${APP_FORM}?id=0&name=from-url&REQUEST=Delete&Delete=Delete" \
  "__SUMMIT_FORM_ID__=form--21100" "id=0" "application_num=${TEST_NUM}" "name=from-body" "Save=Save"
assert_eq "POST redirects" "302" "${RESPONSE_CODE}"
assert_sql "clicked button and submitted name were used" "from-body" \
  "select name from application where application_num = ${TEST_NUM}"

echo "A form that is not on the page is ignored"
http_get "${APP_FORM}?pageParams=id:0"
http_post_form "${APP_FORM}" "__SUMMIT_FORM_ID__=form-nope" "id=0" "Save=Save"
assert_eq "POST redirects instead of failing" "302" "${RESPONSE_CODE}"

echo "Without a branch, the redirect carries page state only and can be submitted again"
http_get "${TEST_FORM}?pageParams=code:${TEST_CODE}"
http_post_form "${TEST_FORM}?pageParams=code:${TEST_CODE}" "__SUMMIT_FORM_ID__=form--10000" \
  "code=${TEST_CODE}" "description=one" "sort_order=99" "source_identifier=zz" "Save=Save" "hiddencode="
assert_eq "redirect URL has no token, form id or button" \
  "${SUMMIT_URL}${TEST_FORM}?code=${TEST_CODE}&description=one&sort_order=99&source_identifier=zz&hiddencode=" "${REDIRECT_URL}"
http_post_form "${REDIRECT_URL#${SUMMIT_URL}}" "__SUMMIT_FORM_ID__=form--10000" \
  "code=${TEST_CODE}" "description=two" "sort_order=99" "source_identifier=zz" "Update=Update" "hiddencode=${TEST_CODE}"
assert_sql "second submit from the redirected page is applied" "two" \
  "select description from code_source_type where code = '${TEST_CODE}'"

echo "A re-render after a failed validation keeps the submitted dropdown choice only"
http_get "${REGION_FORM}?pageParams=id:-21000"
http_post_form_body "${REGION_FORM}" "__SUMMIT_FORM_ID__=form--23100" "id=-21000" "pageId=-21000" \
  "name=x" "region_num=" "template_id=-103" "code_region_position=body1" "width=full" "content=" "chart_type=bar" "condition_type=none" "condition_source=" "code_region_type=Report" \
  "source_type_code=dml_report" "source=x" "Update=Update"
assert_contains "validation failed" 'class="summit-error"'
assert_contains "submitted template selected" '<option selected="selected" value="-103">'
assert_not_contains "saved template no longer selected" '<option selected="selected" value="-200">'

echo "Report regions accept plain query parameters as well as pageParams"
EXPECTED="$(sql 'select count(*) from application_page where application_id = -20000')"
http_get "/api/filter/json/-20000?applicationId=-20000"
assert_http_ok "GET region JSON"
assert_json "rows are bound by the plain parameter" '.body | length' "${EXPECTED}"
http_get "/js/summit-report.js"
assert_contains "report JS forwards every page parameter" 'getPageParameterQuery()'

echo "A page with validations cannot be deleted from the IDE"
sql "with p as (insert into page (id, template_id, name) select nextval('page_seq'), -100, 'ZZ Verify Validation Page' returning id), ap as (insert into application_page (id, application_id, page_id, page_num) select nextval('application_page_seq'), -20000, id, 999080 from p) insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message) select nextval('validation_seq'), id, 'v', 1, 'NOT_NULL', 'x', 'x' from p" > /dev/null
PAGE_ID="$(sql "select id from page where name = 'ZZ Verify Validation Page'")"
http_get "/run/-20000/-20102?pageParams=id:${PAGE_ID}"
assert_contains "Update shown" 'name="Update"'
assert_not_contains "Delete hidden" 'name="Delete"'

verify_summary
