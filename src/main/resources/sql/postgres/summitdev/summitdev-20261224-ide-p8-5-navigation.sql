/* Summit IDE (application -20000) - Page 8, part 5: navigation of an application.
 *
 * /run/-20000/-28300?applicationId=<applicationId>              the entries
 * /run/-20000/-28400?pageParams=id:0,applicationId:<id>         (create)
 * /run/-20000/-28400?pageParams=id:<entryId>                    (edit)
 *
 * Linked from the application form (p2). Needs summitdev-20261224-ide-p8-1-functions.sql.
 */

START TRANSACTION;

-- The entries as a tree: ordered by path, indented below their heading. The path holds pairs of
-- number and id, so that an entry sorts after its parent and before its parent's next sibling.
create or replace function summit_ide_navigation_list(p_application_id bigint)
returns table (id bigint, entry text, opens text, num bigint, path bigint[], ids bigint[])
language sql stable as $fn$
  with recursive tree as (
    select e.id, 0 as depth, array[e.navigation_num, e.id] as path, array[e.id] as ids from navigation_entry e
     where e.application_id = p_application_id and e.parent_id is null
    union all
    select e.id, t.depth + 1, t.path || array[e.navigation_num, e.id], t.ids || e.id from navigation_entry e join tree t on e.parent_id = t.id
  )
  select e.id, repeat('– ', t.depth) || e.label, coalesce(p.name, 'Page ' || e.page_id, e.url, '(heading)'), e.navigation_num, t.path, t.ids
    from tree t join navigation_entry e on e.id = t.id left join page p on p.id = e.page_id
$fn$;

-- The menu of an application without entries, as NavigationServiceImpl.getDefaultNavigation makes it.
create or replace function summit_ide_default_navigation(p_application_id bigint)
returns table (num bigint, label text, page_id bigint)
language sql stable as $fn$
  select row_number() over (order by x.page_num, x.id), x.label, x.page_id
    from (select distinct on (p.id) ap.id, ap.page_num, p.id as page_id, coalesce(nullif(trim(p.name), ''), 'Page ' || p.id) as label
            from application_page ap join page p on p.id = ap.page_id
           where ap.application_id = p_application_id
             and not exists (select 1 from page_processing pp where pp.page_id = p.id and pp.processing_type_code = 'RENDER_PG1')
             and not exists (select 1 from page_region pr
                               join region r on r.id = pr.region_id
                               join region_source rs on rs.region_id = r.id
                               join source s on s.id = rs.source_id, unnest(summit_ide_sql_binds(s.source)) bind
                              where pr.page_id = p.id and r.source_type_code like 'dml\_%' and bind !~ '^\d')
           order by p.id, ap.page_num, ap.id) x
$fn$;

-- Makes entries of that menu, except for p_page_id. Returns the number that this page has in it.
create or replace function summit_ide_keep_navigation(p_application_id bigint, p_page_id bigint) returns bigint
language plpgsql as $fn$
declare
  v_first constant int := 7; -- NavigationServiceImpl.MAX_DEFAULT_ENTRIES - 1: what is not under More
  v_more bigint;
  item record;
begin
  for item in select d.*, count(*) over () as total from summit_ide_default_navigation(p_application_id) d order by d.num loop
    if item.total > v_first + 1 and item.num > v_first and v_more is null then
      v_more := summit_ide_next_id('navigation_entry');
      insert into navigation_entry (id, application_id, navigation_num, label) values (v_more, p_application_id, item.num * 10, 'More');
    end if;
    if item.page_id is distinct from p_page_id then
      insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id)
      values (summit_ide_next_id('navigation_entry'), p_application_id, v_more, item.num * 10, item.label, item.page_id);
    end if;
  end loop;
  return (select d.num * 10 from summit_ide_default_navigation(p_application_id) d where d.page_id = p_page_id and (v_more is null or d.num <= v_first));
end
$fn$;

-- Creates or updates an entry. Returns its id. p_keep is Y to make entries of the menu that the first one would replace.
drop function if exists summit_ide_save_navigation(text, text, text, text, text, text, text);
create or replace function summit_ide_save_navigation(p_id text, p_application_id text, p_label text, p_page_id text, p_url text, p_parent_id text, p_num text, p_keep text)
returns text language plpgsql as $fn$
declare
  v_application bigint := p_application_id::bigint;
  v_page bigint := nullif(p_page_id, 'none')::bigint;
  v_parent bigint := nullif(p_parent_id, 'none')::bigint;
  v_url text := nullif(trim(p_url), '');
  v_num bigint := summit_ide_whole_number('Order', p_num);
  v_id bigint;
  shown navigation_entry;
begin
  select * into shown from navigation_entry where id::text = p_id;
  if shown.id is not null and summit_ide_same(shown.label, p_label) and shown.page_id is not distinct from v_page and summit_ide_same(shown.url, p_url)
     and shown.parent_id is not distinct from v_parent and shown.navigation_num is not distinct from v_num then
    return p_id;
  end if;
  if v_page is not null and v_url is not null then
    raise exception 'Choose a page or enter an address, not both.';
  end if;
  if v_url !~* '^(/|https?://|mailto:)' then
    raise exception 'The address must start with / for a page of Summit, or with https:// for another site.';
  end if;
  if exists (with recursive above as (
               select e.id, e.parent_id from navigation_entry e where e.id = v_parent
               union select e.id, e.parent_id from navigation_entry e join above a on e.id = a.parent_id)
             select 1 from above where id::text = p_id) then
    raise exception 'An entry cannot be below itself.';
  end if;
  if p_keep = 'Y' and not exists (select 1 from navigation_entry where application_id = v_application) then
    v_num := coalesce(v_num, summit_ide_keep_navigation(v_application, v_page));
  end if;
  if v_num is null then
    select coalesce(max(navigation_num), 0) + 10 into v_num from navigation_entry
     where application_id = v_application and parent_id is not distinct from v_parent and id::text <> p_id;
  end if;
  update navigation_entry set label = trim(p_label), page_id = v_page, url = v_url, parent_id = v_parent, navigation_num = v_num
   where id::text = p_id returning id into v_id;
  if v_id is null then
    insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id, url)
    values (summit_ide_next_id('navigation_entry'), v_application, v_parent, v_num, trim(p_label), v_page, v_url) returning id into v_id;
  end if;
  return v_id::text;
end
$fn$;

---------------------------------------------------------------------------
-- Metadata: ids -28499..-28300
---------------------------------------------------------------------------

delete from validation_conditional where id between -28499 and -28300;
delete from validation where id between -28499 and -28300;
delete from page_processing_conditional where id between -28499 and -28300;
delete from page_processing_source_select where id between -28499 and -28300;
delete from page_processing_source where id between -28499 and -28300;
delete from page_processing where id between -28499 and -28300;
delete from field_conditional where id between -28499 and -28300;
delete from conditional where id between -28499 and -28300;
delete from field_label where id between -28499 and -28300;
delete from label where id between -28499 and -28300;
delete from field_source where id between -28499 and -28300;
delete from region_field where id between -28499 and -28300;
delete from field where id between -28499 and -28300;
delete from region_source where id between -28499 and -28300;
delete from page_region where id between -28499 and -28300;
delete from region where id between -28499 and -28300;
delete from source where id between -28499 and -28300;
delete from application_page where id between -28499 and -28300;
delete from page where id between -28499 and -28300;

-- Page -28300: Navigation
insert into page (id, template_id, name) values
  (-28300, -100, 'Navigation');
insert into application_page (id, application_id, page_id, page_num) values
  (-28300, -20000, -28300, 23);
insert into source (id, source) values
  (-28300, 'select id as _id, entry as "Entry", opens as "Opens", num as "Order" from summit_ide_navigation_list(CAST(:applicationId as BIGINT)) order by path'),
  (-28301, '##__CONTEXTPATH__##/run/-20000/-28400?pageParams=id:'),
  (-28302, 'The menu of the application. Without entries it lists the pages that can be opened without parameters. The first entry you create replaces that list, or adds to it.'),
  (-28303, 'location.href=''##__CONTEXTPATH__##/run/-20000/-28400?pageParams=id:0,applicationId:'' + document.getElementById(''-28300'').value;');
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-28300, -200, 'Navigation', 'body1', 'Report', 'dml_report');
insert into page_region (id, page_id, region_id, region_num) values
  (-28300, -28300, -28300, 1);
insert into region_source (id, region_id, source_id) values
  (-28300, -28300, -28300);
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-28300, -60, 'applicationId', 'static', 'NUMBER', null),
  (-28301, -50, 'navigation-sprt-link', 'static', 'TEXT', 'static'),
  (-28302, -90, 'help_navigation', 'static', 'TEXT', 'static'),
  (-28303, -81, 'Create entry', 'static', 'SUBMIT', 'static');
insert into region_field (id, region_id, field_id, field_num) values
  (-28300, -28300, -28300, 1),
  (-28301, -28300, -28301, 2),
  (-28302, -28300, -28302, 3),
  (-28303, -28300, -28303, 4);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-28300, -28301, -28301, 'Y'),
  (-28301, -28302, -28302, 'Y'),
  (-28302, -28303, -28303, 'Y');

-- Page -28400: Navigation entry
insert into page (id, template_id, name) values
  (-28400, -100, 'Navigation entry');
insert into application_page (id, application_id, page_id, page_num) values
  (-28400, -20000, -28400, 24);
insert into source (id, source) values
  (-28400, 'select ''none'', ''(none)'' union all select CAST(page_id as VARCHAR), label from (select p.id as page_id, coalesce(p.name, ''Page'') || '' ('' || ap.page_num || '')'' as label from application_page ap join page p on p.id = ap.page_id where ap.application_id = CAST(:applicationId as BIGINT) order by ap.page_num, p.id) t union all select CAST(p.id as VARCHAR), coalesce(p.name, ''Page'') || '' (of another application)'' from page p where CAST(p.id as VARCHAR) = :page_id and not exists (select 1 from application_page ap where ap.page_id = p.id and ap.application_id = CAST(:applicationId as BIGINT))'),
  (-28401, 'Choose a page that can be opened on its own, such as a report. A form page needs to know which row to show.'),
  (-28402, 'For anything else: /run/&lt;application id&gt;/&lt;page id&gt;?name=value, or the full address of another site. Without a page and an address the entry is a heading for the entries below it.'),
  (-28403, 'select ''none'', ''(top level)'' union all select CAST(id as VARCHAR), entry from (select id, entry, path from summit_ide_navigation_list(CAST(:applicationId as BIGINT)) where not ids && array[coalesce(CAST(:id as BIGINT), 0)] order by path) t'),
  (-28404, 'Entries are ordered by this number within their level. Leave it blank to add this one at the end.'),
  (-28405, 'select 1 from navigation_entry where id = :id'),
  (-28415, 'Y'),
  (-28416, 'select 1 where coalesce(:id, 0) = 0 and not exists (select 1 from navigation_entry where application_id = :applicationId) and exists (select 1 from summit_ide_default_navigation(CAST(:applicationId as BIGINT)))'),
  (-28406, 'Delete this entry, and the entries below it?'),
  (-28407, 'select id, application_id, label, coalesce(CAST(page_id as VARCHAR), ''none''), url, coalesce(CAST(parent_id as VARCHAR), ''none''), navigation_num from navigation_entry where CAST(id as VARCHAR) = :id'),
  (-28408, 'select summit_ide_save_navigation(:id, :applicationId, :label, :page_id, :url, :parent_id, :navigation_num, :keep)'),
  (-28409, 'select ''true'' where :REQUEST = ''Save'''),
  (-28410, 'select ''true'' where :REQUEST = ''Update'''),
  (-28411, 'delete from navigation_entry where CAST(id as VARCHAR) = :id returning id'),
  (-28412, 'select ''true'' where :REQUEST = ''Delete'''),
  (-28413, '/run/-20000/-28300?applicationId=:applicationId'),
  (-28414, 'select ''true'' where :REQUEST <> ''Delete''');
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-28400, -103, 'Navigation entry', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values
  (-28400, -28400, -28400, 1);
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-28400, -60, 'id', 'static', 'NUMBER', null),
  (-28401, -60, 'applicationId', 'static', 'NUMBER', null),
  (-28402, -61, 'label', 'static', 'TEXT', null),
  (-28403, -63, 'page_id', 'dml_select', 'DROPDOWN', null),
  (-28404, -90, 'help_page', 'static', 'TEXT', 'static'),
  (-28405, -61, 'url', 'static', 'TEXT', null),
  (-28406, -90, 'help_url', 'static', 'TEXT', 'static'),
  (-28407, -63, 'parent_id', 'dml_select', 'DROPDOWN', null),
  (-28408, -62, 'navigation_num', 'static', 'NUMBER', null),
  (-28409, -90, 'help_order', 'static', 'TEXT', 'static'),
  (-28413, -67, 'keep', 'static', 'TEXT', 'static'),
  (-28414, -60, 'keep', 'static', 'TEXT', null), -- a submit needs the parameter, also when there is no choice
  (-28410, -80, 'Save', 'static', 'SUBMIT', null),
  (-28411, -80, 'Update', 'static', 'SUBMIT', null),
  (-28412, -83, 'Delete', 'static', 'SUBMIT', 'static');
insert into region_field (id, region_id, field_id, field_num) values
  (-28400, -28400, -28400, 1),
  (-28401, -28400, -28401, 2),
  (-28402, -28400, -28402, 3),
  (-28403, -28400, -28403, 4),
  (-28404, -28400, -28404, 5),
  (-28405, -28400, -28405, 6),
  (-28406, -28400, -28406, 7),
  (-28407, -28400, -28407, 8),
  (-28408, -28400, -28408, 9),
  (-28409, -28400, -28409, 10),
  (-28413, -28400, -28413, 11),
  (-28414, -28400, -28414, 11),
  (-28410, -28400, -28410, 12),
  (-28411, -28400, -28411, 13),
  (-28412, -28400, -28412, 14);
update field set help_text = 'Also makes entries of the pages that the menu lists now, which you can then change. Otherwise this entry replaces them.' where id = -28413;
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-28400, -28403, -28400, 'N'),
  (-28401, -28404, -28401, 'Y'),
  (-28402, -28406, -28402, 'Y'),
  (-28403, -28407, -28403, 'N'),
  (-28404, -28409, -28404, 'Y'),
  (-28405, -28412, -28406, 'Y'),
  (-28406, -28413, -28415, 'Y');
insert into label (id, template_id, label_type_code, text) values
  (-28400, -1000, 'LEFT_MAND', 'Text'),
  (-28401, -1000, 'LEFT_OPT', 'Opens page'),
  (-28402, -1000, 'LEFT_OPT', 'Or opens address'),
  (-28403, -1000, 'LEFT_OPT', 'Below'),
  (-28404, -1000, 'LEFT_OPT', 'Order'),
  (-28405, -1000, 'LEFT_OPT', 'Keep the current menu');
insert into field_label (id, field_id, label_id) values
  (-28400, -28402, -28400),
  (-28401, -28403, -28401),
  (-28402, -28405, -28402),
  (-28403, -28407, -28403),
  (-28404, -28408, -28404),
  (-28405, -28413, -28405);
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-28400, -28405, 'dml_selcel', 'NOTEXISTS'),
  (-28401, -28405, 'dml_selcel', 'EXISTS'),
  (-28402, -28405, 'dml_selcel', 'EXISTS'),
  (-28403, -28409, 'dml_selcel', 'TEXT_TRUE'),
  (-28404, -28410, 'dml_selcel', 'TEXT_TRUE'),
  (-28405, -28412, 'dml_selcel', 'TEXT_TRUE'),
  (-28406, -28414, 'dml_selcel', 'TEXT_TRUE'),
  (-28407, -28416, 'dml_selcel', 'EXISTS'),
  (-28408, -28416, 'dml_selcel', 'NOTEXISTS');
insert into field_conditional (id, field_id, conditional_id) values
  (-28400, -28410, -28400),
  (-28401, -28411, -28401),
  (-28402, -28412, -28402),
  (-28403, -28413, -28407),
  (-28404, -28414, -28408);
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-28400, -28400, 'RENDER_PG1', 1, null),
  (-28401, -28400, 'POST1', 1, 'Navigation entry created.'),
  (-28402, -28400, 'POST1', 2, 'Navigation entry updated.'),
  (-28403, -28400, 'POST1', 3, 'Navigation entry deleted.'),
  (-28404, -28400, 'BRANCH1', 1, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-28400, -28400, -28407, 'dml_selrow'),
  (-28401, -28401, -28408, 'dml_selcel'),
  (-28402, -28402, -28408, 'dml_selcel'),
  (-28403, -28403, -28411, 'dml_selcel'),
  (-28404, -28404, -28413, 'static');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-28400, -28400, 0, 'id'),
  (-28401, -28400, 1, 'applicationId'),
  (-28402, -28400, 2, 'label'),
  (-28403, -28400, 3, 'page_id'),
  (-28404, -28400, 4, 'url'),
  (-28405, -28400, 5, 'parent_id'),
  (-28406, -28400, 6, 'navigation_num');
insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-28400, -28401, -28403),
  (-28401, -28402, -28404),
  (-28402, -28403, -28405);
insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message) values
  (-28400, -28400, 'label is filled in', 1, 'NOT_NULL', 'label', 'Text is required.');
insert into validation_conditional (id, validation_id, conditional_id) values
  (-28400, -28400, -28406);

commit;
