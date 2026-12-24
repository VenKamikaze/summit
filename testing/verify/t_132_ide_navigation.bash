#!/bin/bash
# Verifies the maintenance of navigation entries: the report (-28300) and form (-28400).
# Built by summitdev/summitdev-20261224-ide-p8-5-navigation.sql

source "$(dirname "$0")/verify-lib.bash"
require_app

APP=-39100 # scratch application; ids -39100..-39114
cleanup() {
  sql "delete from page_processing where id = -39104; delete from region_source where id in (-39102, -39103); delete from source where id in (-39102, -39103);
       delete from page_region where id in (-39102, -39103); delete from region where id in (-39102, -39103);
       delete from application_page where id between -39114 and -39100; delete from application where id = ${APP}; delete from page where id between -39114 and -39100" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
sql "insert into application (id, application_num, name) values (${APP}, ${APP}, 'ZZ Nav');
     insert into page (id, template_id, name) values (-39100, -100, 'ZZ Home'), (-39101, -100, 'ZZ <Other>');
     insert into application_page (id, application_id, page_id, page_num) values (-39100, ${APP}, -39100, 1), (-39101, ${APP}, -39101, 2)" > /dev/null

FORM="/run/-20000/-28400"
entry() { # <button> <id> <label> <page> <url> <parent> <num> [<keep>]
  http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--28400" "id=$2" "applicationId=${APP}" "label=$3" "page_id=$4" "url=$5" "parent_id=$6" "navigation_num=$7" "keep=${8:-N}" "$1=$1"
}
id_of() { sql "select id from navigation_entry where application_id = ${APP} and label = '$1'"; }

echo "Create"
http_get "/run/-20000/-28300?applicationId=${APP}"
assert_http_ok "GET report"
assert_contains "explains the default" 'The first entry you create replaces that list, or adds to it.'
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

echo "Start from the current menu"
menu() { http_get "/run/${APP}/-39100"; grep -o '<nav class="summit-nav".*</nav>' <<< "${RESPONSE_BODY}" | grep -oP '(<(a|button type="button" class="summit-nav-group")[^>]*>\K[^<]+)' | paste -sd'|'; }
sql "delete from navigation_entry where application_id = ${APP}" > /dev/null
http_get "${FORM}?pageParams=id:0,applicationId:${APP}"
assert_contains "offered for the first entry" 'type="checkbox" name="keep"'
assert_contains "and the default" 'value="Y" checked'
DEFAULT="$(menu)"
assert_eq "menu before" 'ZZ Home|ZZ &lt;Other&gt;' "${DEFAULT}"
http_get "${FORM}?pageParams=id:0,applicationId:${APP}"
entry Save 0 Site none "https://example.org/" none "" Y
assert_eq "the same, and the new entry" "${DEFAULT}|Site" "$(menu)"
http_get "${FORM}?pageParams=id:0,applicationId:${APP}"
assert_not_contains "not offered for the next one" 'type="checkbox"'
entry Save 0 Heading none "" none "" Y
assert_sql "nor done again" "4" "select count(*) from navigation_entry where application_id = ${APP}"

# More pages than the default shows at the top, and some that it does not list
sql "delete from navigation_entry where application_id = ${APP};
     insert into page (id, template_id, name) select n, -100, 'ZZ ' || n from generate_series(-39114, -39102) n;
     insert into application_page (id, application_id, page_id, page_num) select n, ${APP}, n, -n from generate_series(-39114, -39102) n;
     insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
       (-39102, -200, 'ZZ', 'body1', 'Report', 'dml_report'), (-39103, -200, 'ZZ', 'body1', 'Report', 'dml_report');
     insert into page_region (id, page_id, region_id, region_num) values (-39102, -39102, -39102, 1), (-39103, -39103, -39103, 1);
     insert into source (id, source) values (-39102, 'select :x as id'), (-39103, 'select '':x'' as id, ''1''::text /* :y */');
     insert into region_source (id, region_id, source_id) values (-39102, -39102, -39102), (-39103, -39103, -39103);
     insert into page_processing (id, page_id, processing_type_code, processing_num) values (-39104, -39104, 'RENDER_PG1', 1);
     update page set name = '  ' where id = -39105" > /dev/null
DEFAULT="$(menu)"
assert_contains_in() { assert_eq "$1" "$2" "$(grep -oF -- "$2" <<< "$3" | head -1)"; }
assert_contains_in "a page without a name, and a group" 'ZZ -39103|Page -39105' "${DEFAULT}"
assert_eq "entries before: 13 pages and the group" "14" "$(tr '|' '\n' <<< "${DEFAULT}" | wc -l)"
entry Save 0 Start -39100 "" none "" Y
assert_eq "the same, with the new entry in the place of its page" "${DEFAULT/#ZZ Home/Start}" "$(menu)"

verify_summary
