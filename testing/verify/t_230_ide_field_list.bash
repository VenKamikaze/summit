#!/bin/bash
# Verifies the list of fields (-24000), the page that has all fields of a region as lines of text
# (-36000, summitdev/summitdev-20261224-ide-p15-field-list.sql), and the buttons that run what is edited.

source "$(dirname "$0")/verify-lib.bash"
require_app

FIELDS="/run/-20000/-24000"
LINES="/run/-20000/-36000"
MARK="ZZ Field Lines"
cleanup() {
  local application region
  application="$(sql "select id from application where name = '${MARK}'")"
  [ -n "${application}" ] && sql "select summit_ide_delete_application('${application}', '${MARK}')" > /dev/null
}
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
cleanup

sql "insert into application (id, application_num, name) values (nextval('application_seq'), 98220, '${MARK}')" > /dev/null
APP="$(sql "select id from application where name = '${MARK}'")"
PAGE="$(sql "select summit_ide_save_page('0', '${APP}', 'ZZ Page', '1', '-100')")"
REGION="$(sql "select summit_ide_save_region('Save', '0', '${PAGE}', 'ZZ Form', '', '-103', 'body1', 'Form', 'static', '')")"

save() { http_get "${LINES}?regionId=${REGION}"; http_post_form "${LINES}" "__SUMMIT_FORM_ID__=form--36000" "regionId=${REGION}" "original=$(lines)" "fields=$1" "Save=Save"; }
rejected() { http_get "${LINES}?regionId=${REGION}"; http_post_form_body "${LINES}" "__SUMMIT_FORM_ID__=form--36000" "regionId=${REGION}" "original=$(lines)" "fields=$2" "Save=Save"; assert_contains "$1" "$3"; }
lines() { sql "select summit_ide_field_lines('${REGION}')"; }

echo "Several fields at once"
save $'id | | Hidden\r\n\r\nname | Name\r\nquantity | How many | number\r\nbought_on | Bought | Date | date\r\nSave | | button'
assert_eq "back to the list of fields" "302 ${SUMMIT_URL}${FIELDS}?regionId=${REGION}" "${RESPONSE_CODE} ${REDIRECT_URL}"
http_get "${FIELDS}?regionId=${REGION}"
assert_contains "with a message" 'Fields saved.'
ALL=$'id |  | Hidden\nname | Name | Text\nquantity | How many | Number\nbought_on | Bought | Date | Date\nSave |  | Basic Submit'
assert_eq "all are there" "${ALL}" "$(lines)"
assert_sql "with the right data types" "TEXT,TEXT,NUMBER,TEXT,SUBMIT" \
  "select string_agg(f.field_type_code, ',' order by rf.field_num) from region_field rf join field f on f.id = rf.field_id where rf.region_id = ${REGION}"
http_get "${LINES}?regionId=${REGION}"
assert_contains "the page shows the lines" 'quantity | How many | Number'
IDS="$(sql "select string_agg(field_id::text, ',' order by field_num) from region_field where region_id = ${REGION}")"

echo "The list of fields"
http_get "/api/filter/json/-24000?regionId=${REGION}"
assert_json "headings" '.header.cells[1:] | map(.value) | join("|")' "Field Name|Label|Item Type|Shown|Order"
assert_json "what matters of each field" '[.body[0,2,4].cells[1:] | map(.value) | join("|")] | join("; ")' "id||Hidden|Never|1; quantity|How many|Number|Always|3; Save||Basic Submit|Always|5"
http_get "${FIELDS}?regionId=${REGION}"
assert_contains "leads to the lines" 'name="Edit as list"'
for type in Text Chart; do
  sql "update region set code_region_type = '${type}' where id = ${REGION}" > /dev/null
  http_get "${FIELDS}?regionId=${REGION}"
  assert_not_contains "but not for a ${type} region, which has no input" 'name="Edit as list"'
done
sql "update region set code_region_type = 'Form' where id = ${REGION}" > /dev/null

echo "Moving and changing"
save "${ALL}"
assert_eq "saving without a change" "${IDS} ${ALL}" "$(sql "select string_agg(field_id::text, ',' order by field_num) from region_field where region_id = ${REGION}") $(lines)"
NEW=$'id |  | Hidden\nquantity | Pieces | Decimal Number\nname | Name | Text\nnote | A & <b> | TextArea\nbought_on | Bought | Date | Date\nSave |  | Basic Submit'
save "${NEW}"
assert_eq "order, label, type and a line in between" "${NEW}" "$(lines)"
assert_sql "they are the same fields as before" "t" "select '${IDS//,/|}' ~ (select string_agg(field_id::text, '|') from region_field where region_id = ${REGION} and field_num = 2)"
assert_sql "numbered from 1" "1,2,3,4,5,6" "select string_agg(field_num::text, ',' order by field_num) from region_field where region_id = ${REGION}"

echo "Refused, with nothing saved"
rejected "a field without a line" $'id\nname' 'There is no line for: quantity, note, bought_on, Save.'
rejected "an unknown type" "${NEW}"$'\nx | X | Gizmo' 'Line 7: &quot;Gizmo&quot; is not an item type.'
rejected "a name that no query can use" "${NEW}"$'\ntwo words' 'Line 7: Use only letters, digits and underscores'
rejected "a line twice" "${NEW}"$'\nname' 'Line 7: there are more lines for &quot;name&quot; than fields.'
rejected "a drop-down without options" "${NEW}"$'\ny | Y | drop-down' 'Line 7: a drop-down or a radio group needs a query'
rejected "nothing at all" "" 'Fields is required.'
rejected "counting blank lines" $'\n\n'"${NEW}"$'\n\ntwo words' 'Line 10: Use only letters'
rejected "a long name" "${NEW}"$'\n'"$(printf 'x%.0s' {1..201})" 'Line 7: a name can have up to 200 characters'
rejected "a long label" "${NEW}"$'\nx | '"$(printf 'x%.0s' {1..4001})" 'Line 7: a name can have up to 200 characters'
assert_eq "all as before" "${NEW}" "$(lines)"

echo "Changes of somebody else"
http_get "${LINES}?regionId=${REGION}"
NOTE="$(sql "select rf.field_id from region_field rf join field f on f.id = rf.field_id where rf.region_id = ${REGION} and f.name = 'note'")"
sql "update label set text = 'Changed by Bo' where id = (select label_id from field_label where field_id = ${NOTE})" > /dev/null
http_post_form_body "${LINES}" "__SUMMIT_FORM_ID__=form--36000" "regionId=${REGION}" "original=${NEW//$'\n'/$'\r\n'}" "fields=${NEW/Pieces/Mine}" "Save=Save"
assert_contains "are not undone" 'The fields were changed since you opened this list'
assert_contains "and the own lines stay on the page" 'quantity | Mine | Decimal Number'
assert_eq "nothing is saved" "${NEW/A & <b>/Changed by Bo}" "$(lines)"
sql "select summit_ide_delete_field('${NOTE}')" > /dev/null
http_post_form_body "${LINES}" "__SUMMIT_FORM_ID__=form--36000" "regionId=${REGION}" "original=${NEW}" "fields=${NEW}" "Save=Save"
assert_contains "nor does a deleted field come back" 'The fields were changed since you opened this list'
assert_sql "as it is gone" "0" "select count(*) from region_field rf join field f on f.id = rf.field_id where rf.region_id = ${REGION} and f.name = 'note'"
LEFT="$(lines)"
save "${LEFT//$'\n'/$'\r\n'}"
assert_eq "with the current lines it is saved" "302 ${LEFT}" "${RESPONSE_CODE} $(lines)"

echo "The data type"
type_of() { sql "select f.field_type_code from region_field rf join field f on f.id = rf.field_id where rf.region_id = ${REGION} and f.name = '$1'"; }
for item in 'Display Only, Submitted' Hidden 'Display Only'; do
  save "$(lines | sed "s/^quantity .*/quantity | Pieces | ${item}/")"
  assert_eq "a number stays one as ${item}" "NUMBER quantity | Pieces | ${item}" "$(type_of quantity) $(lines | grep '^quantity')"
done
save "$(lines | sed 's/^quantity .*/quantity | Pieces | Text/')"
assert_eq "but not as Text" "TEXT" "$(type_of quantity)"

echo "Running what is edited"
RUN="window.open('../${APP}/${PAGE}"
FIELD="$(sql "select min(field_id) from region_field where region_id = ${REGION}")"
for path in "-20102?id=${PAGE}" "-23100?id=${REGION}" "-24000?regionId=${REGION}" "-24100?id=${FIELD}"; do
  http_get "/run/-20000/${path}"
  assert_contains "Run page on ${path%%\?*}" "${RUN}"
done
http_get "/run/-20000/-21100?id=${APP}"
assert_contains "Run application" 'name="Run application"'
http_get "/run/-20000/-21100?id=0"
assert_not_contains "not for a new one" 'name="Run application"'

verify_summary
