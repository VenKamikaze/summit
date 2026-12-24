#!/bin/bash
# Verifies the list of tables (page -31200) and the page of one table (-31300): its
# columns, creating pages for it, and adding a column.
# Built by summitdev/summitdev-20261224-ide-p11-tables.sql

source "$(dirname "$0")/verify-lib.bash"
require_app

LIST="/run/-20000/-31200"
TABLE="/run/-20000/-31300"
cleanup() {
  sql "drop view if exists zz_tab_view; drop table if exists zz_tab_list, \"ZZ Tab Odd\"; drop type if exists zz_tab_list_size" > /dev/null 2>&1
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
sql "create table zz_tab_list (id serial primary key, name varchar(20) not null, notes text, parent int references zz_tab_list(id));
     comment on column zz_tab_list.notes is 'What to know';
     insert into zz_tab_list (name) values ('a'), ('b');
     create view zz_tab_view as select * from zz_tab_list;
     create table \"ZZ Tab Odd\" (\"a b\" int)" > /dev/null
OID="$(sql "select 'zz_tab_list'::regclass::oid")"

echo "List"
http_get "${LIST}"
assert_http_ok "GET Tables"
assert_contains "Create Table button" "location.href='/run/-20000/-31000';"
assert_contains "From a Spreadsheet button" "location.href='/run/-20000/-31100';"
assert_contains "rows link to the table" 'value="/run/-20000/-31300?table="'
http_get "/api/filter/json/-31200?rows=0"
row() { jq -r --arg t "$1" '.body[] | select(.cells[1].value == $t) | [.cells[1:][].value] | join("|")' <<< "${RESPONSE_BODY}"; }
assert_eq "a table with its size" "zz_tab_list|Table|4|2|id" "$(row zz_tab_list)"
assert_eq "a view" "zz_tab_view|View|4|2|" "$(row zz_tab_view)"
assert_eq "a name that needs quotes" '"ZZ Tab Odd"|Table|1|0|' "$(row '"ZZ Tab Odd"')"
assert_eq "none of Summit's own tables" "" "$(row page)$(row summit_ide_draft)$(row spring_session)$(row application_user)$(row application_user_role)"

echo "One table"
http_get "${TABLE}?table=$(sql "select 'application_user'::regclass::oid")"
assert_contains "not one with the users of applications" "Table not found"
http_get "${TABLE}?table=${OID}"
assert_http_ok "GET Table"
assert_contains "named in the breadcrumb" 'zz_tab_list</'
assert_contains "Create Report and Form opens the wizard" 'name="Create Report and Form"'
assert_not_contains "nothing to add yet" 'name="Add Column"'
http_get "/api/filter/json/-31300?table=${OID}"
assert_json "columns in words" '[.body[] | [.cells[].value] | join("|")] | join(",")' \
  "id|whole number|Yes|nextval('zz_tab_list_id_seq'::regclass)||,name|text(20)|Yes|||,notes|long text||||What to know,parent|whole number|||zz_tab_list|"
http_get "${TABLE}?table=1"
assert_contains "an unknown table" 'Table not found'
assert_not_contains "has no wizard" 'name="Create Report and Form"'

echo "Add a column"
column() { # <button> <table> <column> <shown>
  http_post_form "${TABLE}" "__SUMMIT_FORM_ID__=form--31310" "table=$2" "column=$3" "shown=$4" "result=" "$1=$1"
}
column_error() { # <description> <message> <table> <column>
  http_post_form_body "${TABLE}" "__SUMMIT_FORM_ID__=form--31310" "table=$3" "column=$4" "shown=" "result=" "Review=Review"
  assert_contains "$1" "$2"
}
column Review "${OID}" "Price € number(10,2) default 1" ""
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "Review shows the statement" "alter table zz_tab_list add column price numeric(10,2) default 1.00;"
assert_contains "the text it is for" 'name="shown" id="-31311" value="Price &euro; number(10,2) default 1"'
column "Add Column" "${OID}" "Price € number(10,2) default 2" "Price € number(10,2) default 1"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "an edit is reviewed first" "default 2.00;"
assert_sql "nothing was added" "4" "select count(*) from pg_attribute where attrelid = ${OID} and attnum > 0"
column "Add Column" "${OID}" "Price € number(10,2) default 2" "Price € number(10,2) default 2"
assert_eq "Add Column returns to the table" "${SUMMIT_URL}${TABLE}?table=${OID}" "${REDIRECT_URL}"
http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"
assert_contains "success message" '<div class="summit-success">Column added.'
assert_sql "existing rows have the default" "2.00,2.00|Label: Price €" "select string_agg(price::text, ','), col_description(${OID}, 5) from zz_tab_list"
column "Add Column" "${OID}" "size one of: S, M" "size one of: S, M"
assert_sql "choices get their type" "zz_tab_list_size" "select format_type(atttypid, null) from pg_attribute where attrelid = ${OID} and attname = 'size'"
column "Add Column" "$(sql "select '\"ZZ Tab Odd\"'::regclass::oid")" "x whole number" "x whole number"
assert_sql "in a table with a quoted name" "1" "select count(*) from information_schema.columns where table_name = 'ZZ Tab Odd' and column_name = 'x'"

column_error "blank"               "Describe the new column first" "${OID}" ""
column_error "no type"             "Line 1: no type recognised" "${OID}" "x nothing"
column_error "exists"              "The table already has a column &quot;name&quot;." "${OID}" "Name text"
column_error "required, no value for the rows there are" "Give it a default" "${OID}" "x text required"
column_error "unique with a default" "Leave out the default." "${OID}" "x text unique default a"
column_error "a view"              "is not a table but a view" "$(sql "select 'zz_tab_view'::regclass::oid")" "x text"
column_error "Summit's own table"  "This table does not exist" "$(sql "select 'page'::regclass::oid")" "x text"
column_error "SQL in the name"     "alter" "${OID}" 'x"; drop table zz_tab_list; -- alter'
assert_sql "the table is still there" "2" "select count(*) from zz_tab_list"

verify_summary
