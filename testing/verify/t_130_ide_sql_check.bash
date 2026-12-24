#!/bin/bash
# Verifies the SQL check of the IDE forms (summit_ide_sql_error and friends in
# summitdev/summitdev-20261224-ide-p8-1-functions.sql): it finds errors, and never executes
# the statement. Also how a condition is composed from and split into its form inputs,
# and the check in the region form.

source "$(dirname "$0")/verify-lib.bash"
require_app

cleanup() {
  sql "drop table if exists zz_sqlcheck;
       drop sequence if exists zz_sqlcheck_seq;
       update source set source = 'select 1 as id' where source like 'select%zz_%sqlcheck%';
       delete from region_source where region_id in (select id from region where name like 'ZZ Check%');
       delete from page_region where region_id in (select id from region where name like 'ZZ Check%');
       delete from region where name like 'ZZ Check%';
       delete from application_page where page_id in (select id from page where name like 'ZZ Check%');
       delete from page where name like 'ZZ Check%'" > /dev/null
}
cleanup 2> /dev/null
trap 'cleanup 2> /dev/null; rm -f "${_COOKIE_JAR}"' EXIT
sql "create table zz_sqlcheck (id bigint, name text, born date, tags jsonb, nums int[]); insert into zz_sqlcheck values (1, 'a'); create sequence zz_sqlcheck_seq" > /dev/null

check() { # <description> <kind> <sql> <expected start of the error, empty if it is fine> [number binds] [text binds]
  local actual
  actual="$(sql "select coalesce(left(summit_ide_sql_error(\$q\$$3\$q\$, '$2'${5:+, $5}${6:+, $6}), ${#4} + 1), '')")"
  if [ -n "$4" ]; then actual="${actual:0:${#4}}"; fi
  assert_eq "$1" "$4" "${actual}"
}

echo "Finds errors"
check "valid query" dml_selrow "select id, name from zz_sqlcheck where CAST(id as VARCHAR) = :id" ""
check "syntax error" dml_selrow "selct 1" 'Syntax error at or near "selct"'
check "unknown table" dml_selrow "select 1 from zz_nope" 'Relation "zz_nope" does not exist'
check "unknown column" dml_modify "update zz_sqlcheck set nope = :x" 'Column "nope" of relation "zz_sqlcheck" does not exist'
check "text bind compared with a number" dml_selrow "select 1 from zz_sqlcheck where id = :id" 'Operator does not exist: bigint = character varying. :id is text, like all values of a page here. Compare a number or date with CAST(column as VARCHAR) = :id'
check "number bind compared with a number" dml_report "select 1 from zz_sqlcheck where id = :id" "" "'{id}'"
check "bind of unknown type" dml_report "select 1 from zz_sqlcheck where id = :id" "" "'{}'" "'{other}'"
check "binds in literals, comments and casts are left alone" dml_selrow "select ':no', id::text, 'it''s' from zz_sqlcheck -- :no ' 
 where name = NULLIF(:x, '') /* ' :no */" ""
check "query where data should change" dml_modify "select 1" 'This statement returns rows'
check "change where a query is needed" dml_selcel "delete from zz_sqlcheck" 'This statement returns no rows'
check "change that returns a value" dml_selcel "with d as (delete from zz_sqlcheck returning id) select id from d" ""
check "message of a query with a trailing semicolon" dml_selrow "select 1;" ""

echo "Says what to do, and for which bind"
check "text stored as a number" dml_modify "update zz_sqlcheck set name = :name, id = :price" \
  'Column "id" is of type bigint but expression is of type character varying. :price is text. Write CAST(NULLIF(:price, '"''"') as BIGINT)'
check "text stored as a date" dml_modify "insert into zz_sqlcheck (id, name, born) values (1, :name, :born)" \
  'Column "born" is of type date but expression is of type character varying. :born is text. Write CAST(NULLIF(:born, '"''"') as DATE)'
check "that advice" dml_modify "insert into zz_sqlcheck (id, born) values (CAST(NULLIF(:price, '') as BIGINT), CAST(NULLIF(:born, '') as DATE))" ""
check "coalesce" dml_selrow "select coalesce(:x, id), :y from zz_sqlcheck" 'COALESCE types character varying and bigint cannot be matched. :x is text. Write CAST(NULLIF(:x, '"''"') as BIGINT)'
check "limit" dml_selrow "select id from zz_sqlcheck where name = :name limit :n" 'Argument of LIMIT must be type bigint, not type character varying. :n is text. Write CAST(NULLIF(:n, '"''"') as BIGINT)'
check "function" dml_selrow "select round(:x)" 'Function round(character varying) does not exist. :x is text. If the function needs a number'
check "field that is not a number, in a region" dml_report "select 1 from zz_sqlcheck where id = :id" \
  'Operator does not exist: bigint = character varying. :id is text. If it is a number, give the field id the data type Number' "'{}'" "'{id}', true"
check "a column that is neither a number nor text" dml_report "select 1 from zz_sqlcheck where born = :born" \
  'Operator does not exist: date = character varying. :born is text, unlike the column. Compare CAST(column as VARCHAR) = :born.' "'{}'" "'{born}', true"
check "number field compared with text" dml_report "select 1 from zz_sqlcheck where name = :id" 'Operator does not exist: text = numeric. :id is a number, because its field' "'{id}'"
check "misplaced bind" dml_selrow "select id from zz_sqlcheck order :x" 'Syntax error at or near ":x".'
check "jsonb operator" dml_selrow "select 1 from zz_sqlcheck where tags ? 'a'" 'The operators ?, ?| and ?& cannot be used here'
check "question marks in text" dml_selrow "select 'why?' as \"what?\" /* ? */ -- ?" ""
check "jsonb function" dml_selrow "select 1 from zz_sqlcheck where jsonb_exists(tags, :key)" ""
check "array slice" dml_selrow "select nums[1:3] from zz_sqlcheck" ':3 is taken for the value of a field. In an array slice, put a space after the colon: [1 : 3].'
check "array slice, as advised" dml_selrow "select nums[1 : 3] from zz_sqlcheck" ""

echo "Never executes"
for attack in \
  "delete from zz_sqlcheck" "drop table zz_sqlcheck" "truncate zz_sqlcheck" \
  "select 1; delete from zz_sqlcheck" "select 1; drop table zz_sqlcheck; commit" \
  "with d as (delete from zz_sqlcheck returning id) select id from d" \
  "explain analyze delete from zz_sqlcheck" "analyze delete from zz_sqlcheck" "(analyze) delete from zz_sqlcheck" \
  "do \$x\$ begin delete from zz_sqlcheck; end \$x\$" \
  "' ; drop table zz_sqlcheck; --" "\\' ; drop table zz_sqlcheck; --" "\$\$; drop table zz_sqlcheck; --" \
  "\$fn\$ language sql; drop table zz_sqlcheck; create function x() returns void as \$fn\$" \
  "select nextval('zz_sqlcheck_seq'), pg_notify('a', 'b')" "commit; drop table zz_sqlcheck"; do
  sql "select summit_ide_sql_error(\$q\$${attack}\$q\$, 'dml_modify'), summit_ide_sql_error(\$q\$${attack}\$q\$, 'dml_selcel')" > /dev/null
  assert_sql "not executed: ${attack:0:60}" "1|f" "select (select count(*) from zz_sqlcheck), (select is_called from zz_sqlcheck_seq)"
done
assert_sql "leaves no function behind" "0" "select count(*) from pg_proc where pronamespace::regnamespace::text like 'pg_temp%'"

echo "Conditions: form inputs -> query -> form inputs"
round_trip() { # <buttons array> <type> <sql>
  assert_sql "round trip: $1 $2" "$4" \
    "select concat_ws('|', p.buttons, p.type, p.sql) from summit_ide_condition('$1', '$2', \$q\$$3\$q\$) c, summit_ide_condition_parts(c.type, c.sql) p"
}
round_trip "{Save}" none "" "Save|none"
round_trip "{Save,Bob''s}" none "" "Save, Bob's|none"
round_trip "{Save,Update}" EXISTS "select 1 from t where a in ('x') -- y" "Save, Update|EXISTS|select 1 from t where a in ('x') -- y"
round_trip "{Save}" NOTEXISTS "select 1;" "Save|NOTEXISTS|select 1"
round_trip "{Save}" TEXT_TRUE "select 'true'" "Save|TEXT_TRUE|select 'true'"
round_trip "{}" NOTEXISTS "select 1" "NOTEXISTS|select 1"
assert_sql "hand-written button condition is recognised" "Save" "select buttons from summit_ide_condition_parts('TEXT_TRUE', 'select ''true'' where :REQUEST = ''Save''')"
assert_sql "anything else is shown as it is" "t" "select buttons is null and type = 'TEXT_TRUE' and sql like '% or 1=1' from summit_ide_condition_parts('TEXT_TRUE', 'select ''true'' where :REQUEST = ''Save'' or 1=1')"

echo "Region form"
sql "with p as (insert into page (id, template_id, name) values (nextval('page_seq'), -100, 'ZZ Check') returning id) insert into application_page (id, application_id, page_id, page_num) select nextval('application_page_seq'), -20000, id, 999130 from p" > /dev/null
PAGE_ID="$(sql "select id from page where name = 'ZZ Check'")"
FORM="/run/-20000/-23100"
post_region() { # <id> <sql> <button>
  http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--23100" "id=$1" "pageId=${PAGE_ID}" "name=ZZ Check region" "region_num=1" "template_id=-200" \
    "code_region_position=body1" "width=full" "content=" "chart_type=bar" "condition_type=none" "condition_source=" "code_region_type=Report" "source_type_code=dml_report" "source=$2" "$3=$3"
}
region_sql() { sql "select s.source from region r join region_source rs on rs.region_id = r.id join source s on s.id = rs.source_id where r.name = 'ZZ Check region'"; }
http_get "${FORM}?pageParams=id:0,pageId:${PAGE_ID}"
assert_contains "help explains the id column" 'the query must have the key of the row with the alias _id'
post_region 0 "select id from zz_later_sqlcheck" Save
assert_contains "error of Postgres is shown" 'Region Source: Relation &quot;zz_later_sqlcheck&quot; does not exist.'
assert_contains "the way out is shown" 'Save without checking&quot; if it is meant to work later'
assert_contains "the query is still there" 'select id from zz_later_sqlcheck</textarea>'
assert_eq "nothing was saved" "" "$(region_sql)"
post_region 0 "select id from zz_later_sqlcheck" "Save without checking"
assert_eq "saved on request" "select id from zz_later_sqlcheck" "$(region_sql)"
REGION_ID="$(sql "select id from region where name = 'ZZ Check region'")"
post_region "${REGION_ID}" "drop table zz_sqlcheck" Update
assert_contains "not a query" 'This statement returns no rows'
post_region "${REGION_ID}" "select id from zz_sqlcheck" Update
assert_eq "updated" "select id from zz_sqlcheck" "$(region_sql)"
post_region "${REGION_ID}" "select id from zz_later_sqlcheck" "Save without checking"
assert_eq "updated without checking, not created again" "select id from zz_later_sqlcheck" "$(region_sql)"
assert_sql "the table is still there" "1" "select count(*) from zz_sqlcheck"

verify_summary
