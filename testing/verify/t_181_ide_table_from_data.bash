#!/bin/bash
# Verifies creating a table from spreadsheet data (page -31100, then -31000):
# reading the cells, guessing the types, and loading all rows or none.
# Built by summitdev/summitdev-20261224-ide-p11-tables.sql

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/wizard-lib.bash"
source "$(dirname "$0")/tables-lib.bash"
require_app

APP="ZZ Tab"
cleanup() {
  delete_applications "${APP}"
  sql "delete from summit_ide_draft where table_name ilike 'zz%';
       drop table if exists zz_tab_data, zz_tab_city, zz_tab_big;
       drop type if exists zz_tab_data_size" > /dev/null 2>&1
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
sql "create table zz_tab_city (code varchar(3) primary key, name text);
     insert into zz_tab_city values ('B', 'Berlin'), ('P', 'Paris'), ('P2', 'Paris')" > /dev/null
http_get "${FROM_DATA}"
assert_http_ok "GET From a Spreadsheet"
assert_contains "a file can be chosen" '<input type="file"'

# Creates the draft's table with other columns than guessed, after the review of them.
create_from_draft() { # <columns>
  table_form Review "${DRAFT}" "" "ZZ Tab Data" "$1"
  table_form "Create Table" "${DRAFT}" "" "ZZ Tab Data" "$1"
}
rows() { sql "select * from zz_tab_data order by id"; }
drop_data() { sql "drop table if exists zz_tab_data; drop type if exists zz_tab_data_size" > /dev/null; delete_applications "ZZ Tab Data"; }

echo "CSV with quotes, commas, line breaks and unicode"
data_form "" "ZZ Tab Data" $'\xef\xbb\xbfName,"Order ""No""",Größe,When,Seen,Paid,ZIP,Mixed,Empty,Notes\r\n"Doe, Jane",1,1.5,2026-01-31,2026-01-31 10:20,yes,01234,1,,"two\r\nlines, and ""quotes"""\r\nÅsa 名前,2,2,,2026-02-01T00:00:30,NO,99999,1/2/2026,,\r\n\r\n,3,-0.25,2026-12-01,,yes,10115,x,,plain\r\n'
follow_redirect
assert_contains "says what was read" '3 rows with 10 cells each, separated by commas; the first row has the names'
assert_contains "shows the first rows" 'Doe, Jane | 1 | 1.5 | 2026-01-31'
assert_eq "types are guessed; what is not certain stays text" \
  $'Name text\n"Order ""No""" whole number\n"Größe" number\nWhen date\nSeen date and time\nPaid yes/no\nZIP text\nMixed text\nEmpty text\nNotes long text' "$(draft_columns)"
table_form "Create Table" "${DRAFT}" "" "ZZ Tab Data" "$(draft_columns)"
APP_ID="$(sql "select id from application where name = 'ZZ Tab Data'")"
assert_eq "Create Table goes straight to the wizard" "${SUMMIT_URL}${WIZARD}?applicationId=${APP_ID}&table_name=zz_tab_data&page_name=ZZ%20Tab%20Data" "${REDIRECT_URL}"
follow_redirect
assert_eq "every cell arrived" $'1|Doe, Jane|1|1.5|2026-01-31|2026-01-31 10:20:00|t|01234|1||two\nlines, and "quotes"
2|Åsa 名前|2|2||2026-02-01 00:00:30|f|99999|1/2/2026||
3||3|-0.25|2026-12-01||t|10115|x||plain' "$(rows)"
assert_sql "the data is not kept twice" "0" "select count(*) from summit_ide_draft_row r join summit_ide_draft d on d.id = r.draft_id where d.table_name = 'ZZ Tab Data'"
generate_pages "${APP_ID}" zz_tab_data both
http_get_region_json "$(region_of "${REPORT_ID}")"
assert_json "the report has the rows" '.body | length' "3"
assert_json "and the names of the spreadsheet" '[.header.cells[].value] | join("|")' "_id|Name|Order No|Größe|When|Seen|Paid|ZIP|Mixed|Empty|Notes"
http_get "/run/${APP_ID}/${FORM_ID}?id=1"
assert_contains "the form shows a row" 'value="Doe, Jane"'
http_post_form "/run/${APP_ID}/${FORM_ID}" "__SUMMIT_FORM_ID__=form-$(region_of "${FORM_ID}")" "id=" "Name=x" "name=New" "order_no=4" "groesse=" "when=" \
  "seen=" "paid=" "zip=" "mixed=" "empty=" "notes=" "Save=Save"
assert_sql "new rows continue after the loaded ones" "4|New" "select id, name from zz_tab_data order by id desc limit 1"
drop_data

echo "Copied cells, and other separators"
data_form "" "ZZ Tab Data" $'a, b\tc;d\n1\t"x\ty"\n2\t5" pipe'
assert_eq "tabs win" $'"a, b" whole number\n"c;d" text' "$(draft_columns)"
create_from_draft "$(draft_columns)"
assert_eq "quotes inside a cell are kept" $'1|1|x\ty\n2|2|5" pipe' "$(rows)"
drop_data
data_form "" "ZZ Tab Data" $'Preis;Datum\n1.234,50;31.12.2026\n-7;1.2.2026'
assert_eq "decimal commas and other dates stay text" $'Preis text\nDatum text' "$(draft_columns)"
create_from_draft $'Preis number(10,2) decimal comma\nDatum date dd.mm.yyyy'
assert_eq "until told how they are written" $'1|1234.50|2026-12-31\n2|-7.00|2026-02-01' "$(rows)"
drop_data
data_form "" "ZZ Tab Data" $'d\n12/31/2026' names
create_from_draft 'd date mm/dd/yyyy'
assert_eq "the American way" "1|2026-12-31" "$(rows)"
drop_data

echo "First row, blank names, keys"
data_form "" "ZZ Tab Data" $'1,x\n2,y'
assert_eq "numbers are no names" $'"Column 1" whole number\n"Column 2" text' "$(draft_columns)"
follow_redirect
assert_contains "and it says so" '2 rows with 2 cells each, separated by commas; the first row is data'
data_form "" "ZZ Tab Data" $'x\ny' data
assert_eq "the first row can be declared data" $'"Column 1" text' "$(draft_columns)"
assert_sql "so both rows are" "2" "select count(*) from summit_ide_draft_row where draft_id = '${DRAFT}'"
for i in 1 2 3 4 5 6 7 8; do # on every connection, and with cached plans
  data_form "" "ZZ Tab Data" $'x\ny' data
  [ -n "${DRAFT}" ] || _fail "read as declared, time ${i}"
done
data_form "" "ZZ Tab Data" $'Name,,name,id,ctid,名前,\na,b,c,d,e,f,\n' names
assert_eq "missing, repeated and impossible names are replaced" \
  $'Name text\n"Column 2" text\n"name 2" text\n"Original id" text\n"Original ctid" text\n"Column 6 名前" text' "$(draft_columns)"
data_form "" "ZZ Tab Data" $'ID,Name,Size,City\n10,a,S,Berlin\n20,b,,P\n7,c,XL,'
assert_eq "an id column can be the key" $'ID key\nName text\nSize text\nCity text' "$(draft_columns)"
create_from_draft $'ID key\nLast Name text(5) default z\nSize one of: S, M, XL\nCity -> zz_tab_city'
assert_eq "renamed, with choices and references by key or name" $'7|c|XL|\n10|a|S|B\n20|b||P' "$(rows)"
assert_sql "new ids follow the loaded ones" "21" "with n as (insert into zz_tab_data (last_name) values ('n') returning id) select id from n"
drop_data
data_form "" "ZZ Tab Data" $'a,b,c\n1,2,3\n4,,6'
create_from_draft $'a skip\nb whole number default 5 required\nc number'
assert_eq "columns can be left out; empty cells get the default" $'1|2|3\n2|5|6' "$(rows)"
drop_data

guess() { # <description> <expected columns, separated by |> <data>
  data_form "" "ZZ Tab Data" "$3"
  assert_eq "$1" "$2" "$(draft_columns | paste -sd'|')"
}
guess "years are names above other numbers"  'Region text|2024 whole number|2025 number' $'Region,2024,2025\nNorth,5,1.5'
guess "but data above other years"   '"Column 1" whole number|"Column 2" text' $'2024,a\n2025,b'
guess "repeated names"               'Name text|"Name 2" text' $'Name,Name\na,b'
guess "a blank name"                 'Name text|"Column 2" text|Qty whole number' $'Name,,Qty\na,b,1'
guess "text above numbers is a name" 'Qty whole number|5 text' $'Qty,5\n1,x'
data_form "" "ZZ Tab Data" $'x,1\ny,2'
follow_redirect
assert_contains "a guess of data says what to do if it is wrong" '<div class="summit-warning" id="-31013">The first row looks like data'
assert_contains "with the button for it" 'name="Correct the Data"'
assert_not_contains "instead of starting over" 'name="From a Spreadsheet"'

echo "Correct the data"
data_form "" "ZZ Tab Data" $'Name,Amount\n"a, b",x\nc,2'
FIRST="${DRAFT}"
EDITED=$'"Full Name" text required\nAmount number'
table_form Review "${DRAFT}" "" "ZZ Tab Data" "${EDITED}"
http_get "${FROM_DATA}?draft=${DRAFT}"
assert_contains "the page has the data again" $'Name,Amount\n&quot;a, b&quot;,x\nc,2</textarea>'
assert_contains "and the table name" 'value="ZZ Tab Data"'
data_form "" "ZZ Tab Data" $'Name,Amount\n"a, b",y\nc,2' detect "${DRAFT}"
assert_eq "edited columns are kept" "${EDITED}" "$(draft_columns)"
assert_sql "the old draft is replaced" "0" "select count(*) from summit_ide_draft where id = '${FIRST}'"
data_form "" "ZZ Tab Data" $'Name,Amount\n"a, b",1\nc,2' detect "${DRAFT}"
assert_eq "but not if other types are guessed now" $'Name text\nAmount whole number' "$(draft_columns)"
data_form "" "ZZ Tab Data" $'n\n1'
follow_redirect
assert_contains "one row" '>1 row with 1 cell, the first row has the names'

echo "Ways to write values"
data_form "" "ZZ Tab Data" $'Total;Count;At;Us;Note\n1,234.50;1,234;31/12/2026 14:30;12/31/2026, 2:30 PM;N/A\n-1,000,000.00;7;1.2.2026;1/2/2026;x\n12;-;N/A;1/2/2026 10:00;y'
assert_eq "1,234.50 is certainly a number, 1,234 is not" $'Total number\nCount text\nAt text\nUs text\nNote text' "$(draft_columns)"
create_from_draft $'Total number(12,2)\nCount whole number empty: -\nAt date and time dd/mm/yyyy empty: N/A default 2000-01-01\nUs date and time mm/dd/yyyy\nNote text empty: "N/A"'
assert_eq "loaded as written" $'1|1234.50|1234|2026-12-31 14:30:00|2026-12-31 14:30:00|\n2|-1000000.00|7|2026-02-01 00:00:00|2026-01-02 00:00:00|x\n3|12.00||2000-01-01 00:00:00|2026-01-02 10:00:00|y' "$(rows)"
drop_data
data_form "" "ZZ Tab Data" $'At,Time\n2026-12-31T10:00Z,10:00+02\n2026-12-31 10:00+02:00,10:00'
COLUMNS=$'At date and time\nTime time'
table_form Review "${DRAFT}" "" "ZZ Tab Data" "${COLUMNS}"
table_error "a time zone is refused, not dropped" 'Row 2, At: &quot;2026-12-31T10:00Z&quot; is not a date and time written as 2026-12-31 14:30, without a time zone.' "Create Table" "${DRAFT}" "" "ZZ Tab Data" "${COLUMNS}"
assert_contains "as an offset" 'Row 3, At: '
assert_contains "with a time" 'Row 2, Time: &quot;10:00+02&quot;'

echo "Large references"
sql "create table zz_tab_big (id int primary key, name text); insert into zz_tab_big select i, 'Customer ' || i from generate_series(1, 10000) i" > /dev/null
data_form "" "ZZ Tab Data" $'Ref,By name\n'"$(seq 10000 | sed 's/.*/&,Customer &/')"
COLUMNS=$'Ref -> zz_tab_big\nBy name -> zz_tab_big unique'
table_form Review "${DRAFT}" "" "ZZ Tab Data" "${COLUMNS}"
START="$(date +%s)"
table_form "Create Table" "${DRAFT}" "" "ZZ Tab Data" "${COLUMNS}"
SECONDS_TAKEN=$(($(date +%s) - START))
assert_sql "10000 rows with two references" "10000|0" "select count(*), count(*) filter (where ref <> by_name) from zz_tab_data"
[ "${SECONDS_TAKEN}" -le 15 ] && _pass "in seconds (${SECONDS_TAKEN})" || _fail "took ${SECONDS_TAKEN} seconds"
drop_data

echo "Data that cannot be read"
data_error "nothing"         "Paste the data first" "ZZ Tab Data" $' \n '
data_error "short row"       "Row 3 has only 1 of 2 cells." "ZZ Tab Data" $'a,b\n1,2\n3'
data_error "long row"        "Row 3 has 3 cells, but there are only 2 names in row 1." "ZZ Tab Data" $'a,b\n1,2\n3,4,5\n6,7'
assert_contains "the data is kept" $'a,b\n1,2\n3,4,5\n6,7</textarea>'
data_error "blank rows count" "Row 4 has only 1 of 2 cells." "ZZ Tab Data" $'a,b\n1,2\n\n3'
data_error "open quote"      "Row 2, cell 2: the quotes do not match." "ZZ Tab Data" $'a,b\n1,"x\n3,4'
data_error "text after a quote" "Row 2, cell 1: the quotes do not match." "ZZ Tab Data" $'a,b\n"x" y,2'
data_error "a title"         "Row 1 has only one cell with content. If it is a title, delete it" "ZZ Tab Data" $'Sales,,\na,b,c\n1,2,3'
data_error "names only"      "There is only one row." "ZZ Tab Data" 'a,b' names
data_error "too many columns" "The data has 101 columns, and at most 100 are possible." "ZZ Tab Data" "$(seq -s, 101)"
data_error "no table name"   "Table Name is required." "" 'a,b'
data_error "a table that exists" "There is already a table" "zz_tab_city" 'a,b'
data_error "markup is escaped" "Row 2 has only 1 of 3 cells." "ZZ Tab Data" $'<b>,"</textarea><script>",c\nx'
assert_not_contains "in the data too" '</textarea><script>'
data_error "too many rows"   "10,002 rows, and at most 10,000 are possible" "ZZ Tab Data" "$(seq 10002)"
BIG="$(mktemp /tmp/summit-verify-data.XXXXXX)"
head -c 1000001 /dev/zero | tr '\0' 'x' > "${BIG}"
RESPONSE_BODY="$(curl -s -b "${_COOKIE_JAR}" -c "${_COOKIE_JAR}" --data-urlencode "_csrf=$(csrf_token)" --data-urlencode "__SUMMIT_FORM_ID__=form--31100" \
  --data-urlencode "data@${BIG}" -d "draft=&applicationId=&table_name=zz_tab_data&first_row=detect&Continue=Continue" "${SUMMIT_URL}${FROM_DATA}" | head -c 20000)"
rm -f "${BIG}"
assert_contains "too much text" "1,000,001 characters, and at most 1,000,000 are possible"
assert_sql "no draft is left of any of these" "0" "select count(*) from summit_ide_draft where columns = ''"

echo "Rows that do not fit: named, and nothing is created"
data_form "" "ZZ Tab Data" $'Name,Amount,Day,City,Size,Code\nabcdef,1.239,2026-02-30,Rome,L,1\n,x,1/2/2026,Paris,S,1'
COLUMNS=$'Name text(5) required\nAmount number(10,2)\nDay date\nCity -> zz_tab_city\nSize one of: S, M\nCode whole number unique'
table_form Review "${DRAFT}" "" "ZZ Tab Data" "${COLUMNS}"
table_error "too long" 'Row 2, Name: &quot;abcdef&quot; is too long, the column takes 5 characters.' "Create Table" "${DRAFT}" "" "ZZ Tab Data" "${COLUMNS}"
assert_contains "would be rounded" 'Row 2, Amount: &quot;1.239&quot; is not a number that fits number(10,2).'
assert_contains "no such day" 'Row 2, Day: &quot;2026-02-30&quot; is not a date'
assert_contains "unknown reference" 'Row 2, City: &quot;Rome&quot; is not the key or the name of exactly one row of zz_tab_city.'
assert_contains "not a choice" 'Row 2, Size: &quot;L&quot; is not one of the choices.'
assert_contains "required cell" 'Row 3, Name: is empty, but the column is required.'
assert_contains "not a number" 'Row 3, Amount: &quot;x&quot; is not a number'
assert_contains "ambiguous date" 'Row 3, Day: &quot;1/2/2026&quot; is not a date written as 2026-12-31.'
assert_contains "ambiguous reference" 'Row 3, City: &quot;Paris&quot;'
assert_contains "repeated value" 'Row 3, Code: &quot;1&quot; is already in row 2, but the column is unique.'
assert_contains "says that nothing happened" 'Nothing was created.'
assert_contains "the columns are kept" $'Code whole number unique</textarea>'
assert_sql "no table, type or application" "t|t|0" \
  "select to_regclass('zz_tab_data') is null, to_regtype('zz_tab_data_size') is null, (select count(*) from application where name = 'ZZ Tab Data')"
table_error "every column needs its line" 'The data has 6 columns, but 2 are described.' Review "${DRAFT}" "" "ZZ Tab Data" $'a\nb'
create_from_draft $'Name\nAmount\nDay\nCity\nSize\nCode'
assert_eq "it can be corrected and created after all" "302" "${RESPONSE_CODE}"
assert_sql "with all rows" "2" "select count(*) from zz_tab_data"
drop_data
data_form "" "ZZ Tab Data" $'n\n'"$(printf 'x%s\n' {1..30})"
table_form Review "${DRAFT}" "" "ZZ Tab Data" "n number"
table_error "a long list of mistakes is cut" $'Row 11, N: &quot;x10&quot; is not a number.\n... and more.\nNothing was created.' "Create Table" "${DRAFT}" "" "ZZ Tab Data" "n number"

verify_summary
