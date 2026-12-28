#!/bin/bash
# Verifies the "new application from a table" path of the IDE: quick start
# (page -26200) -> wizard (-26000) -> result page (-26100) -> the generated
# report and form, used end to end. Built by
# summitdev/summitdev-20261224-ide-p7-wizard.sql

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/wizard-lib.bash"
require_app

APP="ZZ Verify Wizard"
QUICK="/run/-20000/-26200"

cleanup() {
  delete_applications "${APP}"
  sql "drop table if exists zz_wiz_order, zz_wiz_customer, zz_wiz_link" > /dev/null 2>&1
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
ROWS_BEFORE="$(metadata_rows)"

sql "create table zz_wiz_customer (id serial primary key, name varchar(60) not null, email text unique, notes text,
       active boolean not null default true, credit numeric(8,2), born date, seen timestamp);
     create table zz_wiz_order (id bigint generated always as identity primary key,
       customer_id int not null references zz_wiz_customer(id), qty int);
     comment on column zz_wiz_customer.credit is 'In <euros>.';
     create table zz_wiz_link (a int, b int, note text, primary key (a, b));" > /dev/null

echo "Entry points"
http_get "/run/-20000/-21000"
assert_contains "applications list has a Create Application button" "location.href='/run/-20000/-26200';"
http_get "/run/-20000/-20002?applicationId=-10000"
assert_contains "pages report has a Create from Table button" \
  "location.href='/run/-20000/-26000?applicationId=' + document.getElementById('-20002').value;"
http_get "/run/-20000/-21100?pageParams=id:-10000"
assert_contains "application form has a Create from Table button" \
  "location.href='/run/-20000/-26000?applicationId=' + document.getElementById('-21100').value;"
http_get "/run/-20000/-21100?pageParams=id:0"
assert_not_contains "but not for an application that does not exist yet" 'name="Create from Table"'

echo "Quick start: an application from just a name"
http_get "${QUICK}"
assert_http_ok "GET quick start"
http_post_form_body "${QUICK}" "__SUMMIT_FORM_ID__=form--26200" "id=" "name= " "Create Empty=Create Empty"
assert_contains "a name is required" '<div class="summit-error">Application Name is required.</div>'
http_post_form "${QUICK}" "__SUMMIT_FORM_ID__=form--26200" "id=" "name=${APP} Empty" "Create Empty=Create Empty"
assert_eq "Create Empty lands on the application form" \
  "${SUMMIT_URL}/run/-20000/-21100?id=$(sql "select id from application where name = '${APP} Empty'")" "${REDIRECT_URL}"
follow_redirect
http_post_form "${QUICK}" "__SUMMIT_FORM_ID__=form--26200" "id=" "name=${APP}" "Create and Choose a Table=Create and Choose a Table"
APP_ID="$(sql "select id from application where name = '${APP}'")"
assert_eq "Create and Choose a Table lands on the wizard" "${SUMMIT_URL}${WIZARD}?applicationId=${APP_ID}" "${REDIRECT_URL}"
assert_sql "application numbers are generated from 100 upwards" "t|1" \
  "select b.application_num >= 100, b.application_num - a.application_num from application a, application b where a.name = '${APP} Empty' and b.name = '${APP}'"
follow_redirect
assert_contains "success message shown" '<div class="summit-success">Application created.</div>'

echo "Wizard form"
assert_contains "the new application is preselected" "<option selected=\"selected\" value=\"${APP_ID}\">"
assert_contains "user tables are offered" '<option  value="zz_wiz_customer">zz_wiz_customer</option>'
assert_contains "tables without a usable key are marked" \
  '<option  value="zz_wiz_link">zz_wiz_link (no single-column primary key: report only)</option>'
assert_not_contains "Summit's own tables are not offered" 'value="page_region"'
assert_not_contains "session tables are not offered" 'value="spring_session"'

wizard_error() { # <description> <message> <applicationId> <table> <what> [page name]
  http_post_form_body "${WIZARD}" "__SUMMIT_FORM_ID__=form--26000" "result=" \
    "applicationId=$3" "table_name=$4" "create_what=$5" "page_name=${6:-}" "Generate=Generate"
  assert_contains "$1" "<div class=\"summit-error\">$2"
}
wizard_error "application required"  "Choose the application" "" zz_wiz_customer both
wizard_error "unknown application"   "This application does not exist." 987654321 zz_wiz_customer both
wizard_error "table required"        "Choose a table." "${APP_ID}" "" both
wizard_error "unknown table"         "This table does not exist" "${APP_ID}" "zz_nope; drop table zz_wiz_link" both
wizard_error "Summit's own tables are refused" "This table does not exist" "${APP_ID}" application both
wizard_error "form needs a key"      "This table has no single-column primary key" "${APP_ID}" zz_wiz_link form
assert_contains "choices survive a validation error" '<option selected="selected" value="zz_wiz_link">'
wizard_error "unknown choice"        "Choose what to create." "${APP_ID}" zz_wiz_customer everything
wizard_error "page name too long"    "Page Name can be at most 180 characters." "${APP_ID}" zz_wiz_customer both "$(printf 'x%.0s' {1..181})"
assert_sql "nothing was generated by any of these" "0" "select count(*) from application_page where application_id = ${APP_ID}"

echo "Generate a report and a form"
generate_pages "${APP_ID}" zz_wiz_customer both "Customers"
assert_http_ok "result page"
assert_contains "success message" '<div class="summit-success">Pages created.'
assert_contains "Run Report button" 'name="Run Report"'
assert_contains "Run Form button" 'name="Run Form"'
http_get "/api/filter/json/-26100?applicationId=${APP_ID}&report_page=${REPORT_ID}&form_page=${FORM_ID}"
assert_json "result page lists both pages with their numbers" '[.body[] | .cells[1].value + "|" + .cells[2].value] | join(",")' \
  "Customers|1,Customers - Create / Edit|2"
REPORT="/run/${APP_ID}/${REPORT_ID}"; FORM="/run/${APP_ID}/${FORM_ID}"
R_REGION="$(region_of "${REPORT_ID}")"; F_REGION="$(region_of "${FORM_ID}")"

echo "Generated report"
http_get "${REPORT}"
assert_http_ok "GET report"
assert_contains "rows link to the form" "id=\"region-${R_REGION}-sprt-link\" value=\"${FORM}?id=\""
assert_contains "Create button opens an empty form" "location.href='${FORM}?id=';"

echo "Generated form, create mode"
http_get "${FORM}?id="
assert_http_ok "GET empty form"
assert_contains "Save shown" 'name="Save"'
assert_not_contains "Update hidden" 'name="Update"'
assert_not_contains "Delete hidden" 'name="Delete"'
assert_contains "Cancel returns to the report" "location.href='${REPORT}';"
assert_contains "required column has a mandatory label" '>Name</label>'
assert_sql "label types follow the not-null constraints, except for a checkbox" "active:LEFT_OPT,born:LEFT_OPT,credit:LEFT_OPT,email:LEFT_OPT,name:LEFT_MAND,notes:LEFT_OPT,seen:LEFT_OPT" \
  "select string_agg(f.name || ':' || l.label_type_code, ',' order by f.name) from region_field rf join field f on f.id = rf.field_id join field_label fl on fl.field_id = f.id join label l on l.id = fl.label_id where rf.region_id = ${F_REGION}"
assert_contains "column default preselected, in a checkbox" 'value="true" checked="checked"'
assert_sql "input items follow the types and names of the columns" "active:-67,born:-65,credit:-74,email:-72,name:-61,notes:-64,seen:-66" \
  "select string_agg(f.name || ':' || f.template_id, ',' order by f.name) from region_field rf join field f on f.id = rf.field_id join field_label fl on fl.field_id = f.id where rf.region_id = ${F_REGION}"
assert_contains "a comment on a column is the help text" '>In &lt;euros&gt;.</div>'
assert_contains "typing stops at the length of the column" 'maxlength="60"'
assert_contains "text column without a length is a textarea" '<textarea name="notes"'

post_customer() { # <button> <id> <name> <email> <credit> <born> <seen> [active]
  http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form-${F_REGION}" "id=$2" "name=$3" "email=$4" "notes=line 1
it's :name" "active=${8-true}" "credit=$5" "born=$6" "seen=$7" "$1=$1"
}

echo "Validation failures"
post_customer Save "" "" "a@x" "12.345.6" "2026-02-30" "yesterday-ish" ""
assert_eq "re-rendered in place" "200" "${RESPONSE_CODE}"
for message in "Name is required." "Active is required." "Credit is not a valid number." \
  "Born is not a valid date (YYYY-MM-DD)." "Seen is not a valid date and time (YYYY-MM-DD HH:MM:SS)."; do
  assert_contains "${message}" "<div class=\"summit-error\">${message}</div>"
done
assert_contains "submitted value kept" 'value="2026-02-30"'
post_customer Save "" "Ann" "" "" "" "" "perhaps"
assert_contains "a checkbox value made by hand is checked" '<div class="summit-error">Active is not a valid'
post_customer Save "" "$(printf 'n%.0s' {1..61})" "" "1234567.89" "" ""
assert_contains "length checked" '<div class="summit-error">Name can be at most 60 characters.</div>'
assert_contains "number range checked" '<div class="summit-error">Credit is not a valid number.</div>'
assert_sql "nothing was stored" "0" "select count(*) from zz_wiz_customer"

echo "Create"
post_customer Save "" "Ann O'Neil <b>" "ann@example.com" "12.50" "2001-02-03" "2026-01-02 03:04:05.123456"
assert_eq "Save redirects" "302" "${RESPONSE_CODE}"
ID="$(sql "select id from zz_wiz_customer")"
assert_sql "row stored with every value" "Ann O'Neil <b>|ann@example.com|t|t|12.50|2001-02-03|2026-01-02 03:04:05.123456" \
  "select name, email, notes like 'line 1%it''s :name', active, credit, born, seen from zz_wiz_customer"
http_get "${FORM}?id=${ID}"
assert_contains "lands with a success message" '<div class="summit-success">Record created.</div>'
assert_contains "text populated and escaped" 'value="Ann O'"'"'Neil &lt;b&gt;"'
assert_contains "timestamp populated without losing precision" 'value="2026-01-02 03:04:05.123456"'
assert_contains "Update shown" 'name="Update"'
assert_contains "Delete shown" 'name="Delete"'
assert_not_contains "Save hidden" 'name="Save"'
http_get_region_json "${R_REGION}"
assert_json "report: key first, for row links only" '.header.cells[0].value + " " + (.columnInfo[0].hidden | tostring)' "_id true"
assert_json "report: readable headings" '[.header.cells[1:][].value] | join(",")' "Name,Email,Notes,Active,Credit,Born,Seen"
assert_json "report: row values" '[.body[0].cells[] | .value] | [.[0], .[1], .[4], .[5], .[6], .[7]] | join("|")' \
  "${ID}|Ann O'Neil <b>|Yes|12.50|2001-02-03|2026-01-02 03:04:05"

echo "Unique key"
post_customer Save "" "Bob" "ann@example.com" "" "" ""
assert_contains "duplicate refused with a message" '<div class="summit-error">A record with this Email already exists.</div>'

echo "Edit, and clear nullable values"
post_customer Update "${ID}" "Ann" "" " " "" "" "false"
assert_eq "Update redirects" "302" "${RESPONSE_CODE}"
assert_sql "row updated, blank values stored as null" "Ann|t|t|t|t|f" \
  "select name, email is null, credit is null, born is null, seen is null, active from zz_wiz_customer where id = ${ID}"
http_get "${REPORT}"
assert_contains "Update returns to the report with a message" '<div class="summit-success">Record updated.</div>'

echo "Child table: foreign key as a dropdown"
generate_pages "${APP_ID}" zz_wiz_order both
O_FORM="/run/${APP_ID}/${FORM_ID}"; O_REGION="$(region_of "${FORM_ID}")"; O_REPORT_REGION="$(region_of "${REPORT_ID}")"
assert_sql "page name defaults to the table name, page numbers continue" "Zz Wiz Order|3" \
  "select p.name, ap.page_num from page p join application_page ap on ap.page_id = p.id where p.id = ${REPORT_ID}"
http_get "${O_FORM}?id=&customer_id=${ID}"
assert_contains "options show the name; a page parameter preselects" \
  "<option  value=\"\">- Select -</option><option selected=\"selected\" value=\"${ID}\">Ann</option>"
http_post_form "${O_FORM}" "__SUMMIT_FORM_ID__=form-${O_REGION}" "id=" "customer_id=${ID}" "qty=3" "Save=Save"
follow_redirect
assert_sql "order stored" "${ID}|3" "select customer_id, qty from zz_wiz_order"
http_get_region_json "${O_REPORT_REGION}"
assert_json "report shows the referenced row's name" '[.header.cells[1].value, .body[0].cells[1].value] | join("|")' "Customer|Ann"
http_get "${FORM}?id=${ID}"
assert_not_contains "Delete hidden while another table refers to the row" 'name="Delete"'

echo "Delete"
http_post_form "${O_FORM}" "__SUMMIT_FORM_ID__=form-${O_REGION}" "id=$(sql "select id from zz_wiz_order")" "customer_id=${ID}" "qty=3" "Delete=Delete"
follow_redirect
assert_contains "Delete returns to the report with a message" '<div class="summit-success">Record deleted.</div>'
http_get "${FORM}?id=${ID}"
assert_contains "Delete shown again" 'name="Delete"'
post_customer Delete "${ID}" "" "" "" "" ""
assert_eq "Delete skips the validations" "302" "${RESPONSE_CODE}"
assert_sql "row deleted" "0" "select count(*) from zz_wiz_customer"

echo "Report only"
generate_pages "${APP_ID}" zz_wiz_link report
assert_not_contains "no Run Form button without a form" 'name="Run Form"'
sql "insert into zz_wiz_link values (1, 2, 'x')" > /dev/null
http_get "/run/${APP_ID}/${REPORT_ID}"
assert_http_ok "GET report on a table without a single-column key"
assert_not_contains "no Create button" 'name="Create"'
assert_not_contains "no row links" "sprt-link\" value"
http_get_region_json "$(region_of "${REPORT_ID}")"
assert_json "all columns listed" '[.header.cells[].value] | join(",")' "A,B,Note"

echo "Form only"
generate_pages "${APP_ID}" zz_wiz_customer form
assert_not_contains "no Run Report button without a report" 'name="Run Report"'
FORM="/run/${APP_ID}/${FORM_ID}"; F_REGION="$(region_of "${FORM_ID}")"
http_get "${FORM}?id="
assert_not_contains "no Cancel button without a report" 'name="Cancel"'
post_customer Save "" "Cy" "" "" "" ""
ID="$(sql "select id from zz_wiz_customer")"
http_get "${FORM}?id=${ID}"
http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form-${F_REGION}" "id=${ID}" "name=Cyd" "email=" "notes=" "active=true" "credit=" "born=" "seen=" "Update=Update"
assert_eq "Update stays on the record" "${SUMMIT_URL}${FORM}?id=${ID}" "${REDIRECT_URL}"
follow_redirect
http_post_form "${FORM}" "__SUMMIT_FORM_ID__=form-${F_REGION}" "id=${ID}" "name=Cyd" "email=" "notes=" "active=true" "credit=" "born=" "seen=" "Delete=Delete"
assert_eq "Delete leaves an empty form" "${SUMMIT_URL}${FORM}?id=" "${REDIRECT_URL}"
follow_redirect
assert_http_ok "GET the empty form"

echo "The generated pages are ordinary metadata: edit them with the other IDE forms"
http_get_region_json "-23000" "pageId:${FORM_ID}"
assert_json "regions report lists the form region" '.body[0].cells[0].value' "${F_REGION}"
NAME_FIELD="$(sql "select f.id from field f join region_field rf on rf.field_id = f.id where rf.region_id = ${F_REGION} and f.name = 'notes'")"
http_get "/run/-20000/-24100?pageParams=id:${NAME_FIELD}"
assert_http_ok "field form opens a generated field"
assert_contains "with its name" 'value="notes"'
R_SOURCE="$(sql "select s.source from region_source rs join source s on s.id = rs.source_id where rs.region_id = ${R_REGION}")"
http_get "/run/-20000/-23100?pageParams=id:${R_REGION}"
assert_http_ok "region form opens the generated report region"
http_post_form "/run/-20000/-23100" "__SUMMIT_FORM_ID__=form--23100" "id=${R_REGION}" "pageId=1" "name=Customers" "region_num=1" \
  "template_id=-200" "code_region_position=body1" "width=full" "content=" "chart_type=bar" "condition_type=none" "condition_source=" "code_region_type=Report" "source_type_code=dml_report" \
  "source=${R_SOURCE/ as \"Email\"/ as \"Mail\"}" "Update=Update"
assert_eq "region form saves it" "302" "${RESPONSE_CODE}"
follow_redirect
sql "insert into zz_wiz_customer (name) values ('Dee')" > /dev/null
http_get_region_json "${R_REGION}"
assert_json "the edited heading shows" '.header.cells[2].value' "Mail"

echo "Clean up"
cleanup
assert_sql "no metadata rows left behind" "${ROWS_BEFORE}" "select $(metadata_rows)"

verify_summary
