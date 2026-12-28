#!/bin/bash
# Verifies that deleting a page, region or application does not open others to more people without saying so: what shares
# a region with a protected page, or is in a protected application too, loses that protection (summit_ide_delete_opens, p9).

source "$(dirname "$0")/verify-lib.bash"
require_app

# The report "Figures" is on the page Guarded of -39340, which needs a role, and on the page Open of the public -39341.
# The page Both, without regions, is in the two applications.
GUARD=-39340; OPEN=-39341
RANGE="between -39349 and -39340"
cleanup() {
  sql "delete from page_region where id ${RANGE}; delete from application_page where id ${RANGE}; delete from application where id ${RANGE};
       delete from page where id ${RANGE}; delete from region_source where id ${RANGE}; delete from region where id ${RANGE}; delete from source where id ${RANGE}" > /dev/null
}
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
fixture() {
  cleanup
  sql "insert into application (id, application_num, name, access_code) values (${GUARD}, 39340, 'ZZ Guard', 'LOGIN'), (${OPEN}, 39341, 'ZZ <Open>', 'PUBLIC');
       insert into page (id, template_id, name) values (-39340, -100, 'Guarded'), (-39341, -100, 'Open'), (-39342, -100, 'Both'), (-39343, -100, 'Alone');
       insert into application_page (id, application_id, page_id, page_num, access_code, access_role) values (-39340, ${GUARD}, -39340, 1, 'ROLE', 'guard'), (-39341, ${OPEN}, -39341, 1, null, null),
         (-39342, ${GUARD}, -39342, 2, null, null), (-39343, ${OPEN}, -39342, 2, null, null), (-39344, ${GUARD}, -39343, 3, null, null);
       insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values (-39340, -200, 'Figures', 'body1', 'Report', 'dml_report');
       insert into source (id, source) values (-39340, 'select 1 as id, ''guarded data'' as what');
       insert into region_source (id, region_id, source_id) values (-39340, -39340, -39340);
       insert into page_region (id, page_id, region_id, region_num) values (-39340, -39340, -39340, 1), (-39341, -39341, -39340, 1)" > /dev/null
}
visitor() { # what somebody without a login gets: the data, the page Open, the page Both
  local url
  for url in /api/filter/json/-39340 "/run/${OPEN}/-39341" "/run/${OPEN}/-39342"; do http_get "${url}"; printf '%s ' "${RESPONSE_CODE}"; done
}
submit() { http_get "/run/-20000/$1"; http_post_form_body "/run/-20000/${1%%\?*}" "__SUMMIT_FORM_ID__=form-$2" "${@:3}" "Delete=Delete"; }
follow() { http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"; }

OPENS_PAGE='The page &quot;Open&quot; of &quot;ZZ &lt;Open&gt;&quot; becomes open to everyone: until now it also needed the role &quot;guard&quot; in &quot;ZZ Guard&quot;.'
OPENS_BOTH='The page &quot;Both&quot; of &quot;ZZ &lt;Open&gt;&quot; becomes open to everyone: until now it also needed a login to &quot;ZZ Guard&quot;.'
HOW='To avoid that, first set who can open it under Users and access.'

echo "Delete a page with contents"
fixture
assert_eq "closed to visitors" "401 403 403 " "$(visitor)"
http_get "/run/-20000/-29500?id=-39340&applicationId=${GUARD}"
assert_contains "says what becomes open" "${OPENS_PAGE}"
assert_contains "and what to do" "${HOW}"
assert_eq "before the field to confirm" "1" "$(grep -c 'summit-warning.*name="confirm"' <<< "$(tr -d '\n' <<< "${RESPONSE_BODY}")")"
assert_not_contains "not what stays as it is" "&quot;Both&quot;"
submit "-29500?id=-39340&applicationId=${GUARD}" -29510 "id=-39340" "applicationId=${GUARD}" "confirm=wrong"
assert_contains "not confirmed: still there" "${OPENS_PAGE}"
assert_eq "still closed" "401 403 403 " "$(visitor)"
http_get "/run/-20000/-29500?id=-39340&applicationId=${GUARD}"
http_post_form "/run/-20000/-29500" "__SUMMIT_FORM_ID__=form--29510" "id=-39340" "applicationId=${GUARD}" "confirm=1" "Delete=Delete"
assert_eq "confirmed" "302" "${RESPONSE_CODE}"
follow
assert_eq "then it is as it said" "200 200 403 " "$(visitor)"

echo "Following the advice"
fixture
sql "update application_page set access_code = 'LOGIN' where id = -39341" > /dev/null
http_get "/run/-20000/-29500?id=-39340&applicationId=${GUARD}"
assert_contains "the page has a setting of its own" "becomes open to more people: until now it also needed the role &quot;guard&quot;"
sql "select summit_ide_delete_page(-39340, ${GUARD}, '1')" > /dev/null 2>&1
assert_eq "it stays closed to visitors" "401 302 403 " "$(visitor)"
fixture
http_get "/run/-20000/-29500?id=-39341&applicationId=${OPEN}"
assert_not_contains "deleting the open page opens nothing" "summit-warning"
assert_contains "and can be done" 'name="Delete"'
http_get "/run/-20000/-29500?id=-39343&applicationId=${GUARD}"
assert_not_contains "nor does a page that shares nothing" "summit-warning"

echo "Delete a region from a page"
http_get "/run/-20000/-23100?id=-39340&pageId=-39341"
assert_not_contains "no plain Delete, as it opens the rest of the page" 'name="Delete"'
assert_contains "but Delete with contents" 'name="Delete with contents"'
assert_contains "and why" "Without this region here, more people can open other pages."
submit "-23100?id=-39340&pageId=-39341" -23100 "id=-39340" "pageId=-39341" "name=Figures" "region_num=1" "template_id=-200" "code_region_position=body1" "code_region_type=Report" "source_type_code=dml_report" "source=select 1 as id"
assert_contains "refused, if sent anyway" "Nothing was deleted. ${OPENS_PAGE}"
assert_sql "nothing deleted" "2" "select count(*) from page_region where region_id = -39340"
http_get "/run/-20000/-29600?id=-39340&pageId=-39341"
assert_contains "Delete with contents says it" "${OPENS_PAGE}"
submit "-23100?id=-39340&pageId=-39340" -23100 "id=-39340" "pageId=-39340" "name=Figures" "region_num=1" "template_id=-200" "code_region_position=body1" "code_region_type=Report" "source_type_code=dml_report" "source=select 1 as id"
assert_contains "the same from the protected page" "Nothing was deleted. ${OPENS_PAGE}"
assert_eq "still closed" "401 403 403 " "$(visitor)"

echo "Delete a page without contents"
http_get "/run/-20000/-20102?id=-39342&applicationId=${GUARD}"
assert_not_contains "no plain Delete" 'name="Delete"'
assert_contains "but Delete with contents" 'name="Delete with contents"'
assert_contains "and why" "Without this page, more people can open others."
submit "-20102?id=-39342&applicationId=${GUARD}" -22000 "id=-39342" "applicationId=${GUARD}" "name=Both" "page_num=2" "template_id=-100"
assert_contains "refused, if sent anyway" "Nothing was deleted. ${OPENS_BOTH}"
assert_eq "still closed" "401 403 403 " "$(visitor)"
http_get "/run/-20000/-20102?id=-39343&applicationId=${GUARD}"
assert_contains "a page that opens nothing has it" 'name="Delete"'
http_post_form "/run/-20000/-20102" "__SUMMIT_FORM_ID__=form--22000" "id=-39343" "applicationId=${GUARD}" "name=Alone" "page_num=3" "template_id=-100" "Delete=Delete"
follow
assert_contains "and is deleted" "Page deleted."

echo "Delete an application"
http_get "/run/-20000/-29300?id=${GUARD}"
assert_contains "all pages that become open" "${OPENS_BOTH}"
assert_contains "each of them" "${OPENS_PAGE}"
http_get "/run/-20000/-29300?id=${OPEN}"
assert_not_contains "nothing for the public one" "summit-warning"
NOTICE="$(sql "select summit_ide_delete_application(${GUARD}, '39340')" 2>&1 > /dev/null)"
RESPONSE_BODY="${NOTICE}"
assert_contains "psql is told as well" 'The page "Both" of "ZZ <Open>" becomes open to everyone'
assert_eq "then it is as it said" "200 200 200 " "$(visitor)"

echo "Only the data of a region"
fixture
# Open needs the role anyway, because of another region; the report on it does not.
sql "insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values (-39341, -103, 'Other', 'body1', 'Form', 'static');
     insert into page (id, template_id, name) values (-39344, -100, 'Guarded too');
     insert into application_page (id, application_id, page_id, page_num, access_code, access_role) values (-39345, ${GUARD}, -39344, 4, 'ROLE', 'Guard');
     insert into page_region (id, page_id, region_id, region_num) values (-39342, -39344, -39341, 1), (-39343, -39341, -39341, 2)" > /dev/null
http_get "/run/-20000/-29500?id=-39340&applicationId=${GUARD}"
assert_contains "is said as well" 'The data of region &quot;Figures&quot; on page &quot;Open&quot; of &quot;ZZ &lt;Open&gt;&quot; becomes open to everyone'
sql "select summit_ide_delete_page(-39340, ${GUARD}, '1')" > /dev/null 2>&1
assert_eq "as it is" "200 403 403 " "$(visitor)"

verify_summary
