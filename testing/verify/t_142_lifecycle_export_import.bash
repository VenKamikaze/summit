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
refused "a missing value"        'not valid for this database' 'del(.application.pages[0].page_num)'
refused "text for a number"      'not valid for this database' '.application.pages[0].page_num = "one"'
refused "an unknown standard template" 'uses the standard template -1999, which this database does not have' '.application.pages[0].page.template = -1999'
refused "another custom template by id" 'refers to a template that is not in it' '.application.pages[0].page.template = "-29000"'
import_file "${FILE}" "12.5"
assert_contains "a number that is not whole" 'The application number must be a whole number, not &quot;12.5&quot;.'
import_file "${FILE}" "12x"
assert_contains "text for the application number" '12x'
assert_not_contains "does not import" 'Application imported.'
RESPONSE_BODY="$(sql "select summit_ide_import_application(summit_ide_export_application(1), '12x')" 2>&1)"
assert_contains "text for the application number, from psql" 'The application number must be a whole number, not "12x".'
assert_eq "nothing was changed" "${BEFORE}" "$(metadata_fingerprint)"

echo "A large application fits in the form"
jq '.application.pages[2].page.regions[0].region.fields[0].field.notes = null
    | .application.pages[0].page.regions[0].region.sources[0].source.source += " /* " + ("x" * 3000000) + " */"' "${FILE}" > "${FILE}.large"
import_file "${FILE}.large" "37071" "ZZ Large"
assert_sql "3 MB is imported" "1" "select count(*) from application where application_num = 37071"

verify_summary
