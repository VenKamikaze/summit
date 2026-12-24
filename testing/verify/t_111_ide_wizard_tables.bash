#!/bin/bash
# Verifies that the pages-from-a-table wizard copes with awkward tables: names
# that need quoting or collide with parameters Summit uses, keys that people
# type, generated keys of every kind, and less common column types.
# See t_110 for the wizard itself.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/wizard-lib.bash"
require_app

APP="ZZ Verify Wizard Tables"

cleanup() {
  delete_applications "${APP}"
  sql "set client_min_messages = warning;
       drop schema if exists zz_wiz cascade;
       drop table if exists zz_wiz_country, zz_wiz_seq, zz_wiz_uuid, zz_wiz_big, zz_wiz_only_key cascade;
       drop sequence if exists zz_wiz_seq_id_seq" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
ROWS_BEFORE="$(metadata_rows)"

sql "
  create schema zz_wiz;
  create type zz_wiz.\"Mood Type\" as enum ('happy', 'not so happy');
  create domain zz_wiz.percent as numeric(5,2) check (value between 0 and 100);
  create table zz_wiz.\"Order Items; drop\"\"x\" (
    \"Item No\" int primary key,
    id int, name varchar(20) not null, source text, \"order\" int, \"select\" text not null default '',
    \"Save\" varchar(10), request varchar(10), \"pageParams\" varchar(10), _csrf varchar(10),
    \"lineTotal\" double precision, \"2nd: note?\" varchar(30), \"a-b\" int, \"a b\" int,
    mood zz_wiz.\"Mood Type\", discount zz_wiz.percent, tags jsonb default '{\"a\": \":id\"}', codes text[],
    code uuid, at_time time, created_at timestamptz not null default now(), pic bytea,
    doubled int generated always as (\"order\" * 2) stored);
  create table zz_wiz_country (code varchar(5) primary key, title text not null,
    parent_code varchar(5) references zz_wiz_country(code));
  create table zz_wiz_seq (id int primary key, label varchar(300));
  create sequence zz_wiz_seq_id_seq start 41;
  create table zz_wiz_uuid (key uuid primary key default gen_random_uuid(), title text);
  create table zz_wiz_big (id int primary key, name text);
  insert into zz_wiz_big select n, 'big ' || n from generate_series(1, 1001) n;
  alter table zz_wiz_seq add big_id int references zz_wiz_big(id);
  create table zz_wiz_only_key (id serial primary key);
  insert into application (id, application_num, name)
  select summit_ide_next_id('application'), max(application_num) + 1, '${APP}' from application" > /dev/null
APP_ID="$(sql "select id from application where name = '${APP}'")"

echo "Building blocks"
assert_sql "labels from every naming style" "Order Date,Order Date,Order Date,Http2 Url,Unnamed" \
  "select string_agg(summit_ide_label(n), ',' order by o) from unnest(array['order_date', 'orderDate', ' Order  Date', 'http2_url', '***']) with ordinality x(n, o)"
assert_sql "summit_valid_input accepts what the type accepts" "true,true,false,false,true" \
  "select concat_ws(',', summit_valid_input('integer', '12'), summit_valid_input('integer', ' '), summit_valid_input('integer', '1.5'), summit_valid_input('numeric(4,2)', '100'), summit_valid_input('date', '2024-02-29'))"
_ERROR="$(sql "select summit_valid_input('int); drop table zz_wiz_big; --', '1')" 2>&1)"
assert_eq "summit_valid_input refuses anything but a type name" "1" "$(grep -c 'ERROR:  syntax error' <<< "${_ERROR}")"
_ERROR="$(sql "select summit_ide_generate_pages(${APP_ID}, 'pg_class; select 1', '', 'both')" 2>&1)"
assert_eq "the generator itself refuses unknown tables" "1" "$(grep -c 'Unknown table' <<< "${_ERROR}")"

# Usage: open_pages  - after generate_pages: sets REPORT, FORM and their region ids
open_pages() {
  REPORT="/run/${APP_ID}/${REPORT_ID}"; FORM="/run/${APP_ID}/${FORM_ID}"
  R_REGION="$(region_of "${REPORT_ID}")"; F_REGION="$(region_of "${FORM_ID}")"
}
post() { http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form-${F_REGION}" "$@"; }

echo "Quoted names, other schema, reserved column names, unusual types"
T='zz_wiz."Order Items; drop""x"'
generate_pages "${APP_ID}" "${T}" both "Items"
open_pages
assert_sql "colliding and unusual column names get their own field names" \
  "id,Item_No,id_value,name,source,order,select,Save_value,request_value,pageParams_value,_csrf_value,lineTotal,c_2nd__note_,a_b,a_b_2,mood,discount,tags,codes,code,at_time,created_at,Save,Update,Delete,Cancel" \
  "select string_agg(f.name, ',' order by rf.field_num) from region_field rf join field f on f.id = rf.field_id where rf.region_id = ${F_REGION}"
http_get "${FORM}?id="
assert_http_ok "GET empty form"
assert_contains "a typed integer key starts with the next number" 'value="1"'
ITEM=("Item_No=0" "id_value=7" "name=n" "source=select 1" "order=4" "select=" "Save_value=s" "request_value=r" "pageParams_value=p" "_csrf_value=c"
  "lineTotal=1.25" "c_2nd__note_=2nd" "a_b=1" "a_b_2=2" "mood=not so happy" "discount=99.5" 'tags={"b": 1}' "codes={x,y}"
  "code=" "at_time=10:20" "created_at=2026-01-02 03:04:05+00")
post "id=" "${ITEM[@]}" "Save=Save"
assert_eq "Save redirects" "302" "${RESPONSE_CODE}"
assert_sql "every column stored, key 0 included" "0|7|n|select 1|4||s|r|p|c|1.25|2nd|1|2|not so happy|99.50|{\"b\": 1}|{x,y}|t|10:20:00|t|8" \
  "select \"Item No\", id, name, source, \"order\", \"select\", \"Save\", request, \"pageParams\", _csrf, \"lineTotal\", \"2nd: note?\", \"a-b\", \"a b\", mood, discount, tags, codes, code is null, at_time, created_at = '2026-01-02 03:04:05+00', doubled from ${T}"
http_get "${FORM}?id=0"
assert_contains "the column named id does not shadow the key" 'name="id_value"'
assert_contains "enum value selected" '<option selected="selected" value="not so happy">not so happy</option>'
assert_contains "Update shown" 'name="Update"'
http_get "${FORM}?id="
assert_contains "the row with key 0 does not get in the way of creating one" 'name="Save"'
assert_contains "json default shown as is" '{&quot;a&quot;: &quot;:id&quot;}'
post "id=0" "${ITEM[@]/Item_No=0/Item_No=5}" "Update=Update"
assert_eq "Update redirects" "302" "${RESPONSE_CODE}"
assert_sql "a typed key can be changed" "5" "select string_agg(\"Item No\"::text, ',') from ${T}"
post "id=" "${ITEM[@]/Item_No=0/Item_No=5}" "Save=Save"
assert_contains "duplicate key refused" "A record with this Item No already exists."
ITEM[15]="discount=101"; ITEM[16]='tags={b}'; ITEM[17]="codes=x"; ITEM[18]="code=1"; ITEM[19]="at_time=25:00"
post "id=5" "${ITEM[@]/Item_No=0/Item_No=5}" "Update=Update"
for message in "Discount is not a valid" "Tags is not a valid jsonb value." "Codes is not a valid text[] value." "Code is not a valid uuid value." "At Time is not a valid"; do
  assert_contains "${message}" "<div class=\"summit-error\">${message}"
done
http_get "${REPORT}"
assert_contains "Create leaves a typed key blank" "location.href='${FORM}?id=';"
http_get_region_json "${R_REGION}"
assert_json "report shows readable, unique headings and the computed column" '[.header.cells[].value] | join(",")' \
  "id,Id,Name,Source,Order,Select,Save,Request,Page Params,Csrf,Line Total,2nd Note,A B,A B 2,Mood,Discount,Tags,Codes,Code,At Time,Created At,Doubled"

echo "Text key with a self reference"
generate_pages "${APP_ID}" zz_wiz_country both
open_pages
http_get "${FORM}?id="
assert_contains "key is a required, visible field" 'name="code"'
assert_contains "optional reference offers none" '<option  value="">- None -</option></select>'
post "id=" "code=a,&%" "title=World" "parent_code=" "Save=Save"
assert_sql "stored" "a,&%|t" "select code, parent_code is null from zz_wiz_country"
http_get "${FORM}?id=a%2C%26%25"
assert_contains "comma and other special characters survive the link" 'name="Update"'
post "id=a,&%" "code=W" "title=World" "parent_code=" "Update=Update"
post "id=" "code=0" "title=Zero" "parent_code=W" "Save=Save"
assert_sql "key 0 is just another text key" "0,W" "select string_agg(code, ',' order by code) from zz_wiz_country"
http_get "${FORM}?id="
assert_contains "and does not open instead of an empty form" 'name="Save"'
http_get "${FORM}?id=W"
assert_not_contains "Delete hidden for a row with children" 'name="Delete"'
post "id=W" "code=toolong" "title=World" "parent_code=" "Update=Update"
assert_contains "key length checked" "Code can be at most 5 characters."

echo "Key from a sequence, long list of referenced rows"
generate_pages "${APP_ID}" zz_wiz_seq both
open_pages
http_get "${FORM}?id=0"
assert_contains "long text gets a textarea" '<textarea name="label"'
assert_contains "too many rows for a dropdown: the key is typed" '<input type="number" name="big_id"'
post "id=0" "label=a" "big_id=1002" "Save=Save"
assert_contains "and checked" '<div class="summit-error">Big does not exist.</div>'
post "id=0" "label=a" "big_id=1001" "Save=Save"
assert_sql "key came from the sequence" "41|1001" "select id, big_id from zz_wiz_seq"
sql "update zz_wiz_seq set label = 'x'" > /dev/null
http_get_region_json "${R_REGION}"
assert_json "report shows the referenced name" '.body[0].cells[2].value' "big 1001"

echo "Generated uuid key; table with nothing but a key"
generate_pages "${APP_ID}" zz_wiz_uuid both
open_pages
http_get "${FORM}?id=0"
assert_not_contains "no field for a generated key" 'name="key"'
post "id=0" "title=t" "Save=Save"
assert_sql "row stored" "t" "select title from zz_wiz_uuid"
http_get "${FORM}?id=$(sql "select key from zz_wiz_uuid")"
assert_contains "edit mode by uuid" 'name="Update"'
generate_pages "${APP_ID}" zz_wiz_only_key both
open_pages
http_get "${FORM}?id=0"
post "id=0" "Save=Save"
assert_sql "row stored" "1" "select count(*) from zz_wiz_only_key"
http_get "${FORM}?id=1"
assert_contains "Delete shown" 'name="Delete"'
assert_not_contains "nothing to update" 'name="Update"'

echo "Clean up"
cleanup
assert_sql "no metadata rows left behind, not even unreferenced ones" "${ROWS_BEFORE}" "select $(metadata_rows)"

verify_summary
