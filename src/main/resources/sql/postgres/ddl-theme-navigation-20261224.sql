/* DDL and template delta 2026-12-24: navigation, breadcrumbs, page titles and theme.
 *
 *  - NAVIGATION_ENTRY and PAGE_BREADCRUMB tables (see doc/metadata-authoring-guide.md).
 *  - Page template -100 shows the application's navigation, the breadcrumb and the page
 *    name; -105 is the same with the navigation down the left.
 *  - Region templates -101 and -103 show the region name.
 *  - Report region templates -200 and -102 do too. They are patched, so load this after
 *    ddl-runtime-templates-20261224.sql, as name order does.
 *  - Button templates -80 to -83 have the field-button class.
 *
 * Replaces the source of all but the patched templates: move your own changes to them to a template
 * with an id of your own first.
 *
 * Re-runnable. ddl.sql and setup-backend.sql have the same content for fresh databases.
 */

START TRANSACTION;

-- Navigation of an application. An entry links to a page (without parameters) or
-- a URL, or neither if it only groups its children. An application without entries
-- lists its pages that need no parameters.
create table if not exists NAVIGATION_ENTRY
(
  ID bigint primary key,
  APPLICATION_ID bigint not null references APPLICATION(ID) on delete cascade,
  PARENT_ID bigint references NAVIGATION_ENTRY(ID) on delete cascade,
  NAVIGATION_NUM bigint not null,
  LABEL character varying(200) not null,
  PAGE_ID bigint, -- PAGE(ID), see summit_delete_page_links
  URL character varying(4000)
);

-- Where a page sits in its application. SOURCE is a query returning one row: the
-- label of this page, then the parameters of the parent page (column name = parameter
-- name). Its binds are the parameters of this page, always VARCHAR, null if not passed.
create table if not exists PAGE_BREADCRUMB
(
  ID bigint primary key,
  PAGE_ID bigint not null unique, -- PAGE(ID), see summit_delete_page_links
  PARENT_PAGE_ID bigint,
  SOURCE text
);

-- Deletes the navigation entries and breadcrumb of a deleted page. It runs at the end of
-- the transaction and only if the page is still gone: metadata files delete and re-insert
-- their pages, which must not lose rows that other files own. A foreign key cannot do that.
create or replace function summit_delete_page_links() returns trigger as $$
begin
  if not exists (select 1 from page where id = old.id) then
    delete from navigation_entry where page_id = old.id;
    delete from page_breadcrumb where page_id = old.id;
    update page_breadcrumb set parent_page_id = null where parent_page_id = old.id;
  end if;
  return null;
end $$ language plpgsql;

drop trigger if exists page_delete_links on PAGE;
create constraint trigger page_delete_links after delete on PAGE
  deferrable initially deferred for each row execute function summit_delete_page_links();

create sequence if not exists navigation_entry_seq start 1;
create sequence if not exists page_breadcrumb_seq start 1;

insert into template (id, parent_id, description, class_name, source) values
(-80, null, 'Input Item - Basic Submit', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="submit" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" /></div>'),
(-81, null, 'Input Item - Javascript Button', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="button" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" onclick="##__DATA__##" /></div>'),
(-100, null, 'Summit Standard Page Style 1', 'org.awiki.kamikaze.summit.dto.render.PageDto', '<!DOCTYPE html> <html lang="en"> <head> <meta charset="utf-8" /> <meta name="viewport" content="width=device-width, initial-scale=1" /> <title>##__PAGE-NAME__## | ##__APPLICATION-NAME__##</title> <script src="##__CONTEXTPATH__##/js/mustache.min.js" type="text/javascript"></script> <script src="##__CONTEXTPATH__##/webjars/jquery/jquery.min.js" type="text/javascript"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-page.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report-reportinstance.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form-forminstance.js"></script> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.css" /> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/main.css" /> <script type="text/javascript"> /* initialise summit page variables. */ $( function() { Summit.Page.initialise("##__CONTEXTPATH__##", "##__APIPATH__##"); } ); </script> </head> <body class="thebody"> <a class="skip-link" href="#main">Skip to content</a> <header class="summit-header"><a class="summit-brand" href="##__APPLICATION-HOME__##">##__APPLICATION-NAME__##</a>##__NAVIGATION__##</header> <main class="main-content" id="main" tabindex="-1">##__BREADCRUMB__##<h1 class="page-title">##__PAGE-NAME__##</h1><div class="notification" id="summit-notification">##__NOTIFICATION__##</div>##__DATA__##</main> </body> </html>'),
(-101, null, 'Summit Standard Region Style 1', 'org.awiki.kamikaze.summit.dto.render.RegionDto', '<div class="region" id="mustacheReportRegion"><h2 class="region-title">##__REGION-NAME__##</h2>##__DATA__##</div>'),
(-103, null, 'Summit - Internal Edit - Form Region', 'org.awiki.kamikaze.summit.dto.edit.EditRegionDto', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/form.css" /> <div class="region" id="formRegion-##__REGION-ID__##"><h2 class="region-title">##__REGION-NAME__##</h2><form action="#" method="post" id="form-##__REGION-ID__##"><input type="hidden" name="_csrf" value="##__CSRF__##" /><input type="hidden" id="form-##__REGION-ID__##" name="__SUMMIT_FORM_ID__" value="form-##__REGION-ID__##" />##__DATA__##</form></div><script type="text/javascript"> /* initialise summit form, create and setup form instance */ $(document).ready( function() { Summit.Form.initialise(); var formId = "form-##__REGION-ID__##"; var templateHtml = null; var fInstance = Summit.Form.createNewFormInstance("##__REGION-ID__##", formId, templateHtml); }); </script>'),
(-105, null, 'Summit Standard Page - Side Navigation', 'org.awiki.kamikaze.summit.dto.render.PageDto', '<!DOCTYPE html> <html lang="en"> <head> <meta charset="utf-8" /> <meta name="viewport" content="width=device-width, initial-scale=1" /> <title>##__PAGE-NAME__## | ##__APPLICATION-NAME__##</title> <script src="##__CONTEXTPATH__##/js/mustache.min.js" type="text/javascript"></script> <script src="##__CONTEXTPATH__##/webjars/jquery/jquery.min.js" type="text/javascript"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-page.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-report-reportinstance.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form.js"></script> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-form-forminstance.js"></script> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/webjars/jquery-ui/jquery-ui.min.css" /> <link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/main.css" /> <script type="text/javascript"> /* initialise summit page variables. */ $( function() { Summit.Page.initialise("##__CONTEXTPATH__##", "##__APIPATH__##"); } ); </script> </head> <body class="thebody summit-side-nav"> <a class="skip-link" href="#main">Skip to content</a> <header class="summit-header"><a class="summit-brand" href="##__APPLICATION-HOME__##">##__APPLICATION-NAME__##</a>##__NAVIGATION__##</header> <main class="main-content" id="main" tabindex="-1">##__BREADCRUMB__##<h1 class="page-title">##__PAGE-NAME__##</h1><div class="notification" id="summit-notification">##__NOTIFICATION__##</div>##__DATA__##</main> </body> </html>')
on conflict (id) do update set description = excluded.description, class_name = excluded.class_name, source = excluded.source;

update template
set source = replace(source, '<div style="clear: both;"></div>', '<h2 class="region-title">##__REGION-NAME__##</h2>')
where id in (-200, -102) and source not like '%##__REGION-NAME__##%';

update template
set source = replace(source, '<div class="field">', '<div class="field field-button">')
where id in (-82, -83);

commit;
