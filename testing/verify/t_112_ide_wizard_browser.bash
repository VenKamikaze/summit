#!/bin/bash
# Verifies in a real browser that a generated form does not change values that
# were not edited: browsers submit line breaks as CRLF, ignore the first line
# break of a textarea, drop line breaks in a single-line input, blank dates and
# numbers they cannot hold, trim email addresses, and refuse invalid ones.
# Needs node with playwright; reports a skip and passes if they are not installed.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/wizard-lib.bash"
if ! node -e "require('playwright')" 2> /dev/null; then
  echo "SKIPPED: node with playwright is not available"
  echo "  0 passed, 0 failed"
  exit 0
fi
require_app

APP="ZZ Verify Wizard Browser"
cleanup() {
  delete_applications "${APP}"
  sql "drop table if exists zz_wiz_browser" > /dev/null 2>&1
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

sql "create table zz_wiz_browser (id serial primary key, name varchar(30) not null, notes text, dos text,
       short varchar(300), words text[], must text not null, touched text,
       day date, day_far date, day_end date, at timestamp, at_micro timestamp, at_end timestamp, at_zone timestamptz, at_time time,
       price numeric, huge numeric, nothing numeric, scaled numeric(9,3), ratio float8, tiny float4, endless float8, whole bigint,
       is_on boolean not null, is_off boolean not null, is_known boolean, email varchar(40), contact_email text, url text, website varchar(200),
       homepage_url text, padded varchar(20), fixed char(6), emoji varchar(8));
     insert into application (id, application_num, name)
     select summit_ide_next_id('application'), max(application_num) + 1, '${APP}' from application" > /dev/null
APP_ID="$(sql "select id from application where name = '${APP}'")"
generate_pages "${APP_ID}" zz_wiz_browser both "Browser"

# Inserted after the form was generated, so that it did not adapt to these values.
# short: 300 characters, more if a line break counted as two.
sql "insert into zz_wiz_browser (name, notes, dos, short, words, must, touched, day, day_far, day_end, at, at_micro, at_end, at_zone, at_time,
    price, huge, nothing, scaled, ratio, tiny, endless, whole, is_on, is_off, is_known, email, contact_email, url, website, homepage_url, padded, fixed, emoji) values
  (E'one\ntwo', E'\n\n  first\nsecond\n', E'a\r\nb\rc', repeat('x', 200) || E'\n' || repeat('y', 99), array[E'a\nb', 'c\"d'], ' ', 'before',
   '2024-02-29', '12027-01-15', 'infinity', '2027-01-15 09:30:45', '2027-01-15 09:30:45.123456', '-infinity', '2026-10-25 01:30:00.654321+02', '23:59:59.999999',
   1e30, 1e400, 'NaN', 1.5, 1e30, 1e-10, 'Infinity', 9007199254740993, true, false, null, 'ann@example.com', ' ann@example.com ',
   'https://example.com/?a=1&b=%20', 'www.example.com', E'https://example.com/\nhttps://example.org/', '  spaces  ', 'ab', repeat(U&'\+01F600', 8))" > /dev/null
ROW="select to_jsonb(b) - 'touched' - 'notes' || jsonb_build_object('notes', notes, 'huge', huge::text) from zz_wiz_browser b"
BEFORE="$(sql "${ROW}")"

run_browser() { # <description> <notes to enter, or nothing>
  local out
  out="$(node "$(dirname "$0")/fixtures/t_112.js" "${SUMMIT_URL}/run/${APP_ID}/${FORM_ID}?id=1" "$2" 2>&1)"
  assert_eq "$1" "Record updated." "${out}"
}
run_browser "a form opened and saved with one change" ""
assert_sql "stores that change" "after" "select touched from zz_wiz_browser"
assert_sql "and keeps every other value as it was" "${BEFORE}" \
  "${ROW}"
run_browser "text with line breaks entered in the browser" $'\nx\n\ny'
assert_sql "is stored with plain line breaks" "t" "select notes = E'\nx\n\ny' from zz_wiz_browser"

echo "The items that these columns have"
http_get "/run/${APP_ID}/${FORM_ID}?id=1"
for item in "date|day" "text|day_far" "text|day_end" "datetime-local\" step=\"any|at" "text|at_micro" "text|at_zone" "number|price" "text|huge" "text|nothing" \
            "checkbox|is_on" "checkbox|is_off" "email|email" "text|contact_email" "url|url" "text|website"; do
  assert_contains "${item#*|}: ${item%%|*}" "type=\"${item%%|*}\" name=\"${item#*|}\""
done
assert_contains "nullable boolean: a drop-down" '<select name="is_known"'
assert_contains "line breaks: a textarea" '<textarea rows="3" name="homepage_url"'

verify_summary
