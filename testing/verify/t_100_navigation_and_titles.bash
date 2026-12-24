#!/bin/bash
# Verifies page titles, navigation (NAVIGATION_ENTRY) and breadcrumbs (PAGE_BREADCRUMB):
# the default navigation of an application without entries, nested entries, the marker for
# the current page, escaping, and the IDE's drill-down trail in edit and create mode.
# Built by ddl-theme-navigation-20261224.sql, setup-backend.sql (page templates -100, -105)
# and summitdev/summitdev-20261224-ide-p10-navigation.sql

source "$(dirname "$0")/verify-lib.bash"
require_app

APP=-39000 # scratch application; ids -39000..-39009

cleanup() {
  sql "delete from application_page where id between -39009 and -39000;
       delete from application where id between -39009 and -39000;
       delete from page_processing where id between -39009 and -39000;
       delete from page_region where id between -39009 and -39000;
       delete from page where id between -39009 and -39000;
       delete from region_field where id between -39009 and -39000;
       delete from field where id between -39009 and -39000;
       delete from region_source where id between -39009 and -39000;
       delete from region where id between -39009 and -39000;
       delete from source where id between -39009 and -39000;" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

sql "insert into application (id, application_num, name) values (${APP}, ${APP}, 'ZZ <Verify> & Co');
     insert into page (id, template_id, name) values
       (-39001, -100, 'ZZ \"Orders\" <b>##__DATA__##</b>'),
       (-39002, -100, 'ZZ Order lines'), -- its report has a bind
       (-39003, -100, 'ZZ Order form'),  -- has render processing
       (-39004, -105, 'ZZ About');
     insert into application_page (id, application_id, page_id, page_num) values
       (-39001, ${APP}, -39001, 1), (-39002, ${APP}, -39002, 2), (-39003, ${APP}, -39003, 3), (-39004, ${APP}, -39004, 4);
     insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
       (-39001, -200, 'ZZ Orders', 'body1', 'Report', 'dml_report'),
       (-39002, -200, 'ZZ Lines', 'body1', 'Report', 'dml_report'),
       (-39003, -103, 'zz about', 'body1', 'Form', 'static'),
       (-39004, -103, 'ZZ <Contact>', 'body1', 'Form', 'static');
     insert into page_region (id, page_id, region_id, region_num) values
       (-39001, -39001, -39001, 1), (-39002, -39002, -39002, 1), (-39003, -39004, -39003, 1), (-39004, -39004, -39004, 2);
     insert into source (id, source) values
       (-39001, 'select id, description::text from template'), (-39002, 'select id from page where CAST(id as VARCHAR) = :orderId');
     insert into field (id, template_id, name, source_type_code, field_type_code) values (-39001, -60, 'orderId', 'static', 'TEXT');
     insert into region_field (id, region_id, field_id, field_num) values (-39001, -39002, -39001, 1);
     insert into region_source (id, region_id, source_id) values (-39001, -39001, -39001), (-39002, -39002, -39002);
     insert into page_processing (id, page_id, processing_type_code, processing_num) values (-39001, -39003, 'RENDER_PG1', 1);" > /dev/null

echo "Titles"
http_get "/run/${APP}/-39001"
assert_http_ok "GET scratch page"
assert_contains "document title is the escaped page and application name" \
  '<title>ZZ &quot;Orders&quot; &lt;b&gt;&#35;&#35;__DATA__##&lt;/b&gt; | ZZ &lt;Verify&gt; &amp; Co</title>'
assert_contains "page name is the heading" '<h1 class="page-title">ZZ &quot;Orders&quot; &lt;b&gt;&#35;&#35;__DATA__##&lt;/b&gt;</h1>'
assert_contains "report region shows its name" '<h2 class="region-title">ZZ Orders</h2>'
assert_contains "notification area is there and empty" '<div class="notification" id="summit-notification"></div>'
assert_not_contains "no page variable left over" '##__PAGE-NAME__##'
assert_not_contains "no breadcrumb by default" 'summit-breadcrumb'
http_get "/run/${APP}/-39004"
assert_contains "region name is the region heading" '<h2 class="region-title">ZZ &lt;Contact&gt;</h2>'
assert_contains "a region named as its page does not repeat the title" '<h2 class="region-title"></h2>'
assert_contains "template -105 has side navigation" 'summit-side-nav'

echo "Default navigation"
assert_contains "current page is marked" \
  '<li class="active"><a href="/run/-39000/-39004" aria-current="page">ZZ About</a></li>'
assert_contains "report without binds (a ::cast is not a bind) is listed" '<a href="/run/-39000/-39001">'
assert_not_contains "report with a bind is not listed" '/run/-39000/-39002'
assert_not_contains "page with render processing is not listed" '/run/-39000/-39003'
assert_contains "application name links to the first entry" \
  '<a class="summit-brand" href="/run/-39000/-39001">ZZ &lt;Verify&gt; &amp; Co</a>'

echo "Navigation entries"
sql "insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id, url) values
       (-39001, ${APP}, null, 20, 'Sales', null, null),
       (-39002, ${APP}, -39001, 1, 'Orders & more', -39001, null),
       (-39003, ${APP}, null, 10, 'API', null, '/api/x?a=1&b=2'),
       (-39004, ${APP}, null, 30, 'Site', null, 'https://example.org/');
     insert into page_breadcrumb (id, page_id, parent_page_id, source) values
       (-39002, -39002, -39001, 'select ''Lines of '' || :orderId, null as skipped'),
       (-39003, -39004, null, 'select broken from nowhere');" > /dev/null
http_get "/run/${APP}/-39001"
assert_contains "entries replace the default; ordered, nested, escaped" \
  '<nav class="summit-nav" aria-label="Main"><ul><li><a href="/api/x?a=1&amp;b=2">API</a></li><li class="active"><button type="button" class="summit-nav-group">Sales</button><ul><li class="active"><a href="/run/-39000/-39001" aria-current="page">Orders &amp; more</a></li></ul></li><li><a href="https://example.org/">Site</a></li></ul></nav>'
http_get "/run/${APP}/-39002?orderId=%3Ci%3E7"
assert_contains "breadcrumb label is escaped, null parent parameters are left out" \
  '<li><a href="/run/-39000/-39001">ZZ &quot;Orders&quot; &lt;b&gt;&#35;&#35;__DATA__##&lt;/b&gt;</a></li><li><span aria-current="page">Lines of &lt;i&gt;7</span></li>'
assert_contains "entry of the closest page above is marked" '<li class="active"><a href="/run/-39000/-39001">Orders &amp; more</a></li>'
http_get "/run/${APP}/-39004"
assert_http_ok "a broken breadcrumb source does not break the page"
sql "delete from page_region where page_id = -39001; begin; delete from application_page where page_id = -39001; delete from page where id = -39001;
     insert into page (id, template_id, name) values (-39001, -100, 'ZZ Orders'); insert into application_page (id, application_id, page_id, page_num) values (-39001, ${APP}, -39001, 1); commit;" > /dev/null
assert_sql "reloading a page keeps the entries that link to it, and breadcrumbs through it" "1|-39001" \
  "select (select count(*) from navigation_entry where id = -39002), (select parent_page_id from page_breadcrumb where page_id = -39002)"
sql "delete from application_page where page_id = -39001; delete from page where id = -39001" > /dev/null
assert_sql "deleting a page deletes the entries that link to it" "0" "select count(*) from navigation_entry where id = -39002"
assert_sql "and shortens the breadcrumbs through it" "t" "select parent_page_id is null from page_breadcrumb where page_id = -39002"

echo "IDE trail"
APPS='<li><a href="/run/-20000/-21000">Applications</a></li>'
IDE='<li><a href="/run/-20000/-21100?id=-20000">Summit - IDE</a></li>'
PAGES='<li><a href="/run/-20000/-20002?applicationId=-20000">Pages</a></li>'
PAGE='<li><a href="/run/-20000/-20102?id=-21000">Applications</a></li>'
REGIONS='<li><a href="/run/-20000/-23000?pageId=-21000">Regions</a></li>'
REGION='<li><a href="/run/-20000/-23100?id=-21000">Applications</a></li>'
FIELDS='<li><a href="/run/-20000/-24000?regionId=-21000">Fields</a></li>'
here() { echo "<li><span aria-current=\"page\">$1</span></li></ol></nav>"; }
check_trail() { # <description> <path> <trail>
  http_get "/run/-20000/$2"
  assert_http_ok "GET $1"
  assert_contains "$1: trail" "aria-label=\"Breadcrumb\"><ol>$3"
}
check_trail "application"     "-21100?pageParams=id:-20000"               "${APPS}$(here 'Summit - IDE')"
check_trail "new application" "-21100?pageParams=id:0"                    "${APPS}$(here 'New application')"
check_trail "pages"           "-20002?pageParams=applicationId:-20000"    "${APPS}${IDE}$(here Pages)"
check_trail "page"            "-20102?pageParams=id:-21000"               "${APPS}${IDE}${PAGES}$(here Applications)"
check_trail "new page"        "-20102?pageParams=id:0,applicationId:-20000" "${APPS}${IDE}${PAGES}$(here 'New page')"
check_trail "regions"         "-23000?pageParams=pageId:-21000"           "${APPS}${IDE}${PAGES}${PAGE}$(here Regions)"
check_trail "region"          "-23100?pageParams=id:-21000"               "${APPS}${IDE}${PAGES}${PAGE}${REGIONS}$(here Applications)"
check_trail "new region"      "-23100?pageParams=id:0,pageId:-21000"      "${APPS}${IDE}${PAGES}${PAGE}${REGIONS}$(here 'New region')"
check_trail "fields"          "-24000?pageParams=regionId:-21000"         "${APPS}${IDE}${PAGES}${PAGE}${REGIONS}${REGION}$(here Fields)"
check_trail "field"           "-24100?pageParams=id:-21002"               "${APPS}${IDE}${PAGES}${PAGE}${REGIONS}${REGION}${FIELDS}$(here Create)"
check_trail "new field"       "-24100?pageParams=id:0,regionId:-21000"    "${APPS}${IDE}${PAGES}${PAGE}${REGIONS}${REGION}${FIELDS}$(here 'New field')"
assert_contains "Applications is marked in the navigation throughout" '<li class="active"><a href="/run/-20000/-21000">Applications</a></li>'

# A failed validation renders the page from the submitted form
http_post_form_body "/run/-20000/-20102" "__SUMMIT_FORM_ID__=form--22000" "id=0" "applicationId=-20000" "name=x" "page_num=" "template_id=-100" "Save=Save"
assert_contains "validation failed" 'class="summit-error"'
assert_contains "trail survives a failed validation" "aria-label=\"Breadcrumb\"><ol>${APPS}${IDE}${PAGES}$(here 'New page')"

echo "Stylesheets"
for css in theme main table form; do
  http_get "/styles/${css}.css"
  assert_http_ok "GET ${css}.css"
done

verify_summary
