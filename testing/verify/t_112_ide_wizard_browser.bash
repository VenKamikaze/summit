#!/bin/bash
# Verifies in a real browser that a generated form does not change values that
# were not edited: browsers submit line breaks as CRLF, ignore the first line
# break of a textarea, and drop line breaks in a single-line input.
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
       short varchar(300), words text[], must text not null, touched text);
     insert into application (id, application_num, name)
     select summit_ide_next_id('application'), max(application_num) + 1, '${APP}' from application" > /dev/null
APP_ID="$(sql "select id from application where name = '${APP}'")"
generate_pages "${APP_ID}" zz_wiz_browser both "Browser"

# Inserted after the form was generated, so that it did not adapt to these values.
# short: 300 characters, more if a line break counted as two.
sql "insert into zz_wiz_browser (name, notes, dos, short, words, must, touched) values
  (E'one\ntwo', E'\n\n  first\nsecond\n', E'a\r\nb\rc', repeat('x', 200) || E'\n' || repeat('y', 99), array[E'a\nb', 'c\"d'], ' ', 'before')" > /dev/null
BEFORE="$(sql "select md5(concat_ws('|', name, notes, dos, short, words, must)) from zz_wiz_browser")"

run_browser() { # <description> <notes to enter, or nothing>
  local out
  out="$(node "$(dirname "$0")/fixtures/t_112.js" "${SUMMIT_URL}/run/${APP_ID}/${FORM_ID}?id=1" "$2" 2>&1)"
  assert_eq "$1" "Record updated." "${out}"
}
run_browser "a form opened and saved with one change" ""
assert_sql "stores that change" "after" "select touched from zz_wiz_browser"
assert_sql "and keeps every other value as it was" "${BEFORE}" \
  "select md5(concat_ws('|', name, notes, dos, short, words, must)) from zz_wiz_browser"
run_browser "text with line breaks entered in the browser" $'\nx\n\ny'
assert_sql "is stored with plain line breaks" "t" "select notes = E'\nx\n\ny' from zz_wiz_browser"

verify_summary
