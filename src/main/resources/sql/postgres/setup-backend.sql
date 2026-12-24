START TRANSACTION;

delete from application_page where id < 0;
delete from application where id < 0;
delete from page_region where id < 0;
delete from page where id < 0;
delete from region_source where id < 0;
delete from region_field where id < 0;
delete from region where id < 0;
delete from source where id < 0;
delete from field where id < 0;
delete from template where id < 0;

commit;

START TRANSACTION;

insert into application select -1, -1, 'Summit - Internal Application';

-- Holds the target app/page to link SPRT rows into, one per region only.
insert into template select -50, null, 'Link table rows to URL - Hidden', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<input type="hidden" name="##__NAME__##" id="region-##__REGION-ID__##-sprt-link" value="##__DATA__##" />';

insert into template select -60, null, 'Input Item - Hidden', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<input type="hidden" name="##__NAME__##" id="##__ID__##" value="##__DATA__##" />';
insert into template select -61, null, 'Input Item - Text', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="text" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -62, null, 'Input Item - Number', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="number" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'; -- HTML5 and IE10+ only.
insert into template select -63, null, 'Input Item - DropDown', 'org.awiki.kamikaze.summit.dto.render.DropDownFieldDto', '<div class="field">##__LABEL-LEFT__##<select name="##__NAME__##" id="##__ID__##"##__ATTRIBUTES__##>##__DATA__##</select>##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -64, null, 'Input Item - TextArea', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<textarea name="##__NAME__##" id="##__ID__##" rows="10" cols="80"##__ATTRIBUTES__##>
##__DATA__##</textarea>##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'; -- the line break after the tag is ignored by browsers, and would otherwise be the first one of the value; existing DBs get it via ddl-textarea-template-20261224.sql
-- Browsers cannot hold every value in the inputs below; InputValue.java falls back to a text input for the others.
insert into template select -65, null, 'Input Item - Date', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="date" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -66, null, 'Input Item - Date and Time', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="datetime-local" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
-- The hidden input is what an unchecked checkbox or an empty radio group submits. It must come last: the first value counts.
insert into template select -67, null, 'Input Item - Checkbox', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="checkbox" name="##__NAME__##" id="##__ID__##" value="##__CHECKED-VALUE__##" ##__CHECKED__####__ATTRIBUTES__## />##__LABEL-RIGHT__##<input type="hidden" name="##__NAME__##" value="##__UNCHECKED-VALUE__##" />##__FIELD-ERROR__####__HELP__##</div>';
insert into template select -68, null, 'Input Item - Radio Group', 'org.awiki.kamikaze.summit.dto.render.DropDownFieldDto', '<div class="field">##__LABEL-LEFT__##<div class="field-options" role="radiogroup" id="##__ID__##" aria-labelledby="##__LABEL-ID__##"##__ATTRIBUTES__##>##__DATA__##</div>##__LABEL-RIGHT__##<input type="hidden" name="##__NAME__##" value="" />##__FIELD-ERROR__####__HELP__##</div>';
-- Display only. Neither protects the value: a hidden input can be changed by the user.
insert into template select -69, null, 'Input Item - Display Only', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<output class="field-display" id="##__ID__##"##__ATTRIBUTES__##>##__DATA__##</output>##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -70, null, 'Input Item - Display Only, Submitted', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<output class="field-display" id="##__ID__##"##__ATTRIBUTES__##>##__DATA__##</output><input type="hidden" name="##__NAME__##" value="##__DATA__##" />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
-- Never shows its value.
insert into template select -71, null, 'Input Item - Password', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="password" name="##__NAME__##" id="##__ID__##" autocomplete="new-password"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -72, null, 'Input Item - Email', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="email" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -73, null, 'Input Item - URL', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="url" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -74, null, 'Input Item - Decimal Number', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="number" name="##__NAME__##" id="##__ID__##" value="##__DATA__##" step="any"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>';
insert into template select -90, null, 'Help text (no input)', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-help" id="##__ID__##">##__DATA__##</div>';

-- Non-selectable template items belong in the -1000 range 
insert into template select -1000, null, 'Label', 'org.awiki.kamikaze.summit.dto.render.LabelDto', '<label class="##__LABEL-CLASS__##" ##__LABEL-FOR__## id="##__LABEL-ID__##">##__DATA__##</label>'; 
-- the following is a dropdown 'option' kvp which is a child template of dropdown
insert into template select -1063, -63, 'DropDown Option Item', 'org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto', '<option ##__SELECTED__## value="##__KEY__##">##__DATA__##</option>'; 
insert into template select -1068, -68, 'Radio Group Option Item', 'org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto', '<label class="field-option"><input type="radio" name="##__FIELD-NAME__##" ##__CHECKED__## value="##__KEY__##" /> ##__DATA__##</label>';

-- Numbers -89 through -80 are reserved for button items. note: button text is not showing TODO 2019-09-16
insert into template select -80, null, 'Input Item - Basic Submit', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="submit" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" /></div>';
insert into template select -81, null, 'Input Item - Javascript Button', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="button" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" onclick="##__DATA__##" /></div>';
insert into template select -82, null, 'Input Item - Javascript Submit', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="submit" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" onclick="Summit.Page.submit(this);" /></div>';
-- For destructive actions such as Delete. An optional static field source is the question to ask (plain text, no double quotes).
insert into template select -83, null, 'Input Item - Submit with confirmation', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="submit" class="summit-button-danger" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" data-confirm="##__DATA__##" onclick="return Summit.Page.confirmSubmit(this);" /></div>';
insert into template select -84, null, 'Input Item - Submit, secondary', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="submit" class="summit-button-secondary" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" /></div>';
-- The submitted value is replaced by its hash, see NewPasswordFields.
insert into template select -32000, null, 'Input Item - New password (stored as a hash)', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="password" name="##__NAME__##" id="##__ID__##" autocomplete="new-password" />##__LABEL-RIGHT__##</div>';

-- Page/region/form templates are <= -100

insert into template select -100, null, 'Summit Standard Page Style 1', 'org.awiki.kamikaze.summit.dto.render.PageDto', '<!DOCTYPE html> <html lang="en"> <head> <meta charset="utf-8" /> <meta name="viewport" content="width=device-width, initial-scale=1" /> <title>##__PAGE-NAME__## | ##__APPLICATION-NAME__##</title> <script src="##__CONTEXTPATH__##/js/mustache.min.js" type="text/javascript"></script> <script src="##__CONTEXTPATH__##/webjars/jquery/jquery.min.js" type="text/javascript"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-page.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report-reportinstance.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form-forminstance.js"></script> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.css" /> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/main.css" /> <script type="text/javascript"> /* initialise summit page variables. */ $( function() { Summit.Page.initialise("##__CONTEXTPATH__##", "##__APIPATH__##"); } ); </script> </head> <body class="thebody"> <a class="skip-link" href="#main">Skip to content</a> <header class="summit-header"><a class="summit-brand" href="##__APPLICATION-HOME__##">##__APPLICATION-NAME__##</a>##__NAVIGATION__##</header> <main class="main-content" id="main" tabindex="-1">##__BREADCRUMB__##<h1 class="page-title">##__PAGE-NAME__##</h1><div class="notification" id="summit-notification">##__NOTIFICATION__##</div>##__DATA__##</main> </body> </html>';
insert into template select -104, null, 'Summit Standard Page Style 1', 'org.awiki.kamikaze.summit.dto.edit.EditPageDto', '<!DOCTYPE html> <html> <head> <script src="##__CONTEXTPATH__##/js/mustache.min.js" type="text/javascript"></script> <script src="##__CONTEXTPATH__##/webjars/jquery/jquery.min.js" type="text/javascript"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-page.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report-reportinstance.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form-forminstance.js"></script> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/main.css" /> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.css" /> <script type="text/javascript"> /* initialise summit page variables. */ $( function() { Summit.Page.initialise("##__CONTEXTPATH__##", "##__APIPATH__##"); } ); </script> </head> <body class="thebody"> <div id="content"> <div class="main-menu" id="sidebar"></div> <div class="main-content" id="main">##__DATA__##</div> </div> </body> </html>';

-- navigation down the left instead of across the top, for applications with many entries
insert into template select -105, null, 'Summit Standard Page - Side Navigation', 'org.awiki.kamikaze.summit.dto.render.PageDto', '<!DOCTYPE html> <html lang="en"> <head> <meta charset="utf-8" /> <meta name="viewport" content="width=device-width, initial-scale=1" /> <title>##__PAGE-NAME__## | ##__APPLICATION-NAME__##</title> <script src="##__CONTEXTPATH__##/js/mustache.min.js" type="text/javascript"></script> <script src="##__CONTEXTPATH__##/webjars/jquery/jquery.min.js" type="text/javascript"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-page.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report-reportinstance.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form-forminstance.js"></script> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.css" /> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/main.css" /> <script type="text/javascript"> /* initialise summit page variables. */ $( function() { Summit.Page.initialise("##__CONTEXTPATH__##", "##__APIPATH__##"); } ); </script> </head> <body class="thebody summit-side-nav"> <a class="skip-link" href="#main">Skip to content</a> <header class="summit-header"><a class="summit-brand" href="##__APPLICATION-HOME__##">##__APPLICATION-NAME__##</a>##__NAVIGATION__##</header> <main class="main-content" id="main" tabindex="-1">##__BREADCRUMB__##<h1 class="page-title">##__PAGE-NAME__##</h1><div class="notification" id="summit-notification">##__NOTIFICATION__##</div>##__DATA__##</main> </body> </html>';

-- standard ir report includes search bar.
insert into template select -200, null, 'Summit Standard Interactive Report Style 1', 'org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/table.css" /> <h2 class="region-title">##__REGION-NAME__##</h2> <div class="searchBar"> <div class="search"> <form id="searchForm-##__REGION-ID__##" autocomplete="off" action="##__APIPATH__##/filter/json/##__REGION-ID__##" method="post"> <div class="search-image">&nbsp;</div> <div class="fieldgroup"> <div class="field"><input name="_ignoreCase" type="hidden" value="true" /><select class="filterType" id="filterType-##__REGION-ID__##" name="filterType" aria-label="Match"><option value="contains" selected="selected">Contains</option><option value="exact">Exact</option><option value="startsWith">Starts With</option><option value="endsWith">Ends With</option></select> <label for="searchInput-##__REGION-ID__##">Search:</label><input name="search" type="text" id="searchInput-##__REGION-ID__##" /> <input name="page" type="hidden" id="searchPage-##__REGION-ID__##" value="1"/> <label class="rowsLabel" for="searchRows-##__REGION-ID__##">Rows:</label><select id="searchRows-##__REGION-ID__##" name="rows"><option value="5">5</option><option value="10">10</option><option selected="selected" value="15">15</option><option value="20">20</option><option value="30">30</option><option value="50">50</option><option value="100">100</option><option value="200">200</option><option value="500">500</option><option value="1000">1000</option><option value="5000">5000</option><option value="0">All</option></select> <div class="searchButton"> <input value="Go" name="action" type="submit" id="searchButton-##__REGION-ID__##" /> <input value="Clear" name="action" type="button" class="clearSearchButton" id="clearSearchButton-##__REGION-ID__##" /> </div> </div> </div> </form> </div> </div> <div class="listContent"> <div class="region"> <div class="regionContent" id="regionFields-##__REGION-ID__##">##__DATA__##</div> <div class="regionContent" id="mustacheReportRegion-##__REGION-ID__##"></div> <div id="mustacheReportNav-##__REGION-ID__##" class="pagination"></div></div> <script type="text/javascript"> $( function() { Summit.Report.initialiseRegion("##__REGION-ID__##", "##__APIPATH__##/filter/json/##__REGION-ID__##"); } ); </script> </div> ';

insert into template select -101, null, 'Summit Standard Region Style 1', 'org.awiki.kamikaze.summit.dto.render.RegionDto', '<div class="region" id="mustacheReportRegion"><h2 class="region-title">##__REGION-NAME__##</h2>##__DATA__##</div>';
insert into template select -102, null, 'Summit - Internal Edit - Table', 'org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/table.css" /> <h2 class="region-title">##__REGION-NAME__##</h2> <div class="listContent"> <div class="region"> <div class="regionContent" id="regionFields-##__REGION-ID__##">##__DATA__##</div> <div class="regionContent" id="mustacheReportRegion-##__REGION-ID__##"></div> <div id="mustacheReportNav-##__REGION-ID__##" class="pagination"></div></div> <script type="text/javascript"> $( function() { Summit.Report.initialiseRegion("##__REGION-ID__##", "##__APIPATH__##/filter/json/##__REGION-ID__##"); } ); </script> </div> ';

insert into template select -103, null, 'Summit - Internal Edit - Form Region', 'org.awiki.kamikaze.summit.dto.edit.EditRegionDto', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/form.css" /> <div class="region" id="formRegion-##__REGION-ID__##"><h2 class="region-title">##__REGION-NAME__##</h2><form action="#" method="post" id="form-##__REGION-ID__##"><input type="hidden" name="_csrf" value="##__CSRF__##" /><input type="hidden" id="form-##__REGION-ID__##" name="__SUMMIT_FORM_ID__" value="form-##__REGION-ID__##" />##__DATA__##</form></div><script type="text/javascript"> /* initialise summit form, create and setup form instance */ $(document).ready( function() { Summit.Form.initialise(); var formId = "form-##__REGION-ID__##"; var templateHtml = null; var fInstance = Summit.Form.createNewFormInstance("##__REGION-ID__##", formId, templateHtml); }); </script>';

-- text and chart regions; the content comes first in ##__DATA__##, then the fields
insert into template select -120, null, 'Summit Text Region', 'org.awiki.kamikaze.summit.dto.render.RegionDto', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/regions.css" /> <div class="region" id="textRegion-##__REGION-ID__##"><h2 class="region-title">##__REGION-NAME__##</h2>##__DATA__##</div>';
insert into template select -121, null, 'Summit Chart Region', 'org.awiki.kamikaze.summit.dto.render.RegionDto', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/regions.css" /> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-chart.js"></script> <div class="region" id="chartRegion-##__REGION-ID__##"><h2 class="region-title">##__REGION-NAME__##</h2>##__DATA__##</div> <script type="text/javascript"> Summit.Chart.initialiseRegion("##__REGION-ID__##"); </script>';
insert into template select -122, null, 'IDE - Behaviour of the region form', 'org.awiki.kamikaze.summit.dto.render.FieldDto (IDE only)', '<div id="summit-ide-region-types" hidden>##__DATA__##</div> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-ide-region.js"></script>';

-- ID, TEMPLATE_ID, NAME
insert into page (select -10, id, 'Summit - Internal Edit - Page' from template where id = -100);

insert into application_page (select -10, id, (select id from page where name = 'Summit - Internal Edit - Page'), -10 from application where name = 'Summit - Internal Application');

insert into region  (select -10, id, 'Summit - Internal Edit - Regions Region', 'body1', 'Report', 'dml_report' from template where class_name = 'org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable' and description like 'Summit - Internal Edit - Table');
insert into region  (select -11, id, 'Summit - Internal Edit - Fields Region', 'body1', 'Report', 'dml_report' from template where class_name = 'org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable' and description like 'Summit - Internal Edit - Table');

-- ID, PAGE_ID, REGION_ID, REGION_NUM
insert into page_region select -10, (select id from page where name like 'Summit - Internal Edit - Page'), id, id from region where name like 'Summit - Internal Edit - Regions Region';
insert into page_region select -11, (select id from page where name like 'Summit - Internal Edit - Page'), id, id from region where name like 'Summit - Internal Edit - Fields Region';

-- Show regions on page
insert into source values (-10, 'select r.name, crp.description region_position, crt.description region_type, cst.description source_type from region r inner join page_region pr on r.id = pr.region_id inner join     application_page ap on ap.page_id = pr.page_id left outer join code_region_position crp on r.CODE_REGION_POSITION = crp.code left outer join code_region_type crt on r.CODE_REGION_TYPE = crt.code left outer join CODE_SOURCE_TYPE cst on r.SOURCE_TYPE_CODE = cst.code where ap.page_id = :hiddenPageId and ap.application_id = :hiddenApplicationId');

-- Show fields on page
insert into source values (-11, 'select f.name, ftc.description, fcst.description source_type, r.name, rcrt.description region_type from field f inner join region_field rf on f.id = rf.field_id inner join region r on rf.region_id = r.id inner join page_region pr on r.id = pr.region_id inner join     application_page ap on ap.page_id = pr.page_id left outer join code_field_type ftc on f.FIELD_TYPE_CODE = ftc.code left outer join code_region_position crp on r.CODE_REGION_POSITION = crp.code left outer join code_region_type rcrt on r.CODE_REGION_TYPE = rcrt.code left outer join CODE_SOURCE_TYPE fcst on f.SOURCE_TYPE_CODE = fcst.code where ap.page_id = :hiddenPageId and ap.application_id = :hiddenApplicationId order by r.name, rf.field_num asc');

-- ID, REGION_ID, SOURCE_ID
insert into region_source (select -10, id, -10 from region where name = 'Summit - Internal Edit - Regions Region');
insert into region_source (select -11, id, -11 from region where name = 'Summit - Internal Edit - Fields Region');

insert into FIELD values (-10, -60, 'hiddenPageId', 'static', 'NUMBER', null, null);
insert into FIELD values (-11, -60, 'hiddenApplicationId', 'static', 'NUMBER', null, null);
insert into FIELD values (-12, -50, 'region-table-sprt-link', 'static', 'TEXT', 'static', null); --Regions region
insert into FIELD values (-13, -50, 'region-table-sprt-link', 'static', 'TEXT', 'static', null); --Fields region

-- ID, REGION_ID, FIELD_ID, FIELD_NUM
insert into REGION_FIELD values (-10, -10, -10, 1);
insert into REGION_FIELD values (-11, -10, -11, 2);
insert into REGION_FIELD values (-14, -10, -12, 3);

-- Need to duplicate hiddenPageId,hiddenApplicationId fields in each region that uses them to search due to current summit limitations.
insert into REGION_FIELD values (-12, -11, -10, 1);
insert into REGION_FIELD values (-13, -11, -11, 2);
insert into REGION_FIELD values (-15, -11, -13, 3);

insert into source values (-13, '##__CONTEXTPATH__##/run/-1/-101'); -- link regions region to page -101
insert into source values (-12, '##__CONTEXTPATH__##/run/-1/-100'); -- link fields region to page -100

-- ID, FIELD_ID, SOURCE_ID, FLAG_DEFAULT_VALUE
insert into FIELD_SOURCE values (-12, -12, -12, 'Y');
insert into FIELD_SOURCE values (-13, -13, -13, 'Y');

commit;
