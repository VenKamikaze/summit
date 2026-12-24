#!/bin/bash
# Verifies IDE pages -29100 (export application) and -29200 (import application), and the
# functions behind them for use from psql.
# Built by summitdev/summitdev-20261224-ide-p9-lifecycle.sql

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/lifecycle-fixture.bash"
require_app

FILE="$(mktemp /tmp/summit-verify-export.XXXXXX)"
trap 'lifecycle_fixture_remove; rm -f "${_COOKIE_JAR}" "${FILE}" "${FILE}".*' EXIT
lifecycle_fixture_load
IMPORT="/run/-20000/-29200"
sql "select summit_ide_export_application(-37000)" > "${FILE}"

import_file() { # <file> [number [name]]
  # As http_post_form, but from a file: a large export is too long for a command line argument.
  http_get "${IMPORT}"
  local out
  out="$(curl -s -w '\nredirect:%{redirect_url}' -b "${_COOKIE_JAR}" -c "${_COOKIE_JAR}" --data-urlencode "_csrf=$(csrf_token)" \
      --data-urlencode "__SUMMIT_FORM_ID__=form--29200" --data-urlencode "application_source@$1" \
      --data-urlencode "application_num=${2:-}" --data-urlencode "name=${3:-}" --data-urlencode "Import=Import" "${SUMMIT_URL}${IMPORT}")"
  REDIRECT_URL="${out##*$'\n'redirect:}"
  RESPONSE_BODY="${out%$'\n'*}"
}

echo "Buttons lead here"
http_get "/run/-20000/-21000"
assert_contains "applications list has Import" "location.href='/run/-20000/-29200'"
http_get "/run/-20000/-21100?id=-37000"
assert_contains "application form has Export" "/run/-20000/-29100?id="

echo "The export"
http_get "/run/-20000/-29100?id=-37000"
assert_http_ok "GET export"
assert_contains "text is there, escaped" '&quot;format&quot;: &quot;summit-application&quot;'
assert_contains "file name" 'value="application-37000.json"'
assert_contains "command" 'psql -tA -c &quot;select summit_ide_export_application(-37000)&quot; &gt; application-37000.json'
assert_eq "it is JSON with a version" "summit-application 1 37000" "$(jq -r '"\(.format) \(.version) \(.application.application_num)"' "${FILE}")"
assert_eq "it has no ids of this application" "0" "$(jq 'del(.. | .source? | strings | select(test("var links")))' "${FILE}" | grep -c -e '"id":' -e '-370[0-5][0-9]' )"
assert_eq "the custom template is included with its child" "ZZ Lifecycle child" "$(jq -r '.templates[] | select(.description | startswith("ZZ Lifecycle")) | .children[].description' "${FILE}")"
assert_eq "exporting again gives the same text" "$(md5sum < "${FILE}")" "$(sql "select summit_ide_export_application(-37000)" | md5sum)"

echo "A change shows as a small difference"
sql "insert into field (id, template_id, name, source_type_code, field_type_code) values (-37090, -61, 'extra', 'static', 'TEXT');
     insert into region_field (id, region_id, field_id, field_num) values (-37090, -37002, -37090, 9)" > /dev/null
sql "select summit_ide_export_application(-37000)" > "${FILE}.changed"
assert_eq "one new field: only added lines" "0" "$(diff "${FILE}" "${FILE}.changed" | grep -c '^<')"
sql "delete from region_field where id = -37090; delete from field where id = -37090" > /dev/null

echo "Import next to the original"
import_file "${FILE}"
assert_contains "the number in the export is in use" 'Application number 37000 is already used by'
assert_contains "the text is still in the form" '&quot;format&quot;: &quot;summit-application&quot;'
import_file "${FILE}" "37060" "ZZ Imported"
NEXT="$(sql "select id from application where application_num = 37060")"
assert_eq "lands on the form of the new application" "${SUMMIT_URL}/run/-20000/-21100?id=${NEXT}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "message" "Application imported."
assert_contains "name" 'value="ZZ Imported"'
assert_eq "same contents" "$(export_without_title -37000)" "$(export_without_title "${NEXT}")"
assert_sql "the template that is there already is used" "1" "select count(*) from template where description like 'ZZ Lifecycle text%'"

echo "Import where the application and its template do not exist"
lifecycle_fixture_remove
sql "create table ${LC_TABLE} (id bigserial primary key, name varchar(200), kind varchar(20)); insert into ${LC_TABLE} (name, kind) values ('elsewhere', 'b')" > /dev/null
assert_sql "it is gone" "0" "select (select count(*) from application where application_num = 37000) + (select count(*) from template where description like 'ZZ Lifecycle%')"
import_file "${FILE}"
NEW="$(sql "select id from application where application_num = 37000")"
assert_eq "keeps its number" "${SUMMIT_URL}/run/-20000/-21100?id=${NEW}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_eq "exporting it gives exactly the same text" "$(md5sum < "${FILE}")" "$(sql "select summit_ide_export_application(${NEW})" | md5sum)"
ITEM="$(id_of "${NEW}" page Item)"
http_get "/run/${NEW}/$(id_of "${NEW}" page Items)"
assert_http_ok "GET report page"
assert_contains "row link leads to the imported form" "/run/${NEW}/${ITEM}?pageParams=id:"
http_get "/run/${NEW}/${ITEM}?id=1"
assert_http_ok "GET form page"
assert_contains "the custom template came along" '<div class="field zz-custom">'
submit "/run/${NEW}/${ITEM}?pageParams=id:0" "$(id_of "${NEW}" region Item)" "id=0" "name=new one" "kind=a" "Save=Save"
assert_eq "its form saves and branches" "${SUMMIT_URL}/run/${NEW}/${ITEM}?id=2" "${REDIRECT_URL}"

echo "From psql"
psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -tA -v ON_ERROR_STOP=1 -v file="${FILE}" > /dev/null <<'EOS'
\set export `cat :'file'`
select summit_ide_import_application(:'export', '37061', 'ZZ From psql');
EOS
assert_eq "same contents" "$(export_without_title "${NEW}")" "$(export_without_title "$(sql "select id from application where application_num = 37061")")"

echo "Refused, with nothing changed"
BEFORE="$(metadata_fingerprint)"
refused() { # <description> <message> <jq filter to break the export>
  jq "$3" "${FILE}" > "${FILE}.broken"
  import_file "${FILE}.broken" "37070"
  assert_contains "$1" "$2"
}
echo "drop table ${LC_TABLE};" > "${FILE}.broken"
import_file "${FILE}.broken"
assert_contains "SQL" 'This is not an application export'
assert_sql "is not run" "t" "select to_regclass('${LC_TABLE}') is not null"
head -c 2000 "${FILE}" > "${FILE}.broken"
import_file "${FILE}.broken"
assert_contains "a part of an export" 'the text is incomplete or was changed'
: > "${FILE}.broken"
import_file "${FILE}.broken"
assert_contains "nothing" 'Paste an export, or load it from a file.'
refused "other JSON"             'it should have &quot;format&quot;: &quot;summit-application&quot;' '{a: 1}'
refused "a newer format"         'This export has format version 2' '.version = 2'
refused "an unknown property"    'unknown property &quot;zz_new&quot; in region' '.application.pages[0].page.regions[0].region.zz_new = 1'
refused "SQL as a column name"   'unknown property &quot;name) select 1; --&quot;' '.application.pages[0].page["name) select 1; --"] = "x"'
refused "an id"                  'unknown property &quot;id&quot;' '.application.pages[0].page.id = 1'
refused "an owner"               'unknown property &quot;page_id&quot;' '.application.pages[0].page.regions[0].page_id = -21000'
refused "a missing object"       'refers to a label that is not in it: &quot;nowhere&quot;' '.application.pages[0].page.regions[0].region.fields[0].field.labels = [{label: {ref: "nowhere"}}]'
refused "a link to nowhere"      'refers to something that is not in it: {{summit:page:77}}' '.application.pages[0].page.regions[0].region.sources[0].source.source = "/run/{{summit:app}}/{{summit:page:77}}"'
refused "a missing template"     'refers to a template that is not in it' '.templates = []'
refused "an unknown code"        'not valid for this database' '.application.pages[0].page.regions[0].region.code_region_type = "ZZ"'
refused "a missing value"        'application_page without a &quot;page_num&quot;' 'del(.application.pages[0].page_num)'
refused "text for a number"      '&quot;page_num&quot; of application_page should be a whole number, not &quot;one&quot;.' '.application.pages[0].page_num = "one"'
refused "an unknown standard template" 'uses the standard template -1999, which this database does not have' '.application.pages[0].page.template = -1999'
refused "another custom template by id" 'refers to a template that is not in it' '.application.pages[0].page.template = "-29000"'
refused "no template"            'page without a &quot;template&quot; (Items)' '.application.pages[0].page.template = null'
refused "an object for a template" 'should name a template' '.application.pages[0].page.template = {a: 1}'
refused "an object for a text"   '&quot;name&quot; of page should be text, not {&quot;a&quot;: 1}.' '.application.pages[0].page.name = {a: 1}'
refused "a text that is too long" '&quot;name&quot; of page should be at most 200 characters' '.application.pages[0].page.name = "x" * 201'
refused "a template that nothing uses" 'nothing in it uses its template &quot;zz&quot;' \
  '.templates += [{key: "zz", class_name: "org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto", source: "x"}]'
refused "a template below a standard one" 'unknown property &quot;parent&quot; in template' '.templates[0].parent = -63'
refused "a template twice"       'more than one template has the key' '.templates += [.templates[0]]'
refused "a template that is not an object" 'a template without a &quot;key&quot;' '.templates = [1]'
import_file "${FILE}" "12.5"
assert_contains "a number that is not whole" 'The application number must be a whole number, not &quot;12.5&quot;.'
import_file "${FILE}" "12x"
assert_contains "text for the application number" '12x'
assert_not_contains "does not import" 'Application imported.'
RESPONSE_BODY="$(sql "select summit_ide_import_application(summit_ide_export_application(1), '12x')" 2>&1)"
assert_contains "text for the application number, from psql" 'The application number must be a whole number, not "12x".'
assert_eq "nothing was changed" "${BEFORE}" "$(metadata_fingerprint)"

echo "Templates with the same description, or one that looks like the key of another"
OUT="$(sql_undone <<'EOS'
insert into template (id, description, class_name, source)
select -37010 - n, d, 'org.awiki.kamikaze.summit.dto.render.PageDto', 'zz' || n from unnest(array['A', 'A', 'A#2', 'A>1', 'A 2']) with ordinality t(d, n);
insert into page (id, template_id, name) select n, n, 'T' || n from generate_series(-37015, -37011) n;
insert into application_page (id, application_id, page_id, page_num) select n, 1, n, -n from generate_series(-37015, -37011) n;
select summit_ide_export_application(1) as export \gset
select 'keys ' || count(distinct t ->> 'key') from jsonb_array_elements(:'export'::jsonb -> 'templates') t where t ->> 'source' like 'zz_';
select summit_ide_import_application(:'export', '37062', 'ZZ keys') as id \gset
select 'pages ' || count(*) from application_page ap join page p on p.id = ap.page_id where ap.application_id = :id and p.name = 'T' || p.template_id;
EOS
)"
assert_eq "each has its own key, and the import finds them" "keys 5|pages 5" "$(paste -sd'|' <<< "${OUT}")"

echo "A dropdown with a template for its options"
sql_script <<'EOS'
insert into template (id, parent_id, description, class_name, source) values
  (-37002, null,   'ZZ Lifecycle dropdown', 'org.awiki.kamikaze.summit.dto.render.DropDownFieldDto', '<select class="zz-select" name="##__NAME__##" id="##__ID__##">##__DATA__##</select>'),
  (-37003, -37002, 'ZZ Lifecycle option',   'org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto', '<option class="zz-option" ##__SELECTED__## value="##__KEY__##">##__DATA__##</option>');
update field set template_id = -37002 where name = 'kind' and id in (select rf.field_id from region_field rf join page_region pr on pr.region_id = rf.region_id
  join application_page ap on ap.page_id = pr.page_id join application a on a.id = ap.application_id where a.application_num = 37061);
EOS
PSQL_APP="$(sql "select id from application where application_num = 37061")"
sql "select summit_ide_export_application(${PSQL_APP})" > "${FILE}.options"
sql_script <<< "delete from template where id = -37003; update field set template_id = -63 where template_id = -37002; delete from template where id = -37002;"
import_file "${FILE}.options" "37063" "ZZ Options"
OPTIONS_APP="$(sql "select id from application where application_num = 37063")"
http_get "/run/${OPTIONS_APP}/$(id_of "${OPTIONS_APP}" page Item)?id=1"
assert_http_ok "GET form page"
assert_contains "has its own options" '<option class="zz-option" selected="selected" value="b">Kind B</option>'
http_get "/run/${PSQL_APP}/$(id_of "${PSQL_APP}" page Item)?id=1"
assert_contains "a dropdown elsewhere has the standard ones" '<option selected="selected" value="b">Kind B</option>'

echo "Input items (test_form_dml.sql)"
COLUMNS="help_text placeholder max_length checked_value unchecked_value"
used() { # <application id>: how many fields use each column
  local column
  for column in ${COLUMNS}; do
    sql "select '${column} ' || count(distinct f.id) from field f join region_field rf on rf.field_id = f.id join page_region pr on pr.region_id = rf.region_id
           join application_page ap on ap.page_id = pr.page_id where ap.application_id = $1 and f.${column} is not null"
  done
}
# The demo leaves the values of its checkbox at their defaults
sql_undone > "${FILE}.items" <<< "update field set checked_value = 'yes', unchecked_value = 'no' where id = -30217; select summit_ide_export_application(-10000);"
USED="$(sed -E 's/^((un)?checked_value) 0$/\1 1/' <<< "$(used -10000)")"
assert_eq "every property is used" "0" "$(grep -c ' 0$' <<< "${USED}")"
import_file "${FILE}.items" "37064" "ZZ Items demo"
ITEMS_APP="$(sql "select id from application where application_num = 37064")"
assert_eq "they are imported" "${USED}" "$(used "${ITEMS_APP}")"
sql "select summit_ide_export_application(${ITEMS_APP})" > "${FILE}.again"
assert_eq "same contents" "$(jq -S 'del(.application.name, .application.application_num)' "${FILE}.items" | md5sum)" "$(jq -S 'del(.application.name, .application.application_num)' "${FILE}.again" | md5sum)"
DEMO="$(sql "select page_num from application_page where page_id = -30210 and application_id = -10000")"
DEMO="$(sql "select page_id from application_page where application_id = ${ITEMS_APP} and page_num = ${DEMO}")"
inputs() { grep -oE '<(input type="[a-z-]+"|select|textarea|output)| (placeholder|maxlength|aria-describedby)=' <<< "${RESPONSE_BODY}" | sort | uniq -c; }
http_get "/run/-10000/-30210?pageParams=id:0"
SHOWN="$(inputs)"
http_get "/run/${ITEMS_APP}/${DEMO}?pageParams=id:0"
assert_http_ok "GET the imported form"
assert_eq "with the same kinds of input" "${SHOWN}" "$(inputs)"
jq "del(.. | objects | .help_text, .placeholder, .max_length, .checked_value, .unchecked_value)" "${FILE}.items" > "${FILE}.older"
import_file "${FILE}.older" "37065" "ZZ Items older"
assert_eq "an export from before there were such properties" "0 0 0 0 0" "$(used "$(sql "select id from application where application_num = 37065")" | cut -d' ' -f2 | paste -sd' ')"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "is imported" "Application imported."

echo "A large application fits in the form"
jq '.application.pages[2].page.regions[0].region.fields[0].field.notes = null
    | .application.pages[0].page.regions[0].region.sources[0].source.source += " /* " + ("x" * 3000000) + " */"' "${FILE}" > "${FILE}.large"
import_file "${FILE}.large" "37071" "ZZ Large"
assert_sql "3 MB is imported" "1" "select count(*) from application where application_num = 37071"

verify_summary
