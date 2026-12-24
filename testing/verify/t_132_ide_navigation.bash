#!/bin/bash
# Verifies the maintenance of navigation entries: the report (-28300) and form (-28400).
# Built by summitdev/summitdev-20261224-ide-p8-5-navigation.sql

source "$(dirname "$0")/verify-lib.bash"
require_app

APP=-39100 # scratch application; ids -39100..-39101
cleanup() {
  sql "delete from application_page where id between -39101 and -39100; delete from application where id = ${APP}; delete from page where id between -39101 and -39100" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
sql "insert into application (id, application_num, name) values (${APP}, ${APP}, 'ZZ Nav');
     insert into page (id, template_id, name) values (-39100, -100, 'ZZ Home'), (-39101, -100, 'ZZ <Other>');
     insert into application_page (id, application_id, page_id, page_num) values (-39100, ${APP}, -39100, 1), (-39101, ${APP}, -39101, 2)" > /dev/null

FORM="/run/-20000/-28400"
entry() { # <button> <id> <label> <page> <url> <parent> <num>
  http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--28400" "id=$2" "applicationId=${APP}" "label=$3" "page_id=$4" "url=$5" "parent_id=$6" "navigation_num=$7" "$1=$1"
}
id_of() { sql "select id from navigation_entry where application_id = ${APP} and label = '$1'"; }

echo "Create"
http_get "/run/-20000/-28300?applicationId=${APP}"
assert_http_ok "GET report"
assert_contains "explains the default" 'The first entry you create replaces that whole list.'
http_get "${FORM}?pageParams=id:0,applicationId:${APP}"
assert_http_ok "GET form"
assert_contains "offers the pages of the application" 'value="-39101">ZZ &lt;Other&gt; (2)</option>'
assert_not_contains "and no others" 'value="-21000"'
entry Save 0 "" none "" none ""
assert_contains "text required" 'Text is required.'
entry Save 0 Both -39100 /x none ""
assert_contains "page and address" 'not both'
entry Save 0 Script none "javascript:alert(1)" none ""
assert_contains "script is not an address" 'The address must start with /'
entry Save 0 Home -39100 "" none ""
http_get "/run/-20000/-28300?applicationId=${APP}"
assert_contains "success message" 'Navigation entry created.'
entry Save 0 More none "" none ""
MORE="$(id_of More)"
entry Save 0 Other -39101 "" "${MORE}" ""
entry Save 0 Site none "https://example.org/" "${MORE}" 5
http_get_region_json -28300 "applicationId:${APP}"
assert_json "report shows the tree in order" '[.body[].cells | map(.value) | .[1:4] | join("|")] | join("; ")' \
  'Home|ZZ Home|10; More|(heading)|20; – Site|https://example.org/|5; – Other|ZZ <Other>|10'
http_get "/run/${APP}/-39100"
assert_contains "the application shows it" \
  '<ul><li class="active"><a href="/run/-39100/-39100" aria-current="page">Home</a></li><li><button type="button" class="summit-nav-group" aria-expanded="false">More</button><ul><li><a href="https://example.org/">Site</a></li><li><a href="/run/-39100/-39101">Other</a></li></ul></li></ul>'

echo "Edit and delete"
http_get "${FORM}?id=$(id_of Other)"
assert_contains "page selected" 'selected="selected" value="-39101"'
assert_contains "parent selected" "selected=\"selected\" value=\"${MORE}\""
http_get "${FORM}?id=${MORE}"
assert_not_contains "an entry cannot be put below itself" "value=\"${MORE}\">"
entry Update "${MORE}" More none "" "$(id_of Other)" 1
assert_contains "not by hand either" 'An entry cannot be below itself.'
entry Update "${MORE}" Extra none "" none 1
assert_sql "updated" "1" "select count(*) from navigation_entry where id = ${MORE} and label = 'Extra' and navigation_num = 1 and parent_id is null"
entry Delete "${MORE}" Extra none "" none 1
assert_sql "deleted with the entries below it" "Home" "select string_agg(label, ',') from navigation_entry where application_id = ${APP}"

verify_summary
