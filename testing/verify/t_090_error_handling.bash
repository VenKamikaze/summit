#!/bin/bash
# Verifies what happens when something is wrong: unknown pages, broken metadata,
# failing submits. Also the start page redirect, any column name in a report search,
# and text outside ASCII.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/runtime-fixture.bash"
require_app
runtime_fixture_load
trap 'runtime_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT

RUN="/run/-19000"

echo "The site address leads to the start page"
assert_eq "GET / redirects to the applications list" "302 ${SUMMIT_URL}/run/-20000/-21000" \
  "$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "${SUMMIT_URL}/")"

echo "Unknown pages are a 404"
http_get "${RUN}/-99999"
assert_eq "unknown page" "404" "${RESPONSE_CODE}"
assert_contains "error page says what is missing" 'Application -19000, page -99999 does not exist.'
assert_contains "error page names the application" 'ZZ Runtime &lt;App&gt; (id -19000)'
http_get "/run/-99999/-19001"
assert_eq "unknown application" "404" "${RESPONSE_CODE}"
http_get "/run/x/1"
assert_eq "malformed ID" "404" "${RESPONSE_CODE}"

echo "A page that cannot be rendered explains why"
http_get "${RUN}/-19003"
assert_eq "broken render processing" "500" "${RESPONSE_CODE}"
assert_contains "names the application" 'ZZ Runtime &lt;App&gt; (id -19000)'
assert_contains "names the page, escaped" 'ZZ Broken &lt;Page&gt; (id -19003)'
assert_contains "names the processing" 'page processing &#39;RENDER_PG1 1&#39; (id -19030)'
assert_contains "shows the root cause" 'column &quot;nope&quot; does not exist'
assert_contains "shows the SQL" 'select nope from zz_verify_runtime'

echo "A broken region is replaced by its error, the rest of the page renders"
http_get "${RUN}/-19001"
assert_http_ok "GET page with a broken region"
assert_contains "error in place of the region" 'id="regionError--19013"'
assert_contains "error names the region, escaped" "region 'ZZ &lt;Broken&gt;' (id -19013)"
assert_contains "error shows the cause" 'relation &quot;zz_no_such_table&quot; does not exist'
assert_not_contains "SQL in the error is escaped" "'<b>'"
assert_not_contains "broken region itself is not rendered" 'id="searchForm--19013"'
assert_contains "region before it is rendered" 'id="searchForm--19012"'
assert_contains "region after it is rendered" 'id="mustacheReportRegion--19014"'
assert_eq "no element ID is used twice" "" "$(grep -o ' id="[^"]*"' <<< "${RESPONSE_BODY}" | sort | uniq -d)"
assert_eq "one row count is preselected per report" "3" "$(grep -o '<option selected="selected" value="[0-9]*">' <<< "${RESPONSE_BODY}" | wc -l)"

echo "The filter API reports errors as JSON"
http_get "/api/filter/json/-19013"
assert_eq "broken region" "500" "${RESPONSE_CODE}"
assert_json "root cause" '.message | startswith("relation \"zz_no_such_table\" does not exist")' "true"
assert_json "location" '.location' "region 'ZZ <Broken>' (id -19013)"
http_get "/api/filter/json/-99999"
assert_eq "unknown region" "404" "${RESPONSE_CODE}"
assert_json "message" '.message' "Region -99999 does not exist."
http_get "/api/filter/json/-19020"
assert_eq "region that is not a report" "404" "${RESPONSE_CODE}"

echo "A region without a type or source type affects only itself"
sql "update region set source_type_code = null where id in (-19010, -19020)" > /dev/null
http_get "${RUN}/-19001"
assert_http_ok "GET page with a report without source type"
assert_contains "error in place of the region" 'id="regionError--19010"'
assert_contains "says what is missing" 'This report region has no source type. It needs dml_report.'
assert_contains "region after it is rendered" 'id="mustacheReportRegion--19014"'
http_get "/api/filter/json/-19010"
assert_eq "its data is refused" "500" "${RESPONSE_CODE}"
assert_json "for the same reason" '.message' "This report region has no source type. It needs dml_report."
http_get "${RUN}/-19002"
assert_http_ok "GET form without source type"
assert_not_contains "a form needs none" 'regionError-'
sql "update region set code_region_type = null where id = -19010" > /dev/null
http_get "${RUN}/-19001"
assert_http_ok "GET page with a region without type"
assert_contains "the others are rendered" 'id="mustacheReportRegion--19014"'
sql "update region set source_type_code = 'dml_report', code_region_type = 'Report' where id = -19010; update region set source_type_code = 'static' where id = -19020" > /dev/null
http_get "/api/filter/json/-19010?page=1&rows=many"
assert_eq "malformed number" "400" "${RESPONSE_CODE}"
http_get "/api/filter/json/-19012?page=1&rows=5&search=x&filterType=exact"
assert_http_ok "search in a report without rows"
assert_json "column names are there without rows" '[.header.cells[].value] | join(",")' "id,name"

echo "The processings of a submit are applied together"
http_get "${RUN}/-19002"
http_post_form "${RUN}/-19002" "__SUMMIT_FORM_ID__=form--19020" "name=fresh" "Save=Save"
assert_eq "valid submit redirects" "302" "${RESPONSE_CODE}"
assert_sql "both rows are there" "fresh,freshfirst" "select string_agg(name, ',' order by name) from ${RT_TABLE} where name like 'fresh%'"
http_get "${REDIRECT_URL#${SUMMIT_URL}}"
http_post_form_body "${RUN}/-19002" "__SUMMIT_FORM_ID__=form--19020" "name=taken" "Save=Save"
assert_http_ok "failed submit shows the form again"
assert_contains "error in the notification area" '<div class="summit-error">Nothing was changed: a record with the same value already exists.'
assert_contains "error has the database's message" 'Key (name)=(taken) already exists.'
assert_not_contains "no success message" 'First saved.'
assert_contains "submitted value is kept" 'name="name" id="-19020" value="taken"'
assert_sql "first processing was rolled back" "0" "select count(*) from ${RT_TABLE} where name = 'takenfirst'"
http_post_form_body "${RUN}/-19002" "__SUMMIT_FORM_ID__=form--19020" "name=<b>much-too-long-for-the-column" "Save=Save"
assert_contains "value too long" 'value too long for type character varying(20)'
assert_contains "submitted markup is escaped" 'value="&lt;b&gt;much-too-long'

echo "A failing IDE form behaves the same"
http_get "/run/-20000/-21100?pageParams=id:0"
http_post_form_body "/run/-20000/-21100" "__SUMMIT_FORM_ID__=form--21100" "id=0" "application_num=-19000" "name=ZZ dup" "Save=Save"
assert_contains "duplicate application number" 'a record with the same value already exists.'
assert_contains "name is kept" 'value="ZZ dup"'
assert_contains "still a create form" 'name="Save"'

echo "The reason of a refused submit is shown even if the page cannot be rendered again"
http_get "${RUN}/-19006?key=taken"
assert_http_ok "GET with the key in the URL"
http_post_form_body "${RUN}/-19006?key=taken" "__SUMMIT_FORM_ID__=form--19060" "qty=1" "name=taken" "Save=Save"
assert_eq "failed submit" "500" "${RESPONSE_CODE}"
assert_contains "reason comes first" '<h1>Your changes were not saved</h1>
<p class="message">Nothing was changed: a record with the same value already exists.'
assert_contains "render failure comes second" 'The form could not be shown again: No value supplied for the SQL parameter &#39;key&#39;'
http_post_form_body "${RUN}/-19006?key=taken" "__SUMMIT_FORM_ID__=form--19060" "qty=1" "name=" "Save=Save"
assert_contains "failed validation, escaped" '<p class="message">Name is &lt;required&gt;.</p>'

echo "A value that is not a number is refused in a NUMBER field"
http_get "/run/-20000/-21100?pageParams=id:0"
http_post_form_body "/run/-20000/-21100" "__SUMMIT_FORM_ID__=form--21100" "id=0" "application_num=12x" "name=ZZ number" "Save=Save"
assert_http_ok "form is shown again"
assert_contains "error names the field" '<div class="summit-error">Application Number must be a number.</div>'
assert_contains "value is kept" 'value="12x"'
assert_contains "other value is kept" 'value="ZZ number"'
assert_not_contains "form is intact" 'regionError-'
assert_sql "nothing saved" "0" "select count(*) from application where name = 'ZZ number'"
http_get "/run/-20000/-21100?pageParams=id:abc"
assert_eq "in a page URL" "400" "${RESPONSE_CODE}"
assert_contains "page says why" 'id must be a number.'
http_post_form_body "${RUN}/-19006" "__SUMMIT_FORM_ID__=form--19060" "name=x" "qty=12x" "Save=Save"
assert_contains "before a validation that casts it" '<p class="message">qty must be a number.</p>'
http_get "/api/filter/json/-19050?pageParams=min:abc"
assert_eq "in an API call" "400" "${RESPONSE_CODE}"
assert_json "API says why" '.message' "min must be a number."

echo "Reports with any column name can be searched and paged"
http_get "${RUN}/-19005?min=5"
assert_not_contains "page with a report ending in a semicolon and a comment renders" 'regionError-'
NAMES="/api/filter/json/-19050?pageParams=min:5"
http_get "${NAMES}&page=2&rows=10&search=item%201&filterType=startsWith"
assert_http_ok "search and page 2"
assert_json "no second page of matches" '.count' "0"
assert_json "total of matches, with the bind applied" '.totalCount' "10"
http_get "${NAMES}&page=1&rows=5&search=60&filterType=exact"
assert_json "match in a column with quotes in its name" '.body[].cells[1].value' "item 6"
http_get "${NAMES}&page=3&rows=5"
assert_json "paging without a search" '[.body[].cells[0].value] | join(",")' "16,17,18,19,20"
assert_json "column names are unchanged" '[.header.cells[].value] | join(",")' 'id,Item Name,the "best" Value,Item Name'
http_get "/api/filter/-19000/-19005/Item%20Name?pageParams=min:5&page=1&rows=5&search=item%207&filterType=exact"
assert_json "search in one column" '.body[].cells[0].value' "7"
http_get "${NAMES}&page=1&rows=5&search=700&filterType=exact"
assert_json "match in the second of two columns with the same name" '.body[].cells[0].value' "7"
assert_json "both keep their own values" '[.body[].cells[1,3].value] | join(",")' "item 7,700"
http_get "/api/filter/-19000/-19005/Item%20Name?pageParams=min:5&page=1&rows=5&search=700&filterType=exact"
assert_json "search by a name that two columns have" '.totalCount' "1"
http_get "${NAMES}&page=1&rows=5&search=item%207"
assert_json "search is exact by default" '.totalCount' "1"
http_get "${NAMES}&page=1&rows=5&search=7&filterType=fuzzy"
assert_eq "unknown filter type" "400" "${RESPONSE_CODE}"
assert_json "is named" '.message | startswith("Unknown filterType")' "true"
http_get "/api/filter/json/-19011?page=2&rows=2"
assert_json "paging in a report with its own limit" '.body[].cells[0].value' "3"
http_get "/api/filter/json/-21000?page=1&rows=5&search=Summit%20IDE&filterType=contains"
assert_http_ok "search in the IDE applications list"

echo "Text outside ASCII survives a form"
TEXT="Größe → 日本 €"
http_get "${RUN}/-19002"
content_type() { curl -s -o /dev/null -w '%{content_type}' "$@"; }
assert_eq "page is sent as UTF-8" "text/html;charset=UTF-8" "$(content_type "${SUMMIT_URL}${RUN}/-19002")"
assert_eq "error page is sent as UTF-8" "text/html;charset=UTF-8" "$(content_type "${SUMMIT_URL}${RUN}/-1")"
assert_eq "re-render of a failed submit is sent as UTF-8" "text/html;charset=UTF-8" \
  "$(content_type -b "${_COOKIE_JAR}" -d "_csrf=$(csrf_token)&__SUMMIT_FORM_ID__=form--19020&name=taken&Save=Save" "${SUMMIT_URL}${RUN}/-19002")"
http_post_form "${RUN}/-19002" "__SUMMIT_FORM_ID__=form--19020" "name=${TEXT}" "Save=Save"
assert_sql "stored unchanged" "1" "select count(*) from ${RT_TABLE} where name = '${TEXT}'"
http_get "${RUN}/-19002?name=Gr%C3%B6%C3%9Fe"
assert_contains "shown again" 'value="Gr&ouml;&szlig;e"'

echo "Delete buttons ask for confirmation"
http_get "/run/-20000/-21100?pageParams=id:-20002"
for f in -21106 -22008 -23112 -24111; do
  assert_sql "field ${f} uses the confirming button" "Delete|-83" "select name, template_id from field where id = ${f}"
done
http_get "${RUN}/-19002"
assert_contains "button asks before submitting" 'onclick="return Summit.Page.confirmSubmit(this);"'

verify_summary
