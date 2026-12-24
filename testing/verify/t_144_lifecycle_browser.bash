#!/bin/bash
# Verifies in a real browser what the lifecycle pages do with JavaScript: download an export,
# copy it to the clipboard, load it from a file, ask before deleting.
# Needs node with playwright; reports a skip and passes if they are not installed.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/lifecycle-fixture.bash"
if ! node -e "require('playwright')" 2> /dev/null; then
  echo "SKIPPED: node with playwright is not available"
  echo "  0 passed, 0 failed"
  exit 0
fi
require_app
WORK="$(mktemp -d /tmp/summit-verify-browser.XXXXXX)"
trap 'lifecycle_fixture_remove; rm -rf "${_COOKIE_JAR}" "${WORK}"' EXIT
lifecycle_fixture_load

while IFS= read -r line; do
  case "${line}" in
    PASS*) _pass "${line#PASS }" ;;
    *)     _fail "${line#FAIL }" ;;
  esac
done < <(node "$(dirname "$0")/fixtures/t_144.js" "${SUMMIT_URL}" "${WORK}" 2>&1)
[ "${_PASS_COUNT}" -gt 0 ] || _fail "browser script produced no results"

verify_summary
