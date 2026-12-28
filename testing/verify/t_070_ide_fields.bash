#!/bin/bash
# Verifies IDE page 6: the fields-on-region report (-24000) and the field
# create/edit form (-24100).
# Built by src/main/resources/sql/postgres/summitdev/summitdev-20260702-ide-p6-fields.sql
#
# Lifecycle: report render -> create-mode form render (template/field-type/
# source-type dropdowns, optional default source type with a 'none' sentinel
# option, textarea for the default value source) -> Save WITH a default source
# (one dml_modify CTE INSERTs FIELD + REGION_FIELD + SOURCE + FIELD_SOURCE) ->
# Save WITHOUT one (CTE inserts FIELD + REGION_FIELD only) -> the created
# field renders on its host page with its static default value -> edit mode ->
# Update -> cleanup.
#
# The test creates its own scratch page + region to hang fields off.

source "$(dirname "$0")/verify-lib.bash"
require_app

NO_EXTRAS=("source=" "label=" "label_type_code=LEFT_OPT" "condition_type=none" "condition_source=")
REPORT="/run/-20000/-24000"
FORM="/run/-20000/-24100"
# The inputs for help text and input settings, left empty (see t_150)
SETTINGS=("help_text=" "placeholder=" "max_length=" "checked_value=" "unchecked_value=")
TEST_NAME="zzverifyfield"

cleanup() {
  sql "delete from field_source where field_id in (select id from field where name like 'zzverifyfield%')" > /dev/null
  sql "delete from source where source like 'ZZ Verify Field Default%'" > /dev/null
  sql "delete from region_field where field_id in (select id from field where name like 'zzverifyfield%')" > /dev/null
  sql "delete from field where name like 'zzverifyfield%'" > /dev/null
  sql "delete from page_region where region_id in (select id from region where name = 'ZZ Verify Field Host Region')" > /dev/null
  sql "delete from region where name = 'ZZ Verify Field Host Region'" > /dev/null
  sql "delete from application_page where page_id in (select id from page where name = 'ZZ Verify Field Host Page')" > /dev/null
  sql "delete from page where name = 'ZZ Verify Field Host Page'" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

# Scratch page + form region to attach fields to
sql "with new_page as (insert into page (id, template_id, name) select nextval('page_seq'), -100, 'ZZ Verify Field Host Page' returning id), new_ap as (insert into application_page (id, application_id, page_id, page_num) select nextval('application_page_seq'), -20000, id, 999070 from new_page returning id), new_region as (insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) select nextval('region_seq'), -103, 'ZZ Verify Field Host Region', 'body1', 'Form', 'static' returning id) insert into page_region (id, page_id, region_id, region_num) select nextval('page_region_seq'), np.id, nr.id, 1 from new_page np, new_region nr" > /dev/null
HOST_PAGE="$(sql "select id from page where name = 'ZZ Verify Field Host Page'")"
HOST_REGION="$(sql "select id from region where name = 'ZZ Verify Field Host Region'")"

echo "Fields report renders for an existing region (applications list report -21000)"
http_get "${REPORT}?pageParams=regionId:-21000"
assert_http_ok "GET fields report"
assert_contains "hidden regionId field populated from pageParams" \
  'name="regionId" id="-24000" value="-21000"'
assert_contains "row link targets the field form in edit mode" \
  'id="region--24000-sprt-link" value="-24100?pageParams=regionId:-21000,id:"'
assert_contains "Create button passes id:0 + regionId in pageParams format" \
  "location.href='/run/-20000/-24100?pageParams=id:0,regionId:' + document.getElementById('-24000').value;"

echo "Fields report API lists the region's fields"
http_get_region_json "-24000" "regionId:-21000"
assert_http_ok "GET region JSON"
assert_json "first column is '_id'" '.header.cells[0].value' "_id"
assert_json "row count matches region_field for region -21000" '.body | length' \
  "$(sql 'select count(*) from region_field where region_id = -21000')"

echo "Create mode (pageParams=id:0,regionId:${HOST_REGION})"
http_get "${FORM}?pageParams=id:0,regionId:${HOST_REGION}"
assert_http_ok "GET form in create mode"
assert_contains "Save button shown" 'name="Save"'
assert_not_contains "Update button hidden" 'name="Update"'
assert_contains "regionId hidden field populated from pageParams" \
  "name=\"regionId\" id=\"-24101\" value=\"${HOST_REGION}\""
assert_contains "template dropdown offers field templates" \
  '<option  value="-61">Input Item - Text</option>'
assert_contains "field type dropdown from CODE_FIELD_TYPE" \
  '<option  value="TEXT">'
assert_contains "source type dropdown from CODE_SOURCE_TYPE" \
  '<option  value="static">'
assert_contains "default source type has the (none) sentinel option" \
  '<option  value="none">(none)</option>'
assert_contains "textarea for the default value source" \
  '<textarea name="default_source" id="-24108" rows="10" cols="80" aria-describedby="-24108-help">'

echo "Edit mode for an existing field (applications list row link -21001)"
http_get "${FORM}?pageParams=id:-21001"
assert_http_ok "GET form in edit mode"
assert_contains "name populated" 'value="applications-sprt-link"'
assert_contains "field_num populated" 'name="field_num" id="-24103" value="1"'
assert_contains "regionId derived from the field id (row link passes id only)" \
  'name="regionId" id="-24101" value="-21000"'
assert_contains "template pre-selected" 'selected="selected" value="-50"'
assert_contains "field type pre-selected" 'selected="selected" value="TEXT"'
assert_contains "default value source shown in the textarea" \
  'run/-20000/-21100?pageParams=id:</textarea>'
assert_contains "Update button shown" 'name="Update"'
assert_not_contains "Save button hidden" 'name="Save"'

echo "POST Save with a default source inserts FIELD + REGION_FIELD + SOURCE + FIELD_SOURCE"
http_get "${FORM}?pageParams=id:0,regionId:${HOST_REGION}"   # refresh CSRF token
http_post_form "${FORM}" "${SETTINGS[@]}" \
  "__SUMMIT_FORM_ID__=form--24100" \
  "id=0" "regionId=${HOST_REGION}" "name=${TEST_NAME}" "field_num=1" \
  "template_id=-61" "field_type_code=TEXT" "source_type_code=static" \
  "default_source_type_code=static" "default_source=ZZ Verify Field Default" "${NO_EXTRAS[@]}" \
  "Save=Save"
assert_eq "POST Save redirects" "302" "${RESPONSE_CODE}"
assert_sql "field row created with codes intact (NULLIF kept 'static')" \
  "-61|TEXT|static|static" \
  "select template_id, field_type_code, source_type_code, default_source_type_code from field where name = '${TEST_NAME}'"
assert_sql "field id came from field_seq (positive)" "t" \
  "select id > 0 from field where name = '${TEST_NAME}'"
assert_sql "region_field row created in the same statement" "${HOST_REGION}|1" \
  "select rf.region_id, rf.field_num from region_field rf join field f on rf.field_id = f.id where f.name = '${TEST_NAME}'"
assert_sql "default source + field_source (flag Y) created in the same statement" \
  "ZZ Verify Field Default|Y" \
  "select s.source, fs.flag_default_value from source s join field_source fs on fs.source_id = s.id join field f on f.id = fs.field_id where f.name = '${TEST_NAME}'"
NEW_ID="$(sql "select id from field where name = '${TEST_NAME}'")"
assert_eq "Save branches to the new field's edit page (generated-id write-back)" \
  "${SUMMIT_URL}${FORM}?id=${NEW_ID}" "${REDIRECT_URL}"

echo "The redirect after Save renders the new row in edit mode"
http_get "${REDIRECT_URL#${SUMMIT_URL}}"
assert_http_ok "GET post-submit redirect target (edit form for the new field)"
assert_contains "success message flashed across the redirect" \
  '<div class="summit-success">Field created.</div>'
assert_contains "form populated with new field name" "value=\"${TEST_NAME}\""
assert_contains "default source shown" $'\nZZ Verify Field Default</textarea>'
assert_contains "Update button shown for new field" 'name="Update"'
assert_not_contains "Save button hidden for new field" 'name="Save"'

echo "POST Save with (none) + empty default source inserts FIELD + REGION_FIELD only"
http_get "${FORM}?pageParams=id:0,regionId:${HOST_REGION}"
http_post_form "${FORM}" "${SETTINGS[@]}" \
  "__SUMMIT_FORM_ID__=form--24100" \
  "id=0" "regionId=${HOST_REGION}" "name=${TEST_NAME}2" "field_num=2" \
  "template_id=-60" "field_type_code=TEXT" "source_type_code=static" \
  "default_source_type_code=none" "default_source=" "${NO_EXTRAS[@]}" \
  "Save=Save"
assert_eq "POST Save redirects" "302" "${RESPONSE_CODE}"
NEW_ID2="$(sql "select id from field where name = '${TEST_NAME}2'")"
assert_eq "second Save also lands on its new edit page" \
  "${SUMMIT_URL}${FORM}?id=${NEW_ID2}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#${SUMMIT_URL}}"   # consume this POST's flash before the next one
assert_sql "field row created with NULL default source type ('none' sentinel)" "t" \
  "select default_source_type_code is null from field where name = '${TEST_NAME}2'"
assert_sql "no field_source row was created" "0" \
  "select count(*) from field_source fs join field f on f.id = fs.field_id where f.name = '${TEST_NAME}2'"

echo "The field the IDE just created actually renders with its default value"
http_get "/run/-20000/${HOST_PAGE}"
assert_http_ok "GET the host page with the new fields"
assert_contains "text field renders with its static default value" \
  "name=\"${TEST_NAME}\""
assert_contains "default value rendered" 'ZZ Verify Field Default'

echo "POST Update modifies FIELD, REGION_FIELD and the default SOURCE via one CTE"
http_post_form "${FORM}" "${SETTINGS[@]}" \
  "__SUMMIT_FORM_ID__=form--24100" \
  "id=${NEW_ID}" "regionId=${HOST_REGION}" "name=${TEST_NAME}renamed" "field_num=3" \
  "template_id=-61" "field_type_code=TEXT" "source_type_code=static" \
  "default_source_type_code=static" "default_source=ZZ Verify Field Default Renamed" "${NO_EXTRAS[@]}" \
  "Update=Update"
assert_eq "POST Update redirects" "302" "${RESPONSE_CODE}"
assert_eq "Update branches to the fields report for the host region" \
  "${SUMMIT_URL}/run/-20000/-24000?regionId=${HOST_REGION}" "${REDIRECT_URL}"
assert_sql "field row updated" "${TEST_NAME}renamed" \
  "select name from field where id = ${NEW_ID}"
assert_sql "region_field row updated in the same statement" "3" \
  "select field_num from region_field where field_id = ${NEW_ID}"
assert_sql "default source updated in the same statement" "ZZ Verify Field Default Renamed" \
  "select s.source from source s join field_source fs on fs.source_id = s.id where fs.field_id = ${NEW_ID}"
assert_sql "still exactly two test fields (INSERT was skipped on Update)" "2" \
  "select count(*) from field where name like 'zzverifyfield%'"

echo "Delete button shown in edit mode (fields are the leaf: no child gate)"
http_get "${FORM}?pageParams=id:${NEW_ID}"
assert_contains "Delete button shown for an existing field" 'name="Delete"'

echo "POST Delete removes FIELD + REGION_FIELD + FIELD_SOURCE + SOURCE"
http_post_form "${FORM}" "${SETTINGS[@]}" \
  "__SUMMIT_FORM_ID__=form--24100" \
  "id=${NEW_ID}" "regionId=${HOST_REGION}" "name=${TEST_NAME}renamed" "field_num=3" \
  "template_id=-61" "field_type_code=TEXT" "source_type_code=static" \
  "default_source_type_code=static" "default_source=x" "${NO_EXTRAS[@]}" "Delete=Delete"
assert_eq "POST Delete redirects" "302" "${RESPONSE_CODE}"
assert_eq "Delete branches to the fields report for the host region" \
  "${SUMMIT_URL}/run/-20000/-24000?regionId=${HOST_REGION}" "${REDIRECT_URL}"
assert_sql "field row deleted" "0" \
  "select count(*) from field where id = ${NEW_ID}"
assert_sql "region_field row deleted in the same statement" "0" \
  "select count(*) from region_field where field_id = ${NEW_ID}"
assert_sql "default source deleted in the same statement" "0" \
  "select count(*) from source where source like 'ZZ Verify Field Default%'"

echo "Update keeps, adds and removes what belongs to a field"
# usage: update_field <name=value>...  ; the last value of a name wins, so defaults come first
post_field() {
  local -A v=([id]="${NEW_ID2}" [regionId]="${HOST_REGION}" [name]="${TEST_NAME}2" [field_num]=2 [template_id]=-61 [field_type_code]=TEXT
    [source_type_code]=static [source]="" [default_source_type_code]=none [default_source]="" [label]="" [label_type_code]=LEFT_OPT
    [condition_type]=none [condition_source]="" [help_text]="" [placeholder]="" [max_length]="" [checked_value]="" [unchecked_value]="")
  local kv button="Update=Update" args=()
  for kv in "$@"; do
    case "${kv}" in Save*|Update=*|Delete=*) button="${kv}" ;; *) v[${kv%%=*}]="${kv#*=}" ;; esac
  done
  for kv in "${!v[@]}"; do args+=("${kv}=${v[${kv}]}"); done
  http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--24100" "${args[@]}" "${button}"
}
field_state() { # label|type|value source|default type|default source|condition type|condition
  sql "select concat_ws('|', label, label_type_code, source, default_source_type_code, default_source, condition_type, condition_source) from summit_ide_field('${NEW_ID2}')"
}
post_field "default_source=ZZ Verify Field Default late"
assert_eq "a default entered in an update is kept, as static text" "LEFT_OPT|static|ZZ Verify Field Default late|none" "$(field_state)"
post_field "default_source=ZZ Verify Field Default late" "label=ZZ Label" "label_type_code=LEFT_MAND" \
  "condition_type=EXISTS" "condition_source=select 1 from region where id = -21000"
assert_eq "label and condition added" \
  "ZZ Label|LEFT_MAND|static|ZZ Verify Field Default late|EXISTS|select 1 from region where id = -21000" "$(field_state)"
http_get "/run/-20000/${HOST_PAGE}"
assert_contains "label renders, and the condition holds" '>ZZ Label</label>'
post_field "label=ZZ Label" "condition_type=NOTEXISTS" "condition_source=select 1 from region where id = -21000"
http_get "/run/-20000/${HOST_PAGE}"
assert_not_contains "field is hidden by the changed condition" "name=\"${TEST_NAME}2\""
post_field "condition_type=EXISTS" "condition_source=select 1 from page where id = :name"
assert_contains "wrong condition is rejected" 'Condition Query: Operator does not exist: bigint = character varying'
assert_contains "the entered condition is still there" 'select 1 from page where id = :name</textarea>'
assert_eq "nothing was saved" "ZZ Label|LEFT_OPT|none|NOTEXISTS|select 1 from region where id = -21000" "$(field_state)"
post_field "source_type_code=dml_select" "source=select 1"
assert_contains "only a drop-down can have a list of rows" 'Options or Value From: only a drop-down can have a query for several rows'
post_field "template_id=-63" "field_type_code=NUMBER"
assert_contains "drop-down type and template go together" 'Data Type: choose &quot;Drop-Down or Radio Group&quot; for the Item Type &quot;Input Item - DropDown&quot;.'
assert_eq "the data type is marked, and nothing else" "field_type_code" "$(grep -o '<[a-z]* [^>]*aria-invalid="true"' <<< "${RESPONSE_BODY}" | sed 's/.*name="\([^"]*\)".*/\1/')"
post_field "field_type_code=SUBMIT"
assert_contains "the data type of a button for a text item" 'Data Type: the Item Type &quot;Input Item - Text&quot; is not a button.'
post_field "template_id=-80"
assert_sql "the item type sets the data type of a button" "SUBMIT" "select field_type_code from field where id = ${NEW_ID2}"
post_field "template_id=-63" \
  "source=select code, description from code_field_type where :zzparam is null or code = :zzparam"
assert_eq "options stored; the rest is removed" "LEFT_OPT|select code, description from code_field_type where :zzparam is null or code = :zzparam|none|none" "$(field_state)"
assert_sql "nothing is left of the removed parts" "0|0|1" \
  "select (select count(*) from label where text = 'ZZ Label'), (select count(*) from field_conditional where field_id = ${NEW_ID2}), (select count(*) from field_source where field_id = ${NEW_ID2})"
http_get "/run/-20000/${HOST_PAGE}"
assert_contains "drop-down shows its options" 'value="TEXT">Text Field</option>'
http_get "/run/-20000/${HOST_PAGE}?zzparam=NUMBER"
assert_contains "options depend on a parameter" 'value="NUMBER">Number</option>'
assert_not_contains "options depend on a parameter (others gone)" 'value="TEXT">Text Field</option>'
post_field "source_type_code=dml_selcel" "source=select '<b>' || :zzparam"
http_get "/run/-20000/${HOST_PAGE}?zzparam=x"
assert_contains "a queried value is escaped" 'value="&lt;b&gt;x"'

echo "Editing a field does not change a source it shares"
sql "insert into field_source (id, field_id, source_id, flag_default_value) select summit_ide_next_id('field_source'), -21001, source_id, 'N' from field_source where field_id = ${NEW_ID2}" > /dev/null
post_field "source=ZZ own copy"
assert_sql "both have their own" "ZZ own copy|select '<b>' || :zzparam" \
  "select (select source from summit_ide_field('${NEW_ID2}')), (select source from summit_ide_field('-21001'))"
sql "with d as (delete from field_source where field_id = -21001 and flag_default_value = 'N' returning source_id) select summit_ide_drop_source(0)" > /dev/null
sql "delete from source where source = 'select ''<b>'' || :zzparam'" > /dev/null
post_field "Delete=Delete" "source=ZZ own copy"
assert_sql "delete removes the field and its source" "0|0" \
  "select (select count(*) from field where id = ${NEW_ID2}), (select count(*) from source where source = 'ZZ own copy')"

verify_summary
