#!/bin/bash
# Verifies the input items -61 to -74 on the demo form (/run/-10000/-30210, see
# test_form_dml.sql): defaults, round trips through the database, values that an
# input cannot hold, errors next to the field, and choosing them in the IDE.

source "$(dirname "$0")/verify-lib.bash"
require_app

FORM="/run/-10000/-30210"
IDE_FORM="/run/-20000/-24100"
NO_EXTRAS=("source=" "label=" "label_type_code=LEFT_OPT" "condition_type=none" "condition_source=")

# Undoes the temporary changes to the demo's metadata
restore_demo() {
  sql "update source set source = 'select '''', ''(none)'' union all select ''clothing'', ''Clothing'' union all select ''tools'', ''Tools''' where id = -30279" > /dev/null
  sql "update source set source = '(when saved)' where id = -30255" > /dev/null
  sql "update page_processing set page_id = -30210 where id in (-30304, -30305)" > /dev/null
}
cleanup() {
  restore_demo
  sql "delete from demo_item where title like 'ZZ Verify%'" > /dev/null
  sql "select summit_ide_delete_field(id::text) from field where name like 'zzverifyitem%'" > /dev/null
  sql "delete from page_region where region_id = -30999; delete from region_field where region_id = -30999; delete from region where id = -30999" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

# The state of the test row, in one line
row() { sql "select concat_ws('|', $1) from demo_item where title = 'ZZ Verify'"; }
# Submits the form as a browser would, with the given values instead of the usual ones
post() {
  local button="$1" id="$2"; shift 2
  local -A values=([title]="ZZ Verify" [notes]="" [quantity]="" [price]="" [due_date]="" [starts_at]="" [is_active]="N"
    [is_featured]="N" [category]="" [priority]="" [email]="" [website]="" [access_code]="" [created_at]="x")
  local kv args=()
  for kv in "$@"; do values["${kv%%=*}"]="${kv#*=}"; done
  for kv in "${!values[@]}"; do args+=("${kv}=${values[$kv]}"); done
  "${POST_WITH:-http_post_form}" "${FORM}" "__SUMMIT_FORM_ID__=form--30210" "id=${id}" "${args[@]}" "${button}=${button}"
}

echo "New row: defaults, help text and placeholders"
http_get "${FORM}?pageParams=id:0"
assert_http_ok "GET form"
assert_contains "text default" 'name="quantity" id="-30213" value="1"'
assert_contains "checkbox default" 'name="is_active" id="-30217" value="Y" checked="checked"'
assert_contains "unchecked checkbox submits a value, after the checkbox" 'name="is_featured" id="-30218" value="Y"  /><input type="hidden" name="is_featured" value="N" />'
assert_contains "radio default" '<input type="radio" name="priority" checked="checked" value="2" /> Normal'
assert_contains "display only default" '<output class="field-display" id="-30225">(when saved)</output>'
assert_contains "help text, and the input refers to it" 'id="-30211" value="" placeholder="e.g. Winter jacket" maxlength="40" aria-describedby="-30211-help" /><div class="field-help" id="-30211-help">Up to 40 characters.</div>'
assert_contains "label refers to the input" '<label class="label_optional" for="-30215" id="label--30215">Date</label><input type="date" name="due_date" id="-30215"'
assert_contains "radio group refers to its label" 'role="radiogroup" id="-30220" aria-labelledby="label--30220"'
assert_not_contains "no error" 'class="fielderror"'

echo "Save, and show the saved values"
post Save 0 "notes=a \"b\" <c>" "quantity=12" "price=12.50" "due_date=2027-01-15" "starts_at=2027-01-15T09:30" "is_active=Y" \
  "is_featured=Y" "category=tools" "priority=3" "email=a@example.com" "website=https://example.com/?a=1&b=2" "access_code=secret"
ID="$(sql "select id from demo_item where title = 'ZZ Verify'")"
assert_eq "Save lands on the new row" "${SUMMIT_URL}${FORM}?id=${ID}" "${REDIRECT_URL}"
assert_eq "all types stored" 'a "b" <c>|12|12.50|2027-01-15|2027-01-15 09:30:00|Y|t|tools|3|a@example.com|https://example.com/?a=1&b=2|64' \
  "$(row 'notes, quantity, price, due_date, starts_at, is_active, is_featured, category, priority, email, website, length(access_code_hash)')"
http_get "${FORM}?id=${ID}"
assert_contains "date" 'type="date" name="due_date" id="-30215" value="2027-01-15"'
assert_contains "date and time in the notation of browsers" 'type="datetime-local" name="starts_at" id="-30216" value="2027-01-15T09:30"'
assert_contains "decimal" 'id="-30214" value="12.50" step="any"'
assert_contains "boolean column checks a Y/N checkbox" 'id="-30218" value="Y" checked="checked"'
assert_contains "radio" 'checked="checked" value="3" /> Low'
assert_not_contains "the default radio button is not checked" 'checked="checked" value="2"'
assert_contains "dropdown" '<option selected="selected" value="tools">'
assert_contains "URL is escaped" 'value="https://example.com/?a=1&amp;b=2"'
assert_not_contains "password is not shown" 'secret'
assert_contains "display only" '>Yes</output>'
assert_contains "submitted display only" '<input type="hidden" name="created_at" value="20'

echo "Update to blank: no default comes back"
post Update "${ID}"
assert_eq "checkboxes are unchecked, the rest is null, the password kept" "N|f|0|64" \
  "$(row 'is_active, is_featured, num_nonnulls(notes, quantity, price, due_date, starts_at, category, priority, email, website), length(access_code_hash)')"
sql "update demo_item set is_active = null where id = ${ID}" > /dev/null
http_get "${REDIRECT_URL#${SUMMIT_URL}}"
http_get "${FORM}?id=${ID}"
assert_contains "null number is blank" 'name="quantity" id="-30213" value=""'
assert_not_contains "null is not the checkbox or radio default" 'checked="checked"'

echo "Values that the input cannot hold are neither lost nor changed"
sql "update demo_item set starts_at = '2027-01-15 09:30:45.123456', due_date = 'infinity', quantity = null,is_active = 'X', category = 'old <stuff>', priority = 9 where id = ${ID}" > /dev/null
http_get "${FORM}?id=${ID}"
assert_contains "microseconds: text input" 'type="text" name="starts_at" id="-30216" value="2027-01-15 09:30:45.123456"'
assert_contains "infinite date: text input" 'type="text" name="due_date" id="-30215" value="infinity"'
assert_contains "neither checked nor unchecked: passed on" 'id="-30217" value="Y"  aria-describedby="-30217-help" /><input type="hidden" name="is_active" value="X" />'
assert_contains "not in the drop-down: an extra option" '<option selected="selected" value="old &lt;stuff&gt;">old &lt;stuff&gt;</option>'
assert_contains "not in the radio group: an extra option" 'checked="checked" value="9" /> 9</label>'
sql "update demo_item set starts_at = '2027-01-15 09:30:45' where id = ${ID}" > /dev/null
http_get "${FORM}?id=${ID}"
assert_contains "seconds: still a date and time input, that takes them" 'type="datetime-local" step="any" name="starts_at" id="-30216" value="2027-01-15T09:30:45"'

echo "Values in the notation of another column type, and values a browser would refuse"
sql "update source set source = 'select ''true'', ''Yes'' union all select ''false'', ''No''' where id = -30279; update demo_item set category = 't', priority = null, email = ' a@example.com', website = 'www.example.com', is_active = '1' where id = ${ID}" > /dev/null
http_get "${FORM}?id=${ID}"
assert_contains "boolean selects its option" '<option selected="selected" value="true">'
assert_not_contains "and adds none" 'value="t"'
assert_contains "email with a space: text input" 'type="text" name="email" id="-30221" value=" a@example.com"'
assert_contains "URL without a scheme: text input" 'type="text" name="website" id="-30222" value="www.example.com"'
assert_contains "1 in a text column is not the checked value Y" '<input type="hidden" name="is_active" value="1" />'
restore_demo

echo "A null in a drop-down without a blank option does not select the first one"
sql "update source set source = 'select ''tools'', ''Tools''' where id = -30279; update demo_item set category = null where id = ${ID}" > /dev/null
http_get "${FORM}?id=${ID}"
assert_contains "a blank option is selected" '<option selected="selected" value=""></option><option  value="tools">'
http_get "${FORM}?pageParams=id:0"
assert_not_contains "a new row has the options only" '<option selected="selected" value="">'
restore_demo

echo "Failed validation: the fields are marked and keep what was submitted"
http_get "${FORM}?id=${ID}"
POST_WITH=http_post_form_body post Update "${ID}" "title=" "due_date=2027-01-01" "starts_at=2027-01-15T09:30:15" "is_active=N" \
  "priority=1" "category=tools" "access_code=secret"
assert_http_ok "form is shown again"
assert_contains "error next to the field" '<div class="fielderror" id="-30211-error">Text is required.</div>'
assert_contains "input refers to error and help" 'aria-invalid="true" aria-describedby="-30211-error -30211-help"'
assert_contains "error of a query validation" '<div class="fielderror" id="-30215-error">Date must not be before the start.</div>'
assert_contains "notification area has it too" '<div class="summit-error">Text is required.</div>'
assert_contains "submitted date" 'name="due_date" id="-30215" value="2027-01-01"'
assert_contains "submitted date and time" 'value="2027-01-15T09:30:15"'
assert_not_contains "unchecked checkbox stays unchecked" 'id="-30217" value="Y" checked'
assert_contains "submitted radio button" 'checked="checked" value="1" /> High'
assert_contains "submitted option" '<option selected="selected" value="tools">'
assert_not_contains "password is not shown" 'secret'
assert_contains "but asked for again" 'Enter the password again.</div>'
assert_not_contains "that is not a reason for refusing" '<div class="summit-error">Enter'
assert_contains "the errors are an alert" '<div role="alert"><div class="summit-error">'
POST_WITH=http_post_form_body post Update "${ID}" "title="
assert_not_contains "a blank password is not asked for" 'Enter the password again.'
sql "alter table demo_item add constraint zz_verify check (notes <> 'refused')" > /dev/null
POST_WITH=http_post_form_body post Update "${ID}" "notes=refused" "access_code=secret"
sql "alter table demo_item drop constraint zz_verify" > /dev/null
assert_contains "asked for again when the processing fails" 'Enter the password again.</div>'

echo "The same fields in a second region of the page"
sql "insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values (-30999, -103, 'ZZ second', 'body1', 'Form', 'static'); insert into page_region (id, page_id, region_id, region_num) values (-30999, -30210, -30999, 9); insert into region_field (id, region_id, field_id, field_num) values (-30999, -30999, -30211, 1), (-30998, -30999, -30220, 2)" > /dev/null
http_get "${FORM}?id=${ID}"
assert_contains "the first keeps its ID" 'name="title" id="-30211"'
assert_contains "the second has another, also for its label and help" '<label class="label_mandatory" for="-30999_-30211" id="label--30999_-30211">Text</label><input type="text" name="title" id="-30999_-30211"'
assert_eq "no field, label or help has the ID of another" "" "$(grep -o ' id="[^"]*"' <<< "${RESPONSE_BODY}" | grep -v 'id="form-' | sort | uniq -d)"
POST_WITH=http_post_form_body post Update "${ID}" "title="
assert_contains "only the submitted one has the error" 'id="-30211-error"'
assert_not_contains "and the other has not" 'id="-30999_-30211-error"'
sql "delete from page_region where id = -30999" > /dev/null

echo "A value of the wrong type marks its field"
POST_WITH=http_post_form_body post Update "${ID}" "price=twelve"
assert_contains "error next to the field" '<div class="fielderror" id="-30214-error">Decimal number must be a number.</div>'
assert_contains "the value is kept, in a text input" 'type="text" name="price" id="-30214" value="twelve"'

echo "Checked checkboxes submit both values, and the first counts"
http_get "${FORM}?id=${ID}"
http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form--30210" "id=${ID}" "title=ZZ Verify" "notes=" "quantity=" "price=" "due_date=" "starts_at=" \
  "is_active=Y" "is_active=N" "is_featured=Y" "is_featured=N" "category=" "priority=2" "priority=" "email=" "website=" "access_code=" "Update=Update"
assert_eq "stored" "Y|t|2" "$(row 'is_active, is_featured, priority')"

echo "Without a branch, a password does not get into the URL of the redirect"
sql "update page_processing set page_id = -30200 where id in (-30304, -30305)" > /dev/null
post Save 0 "title=ZZ Verify 2" "access_code=secret"
restore_demo
[[ "${REDIRECT_URL}" == *"title=ZZ"* && "${REDIRECT_URL}" != *access_code* ]] && _pass "redirect has the other values only" || _fail "redirect has the other values only (${REDIRECT_URL})"

echo "Default values are text, not markup"
sql "update source set source = 'a \"b\" <c>' where id = -30255" > /dev/null
http_get "${FORM}?pageParams=id:0"
assert_contains "escaped" 'value="a &quot;b&quot; &lt;c&gt;"'
restore_demo

echo "The IDE's field form offers the items and their settings"
http_get "${IDE_FORM}?pageParams=id:0,regionId:-30210"
for item in "-65|Date" "-66|Date and Time" "-67|Checkbox" "-68|Radio Group" "-69|Display Only" "-70|Display Only, Submitted" \
            "-71|Password" "-72|Email" "-73|URL" "-74|Decimal Number"; do
  assert_contains "template ${item#*|}" "<option  value=\"${item%%|*}\">Input Item - ${item#*|}</option>"
done
http_post_form "${IDE_FORM}" "__SUMMIT_FORM_ID__=form--24100" "id=0" "regionId=-30210" "name=zzverifyitem" "field_num=20" "template_id=-67" \
  "field_type_code=TEXT" "source_type_code=static" "default_source_type_code=none" "default_source=" "${NO_EXTRAS[@]}" \
  "help_text=5 < 6" "placeholder=" "max_length=" "checked_value=open" "unchecked_value=shut" "Save=Save"
FIELD="$(sql "select id from field where name = 'zzverifyitem'")"
assert_sql "Save stores the settings" "5 < 6|true|true|open|shut" \
  "select help_text || '|' || (placeholder is null) || '|' || (max_length is null) || '|' || checked_value || '|' || unchecked_value from field where id = ${FIELD:-0}" 
http_get "${REDIRECT_URL#${SUMMIT_URL}}"
assert_contains "edit form shows them" 'name="checked_value" id="-30103" value="open"'
http_get "${FORM}?pageParams=id:0"
assert_contains "the new checkbox is on the form" "name=\"zzverifyitem\" id=\"${FIELD}\" value=\"open\"  aria-describedby=\"${FIELD}-help\" /><input type=\"hidden\" name=\"zzverifyitem\" value=\"shut\" /><div class=\"field-help\" id=\"${FIELD}-help\">5 &lt; 6</div>"
http_get "${IDE_FORM}?id=${FIELD}"
http_post_form "${IDE_FORM}" "__SUMMIT_FORM_ID__=form--24100" "id=${FIELD}" "regionId=-30210" "name=zzverifyitem" "field_num=20" "template_id=-61" \
  "field_type_code=TEXT" "source_type_code=static" "default_source_type_code=none" "default_source=" "${NO_EXTRAS[@]}" \
  "help_text=" "placeholder=here" "max_length=7" "checked_value=" "unchecked_value=" "Update=Update"
assert_sql "Update changes them" "true|here|7|true" \
  "select (help_text is null) || '|' || placeholder || '|' || max_length || '|' || (checked_value is null) from field where id = ${FIELD:-0}"

echo "Drop-downs and radio groups made in the IDE"
item() { # <button> <item type> <data type> <name=value>...
  local -A v=([id]="${FIELD}" [regionId]=-30210 [name]=zzverifyitem [field_num]=20 [template_id]="$2" [field_type_code]="$3" [source_type_code]=static
    [source]="" [default_source_type_code]=none [default_source]="" [label]="" [label_type_code]=LEFT_OPT [condition_type]=none [condition_source]=""
    [help_text]="" [placeholder]="" [max_length]="" [checked_value]="" [unchecked_value]="")
  local kv button="$1" args=(); shift 3
  for kv in "$@"; do v["${kv%%=*}"]="${kv#*=}"; done
  for kv in "${!v[@]}"; do args+=("${kv}=${v[$kv]}"); done
  http_post_form_body "${IDE_FORM}" "__SUMMIT_FORM_ID__=form--24100" "${args[@]}" "${button}=${button}"
}
OPTIONS="source=select 1, 'One' union all select 2, 'Two' order by 1"
item Update -63 DROPDOWN "${OPTIONS}" "default_source=2"
http_get "${FORM}?pageParams=id:0"
assert_contains "drop-down with a static default" '<option  value="1">One</option><option selected="selected" value="2">Two</option>'
http_get "${FORM}?id=0&zzverifyitem=1.00"
assert_contains "decimal selects its option" '<option selected="selected" value="1">One</option><option  value="2">Two</option></select>'
item Update -68 TEXT "${OPTIONS}" "default_source_type_code=dml_selcel" "default_source=select 1"
http_get "${FORM}?pageParams=id:0"
assert_contains "radio group with a queried default" 'name="zzverifyitem" checked="checked" value="1" /> One'

assert_sql "with the data type for it" "DROPDOWN" "select field_type_code from field where id = ${FIELD:-0}"

echo "The IDE refuses what cannot work"
item Update -63 DROPDOWN
assert_contains "drop-down without options" 'Options or Value Source is required.'
item Update -63 DROPDOWN "source=select 1"
assert_contains "options without a text to show" 'two columns'
for t in -65 -66 -71 -72 -73; do
  item Update ${t} NUMBER
  assert_contains "item type ${t} as a number" 'needs the Data Type &quot;Text Field&quot;'
  assert_contains "the data type is marked" 'name="field_type_code" id="-24105" aria-invalid="true"'
done
item Update -67 NUMBER
assert_contains "checkbox with Y and N as a number" 'needs numbers as Checked Value'
item Update -67 TEXT "checked_value=N"
assert_contains "checkbox with one value" 'must differ'
item Update -61 TEXT "max_length=0"
assert_contains "maximum length" 'Maximum Length must be from 1'
item Update -67 NUMBER "checked_value=1" "unchecked_value=0"
assert_sql "a checkbox with numbers is fine" "NUMBER|1" "select field_type_code, checked_value from field where id = ${FIELD:-0}"

verify_summary
