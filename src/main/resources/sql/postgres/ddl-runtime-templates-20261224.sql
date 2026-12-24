/* Template delta for databases created before 2026-12-24.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -83        new: submit button that asks for confirmation, for destructive actions.
 *             Load this file before the summitdev files, which use it for Delete.
 *  -200/-102  report regions: element IDs unique per region, no page-global script
 *             variables, so that several reports work on one page.
 *
 * Re-runnable.
 */

START TRANSACTION;

insert into template (id, parent_id, description, class_name, source)
select -83, null, 'Input Item - Submit with confirmation', 'org.awiki.kamikaze.summit.dto.render.FieldDto', ''
where not exists (select 1 from template where id = -83);

update template set source = '<div class="field"><input type="submit" class="summit-button-danger" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" data-confirm="##__DATA__##" onclick="return Summit.Page.confirmSubmit(this);" /></div>'
where id = -83;

update template set source = '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/table.css" /> <div style="clear: both;"></div> <div class="searchBar"> <div class="search"> <form id="searchForm-##__REGION-ID__##" action="##__APIPATH__##/filter/json/##__REGION-ID__##" method="post"> <div class="search-image">&nbsp;</div> <div class="fieldgroup"> <div class="field"><select class="filterType" id="filterType-##__REGION-ID__##" name="filterType"><option value="exact" selected="selected">Exact</option><option value="contains">Contains</option><option value="startsWith">Starts With</option><option value="endsWith">Ends With</option></select> <label for="searchInput-##__REGION-ID__##">Search:</label><input name="search" type="text" id="searchInput-##__REGION-ID__##" /> <input name="page" type="hidden" id="searchPage-##__REGION-ID__##" value="1"/> <label class="rowsLabel" for="searchRows-##__REGION-ID__##">Rows:</label><select id="searchRows-##__REGION-ID__##" name="rows"><option value="5">5</option><option value="10">10</option><option selected="selected" value="15">15</option><option value="20">20</option><option value="30">30</option><option value="50">50</option><option value="100">100</option><option value="200">200</option><option value="500">500</option><option value="1000">1000</option><option value="5000">5000</option><option value="0">All</option></select> <div class="searchButton"> <input value="Go" name="action" type="submit" id="searchButton-##__REGION-ID__##" /> <input value="Clear" name="action" type="button" class="clearSearchButton" id="clearSearchButton-##__REGION-ID__##" /> </div> </div> </div> </form> </div> </div> <div class="listContent"> <div class="region"> <div class="regionContent" id="regionFields-##__REGION-ID__##">##__DATA__##</div> <div class="regionContent" id="mustacheReportRegion-##__REGION-ID__##"></div> <div id="mustacheReportNav-##__REGION-ID__##" class="pagination"></div></div> <script type="text/javascript"> $( function() { Summit.Report.initialiseRegion("##__REGION-ID__##", "##__APIPATH__##/filter/json/##__REGION-ID__##"); } ); </script> </div> '
where id = -200;

update template set source = '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/table.css" /> <div style="clear: both;"></div> <div class="listContent"> <div class="region"> <div class="regionContent" id="regionFields-##__REGION-ID__##">##__DATA__##</div> <div class="regionContent" id="mustacheReportRegion-##__REGION-ID__##"></div> <div id="mustacheReportNav-##__REGION-ID__##" class="pagination"></div></div> <script type="text/javascript"> $( function() { Summit.Report.initialiseRegion("##__REGION-ID__##", "##__APIPATH__##/filter/json/##__REGION-ID__##"); } ); </script> </div> '
where id = -102;

commit;
