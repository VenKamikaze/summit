/* Template delta for databases created before 2026-12-24.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -200  report region: searches with "Contains" by default, ignoring case. The browser does not
 *        fill in the search form itself when going back; summit-report.js does.
 *
 * Patches what ddl-runtime-templates-20261224.sql installs, so load this after it, as name order does.
 * Re-runnable.
 */

START TRANSACTION;

update template
set source = replace(replace(source,
  '<select class="filterType" id="filterType-##__REGION-ID__##" name="filterType"><option value="exact" selected="selected">Exact</option><option value="contains">Contains</option>',
  '<input name="_ignoreCase" type="hidden" value="true" /><select class="filterType" id="filterType-##__REGION-ID__##" name="filterType" aria-label="Match"><option value="contains" selected="selected">Contains</option><option value="exact">Exact</option>'),
  '<form id="searchForm-##__REGION-ID__##" action=',
  '<form id="searchForm-##__REGION-ID__##" autocomplete="off" action=')
where id = -200;

commit;
