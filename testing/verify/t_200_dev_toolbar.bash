#!/bin/bash
# Verifies the developer toolbar: from a page of an application, or an error in it, to where it is edited.
# Its behaviour in the browser is checked by testing/browser/b_090_dev_toolbar.js, and who gets to see it by
# DevToolbarTest. Needs summit.ide.access=open and summit.dev-toolbar=true, the defaults.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/runtime-fixture.bash"
require_app
runtime_fixture_load
trap 'runtime_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT

IDE="/run/-20000"
# A second application that has the first page as well, under another number
sql "insert into application (id, application_num, name) values (-19001, -19001, 'ZZ Second');
     insert into application_page (id, application_id, page_id, page_num) values (-19000, -19001, -19001, 77)" > /dev/null

echo "A page of an application links to where it is edited"
http_get "/run/-19000/-19001"
assert_http_ok "GET page"
assert_contains "names and numbers, escaped" '<p>ZZ Runtime &lt;App&gt; (-19000) <span class="page">ZZ Reports (1)</span></p>'
assert_contains "page overview" "<a href=\"${IDE}/-28000?pageParams=id:-19001,applicationId:-19000\">Edit page</a>"
assert_contains "pages of the application" "<a href=\"${IDE}/-20002?pageParams=applicationId:-19000\""
assert_contains "new page" "<a href=\"${IDE}/-20102?pageParams=id:0,applicationId:-19000\">New page</a>"
assert_contains "pages from a table, which can be new" "<a href=\"${IDE}/-26000?applicationId=-19000\""
assert_contains "region, escaped" "<a href=\"${IDE}/-23100?pageParams=id:-19013,pageId:-19001,applicationId:-19000\" data-region=\"-19013\">ZZ &lt;Broken&gt;</a>"
assert_eq "one link per region" "5" "$(grep -o 'data-region="' <<< "${RESPONSE_BODY}" | wc -l)"
assert_eq "no element ID is used twice" "" "$(grep -o ' id="[^"]*"' <<< "${RESPONSE_BODY}" | sort | uniq -d)"

echo "All of its links work"
while IFS= read -r link; do
  http_get "${link}"
  assert_http_ok "${link}"
  assert_not_contains "without an error" "regionError-"
done < <(grep -o '<aside id="summit-dev-toolbar.*</aside>' <<< "${RESPONSE_BODY}" | grep -o 'href="[^"]*"' | sed 's/^href="//; s/"$//' | sort -u)

echo "A page in several applications"
http_get "/run/-19001/-19001"
assert_contains "is described as in the one it was opened in" 'ZZ Second (-19001) <span class="page">ZZ Reports (77)</span>'
http_get "${IDE}/-28000?pageParams=id:-19001,applicationId:-19001"
assert_contains "its overview is about that one" 'Page 77 of ZZ Second, id -19001.'
assert_contains "and runs it there" 'value="../-19001/-19001"'
http_get "${IDE}/-28000?pageParams=id:-19001"
assert_contains "without that, it is about the first one" 'Page 1 of ZZ Runtime &lt;App&gt;, id -19001.'

echo "The IDE's own pages do not have it"
for page in /run/-20000/-21000 /run/-10000/-10000 /run/-20000/-99999; do
  http_get "${page}"
  assert_not_contains "${page}" 'summit-dev-toolbar'
done

echo "A refused submit has it"
http_get "/run/-19000/-19002"
http_post_form_body "/run/-19000/-19002" "__SUMMIT_FORM_ID__=form--19020" "name=taken" "Save=Save"
assert_contains "form with its error" 'class="summit-error"'
assert_contains "toolbar" '<aside id="summit-dev-toolbar"'

echo "Errors link to their cause"
http_get "/run/-19000/-19001"
assert_contains "in a region" "<a href=\"${IDE}/-23100?pageParams=id:-19013\">Edit this region</a></div></div></div>"
http_get "/run/-19000/-19003"
assert_eq "failed page" "500" "${RESPONSE_CODE}"
assert_contains "in processing" "<a href=\"${IDE}/-28100?pageParams&#x3D;id:-19030\">Edit this processing</a>"
assert_contains "error page has the toolbar" "id:-19003,applicationId:-19000\">Edit page</a>"
http_get "/run/-19000/-99999"
assert_eq "unknown page" "404" "${RESPONSE_CODE}"
assert_contains "a page can be added" 'New page</a>'
assert_not_contains "nothing to edit" 'Edit page</a>'
http_get "/run/-19000/x"
assert_eq "malformed page ID" "404" "${RESPONSE_CODE}"
sql "insert into source (id, source) values (-19070, 'select nope');
     update field set source_type_code = 'dml_selcel' where id = -19062;
     insert into field_source (id, field_id, source_id, flag_default_value) values (-19070, -19062, -19070, 'N')" > /dev/null
http_get "/run/-19000/-19006?key=taken"
assert_contains "in a field: the field, not its region" "<a href=\"${IDE}/-24100?pageParams=id:-19062,regionId:-19060\">Edit this field</a>"
assert_not_contains "one link only" 'Edit this region'

verify_summary
