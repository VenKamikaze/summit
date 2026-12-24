/* Summit IDE (application -20000) - Page 8, part 2: page overview.
 *
 * /run/-20000/-28000?id=<pageId>[&applicationId=<id>]: everything that makes up one page, with links to the
 * forms: page settings (p4), regions (p5), processing (p8-3) and validations (p8-4).
 * The pages report links here. Needs summitdev-20261224-ide-p8-1-functions.sql.
 */

START TRANSACTION;

-- A form that is opened without its parameters (null) is empty, for a new record. The address is
-- relative to this page, because a queried value has no access to the context path.
drop function if exists summit_ide_page_overview(text);
create or replace function summit_ide_page_overview(p_id text, p_application_id text)
returns table (id bigint, application_id bigint, run_url text, info text)
language sql stable as $fn$
  select p.id, ap.application_id,
         '../' || ap.application_id || '/' || p.id,
         concat_ws(' ', 'Page', ap.page_num, 'of ' || coalesce(a.name, 'application ' || a.application_num) || ', id', p.id::text || '.',
                   'Run page opens it without ' || b.parameters || ', as for a new record.',
                   (select 'Also ' || string_agg('page ' || o.page_num || ' of ' || coalesce(oa.name, 'application ' || oa.application_num), ', ' order by o.id) || '.'
                      from application_page o join application oa on oa.id = o.application_id where o.page_id = p.id and o.id <> ap.id))
    from page p
    join application_page ap on ap.page_id = p.id
    join application a on a.id = ap.application_id
    left join lateral (select string_agg(distinct bind, ', ') as parameters
                         from page_processing pp
                         join page_processing_source pps on pps.page_processing_id = pp.id
                         join source s on s.id = pps.source_id, unnest(summit_ide_sql_binds(s.source)) bind
                        where pp.page_id = p.id and pp.processing_type_code = 'RENDER_PG1' and pps.source_type_code <> 'static') b on true
   where p.id::text = p_id
   order by ap.application_id::text is distinct from p_application_id, ap.id limit 1
$fn$;

create or replace function summit_ide_excerpt(p_text text) returns text
language sql immutable as $fn$
  select case when length(t) > 120 then left(t, 117) || '...' else t end from (select regexp_replace(trim(p_text), '\s+', ' ', 'g')) x(t)
$fn$;

-- How the reports show a condition: the buttons, or that there is more to it.
create or replace function summit_ide_condition_summary(p_type text, p_sql text) returns text
language sql immutable as $fn$
  select coalesce(concat_ws(' ', c.buttons, case when c.type <> 'none' then case when c.buttons is null then 'on a condition' else 'and a condition' end end), '')
    from summit_ide_condition_parts(p_type, p_sql) c
$fn$;

create or replace function summit_ide_processing_list(p_page_id bigint)
returns table (id bigint, point bigint, runs text, num bigint, does text, button text, source text, message text)
language sql stable as $fn$
  select pp.id, t.sort_order,
         case pp.processing_type_code when 'RENDER_PG1' then 'Page opens' when 'POST1' then 'Button pressed' when 'BRANCH1' then 'Then go to' else t.description end,
         pp.processing_num,
         case pps.source_type_code when 'dml_selrow' then 'Query one row' when 'dml_selcel' then 'Query one value' when 'dml_modify' then 'Change data'
              when 'static' then case when pp.processing_type_code = 'BRANCH1' then 'Address' else 'Fixed text' end else pps.source_type_code end,
         summit_ide_condition_summary(c.conditional_type_code, cs.source), summit_ide_excerpt(s.source), coalesce(pp.success_message, '')
    from page_processing pp
    join code_processing_type t on t.code = pp.processing_type_code
    left join lateral (select * from page_processing_source x where x.page_processing_id = pp.id order by x.id limit 1) pps on true
    left join source s on s.id = pps.source_id
    left join lateral (select * from page_processing_conditional x where x.page_processing_id = pp.id order by x.id limit 1) ppc on true
    left join conditional c on c.id = ppc.conditional_id
    left join source cs on cs.id = c.source_id
   where pp.page_id = p_page_id
$fn$;

create or replace function summit_ide_validation_list(p_page_id bigint)
returns table (id bigint, num bigint, name text, checks text, button text, message text)
language sql stable as $fn$
  select v.id, v.validation_num, v.name,
         case v.validation_type_code when 'NOT_NULL' then v.field_name || ' is filled in' when 'EXISTS' then 'Query finds a row: ' when 'NOTEXISTS' then 'Query finds no row: '
              else 'Query returns true: ' end || coalesce(summit_ide_excerpt(s.source), ''),
         summit_ide_condition_summary(c.conditional_type_code, cs.source), v.error_message
    from validation v
    left join source s on s.id = v.source_id
    left join lateral (select * from validation_conditional x where x.validation_id = v.id order by x.id limit 1) vc on true
    left join conditional c on c.id = vc.conditional_id
    left join source cs on cs.id = c.source_id
   where v.page_id = p_page_id
$fn$;

---------------------------------------------------------------------------
-- Metadata: ids -28099..-28000
---------------------------------------------------------------------------

delete from validation_conditional where id between -28099 and -28000;
delete from validation where id between -28099 and -28000;
delete from page_processing_conditional where id between -28099 and -28000;
delete from page_processing_source_select where id between -28099 and -28000;
delete from page_processing_source where id between -28099 and -28000;
delete from page_processing where id between -28099 and -28000;
delete from field_conditional where id between -28099 and -28000;
delete from conditional where id between -28099 and -28000;
delete from field_label where id between -28099 and -28000;
delete from label where id between -28099 and -28000;
delete from field_source where id between -28099 and -28000;
delete from region_field where id between -28099 and -28000;
delete from field where id between -28099 and -28000;
delete from region_source where id between -28099 and -28000;
delete from page_region where id between -28099 and -28000;
delete from region where id between -28099 and -28000;
delete from source where id between -28099 and -28000;
delete from application_page where id between -28099 and -28000;
delete from page where id between -28099 and -28000;

-- Page -28000: Page overview
insert into page (id, template_id, name) values
  (-28000, -100, 'Page overview');
insert into application_page (id, application_id, page_id, page_num) values
  (-28000, -20000, -28000, 20);
insert into source (id, source) values
  (-28000, 'window.open(document.getElementById(''-28002'').value);'),
  (-28001, 'location.href=''##__CONTEXTPATH__##/run/-20000/-20102?pageParams=id:'' + document.getElementById(''-28000'').value + '',applicationId:'' + document.getElementById(''-28001'').value;'),
  (-28002, 'select id, application_id, run_url, info from summit_ide_page_overview(:id, :applicationId)'),
  (-28003, 'select r.id as _id, pr.region_num as "Order", r.name as "Region", r.code_region_type || case when r.code_region_type = ''Chart'' then '': '' || coalesce(r.chart_type, ''bar'') else '''' end as "Type", (select count(*) from region_field rf where rf.region_id = r.id) as "Fields", case pr.width when ''half'' then ''Half'' when ''third'' then ''One third'' when ''twothirds'' then ''Two thirds'' else ''Full'' end as "Width", summit_ide_region_shown(r.id, pr.page_id) as "Shown" from page_region pr join region r on r.id = pr.region_id where pr.page_id = :id order by pr.region_num, pr.id'),
  (-28004, 'select concat(''-23100?pageParams=pageId:'', CAST(:id as VARCHAR), '',applicationId:'', CAST(:applicationId as VARCHAR), '',id:'')'),
  (-28005, 'What the page shows, from top to bottom: reports, forms, texts and charts. Open a region to add fields and buttons to it.'),
  (-28006, 'location.href=''##__CONTEXTPATH__##/run/-20000/-23100?pageParams=id:0,pageId:'' + document.getElementById(''-28006'').value + '',applicationId:'' + document.getElementById(''-28001'').value;'),
  (-28007, 'select id as _id, runs as "Runs", num as "Order", does as "Does", button as "When button", source as "Source", message as "Success message" from summit_ide_processing_list(CAST(:id as BIGINT)) order by point, num, id'),
  (-28008, '##__CONTEXTPATH__##/run/-20000/-28100?pageParams=id:'),
  (-28009, 'What the page does: load a row into a form when it opens, change data when a button is pressed, and then go to another page.'),
  (-28010, 'location.href=''##__CONTEXTPATH__##/run/-20000/-28100?pageParams=id:0,pageId:'' + document.getElementById(''-28010'').value;'),
  (-28011, 'select id as _id, num as "Order", name as "Validation", checks as "Checks", button as "When button", message as "Error message" from summit_ide_validation_list(CAST(:id as BIGINT)) order by num, id'),
  (-28012, '##__CONTEXTPATH__##/run/-20000/-28200?pageParams=id:'),
  (-28013, 'Checks on the input when a button is pressed. If one fails, its message is shown and no processing runs.'),
  (-28014, 'location.href=''##__CONTEXTPATH__##/run/-20000/-28200?pageParams=id:0,pageId:'' + document.getElementById(''-28014'').value;'),
  -- Copy and delete: the pages are in summitdev-20261224-ide-p9-lifecycle.sql
  (-28015, 'location.href=''##__CONTEXTPATH__##/run/-20000/-29400?id='' + document.getElementById(''-28000'').value + ''&applicationId='' + document.getElementById(''-28001'').value;'),
  (-28016, 'location.href=''##__CONTEXTPATH__##/run/-20000/-29500?id='' + document.getElementById(''-28000'').value + ''&applicationId='' + document.getElementById(''-28001'').value;'),
  (-28017, 'select 1 from page p where p.id = :id and not summit_ide_has_ide_page(''page'', p.id)'),
  (-28018, 'select 1 from application_page ap where ap.page_id = :id and ap.application_id = :applicationId and not summit_ide_is_protected(ap.application_id)');
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-28000, -28017, 'dml_selcel', 'EXISTS'),
  (-28001, -28018, 'dml_selcel', 'EXISTS');
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-28000, -103, 'Page', 'body1', 'Form', 'static'),
  (-28001, -102, 'Regions', 'body1', 'Report', 'dml_report'),
  (-28002, -102, 'Processing', 'body1', 'Report', 'dml_report'),
  (-28003, -102, 'Validations', 'body1', 'Report', 'dml_report');
insert into page_region (id, page_id, region_id, region_num) values
  (-28000, -28000, -28000, 1),
  (-28001, -28000, -28001, 2),
  (-28002, -28000, -28002, 3),
  (-28003, -28000, -28003, 4);
insert into region_source (id, region_id, source_id) values
  (-28000, -28001, -28003),
  (-28001, -28002, -28007),
  (-28002, -28003, -28011);
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-28000, -60, 'id', 'static', 'NUMBER', null),
  (-28001, -60, 'applicationId', 'static', 'NUMBER', null),
  (-28002, -60, 'run_url', 'static', 'NUMBER', null),
  (-28003, -90, 'page_info', 'static', 'TEXT', null),
  (-28004, -81, 'Run page', 'static', 'SUBMIT', 'static'),
  (-28005, -81, 'Page settings', 'static', 'SUBMIT', 'static'),
  (-28006, -60, 'id', 'static', 'NUMBER', null),
  (-28020, -60, 'applicationId', 'static', 'NUMBER', null),
  (-28007, -50, 'regions-sprt-link', 'static', 'TEXT', 'dml_selcel'),
  (-28008, -90, 'help_regions', 'static', 'TEXT', 'static'),
  (-28009, -81, 'Create region', 'static', 'SUBMIT', 'static'),
  (-28010, -60, 'id', 'static', 'NUMBER', null),
  (-28011, -50, 'processing-sprt-link', 'static', 'TEXT', 'static'),
  (-28012, -90, 'help_processing', 'static', 'TEXT', 'static'),
  (-28013, -81, 'Create processing', 'static', 'SUBMIT', 'static'),
  (-28014, -60, 'id', 'static', 'NUMBER', null),
  (-28015, -50, 'validations-sprt-link', 'static', 'TEXT', 'static'),
  (-28016, -90, 'help_validations', 'static', 'TEXT', 'static'),
  (-28017, -81, 'Create validation', 'static', 'SUBMIT', 'static'),
  (-28018, -81, 'Copy page', 'static', 'SUBMIT', 'static'),
  (-28019, -81, 'Delete page', 'static', 'SUBMIT', 'static');
insert into field_conditional (id, field_id, conditional_id) values
  (-28000, -28018, -28000),
  (-28001, -28019, -28001);
insert into region_field (id, region_id, field_id, field_num) values
  (-28000, -28000, -28000, 1),
  (-28001, -28000, -28001, 2),
  (-28002, -28000, -28002, 3),
  (-28003, -28000, -28003, 4),
  (-28004, -28000, -28004, 5),
  (-28005, -28000, -28005, 6),
  (-28018, -28000, -28018, 7),
  (-28019, -28000, -28019, 8),
  (-28006, -28001, -28006, 1),
  (-28007, -28001, -28007, 2),
  (-28020, -28001, -28020, 5),
  (-28008, -28001, -28008, 3),
  (-28009, -28001, -28009, 4),
  (-28010, -28002, -28010, 1),
  (-28011, -28002, -28011, 2),
  (-28012, -28002, -28012, 3),
  (-28013, -28002, -28013, 4),
  (-28014, -28003, -28014, 1),
  (-28015, -28003, -28015, 2),
  (-28016, -28003, -28016, 3),
  (-28017, -28003, -28017, 4);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-28000, -28004, -28000, 'Y'),
  (-28001, -28005, -28001, 'Y'),
  (-28002, -28007, -28004, 'Y'),
  (-28003, -28008, -28005, 'Y'),
  (-28004, -28009, -28006, 'Y'),
  (-28005, -28011, -28008, 'Y'),
  (-28006, -28012, -28009, 'Y'),
  (-28007, -28013, -28010, 'Y'),
  (-28008, -28015, -28012, 'Y'),
  (-28009, -28016, -28013, 'Y'),
  (-28010, -28017, -28014, 'Y'),
  (-28011, -28018, -28015, 'Y'),
  (-28012, -28019, -28016, 'Y');
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-28000, -28000, 'RENDER_PG1', 1, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-28000, -28000, -28002, 'dml_selrow');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-28000, -28000, 0, 'id'),
  (-28001, -28000, 1, 'applicationId'),
  (-28002, -28000, 2, 'run_url'),
  (-28003, -28000, 3, 'page_info');

commit;
