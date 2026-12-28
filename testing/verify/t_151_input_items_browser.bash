#!/bin/bash
# Verifies the input items in a real browser on the demo form (/run/-10000/-30210):
# submitting an unchanged form does not change the row, labels, and errors.
# Needs node with playwright; reports a skip and passes if they are not installed.
# Set SUMMIT_SCREENSHOT_DIR to keep screenshots.

source "$(dirname "$0")/verify-lib.bash"
if ! node -e "require('playwright')" 2> /dev/null; then
  echo "SKIPPED: node with playwright is not available"
  echo "  0 passed, 0 failed"
  exit 0
fi
require_app

cleanup() { sql "delete from demo_item where title like 'ZZ Verify%'" > /dev/null; }
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

ID="$(sql "insert into demo_item (title, notes, quantity, price, due_date, starts_at, is_active, is_featured, category, priority, email, website) values ('ZZ Verify', '\"q\" <b> ##__ID__##', 7, 129.95, 'infinity', '2027-01-15 09:30:45', 'X', true, 'old', 9, 'a@example.com', 'https://example.com/?a=1&b=2') returning id" | head -1)"
ROW="select to_jsonb(d) from demo_item d where id = ${ID}"
BEFORE="$(sql "${ROW}")"

while IFS= read -r line; do
  case "${line}" in
    PASS*) _pass "${line#PASS }" ;;
    *)     _fail "${line#FAIL }" ;;
  esac
done < <(node "$(dirname "$0")/fixtures/t_151.js" "${SUMMIT_URL}" "${ID}" "${SUMMIT_SCREENSHOT_DIR:-}" 2>&1)
[ "${_PASS_COUNT}" -gt 0 ] || _fail "browser script produced no results"

assert_sql "submitting the unchanged form left the row as it was" "${BEFORE}" "${ROW}"
assert_sql "new row stored" "1.25|2027-02-05|2027-02-04 05:06:00|N|false|3" \
  "select price || '|' || due_date || '|' || starts_at || '|' || is_active || '|' || is_featured || '|' || priority from demo_item where title = 'ZZ Verify new'"

verify_summary
