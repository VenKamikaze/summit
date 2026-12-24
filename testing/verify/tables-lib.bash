#!/bin/bash
# tables-lib.bash - shared by the t_18x scripts: driving the pages that create tables
# (app -20000, pages -31000 and up). Source verify-lib.bash and wizard-lib.bash first.

CREATE_TABLE="/run/-20000/-31000"
FROM_DATA="/run/-20000/-31100"

# Submit the Create Table form. Usage: table_form <button> <draft> <application> <table name> <columns>
# Sets RESPONSE_CODE and, if it was accepted, REDIRECT_URL and DRAFT.
table_form() {
  http_post_form "${CREATE_TABLE}" "__SUMMIT_FORM_ID__=form--31000" "draft=$2" "result=" \
    "applicationId=$3" "table_name=$4" "columns=$5" "$1=$1"
  DRAFT="$(sed -n 's/.*draft=\([0-9a-f-]*\)$/\1/p' <<< "${REDIRECT_URL}")"
}

# The same, expected to be refused. Usage: table_error <description> <message part> <button> <draft> <application> <name> <columns>
table_error() {
  http_post_form_body "${CREATE_TABLE}" "__SUMMIT_FORM_ID__=form--31000" "draft=$4" "result=" \
    "applicationId=$5" "table_name=$6" "columns=$7" "$3=$3"
  assert_contains "$1" "$2"
  assert_contains "$1: as an error" '<div class="summit-error">'
}

# Submit pasted data. Usage: data_form <application> <table name> <data> [names|data|detect] [<draft to correct>]
data_form() {
  local file; file="$(mktemp /tmp/summit-verify-data.XXXXXX)"
  printf '%s' "$3" > "${file}" # may be too long for a command line
  http_post_form "${FROM_DATA}" "__SUMMIT_FORM_ID__=form--31100" "draft=${5:-}" \
    "applicationId=$1" "table_name=$2" "data@${file}" "first_row=${4:-detect}" "Continue=Continue"
  rm -f "${file}"
  DRAFT="$(sed -n 's/.*draft=\([0-9a-f-]*\)$/\1/p' <<< "${REDIRECT_URL}")"
}

# Usage: data_error <description> <message part> <table name> <data> [names|data|detect]
data_error() {
  http_post_form_body "${FROM_DATA}" "__SUMMIT_FORM_ID__=form--31100" "draft=" \
    "applicationId=" "table_name=$3" "data=$4" "first_row=${5:-detect}" "Continue=Continue"
  assert_contains "$1" "$2"
  assert_contains "$1: as an error" '<div class="summit-error">'
}

draft_columns() { sql "select columns from summit_ide_draft where id = '${DRAFT}'"; }
