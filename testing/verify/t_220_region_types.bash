#!/bin/bash
# Verifies text and chart regions, regions next to each other, and the display condition of regions:
# a region that is not shown runs nothing, and its data and form cannot be reached.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/regions-fixture.bash"
require_app
trap 'regions_fixture_remove; rm -f "${_COOKIE_JAR}"' EXIT
regions_fixture_load
TYPES="/run/-34900/-34901"
CONDITIONS="/run/-34900/-34902"

echo "Text region"
http_get "${TYPES}"
assert_http_ok "page renders"
assert_contains "values are escaped, and nothing in them is replaced" '<p>Hello Ann &lt;b&gt; &amp; &#35;&#35;__REGION-NAME__## $1 from Bern,'
assert_contains "variables in the text are replaced, a :name is not" '<a href="/run/-34900/-34902">next</a> :city</p>'
http_get "${TYPES}?city=Rome"
assert_contains "without a row the values are blank" '<p>Hello  from ,'
http_get "${TYPES}?city="
assert_contains "a blank field is null for the query" ' from Bern,'

echo "Chart regions"
http_get "${TYPES}"
assert_contains "bars come as a table" '<div class="chart" id="chart--34912" data-type="bar">'
assert_contains "headings" '<th scope="col">Name</th><th scope="col">Up</th><th scope="col">Down</th>'
assert_contains "a row, escaped" '<th scope="row">Ann &lt;i&gt;</th><td>12.5</td><td>-12.5</td>'
assert_contains "null as name and as number" '<th scope="row">(blank)</th><td></td><td></td>'
assert_contains "months without day and time" '<th scope="row">2026-01</th><td>10</td>'
assert_contains "single numbers" '<div><dt>Revenue &lt;eur&gt;</dt><dd>1,234,567.50</dd></div><div><dt>Average</dt><dd>0.67</dd></div><div><dt>Nothing</dt><dd>&ndash;</dd></div><div><dt>Flag</dt><dd>Yes</dd></div>'
http_get_region_json "-34912"
assert_eq "a chart has no address of its own" "404" "${RESPONSE_CODE}"

echo "Next to each other"
http_get "${TYPES}"
assert_contains "widths" '<div class="summit-regions"><div class="summit-region summit-region-twothirds">'
assert_eq "one place per region that is shown" "4" "$(grep -o 'class="summit-region summit-region-' <<< "${RESPONSE_BODY}" | wc -l)"
http_get "${CONDITIONS}"
assert_not_contains "a page without widths stays as it was" 'summit-regions'

echo "A region that is not shown"
assert_sql "its query never ran" "f" "select is_called from zz_region_ran"
http_get "${TYPES}"
assert_contains "developers can still edit it from there" ' data-region="-34911">ZZ Hidden report</a>'
RESPONSE_BODY="${RESPONSE_BODY%%<aside id=\"summit-dev-toolbar\"*}"
assert_not_contains "is not on the page" "34911"
for path in "/api/filter/json/-34911" "/api/filter/csv/-34911" "/api/filter/json/-34900/-34901" "/api/filter/-34900/-34901/Secret" "/api/filter/json/-34911?show=no&rows=5"; do
  http_get "${path}"
  assert_eq "refused: ${path}" "404" "${RESPONSE_CODE}"
  assert_json "with the reason" .message "Region -34911 is not available: its display condition is not met."
done
assert_sql "and still never ran" "f" "select is_called from zz_region_ran"
http_get "${TYPES}?show=yes"
assert_contains "shown when the condition is met" 'mustacheReportRegion--34911'
assert_contains "in full width" '<div class="summit-region summit-region-full">'
http_get "/api/filter/json/-34911?show=yes"
assert_http_ok "its data"
http_get "/api/filter/csv/-34911?pageParams=show:yes"
assert_http_ok "its download"

echo "The condition"
sql "select setval('zz_region_condition_ran', 100)" > /dev/null
http_get "${CONDITIONS}"
assert_contains "shown; plain text becomes paragraphs" '<div class="region-text"><p>Plain & simple</p><p>second paragraph</p></div>'
assert_sql "evaluated once" "101" "select last_value from zz_region_condition_ran"
http_get "${CONDITIONS}?hide=1"
assert_not_contains "page parameters are its binds" 'second paragraph'

echo "A condition that fails"
http_get "${CONDITIONS}"
assert_http_ok "the page renders"
assert_not_contains "the region is not shown" "must not appear"
assert_contains "a developer sees why" 'relation &quot;zz_no_such_table&quot; does not exist'
assert_contains "and where" "In display condition of region 'ZZ Failing condition'"
assert_contains "and where to correct it" 'pageParams=id:-34920">Edit this region</a>'
http_get "/api/filter/json/-34923"
assert_eq "no data either" "500" "${RESPONSE_CODE}"
assert_not_contains "not even its heading" "Secret"
http_get "/api/filter/csv/-34923"
assert_eq "nor a download" "500" "${RESPONSE_CODE}"

echo "The form of a region that is not shown"
submit() { http_post_form_body "${CONDITIONS}" "__SUMMIT_FORM_ID__=form--34922" "open=$1" "Save=Save"; }
http_get "${CONDITIONS}?open=yes" # the form is open, and with it there is a CSRF token
assert_contains "the form is shown" 'form--34922'
submit no
assert_contains "is refused" "Nothing was changed: this form is not available."
assert_contains "with a hint for the developer" "the form needs a hidden field for that"
assert_sql "nothing ran" "0" "select count(*) from zz_region_data where name = 'submitted'"
form() { http_post_form_body "${CONDITIONS}" "open=no" "Save=Save" "$@"; }
for ids in "" "form--1" "form--34921 form--34922" "form--34922 form--34921" "form--34921"; do
  form ${ids:+$(printf '__SUMMIT_FORM_ID__=%s\n' ${ids})}
  assert_contains "not to be avoided with the form id '${ids}'" "Nothing was changed: this form is not available."
done
assert_sql "still nothing ran" "0" "select count(*) from zz_region_data where name = 'submitted'"
submit yes
assert_sql "accepted when it is shown" "1" "select count(*) from zz_region_data where name = 'submitted'"

echo "Mistakes are explained in place"
http_get "/run/-34900/-34903"
assert_http_ok "the page renders"
assert_contains "unknown column in a text" 'The text uses {{nme}}, but the query has no such column. It has: name.'
assert_contains "a text where a number is needed" 'The column city of this chart is not a number.'
assert_contains "no rows" '<p class="chart-empty">There is no data to show.</p>'
assert_contains "too many rows" 'Only the first 100 rows are shown.'
assert_contains "the last one" '<th scope="row">row 100</th>'
assert_not_contains "and no more" 'row 101'
assert_contains "no query" 'This chart has no query.'
assert_contains "money" 'The column price of this chart has the type money. Cast it to numeric.'

echo "The report of a page is the first one that is shown"
http_get "/api/filter/json/-34900/-34904"
assert_json "after a hidden and a failing one" '.body[0].cells[0].value' "2"
http_get "/api/filter/json/-34900/-34904?show=yes"
assert_json "not after one that is shown" '.columnInfo[0].name' "Secret"

echo "The demo dashboard"
http_get "/run/-10000/-34200"
assert_http_ok "renders"
assert_contains "text with a value" '<strong>12 orders</strong>'
assert_not_contains "no error" 'summit-error'
assert_not_contains "without a status, no report" 'mustacheReportRegion--34202'
assert_contains "is in the navigation: its parameter is optional" 'aria-current="page">Shop dashboard'
http_get "/run/-10000/-34200?status=Open"
assert_contains "with one" 'mustacheReportRegion--34202'

verify_summary
