#!/bin/bash
# run-browser.bash - run all (or selected) browser checks. They cover what the curl-based
# testing/verify suite cannot see: the JavaScript that renders and drives reports and forms.
#
# Usage:
#   ./run-browser.bash              # run every b_*.js in this directory
#   ./run-browser.bash report 030   # run the scripts whose name contains report or 030
#
# Requires a running summit instance and access to its database, like testing/verify, and
# takes the same SUMMIT_URL / SUMMIT_DB_* environment overrides (see verify-lib.bash).
#   SUMMIT_BROWSER          path of the Chromium or Chrome to use
#   SUMMIT_BROWSER_TIMEOUT  milliseconds to wait for a page to react (default 10000)
#
# Needs node and Playwright; without them everything is skipped, with exit code 0.
#   npm install -g playwright && npx playwright install chromium
# (The second command is not needed if Chromium or Chrome is installed: Arch: pacman -S chromium.)

cd "$(dirname "$0")" || exit 2
source ../verify/verify-lib.bash

if ! command -v node > /dev/null; then
  echo "SKIP: browser checks need node, which is not on your PATH"
  exit 0
fi
command -v npm > /dev/null && export NODE_PATH="${NODE_PATH:+${NODE_PATH}:}$(npm root -g 2> /dev/null)"
if ! node -e 'require.resolve("playwright")' 2> /dev/null; then
  echo "SKIP: browser checks need Playwright: npm install -g playwright"
  exit 0
fi
if ! error="$(node -e 'require("./lib").launch().then((b) => b.close()).catch((e) => { console.error(e.message); process.exit(1); })' 2>&1)"; then
  echo "SKIP: Playwright cannot start a browser. Try: npx playwright install chromium"
  echo "${error}" | head -5
  exit 0
fi

require_app
export SUMMIT_URL SUMMIT_DB_HOST SUMMIT_DB_PORT SUMMIT_DB_USER SUMMIT_DB_NAME

scripts=()
for filter in "${@:-b_}"; do
  filter="${filter##*/}"
  found=0
  for script in b_*.js; do
    # Unquoted on purpose: the filter may contain wildcards.
    [[ "${script}" == *${filter}* ]] || continue
    found=1
    [[ " ${scripts[*]} " == *" ${script} "* ]] || scripts+=("${script}")
  done
  [ "${found}" -eq 1 ] || { echo "ERROR: no browser check matches '${filter}'" >&2; exit 2; }
done

failed=()
for script in "${scripts[@]}"; do
  echo "=== ${script}"
  node "${script}" || failed+=("${script}")
  echo
done

if [ ${#failed[@]} -gt 0 ]; then
  echo "RESULT: ${#failed[@]} of ${#scripts[@]} browser script(s) FAILED: ${failed[*]}"
  exit 1
fi
echo "RESULT: all ${#scripts[@]} browser scripts passed"
