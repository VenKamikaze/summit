#!/bin/bash
# Verifies IDE pages -29000 (copy application) and -29400 (copy page): the copy runs, has its
# own rows, links to itself, and the original is untouched.
# Built by summitdev/summitdev-20261224-ide-p9-lifecycle.sql

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/lifecycle-fixture.bash"
require_app

trap 'lifecycle_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT
lifecycle_fixture_load
BEFORE="$(metadata_fingerprint)"
ORIGINAL="$(sql "select md5(summit_ide_export_application(-37000))")"

echo "Buttons lead here"
http_get "/run/-20000/-21100?id=-37000"
assert_contains "application form has Copy" "/run/-20000/-29000?id="
http_get "/run/-20000/-21100?pageParams=id:0"
assert_not_contains "but not for a new application" "/run/-20000/-29000?id="
http_get "/run/-20000/-20102?id=-37002"
assert_contains "page form has Copy" "/run/-20000/-29400?id="
http_get "/run/-20000/-28000?id=-37002"
assert_contains "page overview has Copy" 'name="Copy page"'

echo "Element ids"
http_get "/run/-37000/-37002?id=1"
assert_eq "no two elements of a form share an id, also when a field and its label do" "" \
  "$(grep -o ' id="[^"]*"' <<< "${RESPONSE_BODY}" | grep -v 'id="form-' | sort | uniq -d)"

echo "The copy form suggests a number and a name"
http_get "/run/-20000/-29000?id=-37000"
assert_http_ok "GET copy application"
assert_contains "shows the original, escaped" '>ZZ Shop &lt;&amp;&gt; &quot;&Uuml;n&iuml;code&quot; (number 37000)</output>'
assert_contains "next free number" 'id="-29002" value="37051"'
assert_contains "trail" 'aria-current="page">Copy</'

echo "Refused"
submit_refused "/run/-20000/-29000?id=-37000" -29000 "id=-37000" "application_num=37050" "name=ZZ Copy" "Copy=Copy"
assert_contains "a number in use" 'Application number 37050 is already used by &quot;ZZ Neighbour&quot;. Enter another number.'
assert_contains "entered name is kept" 'value="ZZ Copy"'
submit_refused "/run/-20000/-29000?id=-37000" -29000 "id=-37000" "application_num=" "name=ZZ Copy" "Copy=Copy"
assert_contains "no number" 'Application Number is required.'
submit_refused "/run/-20000/-29000?id=123456789" -29000 "id=123456789" "application_num=37051" "name=ZZ Copy" "Copy=Copy"
assert_contains "an application that does not exist" 'There is no application with id 123456789.'
assert_eq "nothing was changed" "${BEFORE}" "$(metadata_fingerprint)"

echo "Copy an application"
submit "/run/-20000/-29000?id=-37000" -29000 "id=-37000" "application_num=37051" "name=ZZ Copy 'n' <b>" "Copy=Copy"
COPY="$(sql "select id from application where application_num = 37051")"
assert_eq "lands on the form of the copy" "${SUMMIT_URL}/run/-20000/-21100?id=${COPY}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "message" "Application copied."
assert_contains "name" "value=\"ZZ Copy 'n' &lt;b&gt;\""
assert_eq "the copy has the same contents" "$(export_without_title -37000)" "$(export_without_title "${COPY}")"
assert_eq "the original is unchanged" "${ORIGINAL}" "$(sql "select md5(summit_ide_export_application(-37000))")"
assert_sql "no page, region, field, source, label or conditional is shared with the original" "0" \
  "select count(*) from application_page o join application_page c on c.page_id = o.page_id where o.application_id = -37000 and c.application_id = ${COPY}"
assert_sql "all new rows have ids from the sequences" "0" \
  "select count(*) from page p join application_page ap on ap.page_id = p.id where ap.application_id = ${COPY} and p.id < 0"
assert_sql "templates are not copied" "1" "select count(*) from template where description like 'ZZ Lifecycle text%'"

ITEMS="$(id_of "${COPY}" page Items)"; ITEM="$(id_of "${COPY}" page Item)"; ABOUT="$(id_of "${COPY}" page About)"
FORM="$(id_of "${COPY}" region Item)"; REPORT="$(id_of "${COPY}" region Items)"; ID_FIELD="$(id_of "${COPY}" field id)"

echo "Links in the copy"
assert_eq "row link" "##__CONTEXTPATH__##/run/${COPY}/${ITEM}?pageParams=id:" "$(source_of "${COPY}" items-sprt-link)"
assert_eq "button; the application by variable; elements of the page; the report API" \
  "location.href='##__CONTEXTPATH__##/run/##__APPLICATION-ID__##/${ITEM}?id=' + document.getElementById('${ID_FIELD}').value; \$(\"#$(id_of "${COPY}" field name)\").focus(); fetch('/api/filter/json/${REPORT}');" \
  "$(source_of "${COPY}" Self)"
assert_eq "only links to pages of the application change" \
  "var links = ['/run/-37050/-37051', '/run/-37000/-37999', '/run/-37000/-370020', '/run/-370001/-37001', '-37001', '{{summit:page:1}}', '/run/${COPY}/${ABOUT}?note=-37001&region=-37001'];" \
  "$(source_of "${COPY}" "Mixed links")"
assert_sql "navigation keeps its structure" "Items:${ITEMS}: More:: First item::More About us:${ABOUT}:More" \
  "select string_agg(n.label || ':' || coalesce(n.page_id::text, '') || ':' || coalesce(p.label, ''), ' ' order by p.id nulls first, n.navigation_num, n.id)
     from navigation_entry n left join navigation_entry p on p.id = n.parent_id where n.application_id = ${COPY}"
assert_sql "navigation URL" "/run/${COPY}/${ITEM}?id=1" "select url from navigation_entry where application_id = ${COPY} and url is not null"
assert_sql "text with special characters is the same" "t" \
  "select f.notes = o.notes from field f, field o where f.id = $(id_of "${COPY}" field name) and o.id = -37011"

echo "Ids in scripts"
# rewritten <script>: how an export has it, as the source of the button 'Create'
rewritten() {
  sql_undone <<EOS
update source set source = \$zz\$$1\$zz\$ where id = -37003;
select jsonb_path_query_first(summit_ide_export_application(-37000)::jsonb,
         'strict \$.application.pages[0].page.regions[0].region.fields[1].field.sources[0].source.source') #>> '{}';
EOS
}
check_script() { assert_eq "$1" "$3" "$(rewritten "$2")"; }
check_script "every id in a jQuery selector" "\$('#-37011, #region--37002 .x, input#-37010');" "\$('#{{summit:field:2.r1.f2}}, #region-{{summit:region:2.r1}} .x, input#{{summit:field:2.r1.f1}}');"
check_script "jQuery()" 'jQuery( "#-37011 option" );' 'jQuery( "#{{summit:field:2.r1.f2}} option" );'
check_script "querySelector() and querySelectorAll()" "document.querySelector('#-37011').x(document.querySelectorAll(\"#form--37002 input\"));" \
  "document.querySelector('#{{summit:field:2.r1.f2}}').x(document.querySelectorAll(\"#form-{{summit:region:2.r1}} input\"));"
check_script "links relative to the page" "select '-37002?pageParams=kind:' || :kind || ',id:', '-37002', '-370020?id=1', 'x-37002?id=1'" \
  "select '{{summit:page:2}}?pageParams=kind:' || :kind || ',id:', '-37002', '-370020?id=1', 'x-37002?id=1'"
check_script "as a text" "-37002?id=1" "{{summit:page:2}}?id=1"
check_script "the report API with an application and a page" "fetch('/api/filter/json/-37000/-37002?x=1'); fetch('/api/filter/json/-37001');" \
  "fetch('/api/filter/json/{{summit:app}}/{{summit:page:2}}?x=1'); fetch('/api/filter/json/{{summit:region:1.r1}}');"
for script in "open('https://summit.example.com/run/-37000/-37002');" "open('//summit.example.com/s/api/filter/json/-37001');" \
              "\$('#-370110, .c-37011');" "note('#-37011');" "fetch('/api/filter/json/-37050/-37002');"; do
  check_script "not changed: ${script}" "${script}" "${script}"
done

echo "Names that look like references"
NAME="$(sql_undone <<< "select summit_ide_copy_application(-37000, '37052', 'ZZ {{summit:page:1}} {{summit:x}}') as id \\gset
select name from application where id = :id;")"
assert_eq "application" "ZZ {{summit:page:1}} {{summit:x}}" "${NAME}"
NAME="$(sql_undone <<< "select summit_ide_copy_page(-37001, -37000, -37000, null, '{{summit:app}}') as id \\gset
select name from page where id = :id;")"
assert_eq "page" "{{summit:app}}" "${NAME}"
NAME="$(sql_undone <<< "select summit_ide_import_application(summit_ide_export_application(-37000), '37052', '{{summit:app') as id \\gset
select name from application where id = :id;")"
assert_eq "import" "{{summit:app" "${NAME}"
RESPONSE_BODY="$(sql_undone <<< "select summit_ide_copy_application(-37000, '37052', repeat('x', 201));")"
assert_contains "a name that is too long" "The name is too long: 201 characters, 200 are allowed."

echo "The copy runs"
http_get "/run/${COPY}/${ITEMS}"
assert_http_ok "GET report page"
assert_contains "its own report region" "id=\"mustacheReportRegion-${REPORT}\""
http_get_region_json "${REPORT}"
assert_json "rows" '.body | length' "2"
http_get "/run/${COPY}/${ITEM}?id=1"
assert_http_ok "GET form page"
assert_contains "row is loaded in the custom template" 'value="first item" data-note="{{summit:app}}"'
assert_contains "breadcrumb leads to the page above in the copy" "<a href=\"/run/${COPY}/${ITEMS}\">Items</a>"
assert_contains "Update shown" 'name="Update"'
assert_not_contains "Save not shown" 'name="Save"'
http_get "/run/-37000/-37003"
SHOWN="$(grep -o 'Größe.*☃' <<< "${RESPONSE_BODY}")"
http_get "/run/${COPY}/${ABOUT}"
assert_eq "special characters" "${SHOWN}" "$(grep -o 'Größe.*☃' <<< "${RESPONSE_BODY}")"
submit_refused "/run/${COPY}/${ITEM}?pageParams=id:0" "${FORM}" "id=0" "name=" "kind=b" "Save=Save"
assert_contains "validation" 'Enter a &lt;name&gt;.'
submit "/run/${COPY}/${ITEM}?pageParams=id:0" "${FORM}" "id=0" "name=made in copy" "kind=b" "Save=Save"
NEW_ITEM="$(sql "select id from ${LC_TABLE} where name = 'made in copy'")"
assert_eq "Save branches to the copy" "${SUMMIT_URL}/run/${COPY}/${ITEM}?id=${NEW_ITEM}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "success message" "Item created."
submit "/run/${COPY}/${ITEM}?id=${NEW_ITEM}" "${FORM}" "id=${NEW_ITEM}" "name=changed" "kind=a" "Update=Update"
assert_eq "Update branches to the copy (query branch)" "${SUMMIT_URL}/run/${COPY}/${ITEMS}?from=changed" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"

echo "The copy is independent"
sql "update region set name = 'ZZ changed' where id = ${REPORT}; update page set name = 'ZZ changed' where id = ${ITEMS};
     update source set source = 'ZZ' where id in (select source_id from region_source where region_id = ${REPORT})" > /dev/null
assert_eq "changing it leaves the original as it was" "${ORIGINAL}" "$(sql "select md5(summit_ide_export_application(-37000))")"

echo "Copy a page within its application"
http_get "/run/-20000/-29400?id=-37002&applicationId=-37000"
assert_http_ok "GET copy page"
assert_contains "its own application is selected" '<option selected="selected" value="-37000">'
submit_refused "/run/-20000/-29400?id=-37002&applicationId=-37000" -29400 "id=-37002" "applicationId=-37000" "to_application=-37000" "page_num=1" "name=ZZ Second" "Copy=Copy"
assert_contains "a page number in use is refused" 'Page number 1 is already used by &quot;Items&quot; in that application.'
submit "/run/-20000/-29400?id=-37002&applicationId=-37000" -29400 "id=-37002" "applicationId=-37000" "to_application=-37000" "page_num=" "name=ZZ Second" "Copy=Copy"
SECOND="$(id_of -37000 page "ZZ Second")"
assert_eq "lands on the overview of the new page" "${SUMMIT_URL}/run/-20000/-28000?applicationId=-37000&id=${SECOND}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "message" "Page copied."
assert_sql "next free page number" "5" "select page_num from application_page where page_id = ${SECOND}"
assert_sql "links to the page itself lead to the copy" "/run/-37000/${SECOND}?id=:id" \
  "select s.source from page_processing pp join page_processing_source pps on pps.page_processing_id = pp.id join source s on s.id = pps.source_id
    where pp.page_id = ${SECOND} and pps.source_type_code = 'static'"
assert_sql "links to other pages stay" "select concat('/run/-37000/-37001?from=', :name)" \
  "select s.source from page_processing pp join page_processing_source pps on pps.page_processing_id = pp.id join source s on s.id = pps.source_id
    where pp.page_id = ${SECOND} and s.source like '%from=%'"
http_get "/run/-37000/${SECOND}?id=2"
assert_http_ok "GET the copied page"
assert_contains "it shows data" 'value="second item"'
assert_contains "it is below the same page" '<a href="/run/-37000/-37001">Items</a>'
submit "/run/-20000/-29400?id=-37003&applicationId=-37000" -29400 "id=-37003" "applicationId=-37000" "to_application=-37000" "page_num=30" "name=ZZ About 2" "Copy=Copy"
assert_sql "navigation entry next to that of the original" "ZZ About 2|-37002|10" \
  "select label, parent_id, navigation_num from navigation_entry where page_id = $(id_of -37000 page "ZZ About 2")"

echo "Copies at the same time"
PIDS=()
for i in 1 2 3 4; do
  sql "begin; select summit_ide_copy_page(-37003, -37000, -37000, null, 'ZZ Parallel'), pg_sleep(0.3); commit" > /dev/null &
  PIDS+=($!)
  sql "begin; select summit_ide_add_page(-37000, 'ZZ Parallel'), pg_sleep(0.3); commit" > /dev/null &
  PIDS+=($!)
done
wait "${PIDS[@]}"
assert_sql "each gets a page number of its own, also in the wizard" "8|8" \
  "select count(*), count(distinct ap.page_num) from application_page ap join page p on p.id = ap.page_id where ap.application_id = -37000 and p.name = 'ZZ Parallel'"
sql "select summit_ide_delete_page(p.id, -37000, 'zz parallel') from page p where p.name = 'ZZ Parallel'" > /dev/null

sql "begin; select id from application where id = -37000 for no key update; select pg_sleep(2); commit" > /dev/null &
HOLDER=$!
sleep 0.5
submit "/run/-20000/-20102?pageParams=id:0,applicationId:-37000" -22000 "id=0" "applicationId=-37000" "name=ZZ Waited" "page_num=70" "template_id=-100" "Save=Save"
sleep 0.2
kill -0 "${HOLDER}" 2> /dev/null; assert_eq "the page form waits for others that pick a number" "1" "$?"
wait "${HOLDER}"
WAITED="$(id_of -37000 page "ZZ Waited")"
assert_eq "and then saves" "${SUMMIT_URL}/run/-20000/-28000?applicationId=-37000&id=${WAITED}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
sql "select summit_ide_delete_page(${WAITED}, -37000, '70')" > /dev/null

echo "The IDE offers no copies of itself, which would be open to everyone"
sql "insert into page (id, template_id, name) values (-37090, -100, 'ZZ With IDE region');
     insert into application_page (id, application_id, page_id, page_num) values (-37090, -37050, -37090, 90);
     insert into page_region (id, page_id, region_id, region_num) values (-37090, -37090, -21000, 1)" > /dev/null
for page in "-21100?id=-20000" "-21100?id=-1" "-21100?id=-37050" "-20102?id=-21000" "-20102?id=-37090" "-28000?id=-21000" "-28000?id=-37090" \
            "-29000?id=-20000" "-29000?id=-37050" "-29400?id=-21000" "-29400?id=-37090"; do
  http_get "/run/-20000/${page}"
  assert_http_ok "GET ${page}"
  assert_not_contains "no Copy" 'name="Copy'
done
submit_refused "/run/-20000/-29000?id=-20000" -29000 "id=-20000" "application_num=37053" "name=ZZ IDE" "Copy=Copy"
assert_contains "refused if asked for anyway" 'This application has pages of the Summit IDE.'
assert_sql "and not made" "0" "select count(*) from application where application_num = 37053"
submit_refused "/run/-20000/-29400?id=-37090" -29400 "id=-37090" "applicationId=-37050" "to_application=-37000" "page_num=" "name=ZZ x" "Copy=Copy"
assert_contains "a page too" 'This page belongs to the Summit IDE.'
sql "delete from page_region where id = -37090; delete from application_page where id = -37090; delete from page where id = -37090" > /dev/null
http_get "/run/-20000/-21100?id=-37050"
assert_contains "without the region there is a Copy again" 'name="Copy"'

echo "Not into Summit's own applications"
http_get "/run/-20000/-29400?id=-37001&applicationId=-37000"
assert_contains "others are offered" '<option  value="-37050">'
assert_not_contains "the IDE is not" 'value="-20000"'
assert_not_contains "the application of setup-backend.sql is not" 'value="-1"'
for target in -20000 -1; do
  submit_refused "/run/-20000/-29400?id=-37001&applicationId=-37000" -29400 "id=-37001" "applicationId=-37000" "to_application=${target}" "page_num=" "name=ZZ x" "Copy=Copy"
  assert_contains "refused for ${target}" 'Pages cannot be copied into an application that is a part of Summit.'
done

echo "Something that does not exist"
http_get "/run/-20000/-29000?id=123456789"
assert_contains "application" 'Not found: this application does not exist, or was deleted.'
assert_not_contains "nothing to copy" 'name="Copy"'
http_get "/run/-20000/-29400?id=123456789"
assert_contains "page" 'Not found: this page does not exist, or was deleted.'
assert_not_contains "nothing to copy" 'name="Copy"'

echo "Copy a page to another application"
submit "/run/-20000/-29400?id=-37001&applicationId=-37000" -29400 "id=-37001" "applicationId=-37000" "to_application=-37050" "page_num=" "name=ZZ Items" "Copy=Copy"
THIRD="$(id_of -37050 page "ZZ Items")"
assert_sql "page number" "10" "select page_num from application_page where page_id = ${THIRD}"
assert_sql "navigation entry at the end" "ZZ Items|20" "select label, navigation_num from navigation_entry where page_id = ${THIRD}"
http_get "/run/-37050/${THIRD}"
assert_http_ok "GET in the other application"
assert_contains "links to pages that were not copied stay" '/run/-37000/-37002?pageParams=id:'
assert_sql "an application with automatic navigation gets no entry, which would hide its other pages" "0" \
  "select count(*) from navigation_entry where page_id = summit_ide_copy_page(-37001, -37000, 1, null, 'ZZ Items 2')"
sql "select summit_ide_delete_page(p.id, 1, 'ZZ Items 2') from page p where p.name = 'ZZ Items 2'" > /dev/null

echo "From psql the IDE itself can be copied, and the copy works"
IDE="$(sql "select summit_ide_copy_application(-20000, '37090', 'ZZ IDE')")"
assert_eq "same contents" "$(export_without_title -20000)" "$(export_without_title "${IDE}")"
http_get "/run/${IDE}/$(id_of "${IDE}" page "Application settings")?id=-37050"
assert_http_ok "GET application form of the copy"
assert_contains "shows an application" 'value="ZZ Neighbour"'
assert_contains "buttons stay in the copy" "location.href='/run/${IDE}/"
# Except for the developer toolbar, which every application has that is not the IDE itself
RESPONSE_BODY="$(sed 's|<aside id="summit-dev-toolbar.*</aside>||' <<< "${RESPONSE_BODY}")"
assert_not_contains "nothing leads to the original" "/run/-20000/"
http_get "/run/${IDE}/$(id_of "${IDE}" page Pages)?applicationId=-37050"
assert_contains "relative links as well" "value=\"$(id_of "${IDE}" page "Page overview")?pageParams=applicationId:-37050,id:\""

echo "Clean up through the delete functions"
sql "select summit_ide_delete_application(id, name) from application where application_num in (37051, 37090)" > /dev/null
sql "select summit_ide_delete_page(${SECOND}, -37000, 'zz second'), summit_ide_delete_page(${THIRD}, -37050, '10')" > /dev/null
sql "select summit_ide_delete_page($(id_of -37000 page "ZZ About 2"), -37000, '30')" > /dev/null
assert_eq "no row is left of any copy" "${BEFORE}" "$(metadata_fingerprint)"

verify_summary
