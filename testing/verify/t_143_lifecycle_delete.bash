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
for confirm in "" "37001" "ZZ Shop" "%"; do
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

echo "Delete a region"
summary "-29600?id=-37001&pageId=-37001"
assert_eq "summary" "Regions 1 0, Fields and buttons 3 0, Sources (SQL, text) 4 0" "${RESPONSE_BODY}"
submit "/run/-20000/-29600?id=-37001&pageId=-37001" -29610 "id=-37001" "pageId=-37001" "confirm= items " "Delete=Delete"
assert_eq "back to the regions of the page" "${SUMMIT_URL}/run/-20000/-23000?pageId=-37001" "${REDIRECT_URL}"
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
