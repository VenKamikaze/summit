#!/bin/bash
# Verifies in a real browser that several report regions on one page work
# independently, and what they show for no rows and failed requests.
# Needs node with playwright; reports a skip and passes if they are not installed.
# Set SUMMIT_SCREENSHOT_DIR to keep a screenshot.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/runtime-fixture.bash"
if ! node -e "require('playwright')" 2> /dev/null; then
  echo "SKIPPED: node with playwright is not available"
  echo "  0 passed, 0 failed"
  exit 0
fi
require_app
runtime_fixture_load
trap 'runtime_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT

while IFS= read -r line; do
  case "${line}" in
    PASS*) _pass "${line#PASS }" ;;
    *)     _fail "${line#FAIL }" ;;
  esac
done < <(node "$(dirname "$0")/fixtures/t_091.js" "${SUMMIT_URL}" "${SUMMIT_SCREENSHOT_DIR:-}" 2>&1)
[ "${_PASS_COUNT}" -gt 0 ] || _fail "browser script produced no results"

verify_summary
