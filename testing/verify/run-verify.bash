#!/bin/bash
# run-verify.bash - run all (or selected) summit page verification tests.
#
# Usage:
#   ./run-verify.bash                 # run every t_*.bash in this directory
#   ./run-verify.bash t_010*.bash     # run selected tests
#   ./run-verify.bash 04 regions      # run the tests whose name contains 04 or regions
#
# Requires a running summit instance and access to its database.
# See verify-lib.bash for SUMMIT_URL / SUMMIT_DB_* environment overrides.

cd "$(dirname "$0")" || exit 2

# Check the application and the database once, before running anything.
bash -c 'source ./verify-lib.bash; require_app' || exit 2

tests=()
for filter in "${@:-t_}"; do
  filter="${filter##*/}"
  matches=()
  for t in t_*.bash; do
    # Unquoted on purpose: the filter may contain wildcards.
    [[ "${t}" == *${filter}* ]] && matches+=("${t}")
  done
  if [ ${#matches[@]} -eq 0 ]; then
    echo "ERROR: no test script matches '${filter}'" >&2
    exit 2
  fi
  for t in "${matches[@]}"; do
    [[ " ${tests[*]} " == *" ${t} "* ]] || tests+=("${t}")
  done
done

failed=()
for t in "${tests[@]}"; do
  echo "=== ${t}"
  bash "${t}" || failed+=("${t}")
  echo
done

if [ ${#failed[@]} -gt 0 ]; then
  echo "RESULT: ${#failed[@]} of ${#tests[@]} test script(s) FAILED: ${failed[*]}"
  exit 1
fi
echo "RESULT: all ${#tests[@]} test scripts passed"
