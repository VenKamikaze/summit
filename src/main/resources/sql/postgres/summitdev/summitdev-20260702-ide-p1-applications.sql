/* Summit IDE (application -20000) - Page 1: Applications list.
 *
 * Report of all applications with:
 *  - row click -> application edit form (page -21100, built next; shows
 *    "does not exist" until then)
 *  - Create button -> same form page with no id (blank form)
 *
 * See doc/ide-plan.md. ID block for this page: -21000..-21099.
 * Re-runnable: deletes its own rows first.
 */

START TRANSACTION;

-- What an application is to the developer: '' for one of their own.
-- The example is test_dml.sql. Summit's own are those of IdeAccess.IDE_APPLICATION_IDS.
create or replace function summit_ide_application_kind(p_id bigint, p_application_num bigint, p_name text) returns text
language sql immutable as $fn$
  select case when p_id in (-1, -10000, -20000) then 'Part of Summit'
              when p_application_num = 1 and p_name = 'Test Application' then 'Example' else '' end
$fn$;

-- Introduction for an installation without applications, see the end of this file
delete from field_conditional where id = -21060;
delete from conditional where id = -21060;
delete from field_source where id = -21060;
delete from region_field where id = -21060;
delete from field where id = -21060;
delete from source where id in (-21060, -21061);

-- Buttons to the pages of summitdev-20261224-ide-p9-lifecycle.sql, see the end of this file
delete from field_source where id in (-21050);
delete from region_field where id in (-21050);
delete from field where id in (-21050);
delete from source where id in (-21050);

delete from field_source where id in (-21001, -21002, -21003);
delete from region_field where id in (-21001, -21002, -21003);
delete from field where id in (-21001, -21002, -21003);
delete from region_source where id = -21000;
delete from source where id in (-21000, -21001, -21002, -21003);
delete from page_region where id = -21000;
delete from region where id = -21000;
delete from application_page where id = -21000;
delete from page where id = -21000;

-- Page (template -100 = Summit Standard Page Style 1)
insert into page (id, template_id, "name")
values (-21000, -100, 'Applications');

insert into application_page (id, application_id, page_id, page_num)
values (-21000, -20000, -21000, 1);

-- Report region (template -200 = Summit Standard Interactive Report Style 1)
insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-21000, -200, 'Applications', 'body1', 'Report', 'dml_report');

insert into page_region (id, page_id, region_id, region_num)
values (-21000, -21000, -21000, 1);

-- Report source. The column _id is the key for the row links; summit-report.js does not show it.
-- The developer's own applications come first.
insert into source (id, "source")
values (-21000, 'select id as _id, application_num as "Application Number", name as "Application Name", summit_ide_application_kind(id, application_num, name) as "Kind" from application order by summit_ide_application_kind(id, application_num, name), name, id');

insert into region_source (id, region_id, source_id)
values (-21000, -21000, -21000);

-- Row link (template -50): renders hidden input id="region--21000-sprt-link";
-- the report JS appends the clicked row''s id value to this URL prefix.
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-21001, -50, 'applications-sprt-link', 'static', 'TEXT', 'static');

insert into region_field (id, region_id, field_id, field_num)
values (-21001, -21000, -21001, 1);

insert into source (id, "source")
values (-21001, '##__CONTEXTPATH__##/run/-20000/-21100?pageParams=id:');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-21001, -21001, -21001, 'Y');

-- 'New with Details' button (template -81 = Javascript Button). field_type_code SUBMIT is
-- the codetable''s generic button type; button behaviour comes from the
-- template id range (-80..-89), see FieldService.BUTTONS_PREDICATE.
-- default_source_type_code must be set when field_source.flag_default_value
-- is Y, or field rendering fails with "No service found for sourceType=null".
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-21002, -81, 'New with Details', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num)
values (-21002, -21000, -21002, 4);

-- id:0 puts the form in "create" mode: the id never exists, and the form page's
-- render processing requires an :id parameter to be present.
insert into source (id, "source")
values (-21002, 'location.href=''##__CONTEXTPATH__##/run/-20000/-21100?pageParams=id:0'';');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-21002, -21002, -21002, 'Y');

---------------------------------------------------------------------------
-- Import: the pages are in summitdev-20261224-ide-p9-lifecycle.sql
---------------------------------------------------------------------------

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-21050, -81, 'Import', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-21050, -21000, -21050, 20);

insert into source (id, "source") values
  (-21050, 'location.href=''##__CONTEXTPATH__##/run/-20000/-29200'';');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-21050, -21050, -21050, 'Y');

-- 'Create Application' (quick start): a new application from just a name, then straight to the
-- pages-from-a-table wizard (summitdev-20261224-ide-p7-wizard.sql).
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-21003, -81, 'Create Application', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num)
values (-21003, -21000, -21003, 3);

insert into source (id, "source")
values (-21003, 'location.href=''##__CONTEXTPATH__##/run/-20000/-26200'';');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-21003, -21003, -21003, 'Y');

-- Introduction, as long as there are no applications of the developer's own
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-21060, -90, 'introduction', 'static', 'TEXT', 'static');

insert into region_field (id, region_id, field_id, field_num)
values (-21060, -21000, -21060, 2);

insert into source (id, "source") values
  (-21060, 'A Summit application is a set of pages with reports and forms on the tables of this database. You build it here, by filling in forms, and every change shows as soon as you save it.

To make your first one:
1. Press Create Application and give it a name.
2. Choose a table with a primary key. If you have none, press New Table to describe its columns, or From a Spreadsheet to paste cells or load a CSV file. Summit makes a report and a form for the table.
3. Run the application. The bar at the bottom of its pages leads back to where each part is edited.

A worked example is in doc/getting-started.md of the Summit source.'),
  (-21061, 'select 1 where exists (select 1 from application where summit_ide_application_kind(id, application_num, name) = '''')');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-21060, -21060, -21060, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-21060, -21061, 'dml_selcel', 'NOTEXISTS');

insert into field_conditional (id, field_id, conditional_id)
values (-21060, -21060, -21060);

COMMIT;
