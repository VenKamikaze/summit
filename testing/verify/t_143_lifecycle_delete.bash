#!/bin/bash
# Verifies IDE pages -29300, -29500 and -29600: delete an application, page or region with
# its contents after confirmation, keep what something else uses, and refuse for the IDE.
# Built by summitdev/summitdev-20261224-ide-p9-lifecycle.sql

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/lifecycle-fixture.bash"
require_app

trap 'lifecycle_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT
lifecycle_fixture_remove
EMPTY="$(metadata_fingerprint)"
lifecycle_fixture_load
BEFORE="$(metadata_fingerprint)"
APP="/run/-20000/-29300?id=-37000"
PAGE="/run/-20000/-29500?applicationId=-37000&id="
summary() { http_get "/api/filter/json/$1"; RESPONSE_BODY="$(jq -r '[.body[] | [.cells[].value] | join(" ")] | join(", ")' <<< "${RESPONSE_BODY}")"; }

echo "Buttons lead here"
http_get "/run/-20000/-21100?id=-37000"
assert_contains "application with pages" 'name="Delete with contents"'
assert_not_contains "in place of Delete" 'name="Delete"'
http_get "/run/-20000/-20102?id=-37002"
assert_contains "page with regions" 'name="Delete with contents"'
http_get "/run/-20000/-23100?id=-37002"
assert_contains "region with fields" 'name="Delete with contents"'
for page in "-21100?id=-20000" "-20102?id=-21100" "-23100?id=-21100"; do
  http_get "/run/-20000/${page}"
  assert_not_contains "not for the IDE itself (${page})" 'name="Delete with contents"'
done

echo "The confirmation page"
http_get "${APP}"
assert_http_ok "GET delete application"
assert_contains "names the application" '(number 37000)</output>'
assert_contains "asks before it submits" 'data-confirm="Delete this application and everything listed above?'
summary "-29300?id=-37000"
assert_eq "lists what goes and what stays" \
  "Applications 1 0, Pages 3 1, Regions 2 1, Fields and buttons 9 0, Navigation entries 4 0, Processing and branches 5 0, Validations 2 0, Sources (SQL, text) 15 0, Labels 1 1, Conditions 4 0" \
  "${RESPONSE_BODY}"

http_get "${PAGE}-37004"
assert_contains "a page that two applications have: which one" 'Shared page (number 4), in application ZZ Shop'
http_get "/run/-20000/-29600?id=-37003&pageId=-37003"
assert_contains "a region that two pages have: which one" 'Shared region (number 1), on page About</output>'

echo "Refused"
for confirm in "" "  "; do
  submit_refused "${APP}" -29310 "id=-37000" "confirm=${confirm}" "Delete=Delete"
  assert_contains "confirmation '${confirm}'" 'Enter the number or name of the application to confirm.'
done
for confirm in "37001" "ZZ Shop" "%"; do
  submit_refused "${APP}" -29310 "id=-37000" "confirm=${confirm}" "Delete=Delete"
  assert_contains "confirmation '${confirm}'" 'Nothing was deleted. To confirm, enter the number of the application (37000) or its name'
done
submit_refused "/run/-20000/-29300?id=-20000" -29310 "id=-20000" "confirm=-20000" "Delete=Delete"
assert_contains "the IDE" 'is a part of Summit and cannot be deleted.'
submit_refused "/run/-20000/-29300?id=-1" -29310 "id=-1" "confirm=-1" "Delete=Delete"
assert_contains "the application of setup-backend.sql" 'is a part of Summit and cannot be deleted.'
submit_refused "/run/-20000/-29500?id=-21000&applicationId=-20000" -29510 "id=-21000" "applicationId=-20000" "confirm=1" "Delete=Delete"
assert_contains "a page of the IDE" 'is a part of Summit and cannot be deleted.'
submit_refused "/run/-20000/-29600?id=-21000&pageId=-21000" -29610 "id=-21000" "pageId=-21000" "confirm=1" "Delete=Delete"
assert_contains "a region of the IDE" 'is a part of Summit and cannot be deleted.'
submit_refused "${PAGE}-37051" -29510 "id=-37051" "applicationId=-37000" "confirm=1" "Delete=Delete"
assert_contains "a page of another application" 'Application -37000 has no page with id -37051.'
assert_eq "nothing was changed" "${BEFORE}" "$(metadata_fingerprint)"

echo "Things without a name"
sql "update application set name = ' ' where id = -37000; update page set name = null where id = -37002; update region set name = '' where id = -37002" > /dev/null
UNNAMED="$(metadata_fingerprint)"
submit_refused "${PAGE}-37002" -29510 "id=-37002" "applicationId=-37000" "confirm=" "Delete=Delete"
assert_contains "page" 'Enter the number or name of the page to confirm.'
submit_refused "/run/-20000/-29600?id=-37002&pageId=-37002" -29610 "id=-37002" "pageId=-37002" "confirm=" "Delete=Delete"
assert_contains "region" 'Enter the number or name of the region to confirm.'
for call in "application(-37000, " "page(-37002, -37000, " "region(-37002, -37002, "; do
  for confirm in "''" "' '" "null"; do
    RESPONSE_BODY="$(sql "select summit_ide_delete_${call}${confirm})" 2>&1)"
    assert_contains "from psql: summit_ide_delete_${call}${confirm})" "Nothing was deleted. To confirm, enter the number of the ${call%%(*} ("
  done
done
assert_eq "nothing was changed" "${UNNAMED}" "$(metadata_fingerprint)"
lifecycle_fixture_load

echo "Something that does not exist"
for page in "-29300?id=123456789" "-29300" "-29500?id=123456789&applicationId=-37000" "-29500?id=-37051&applicationId=-37000" "-29500?id=" "-29500?id=1.5" \
            "-29600?id=123456789" "-29600?id=99999999999999999999"; do
  http_get "/run/-20000/${page}"
  assert_http_ok "GET ${page}"
  assert_contains "says so" 'does not exist, or was deleted.</output>'
  assert_not_contains "no Delete" 'name="Delete"'
done
http_get "/run/-20000/-29300?id=-20000"
assert_not_contains "no Delete for the IDE" 'name="Delete"'

echo "A page in two applications, a region on two pages"
http_get_region_json -20000 "applicationId:-37050"
assert_json "the pages report lists it" '[.body[].cells[0].value] | join(" ")' "-37051 -37004"
http_get "/run/-20000/-20002?applicationId=-37050"
assert_contains "and passes its application" 'value="-28000?pageParams=applicationId:-37050,id:"'
for application in "-37000 4 Shop 9 Neighbour" "-37050 9 Neighbour 4 Shop"; do
  read -r id num name other_num other <<< "${application}"
  http_get "/run/-20000/-28000?pageParams=applicationId:${id},id:-37004"
  RESPONSE_BODY="$(sed 's/ &lt;&amp;&gt; &quot;&Uuml;n&iuml;code&quot;//g' <<< "${RESPONSE_BODY}")"
  assert_contains "the overview is about ${name}" "Page ${num} of ZZ ${name}, id -37004."
  assert_contains "and says where the page is as well" "Also page ${other_num} of ZZ ${other}."
  assert_contains "it passes the application on" "name=\"applicationId\" id=\"-28001\" value=\"${id}\""
  assert_contains "Delete page" "/run/-20000/-29500?id=' + document.getElementById('-28000').value + '&applicationId=' + document.getElementById('-28001').value;"
done
http_get "/run/-20000/-20102?id=-37004&applicationId=-37000"
assert_contains "the page form keeps to the application passed" 'value="-37000"'
submit "/run/-20000/-20102?id=-37004&applicationId=-37000" -22000 "id=-37004" "applicationId=-37000" "name=Shared page" "page_num=44" "template_id=-100" "Update=Update"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_sql "and changes the page number only there" "-37050:9 -37000:44" \
  "select string_agg(application_id || ':' || page_num, ' ' order by application_id) from application_page where page_id = -37004"
http_get "/run/-20000/-29500?id=-37004"
assert_contains "the page does not guess" 'Shared page - choose an application above</output>'
assert_not_contains "no Delete yet" 'name="Delete"'
assert_contains "links to choose" 'value="?pageParams=id:-37004,applicationId:"'
http_get_region_json -29580 "id:-37004"
assert_json "applications to choose from" '[.body[].cells[0].value] | join(" ")' "-37050 -37000"
http_get "/run/-20000/-29500?pageParams=id:-37004,applicationId:-37050"
assert_contains "after choosing" 'Shared page (number 9), in application ZZ Neighbour (number 37050)</output>'
assert_contains "Delete" 'name="Delete"'
submit_refused "/run/-20000/-29500?id=-37004&applicationId=-37050" -29510 "id=-37004" "applicationId=" "confirm=9" "Delete=Delete"
RESPONSE_BODY="$(sql "select summit_ide_delete_page(-37004, null, '9')" 2>&1)"
assert_contains "from psql" 'Choose an application first: this page is in several.'
http_get "/run/-20000/-23100?id=-37003&pageId=-37051"
assert_contains "the region form keeps to the page passed" 'name="pageId" id="-23101" value="-37051"'
assert_contains "and passes it on" "/run/-20000/-29600?id=' + document.getElementById('-23100').value + '&pageId=' + document.getElementById('-23101').value;"
http_get "/run/-20000/-29600?id=-37003"
assert_contains "the region page does not guess" 'Shared region - choose a page above</output>'
http_get "/run/-20000/-29600?pageParams=id:-37003,pageId:-37051"
assert_contains "after choosing" 'Shared region (number 1), on page Neighbour page</output>'
http_get "/run/-20000/-29500?id=-37002"
assert_contains "a page in one application needs no choice" 'Item (number 2), in application'
assert_contains "Delete" 'name="Delete"'
lifecycle_fixture_load

echo "Delete on the forms works the same way"
sql "delete from page_region where page_id = -37004;
     insert into navigation_entry (id, application_id, navigation_num, label, page_id) values (-37006, -37050, 50, 'Shared', -37004);
     insert into region_field (id, region_id, field_id, field_num) values (-37090, -37004, -37020, 9)" > /dev/null
submit "/run/-20000/-20102?id=-37004&applicationId=-37050" -22000 "id=-37004" "applicationId=-37050" "name=" "page_num=" "template_id=-100" "Delete=Delete"
assert_sql "an empty page is taken out of the application it was opened from, with its navigation entry" "-37000|0" \
  "select application_id, (select count(*) from navigation_entry where id = -37006) from application_page where page_id = -37004"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
submit "/run/-20000/-24100?id=-37020&regionId=-37003" -24100 "id=-37020" "regionId=-37003" "name=" "field_num=" "Delete=Delete"
assert_sql "a field out of the region it was opened from" "-37004|1" "select region_id, (select count(*) from field_label where field_id = -37020) from region_field where field_id = -37020"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
submit "/run/-20000/-24100?id=-37020&regionId=-37004" -24100 "id=-37020" "regionId=-37004" "name=" "field_num=" "Delete=Delete"
assert_sql "and is gone with the last, but not the label another field has" "0|1" "select (select count(*) from field where id = -37020), (select count(*) from label where id = -37001)"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
submit "/run/-20000/-23100?id=-37003&pageId=-37051" -23100 "id=-37003" "pageId=-37051" "region_num=" "Delete=Delete"
assert_sql "an empty region off the page it was opened from" "-37003" "select page_id from page_region where region_id = -37003"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
lifecycle_fixture_load

echo "Delete a region"
summary "-29600?id=-37001&pageId=-37001"
assert_eq "summary" "Regions 1 0, Fields and buttons 3 0, Sources (SQL, text) 4 0" "${RESPONSE_BODY}"
submit "/run/-20000/-29600?id=-37001&pageId=-37001" -29610 "id=-37001" "pageId=-37001" "confirm= items " "Delete=Delete"
assert_eq "back to the overview of the page" "${SUMMIT_URL}/run/-20000/-28000?id=-37001" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "message" "Region deleted."
assert_sql "region, fields, sources and their metadata are gone" "0" \
  "select (select count(*) from region where id = -37001) + (select count(*) from field where id between -37003 and -37001)
        + (select count(*) from source where id between -37004 and -37001) + (select count(*) from source_metadata_cols where id = -37001)"
submit "/run/-20000/-29600?id=-37003&pageId=-37003" -29610 "id=-37003" "pageId=-37003" "confirm=1" "Delete=Delete"
assert_sql "a region that another page has is only taken off this page" "-37051|1" \
  "select pr.page_id, (select count(*) from region_field where region_id = -37003) from page_region pr where pr.region_id = -37003"
lifecycle_fixture_load

echo "Delete a page"
submit "${PAGE}-37002" -29510 "id=-37002" "applicationId=-37000" "confirm=2" "Delete=Delete"
assert_eq "back to the pages of the application" "${SUMMIT_URL}/run/-20000/-20002?applicationId=-37000" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "message" "Page deleted."
assert_sql "page, processing, validations, conditionals are gone" "0" \
  "select (select count(*) from page where id = -37002) + (select count(*) from page_processing where page_id = -37002)
        + (select count(*) from validation where page_id = -37002) + (select count(*) from conditional where id between -37004 and -37001)
        + (select count(*) from page_breadcrumb where page_id = -37002)"
assert_sql "the label that a field on another page has is kept" "-37001" "select id from label where id between -37099 and -37001"
sql "update navigation_entry set parent_id = -37001 where id = -37003" > /dev/null
sql "update page_breadcrumb set parent_page_id = -37001 where page_id = -37003" > /dev/null
submit "${PAGE}-37001" -29510 "id=-37001" "applicationId=-37000" "confirm=ITEMS" "Delete=Delete"
assert_sql "a navigation entry with others below it becomes their heading" "Items||About us" \
  "select n.label, n.page_id, c.label from navigation_entry n join navigation_entry c on c.parent_id = n.id where n.id = -37001"
assert_sql "a breadcrumb that led to the page starts at its own page" "1" "select count(*) from page_breadcrumb where page_id = -37003 and parent_page_id is null"
http_get "/run/-37000/-37003"
assert_http_ok "GET a remaining page"
submit "${PAGE}-37004" -29510 "id=-37004" "applicationId=-37000" "confirm=4" "Delete=Delete"
http_get "/run/-37000/-37004"
assert_eq "a page that another application has is gone here" "404" "${RESPONSE_CODE}"
http_get "/run/-37050/-37004"
assert_http_ok "GET it in the other application"
assert_contains "with its contents" 'value="on the shared page"'

echo "Navigation headings"
lifecycle_fixture_load
sql "delete from navigation_entry where id = -37004;
     insert into navigation_entry (id, application_id, parent_id, navigation_num, label) values (-37005, -37000, null, 30, 'Empty before')" > /dev/null
submit "${PAGE}-37003" -29510 "id=-37003" "applicationId=-37000" "confirm=3" "Delete=Delete"
assert_sql "a heading goes with the last entry below it" "Items, Empty before" \
  "select string_agg(label, ', ' order by navigation_num) from navigation_entry where application_id = -37000"

echo "Delete an application"
lifecycle_fixture_load
submit "${APP}" -29310 "id=-37000" "confirm=37000" "Delete=Delete"
assert_eq "back to the applications" "${SUMMIT_URL}/run/-20000/-21000" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "message" "Application deleted."
http_get "/run/-37000/-37001"
assert_eq "it is gone" "404" "${RESPONSE_CODE}"
http_get "/run/-37050/-37004"
assert_http_ok "GET the page it shared with another application"
http_get "/run/-37050/-37051"
assert_contains "a region it shared works, with its shared label" '>Name</label>'
sql "select summit_ide_delete_application(-37050, 'zz neighbour')" > /dev/null
assert_sql "templates are kept" "2" "select count(*) from template where description like 'ZZ Lifecycle%'"
sql "delete from template where id = -37001; delete from template where id = -37000" > /dev/null
assert_eq "both together leave nothing behind" "${EMPTY}" "$(metadata_fingerprint)"

verify_summary
