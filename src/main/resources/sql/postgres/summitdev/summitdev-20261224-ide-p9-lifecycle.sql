/* Summit IDE (application -20000): copy, export, import and delete whole applications,
 * pages and regions.
 *
 * ID block: -29000..-29999. Re-runnable: deletes its own rows first.
 *
 * /run/-20000/-29000?id=<applicationId>                 -> copy an application
 * /run/-20000/-29100?id=<applicationId>                 -> export an application
 * /run/-20000/-29200                                    -> import an application
 * /run/-20000/-29300?id=<applicationId>                 -> delete an application with contents
 * /run/-20000/-29400?id=<pageId>&applicationId=<appId>  -> copy a page
 * /run/-20000/-29500?id=<pageId>&applicationId=<appId>  -> delete a page with contents
 * /run/-20000/-29600?id=<regionId>&pageId=<pageId>      -> delete a region with contents
 *
 * The buttons that lead here are in the application, page and region form files (p2, p4,
 * p5) and the applications list (p1).
 *
 * The functions also work from psql, see "Moving applications" (7.1) in
 * doc/metadata-authoring-guide.md:
 *   summit_ide_export_application(application id)                     returns the text
 *   summit_ide_import_application(text [, number [, name]])           returns the new id
 *   summit_ide_copy_application(application id, number, name)         returns the new id
 *   summit_ide_copy_page(page id, from app id, to app id, number, name)
 *   summit_ide_delete_application(application id, number or name)     and _page, _region
 *
 * They know the metadata tables from the list in summit_ide_metadata_tables(). A new
 * metadata table must be added there; t_140 fails until it is.
 */

START TRANSACTION;

-- Output of a function changes with its version, so replacing is not enough.
drop function if exists summit_ide_metadata_tables() cascade;
drop function if exists summit_ide_metadata_references() cascade;
drop function if exists summit_ide_delete_summary(text, bigint, bigint);

---------------------------------------------------------------------------
-- The metadata model
---------------------------------------------------------------------------

-- Rows of the tables with an owner_column belong to one owner and are copied and deleted
-- with it. The other tables hold objects that several rows can refer to.
--   load_order      insert in this order, delete in the opposite one
--   json_name       property of the owner that holds these rows in an export
--   order_column    order within the owner, and what the keys in an export are made of
--   contains        columns that refer to an object which is a part of this row
--   links           columns that refer to an object elsewhere in the application
create function summit_ide_metadata_tables() returns table (
  table_name text, load_order int, title text, json_name text, owner_column text,
  order_column text, key_prefix text, contains text[], links text[])
language sql immutable as $fn$
  values
    ('template'::text, 10, 'Templates'::text, null::text, null::text, null::text, null::text, '{}'::text[], '{}'::text[]),
    ('application',        20, 'Applications',             null, null, null, null, '{}', '{}'),
    ('source',             30, 'Sources (SQL, text)',      null, null, null, null, '{}', '{}'),
    ('page',               40, 'Pages',                    null, null, null, null, '{}', '{}'),
    ('label',              50, 'Labels',                   null, null, null, null, '{}', '{}'),
    ('conditional',        60, 'Conditions',               null, null, null, null, '{source_id}', '{}'),
    ('region',             70, 'Regions',                  null, null, null, null, '{}', '{}'),
    ('field',              80, 'Fields and buttons',       null, null, null, null, '{}', '{}'),
    ('application_page',             100, null, 'pages',       'application_id', 'page_num',       '',  '{page_id}', '{}'),
    ('application_schemas',          110, null, 'schemas',     'application_id', 'schema_name',    'schema', '{}', '{}'),
    ('navigation_entry',             120, 'Navigation entries', 'navigation', 'application_id', 'navigation_num', 'n', '{}', '{page_id,parent_id}'),
    ('page_region',                  130, null, 'regions',     'page_id',        'region_num',     'r', '{region_id}', '{}'),
    ('page_processing',              140, 'Processing and branches', 'processing', 'page_id', 'processing_num', 'p', '{}', '{}'),
    ('page_processing_source',       150, null, 'sources',     'page_processing_id', null,         's', '{source_id}', '{}'),
    ('page_processing_source_select', 160, null, 'select',     'page_processing_source_id', 'field_index', 'c', '{}', '{}'),
    ('page_processing_conditional',  170, null, 'conditions',  'page_processing_id', null,         'c', '{conditional_id}', '{}'),
    ('validation',                   180, 'Validations', 'validations', 'page_id', 'validation_num', 'v', '{source_id}', '{}'),
    ('validation_conditional',       190, null, 'conditions',  'validation_id',  null,             'c', '{conditional_id}', '{}'),
    ('page_breadcrumb',              200, null, 'breadcrumb',  'page_id',        null,             'b', '{}', '{parent_page_id}'),
    ('region_source',                210, null, 'sources',     'region_id',      null,             's', '{source_id}', '{}'),
    ('region_field',                 220, null, 'fields',      'region_id',      'field_num',      'f', '{field_id}', '{}'),
    ('region_conditional',           230, null, 'conditions',  'region_id',      null,             'c', '{conditional_id}', '{}'),
    ('field_source',                 240, null, 'sources',     'field_id',       null,             's', '{source_id}', '{}'),
    ('field_label',                  250, null, 'labels',      'field_id',       null,             'l', '{label_id}', '{}'),
    ('field_conditional',            260, null, 'conditions',  'field_id',       null,             'c', '{conditional_id}', '{}'),
    ('label_conditional',            270, null, 'conditions',  'label_id',       null,             'c', '{conditional_id}', '{}'),
    ('source_metadata',              280, null, 'metadata',    'source_id',      null,             'm', '{}', '{}'),
    ('source_metadata_cols',         290, null, 'columns',     'source_metadata_id', 'column_order', 'c', '{}', '{}')
$fn$;

-- Every column that refers to a metadata table: by foreign key, or without one by its name
-- (<table>_id, such as page_breadcrumb.parent_page_id). kind is owner, contains, link or
-- template, and 'unknown' for a column that the list above does not explain.
create function summit_ide_metadata_references() returns table (
  source_table text, source_column text, target_table text, is_foreign_key boolean, kind text)
language sql stable as $fn$
  with col as (
    select c.oid, c.relname::text as tab, a.attname::text as col, a.attnum
      from pg_class c
      join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
     where c.relkind in ('r', 'p') and c.relnamespace = (select relnamespace from pg_class where oid = 'application'::regclass)
  ),
  by_key as (
    select col.tab, col.col, t.relname::text as target
      from col
      join pg_constraint k on k.contype = 'f' and k.conrelid = col.oid and col.attnum = any (k.conkey)
      join pg_class t on t.oid = k.confrelid
     where t.relname::text in (select m.table_name from summit_ide_metadata_tables() m)
  ),
  by_name as (
    select distinct on (col.tab, col.col) col.tab, col.col, m.table_name as target
      from col
      join summit_ide_metadata_tables() m on col.col ~ ('(^|_)' || m.table_name || '_id$')
     order by col.tab, col.col, length(m.table_name) desc
  ),
  ref as (
    select tab, col, target, true as is_key from by_key
    union all
    select n.tab, n.col, n.target, false from by_name n
     where not exists (select 1 from by_key k where k.tab = n.tab and k.col = n.col)
  )
  select r.tab, r.col, r.target, r.is_key,
         case when r.col = m.owner_column then 'owner'
              when r.col = any (m.contains) then 'contains'
              when r.col = any (m.links) then 'link'
              when r.target = 'template' and m.table_name is not null then 'template'
              else 'unknown' end
    from ref r
    left join summit_ide_metadata_tables() m on m.table_name = r.tab
$fn$;

-- Next free id for a metadata table, from its own sequence if it has one and from
-- spare_seq otherwise. Skips ids that were inserted by hand. The table wizard has the
-- same function: keep them equal.
create or replace function summit_ide_next_id(p_table text) returns bigint
language plpgsql as $fn$
declare
  v_seq regclass := coalesce(to_regclass(quote_ident(p_table || '_seq')), 'spare_seq'::regclass);
  v_id bigint;
  v_used boolean;
begin
  loop
    v_id := nextval(v_seq);
    execute format('select exists (select 1 from %I where id = $1)', p_table) into v_used using v_id;
    exit when not v_used;
  end loop;
  return v_id;
end
$fn$;

-- 'My App (number 250)', for display.
create or replace function summit_ide_title(p_name text, p_num bigint) returns text
language sql immutable as $fn$
  select coalesce(p_name || ' ', '') || '(number ' || p_num || ')'
$fn$;

create or replace function summit_ide_parse_number(p_text text, p_what text) returns bigint
language plpgsql immutable as $fn$
begin
  if btrim(coalesce(p_text, '')) = '' then
    return null;
  end if;
  if btrim(p_text) !~ '^-?\d{1,18}$' then
    raise exception '% must be a whole number, not "%".', p_what, btrim(p_text);
  end if;
  return btrim(p_text)::bigint;
end
$fn$;

---------------------------------------------------------------------------
-- References in text: links to pages and to elements of the rendered page.
--
-- In an export, and while copying, an id that belongs to the exported pages is replaced by
-- a token: /run/{{summit:app}}/{{summit:page:3}}, {{summit:region:3.r1}},
-- {{summit:field:3.r1.f2}}. The key says where the object is: page number 3, region 1,
-- field 2. Only these are replaced:
--   /run/<application>/<page>
--   /filter/json/<region>
--   getElementById('...') and $('#...') with the id of a field, or of an element that the
--   standard region templates make (such as region-<region>-sprt-link)
-- Text that looks like a token already is kept as {{summit:literal}}.
---------------------------------------------------------------------------

create or replace function summit_ide_text_to_tokens(p_text text, p_application_id bigint) returns text
language plpgsql as $fn$
declare
  c_element_prefix constant text := '(?:(?:region|form|formRegion|regionFields|mustacheReportRegion|mustacheReportNav|searchForm|searchInput|searchPage|searchRows|searchButton|clearSearchButton|filterType)-)';
  c_pattern constant text := '/run/(?:-?\d+|##__APPLICATION-ID__##)/-?\d+|/filter/json/-?\d+|(?:getElementById\(\s*|\$\(\s*)["''](?:#?)' || c_element_prefix || '?-?\d+';
  v_text text := replace(p_text, '{{summit:', '{{summit:literal}}');
  v_parts text[];
  v_found text[];
  v_part text[];
  v_key text;
  v_result text;
begin
  v_parts := regexp_split_to_array(v_text, c_pattern);
  if cardinality(v_parts) = 1 then
    return v_text;
  end if;
  v_found := array(select m.x[1] from regexp_matches(v_text, '(' || c_pattern || ')', 'g') with ordinality m(x, n) order by m.n);
  v_result := v_parts[1];
  for i in 1 .. cardinality(v_found) loop
    v_key := null;
    if v_found[i] like '/run/%' then
      v_part := regexp_match(v_found[i], '^/run/(.+)/(-?\d+)$');
      if v_part[1] in (p_application_id::text, '##__APPLICATION-ID__##') then
        select 'page:' || n.key into v_key from summit_ide_node n where n.tab = 'page' and n.id = v_part[2]::numeric;
        v_part[1] := '/run/' || case when v_part[1] = p_application_id::text then '{{summit:app}}' else v_part[1] end || '/';
      end if;
    elsif v_found[i] like '/filter/%' then
      v_part := regexp_match(v_found[i], '^(/filter/json/)(-?\d+)$');
      select 'region:' || n.key into v_key from summit_ide_node n where n.tab = 'region' and n.id = v_part[2]::numeric;
    else
      v_part := regexp_match(v_found[i], '^(.*["'']#?)(-?\d+)$');
      if v_part is not null then
        select 'field:' || n.key into v_key from summit_ide_node n where n.tab = 'field' and n.id = v_part[2]::numeric;
      else
        v_part := regexp_match(v_found[i], '^(.*["'']#?' || c_element_prefix || ')(-?\d+)$');
        select 'region:' || n.key into v_key from summit_ide_node n where n.tab = 'region' and n.id = v_part[2]::numeric;
      end if;
    end if;
    v_result := v_result || coalesce(v_part[1] || '{{summit:' || v_key || '}}', v_found[i]) || v_parts[i + 1];
  end loop;
  return v_result;
end
$fn$;

create or replace function summit_ide_tokens_to_text(p_text text, p_application_id bigint) returns text
language plpgsql as $fn$
declare
  c_pattern constant text := '\{\{summit:[^{}]*\}\}';
  v_parts text[] := regexp_split_to_array(p_text, c_pattern);
  v_found text[];
  v_part text[];
  v_value text;
  v_result text;
begin
  if cardinality(v_parts) = 1 then
    return p_text;
  end if;
  v_found := array(select m.x[1] from regexp_matches(p_text, '(' || c_pattern || ')', 'g') with ordinality m(x, n) order by m.n);
  v_result := v_parts[1];
  for i in 1 .. cardinality(v_found) loop
    v_value := null;
    if v_found[i] = '{{summit:literal}}' then
      v_value := '{{summit:';
    elsif v_found[i] = '{{summit:app}}' then
      v_value := p_application_id::text;
    else
      v_part := regexp_match(v_found[i], '^\{\{summit:(page|region|field):(.*)\}\}$');
      select n.id::text into v_value from summit_ide_new n where n.tab = v_part[1] and n.key = v_part[2];
    end if;
    if v_value is null then
      raise exception 'The export refers to something that is not in it: %', v_found[i];
    end if;
    v_result := v_result || v_value || v_parts[i + 1];
  end loop;
  return v_result;
end
$fn$;

---------------------------------------------------------------------------
-- Templates. Ids -1..-1999 come with Summit (setup-backend.sql) and are the same in every
-- database, so an export only names them. It includes all others that the application uses.
---------------------------------------------------------------------------

create or replace function summit_ide_is_standard_template(p_id bigint) returns boolean
language sql immutable as $fn$
  select p_id between -1999 and -1
$fn$;

-- A template with its child templates, without ids: equal templates give equal values.
create or replace function summit_ide_template_json(p_id bigint) returns jsonb
language sql stable as $fn$
  select jsonb_strip_nulls(to_jsonb(t) - 'id' - 'parent_id' || jsonb_build_object('children',
           (select jsonb_agg(x.j order by x.j::text collate "C", x.id)
              from (select c.id, summit_ide_template_json(c.id) as j from template c where c.parent_id = t.id) x)))
    from template t
   where t.id = p_id
$fn$;

create or replace function summit_ide_template_root(p_id bigint) returns bigint
language sql stable as $fn$
  with recursive up as (
    select t.id, t.parent_id, 1 as depth from template t where t.id = p_id
    union all
    select t.id, t.parent_id, up.depth + 1 from up join template t on t.id = up.parent_id
     where not summit_ide_is_standard_template(t.id) and up.depth < 20
  )
  select id from up order by depth desc limit 1
$fn$;

create or replace function summit_ide_template_child(p_parent_id bigint, p_number int) returns bigint
language sql stable as $fn$
  select x.id
    from (select c.id, row_number() over (order by summit_ide_template_json(c.id)::text collate "C", c.id) as n
            from template c where c.parent_id = p_parent_id) x
   where x.n = p_number
$fn$;

-- How an export names a template: its id if it comes with Summit, otherwise the key of its
-- topmost parent followed by >n for the n-th child on the way down.
create or replace function summit_ide_template_key(p_id bigint) returns jsonb
language plpgsql stable as $fn$
declare
  v_key text;
  v_parent_id bigint;
begin
  if summit_ide_is_standard_template(p_id) then
    return to_jsonb(p_id);
  end if;
  select k.key into v_key from summit_ide_template k where k.id = p_id;
  if v_key is null then
    select parent_id into v_parent_id from template where id = p_id;
    select (summit_ide_template_key(v_parent_id) #>> '{}') || '>' || g.n into v_key
      from generate_series(1, 1000) g(n)
     where summit_ide_template_child(v_parent_id, g.n) = p_id;
  end if;
  return to_jsonb(v_key);
end
$fn$;

create or replace function summit_ide_add_template(p_json jsonb, p_parent_id bigint) returns bigint
language plpgsql as $fn$
declare
  v_id bigint;
  v_child jsonb;
begin
  select t.id into v_id
    from template t
   where t.parent_id is not distinct from p_parent_id
     and t.class_name = p_json ->> 'class_name'
     and summit_ide_template_json(t.id) = p_json
   order by t.id
   limit 1;
  if v_id is null then
    v_id := summit_ide_next_id('template');
    insert into template
    select r.* from jsonb_populate_record(null::template,
      p_json - 'children' || jsonb_build_object('id', v_id, 'parent_id', p_parent_id)) r;
    for v_child in select value from jsonb_array_elements(p_json -> 'children') loop
      perform summit_ide_add_template(v_child, v_id);
    end loop;
  end if;
  return v_id;
end
$fn$;

---------------------------------------------------------------------------
-- Export
---------------------------------------------------------------------------

-- Fills the temporary table summit_ide_node with one object and everything that belongs to it.
create or replace function summit_ide_collect(p_table text, p_id bigint) returns void
language plpgsql set client_min_messages = warning as $fn$
declare
  r record;
  v_level int := 0;
  v_count bigint;
  v_found bigint;
begin
  drop table if exists summit_ide_reference;
  create temp table summit_ide_reference on commit drop as select * from summit_ide_metadata_references();
  drop table if exists summit_ide_node;
  create temp table summit_ide_node (
    tab text, id bigint,
    key text,           -- where it is, unique per table
    needs_key boolean,  -- something refers to it by key
    owner_id bigint,    -- for rows with an owner
    ord bigint,         -- order within the owner
    from_tab text, from_id bigint, from_col text, -- for objects: the row that shows it in full, others refer to it
    level int, data jsonb, primary key (tab, id)
  ) on commit drop;
  create index on summit_ide_node (tab, owner_id);

  execute format('insert into summit_ide_node (tab, id, key, level, data) select %L, t.id, case when %1$L = ''application'' then '''' else %1$L end, 0, to_jsonb(t) from %1$I t where t.id = $1', p_table) using p_id;
  get diagnostics v_count = row_count;
  if v_count = 0 then
    raise exception 'There is no % with id %.', p_table, p_id;
  end if;

  -- Level by level, so that keys do not depend on ids.
  while v_count > 0 loop
    v_count := 0;
    for r in
      select ref.source_table, ref.source_column, ref.target_table, m.order_column, m.key_prefix
        from summit_ide_reference ref join summit_ide_metadata_tables() m on m.table_name = ref.source_table
       where ref.kind = 'owner'
       order by m.load_order
    loop
      execute format($sql$
        insert into summit_ide_node (tab, id, key, owner_id, ord, level, data)
        select %1$L, x.id, x.key || case when x.same > 1 then '#' || x.same else '' end, x.owner_id, x.ord, $1 + 1, x.data
          from (select y.*, row_number() over (partition by y.key order by y.id) as same
                  from (select t.id, o.id as owner_id, to_jsonb(t) as data,
                               row_number() over (partition by o.id order by %3$s, t.id) as ord,
                               ltrim(o.key || '.' || %4$L || coalesce((%3$s)::text, row_number() over (partition by o.id order by t.id)::text), '.') as key
                          from %1$I t join summit_ide_node o on o.tab = %5$L and o.id = t.%2$I and o.level = $1) y) x
        $sql$, r.source_table, r.source_column, coalesce('t.' || quote_ident(r.order_column), 'null::bigint'), r.key_prefix, r.target_table)
        using v_level;
      get diagnostics v_found = row_count;
      v_count := v_count + v_found;
    end loop;

    for r in
      select ref.target_table, string_agg(format(
               'select n.key, n.tab, n.id, %1$L::text as col, (n.data ->> %1$L)::bigint as target_id from summit_ide_node n where n.tab = %2$L and n.level = $1 and n.data ->> %1$L is not null',
               ref.source_column, ref.source_table), ' union all ') as query
        from summit_ide_reference ref
       where ref.kind = 'contains'
       group by ref.target_table
       order by ref.target_table
    loop
      execute format($sql$
        insert into summit_ide_node (tab, id, key, from_tab, from_id, from_col, level, data)
        select %1$L, y.target_id, y.key || case when y.same > 1 then '#' || y.same else '' end, y.tab, y.id, y.col, $1 + 1, to_jsonb(t)
          from (select x.*, row_number() over (partition by x.key order by x.tab, x.col) as same
                  from (select distinct on (f.target_id) f.* from (%2$s) f
                         where not exists (select 1 from summit_ide_node n where n.tab = %1$L and n.id = f.target_id)
                         order by f.target_id, f.key collate "C", f.tab, f.col) x) y
          join %1$I t on t.id = y.target_id
        $sql$, r.target_table, r.query)
        using v_level;
      get diagnostics v_found = row_count;
      v_count := v_count + v_found;
    end loop;
    v_level := v_level + 1;
  end loop;
end
$fn$;

create or replace function summit_ide_node_json(p_table text, p_id bigint) returns jsonb
language plpgsql as $fn$
declare
  n record;
  r record;
  v_json jsonb;
  v_value jsonb;
begin
  select x.key, x.needs_key, x.data into n from summit_ide_node x where x.tab = p_table and x.id = p_id;
  v_json := jsonb_strip_nulls(n.data) - 'id';

  for r in select ref.source_column, ref.target_table, ref.kind from summit_ide_reference ref where ref.source_table = p_table loop
    v_value := null;
    if r.kind = 'template' then
      v_value := summit_ide_template_key((n.data ->> r.source_column)::bigint);
    elsif r.kind = 'link' then
      select to_jsonb(x.key) into v_value from summit_ide_node x
       where x.tab = r.target_table and x.id = (n.data ->> r.source_column)::bigint;
    elsif r.kind = 'contains' then
      select case when x.from_tab = p_table and x.from_id = p_id and x.from_col = r.source_column
                  then summit_ide_node_json(x.tab, x.id)
                  else jsonb_build_object('ref', x.key) end
        into v_value from summit_ide_node x
       where x.tab = r.target_table and x.id = (n.data ->> r.source_column)::bigint;
    end if;
    v_json := v_json - r.source_column;
    if v_value is not null then
      v_json := v_json || jsonb_build_object(regexp_replace(r.source_column, '_id$', ''), v_value);
    end if;
  end loop;

  for r in
    select m.json_name, m.table_name
      from summit_ide_reference ref join summit_ide_metadata_tables() m on m.table_name = ref.source_table
     where ref.kind = 'owner' and ref.target_table = p_table
  loop
    select jsonb_agg(summit_ide_node_json(x.tab, x.id) order by x.ord) into v_value
      from summit_ide_node x where x.tab = r.table_name and x.owner_id = p_id;
    if v_value is not null then
      v_json := v_json || jsonb_build_object(r.json_name, v_value);
    end if;
  end loop;

  if n.needs_key then
    v_json := v_json || jsonb_build_object('key', n.key);
  end if;
  return v_json;
end
$fn$;

-- One application or page with everything in it, without ids: {"templates": [...], "<table>": {...}}
create or replace function summit_ide_export_tree(p_table text, p_id bigint, p_application_id bigint) returns jsonb
language plpgsql set client_min_messages = warning as $fn$
declare
  r record;
  v_text text;
begin
  perform summit_ide_collect(p_table, p_id);

  for r in select n.tab, n.id, n.data from summit_ide_node n
            where n.data::text ~ '/run/|/filter/json/|getElementById|\$\(|\{\{summit:' loop
    update summit_ide_node n
       set data = (select jsonb_object_agg(e.key, case when jsonb_typeof(e.value) = 'string'
                            then to_jsonb(summit_ide_text_to_tokens(e.value #>> '{}', p_application_id)) else e.value end)
                     from jsonb_each(r.data) e)
     where n.tab = r.tab and n.id = r.id;
  end loop;

  update summit_ide_node n set needs_key = true
    from (select distinct t.x[1] as tab, t.x[2] as key
            from summit_ide_node s, regexp_matches(s.data::text, '\{\{summit:(page|region|field):([^{}]*)\}\}', 'g') t(x)
           where s.data::text like '%{{summit:%') used
   where n.tab = used.tab and n.key = used.key;
  for r in select * from summit_ide_reference ref where ref.kind in ('contains', 'link') loop
    update summit_ide_node n set needs_key = true
      from summit_ide_node s
     where s.tab = r.source_table and s.data ->> r.source_column is not null
       and n.tab = r.target_table and n.id = (s.data ->> r.source_column)::bigint
       and (n.from_tab, n.from_id, n.from_col) is distinct from (s.tab, s.id, r.source_column);
  end loop;

  drop table if exists summit_ide_template;
  create temp table summit_ide_template on commit drop as
  select x.id, x.json, replace(x.name, '>', ' ') || case when x.same > 1 then '#' || x.same else '' end as key
    from (select t.*, dense_rank() over (partition by t.name order by t.json::text collate "C") as same
            from (select roots.id, coalesce(tpl.description, 'Template') as name,
                         summit_ide_template_json(roots.id)
                         || case when tpl.parent_id is null then '{}' else jsonb_build_object('parent', tpl.parent_id) end as json
                    from (select distinct summit_ide_template_root((n.data ->> ref.source_column)::bigint) as id
                            from summit_ide_node n join summit_ide_reference ref on ref.source_table = n.tab and ref.kind = 'template'
                           where not summit_ide_is_standard_template((n.data ->> ref.source_column)::bigint)) roots
                    join template tpl on tpl.id = roots.id) t) x;

  return jsonb_strip_nulls(jsonb_build_object(
    p_table, summit_ide_node_json(p_table, p_id),
    'templates', (select jsonb_agg(t.json || jsonb_build_object('key', t.key) order by t.key collate "C")
                    from (select distinct key, json from summit_ide_template) t)));
end
$fn$;

-- The export of an application as text. The same metadata always gives the same text, in
-- whatever database it is, so it is suitable for version control.
create or replace function summit_ide_export_application(p_application_id bigint) returns text
language sql as $fn$
  select jsonb_pretty(jsonb_build_object('format', 'summit-application', 'version', 1)
                      || summit_ide_export_tree('application', p_application_id, p_application_id))
$fn$;

---------------------------------------------------------------------------
-- Import
---------------------------------------------------------------------------

-- Collects the rows for one object of an export in summit_ide_new. Nothing in the text is
-- used as SQL: tables and columns come from the list above, and a property it does not
-- explain is an error.
create or replace function summit_ide_read_node(p_table text, p_json jsonb, p_owner_column text, p_owner_id bigint) returns bigint
language plpgsql as $fn$
declare
  e record;
  r record;
  v_item jsonb;
  v_id bigint := summit_ide_next_id(p_table);
  v_data jsonb := jsonb_build_object('id', v_id);
  v_key text;
begin
  if jsonb_typeof(p_json) is distinct from 'object' then
    raise exception 'The export is not valid: % should be an object, not %.', p_table, left(p_json::text, 50);
  end if;
  if p_owner_column is not null then
    v_data := v_data || jsonb_build_object(p_owner_column, p_owner_id);
  end if;

  for e in select key, value from jsonb_each(p_json) loop
    if e.key = 'key' then
      v_key := e.value #>> '{}';
      continue;
    end if;

    select m.table_name, ref.source_column into r
      from summit_ide_reference ref join summit_ide_metadata_tables() m on m.table_name = ref.source_table
     where ref.kind = 'owner' and ref.target_table = p_table and m.json_name = e.key;
    if found then
      if jsonb_typeof(e.value) <> 'array' then
        raise exception 'The export is not valid: "%" should be a list.', e.key;
      end if;
      for v_item in select value from jsonb_array_elements(e.value) loop
        perform summit_ide_read_node(r.table_name, v_item, r.source_column, v_id);
      end loop;
      continue;
    end if;

    select ref.source_column, ref.target_table, ref.kind into r
      from summit_ide_reference ref
     where ref.source_table = p_table and ref.kind in ('contains', 'link', 'template')
       and regexp_replace(ref.source_column, '_id$', '') = e.key;
    if found then
      if r.kind = 'template' then
        v_data := v_data || jsonb_build_object(r.source_column, summit_ide_find_template(e.value));
      elsif r.kind = 'link' then
        insert into summit_ide_new_reference values (p_table, v_id, r.source_column, r.target_table, e.value #>> '{}');
      elsif jsonb_typeof(e.value) = 'object' and e.value ? 'ref' then
        insert into summit_ide_new_reference values (p_table, v_id, r.source_column, r.target_table, e.value ->> 'ref');
      else
        v_data := v_data || jsonb_build_object(r.source_column, summit_ide_read_node(r.target_table, e.value, null, null));
      end if;
      continue;
    end if;

    if jsonb_typeof(e.value) in ('object', 'array') or e.key = 'id' or e.key = p_owner_column
       or not exists (select 1 from pg_attribute a where a.attrelid = to_regclass(quote_ident(p_table))
                         and a.attnum > 0 and not a.attisdropped and a.attname = e.key) then
      raise exception 'The export is not valid for this version of Summit: unknown property "%" in %.', e.key, p_table;
    end if;
    v_data := v_data || jsonb_build_object(e.key, e.value);
  end loop;

  if exists (select 1 from summit_ide_new n where n.tab = p_table and n.key = v_key) then
    raise exception 'The export is not valid: more than one % has the key "%".', p_table, v_key;
  end if;
  insert into summit_ide_new values (p_table, v_id, v_key, v_data);
  return v_id;
end
$fn$;

-- p_value is a template as named by summit_ide_template_key.
create or replace function summit_ide_find_template(p_value jsonb) returns bigint
language plpgsql as $fn$
declare
  v_path text[];
  v_id bigint;
begin
  if jsonb_typeof(p_value) = 'number' then
    select id into v_id from template where id = (p_value #>> '{}')::numeric and summit_ide_is_standard_template(id);
    if v_id is null then
      raise exception 'The export uses the standard template %, which this database does not have. Update its templates (ddl-*.sql) first.', p_value;
    end if;
    return v_id;
  end if;
  v_path := string_to_array(p_value #>> '{}', '>');
  select t.id into v_id from summit_ide_new_template t where t.key = v_path[1];
  for i in 2 .. cardinality(v_path) loop
    v_id := summit_ide_template_child(v_id, v_path[i]::int);
  end loop;
  if v_id is null then
    raise exception 'The export refers to a template that is not in it: %', p_value;
  end if;
  return v_id;
end
$fn$;

-- Inserts what summit_ide_export_tree returned. The result is the id of the new object.
create or replace function summit_ide_import_tree(p_table text, p_tree jsonb, p_application_id bigint) returns bigint
language plpgsql set client_min_messages = warning as $fn$
declare
  r record;
  v_id bigint;
  v_target_id bigint;
  v_application_id bigint;
  v_columns text;
  v_values text;
begin
  drop table if exists summit_ide_reference;
  create temp table summit_ide_reference on commit drop as select * from summit_ide_metadata_references();
  drop table if exists summit_ide_new;
  create temp table summit_ide_new (tab text, id bigint, key text, data jsonb, primary key (tab, id)) on commit drop;
  create index on summit_ide_new (tab, key);
  drop table if exists summit_ide_new_reference;
  create temp table summit_ide_new_reference (tab text, id bigint, col text, target_tab text, target_key text) on commit drop;
  drop table if exists summit_ide_new_template;
  create temp table summit_ide_new_template (key text primary key, id bigint) on commit drop;

  if jsonb_typeof(p_tree -> 'templates') <> 'array' then
    raise exception 'The export is not valid: "templates" should be a list.';
  end if;
  for r in select t.value as json from jsonb_array_elements(p_tree -> 'templates') t loop
    insert into summit_ide_new_template
    values (r.json ->> 'key', summit_ide_add_template(r.json - 'key' - 'parent',
              case when r.json ? 'parent' then summit_ide_find_template(r.json -> 'parent') end));
  end loop;

  v_id := summit_ide_read_node(p_table, p_tree -> p_table, null, null);
  v_application_id := case when p_table = 'application' then v_id else p_application_id end;

  for r in select * from summit_ide_new_reference loop
    select n.id into v_target_id from summit_ide_new n where n.tab = r.target_tab and n.key = r.target_key;
    if v_target_id is null then
      raise exception 'The export refers to a % that is not in it: "%"', r.target_tab, r.target_key;
    end if;
    update summit_ide_new n set data = n.data || jsonb_build_object(r.col, v_target_id) where n.tab = r.tab and n.id = r.id;
  end loop;

  for r in select n.tab, n.id, n.data from summit_ide_new n where n.data::text like '%{{summit:%' loop
    update summit_ide_new n
       set data = (select jsonb_object_agg(e.key, case when jsonb_typeof(e.value) = 'string'
                            then to_jsonb(summit_ide_tokens_to_text(e.value #>> '{}', v_application_id)) else e.value end)
                     from jsonb_each(r.data) e)
     where n.tab = r.tab and n.id = r.id;
  end loop;

  for r in select m.table_name from summit_ide_metadata_tables() m
            where m.table_name in (select tab from summit_ide_new) order by m.load_order loop
    -- A column that the export does not have yet gets its default.
    select string_agg(quote_ident(a.attname), ', ' order by a.attnum),
           string_agg(case when d.adbin is null then format('r.%I', a.attname)
                           else format('coalesce(r.%I, %s)', a.attname, pg_get_expr(d.adbin, d.adrelid)) end, ', ' order by a.attnum)
      into v_columns, v_values
      from pg_attribute a
      left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
     where a.attrelid = to_regclass(quote_ident(r.table_name)) and a.attnum > 0 and not a.attisdropped;
    execute format('insert into %1$I (%2$s) select %3$s from summit_ide_new n, jsonb_populate_record(null::%1$I, n.data) r where n.tab = %1$L order by n.id',
                   r.table_name, v_columns, v_values);
  end loop;
  return v_id;
end
$fn$;

-- Raises an exception if the number cannot be used for a new application.
create or replace function summit_ide_check_application_num(p_num bigint) returns void
language plpgsql as $fn$
declare
  v_name text;
begin
  select coalesce(name, 'without a name') into v_name from application where application_num = p_num;
  if found then
    raise exception 'Application number % is already used by "%". Enter another number.', p_num, v_name;
  end if;
end
$fn$;

create or replace function summit_ide_next_application_num() returns bigint
language sql stable as $fn$
  select greatest(coalesce(max(application_num), 0), 0) + 1 from application
$fn$;

-- p_application_num and p_name replace those in the export, unless they are blank.
create or replace function summit_ide_import_application(p_export text, p_application_num text default null, p_name text default null) returns bigint
language plpgsql as $fn$
declare
  v_doc jsonb;
  v_num bigint := summit_ide_parse_number(p_application_num, 'The application number');
  v_property text;
begin
  begin
    v_doc := p_export::jsonb;
  exception when others then
    raise exception 'This is not an application export: the text is incomplete or was changed (%).', sqlerrm;
  end;
  if jsonb_typeof(v_doc) is distinct from 'object' or v_doc ->> 'format' is distinct from 'summit-application' then
    raise exception 'This is not an application export: it should have "format": "summit-application".';
  end if;
  if v_doc -> 'version' is distinct from '1' then
    raise exception 'This export has format version %, but this version of Summit reads version 1.', coalesce(v_doc ->> 'version', 'unknown');
  end if;
  select k into v_property from jsonb_object_keys(v_doc) k where k not in ('format', 'version', 'application', 'templates') limit 1;
  if v_property is not null then
    raise exception 'The export is not valid for this version of Summit: unknown property "%".', v_property;
  end if;
  if jsonb_typeof(v_doc -> 'application') is distinct from 'object' then
    raise exception 'The export is not valid: it has no application.';
  end if;

  v_num := coalesce(v_num, summit_ide_parse_number(v_doc #>> '{application,application_num}', 'The application number'));
  if v_num is null then
    raise exception 'The export has no application number. Enter one.';
  end if;
  perform summit_ide_check_application_num(v_num);
  v_doc := jsonb_set(v_doc, '{application,application_num}', to_jsonb(v_num));
  if btrim(coalesce(p_name, '')) <> '' then
    v_doc := jsonb_set(v_doc, '{application,name}', to_jsonb(btrim(p_name)));
  end if;

  begin
    return summit_ide_import_tree('application', v_doc, null);
  exception
    when integrity_constraint_violation or data_exception or string_data_right_truncation then
      raise exception 'The export is not valid for this database: %', sqlerrm;
  end;
end
$fn$;

---------------------------------------------------------------------------
-- Copy
---------------------------------------------------------------------------

create or replace function summit_ide_copy_application(p_application_id bigint, p_application_num text, p_name text) returns bigint
language plpgsql as $fn$
declare
  v_tree jsonb := summit_ide_export_tree('application', p_application_id, p_application_id);
  v_num bigint := coalesce(summit_ide_parse_number(p_application_num, 'The application number'), summit_ide_next_application_num());
begin
  perform summit_ide_check_application_num(v_num);
  return summit_ide_import_tree('application', jsonb_set(v_tree, '{application}',
           v_tree -> 'application' || jsonb_build_object('application_num', v_num, 'name', nullif(btrim(p_name), ''))), null);
end
$fn$;

-- Copies a page of one application into the same or another one. Links to the page itself
-- lead to the copy, links to other pages stay as they are.
create or replace function summit_ide_copy_page(p_page_id bigint, p_from_application_id bigint, p_to_application_id bigint, p_page_num text, p_name text) returns bigint
language plpgsql as $fn$
declare
  v_tree jsonb;
  v_id bigint;
  v_num bigint := summit_ide_parse_number(p_page_num, 'The page number');
  v_used_by text;
  e record;
begin
  if not exists (select 1 from application_page where application_id = p_from_application_id and page_id = p_page_id) then
    raise exception 'Application % has no page with id %.', p_from_application_id, p_page_id;
  end if;
  if not exists (select 1 from application where id = p_to_application_id) then
    raise exception 'There is no application with id %.', p_to_application_id;
  end if;
  if v_num is null then
    select greatest(coalesce(max(page_num), 0), 0) + 1 into v_num from application_page where application_id = p_to_application_id;
  end if;
  select coalesce(p.name, 'without a name') into v_used_by
    from application_page ap join page p on p.id = ap.page_id
   where ap.application_id = p_to_application_id and ap.page_num = v_num limit 1;
  if found then
    raise exception 'Page number % is already used by "%" in that application. Enter another number, or none for the next free one.', v_num, v_used_by;
  end if;

  v_tree := summit_ide_export_tree('page', p_page_id, p_from_application_id);
  v_id := summit_ide_import_tree('page', jsonb_set(v_tree, '{page}',
            v_tree -> 'page' || jsonb_build_object('name', nullif(btrim(p_name), ''))), p_to_application_id);
  insert into application_page (id, application_id, page_id, page_num)
  values (summit_ide_next_id('application_page'), p_to_application_id, v_id, v_num);

  -- The page above it was not copied: keep it if the target application has it.
  update page_breadcrumb c
     set parent_page_id = o.parent_page_id
    from page_breadcrumb o
   where c.page_id = v_id and o.page_id = p_page_id and c.parent_page_id is null
     and exists (select 1 from application_page ap where ap.application_id = p_to_application_id and ap.page_id = o.parent_page_id);

  -- A navigation entry like that of the original. An application without entries lists its
  -- pages by itself; a first entry would hide the others.
  for e in select * from navigation_entry where application_id = p_from_application_id and page_id = p_page_id order by id limit 1 loop
    if p_to_application_id = p_from_application_id then
      insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id)
      values (summit_ide_next_id('navigation_entry'), p_to_application_id, e.parent_id, e.navigation_num, coalesce(nullif(btrim(p_name), ''), e.label), v_id);
    else
      insert into navigation_entry (id, application_id, navigation_num, label, page_id)
      select summit_ide_next_id('navigation_entry'), p_to_application_id, max(n.navigation_num) + 10, coalesce(nullif(btrim(p_name), ''), e.label), v_id
        from navigation_entry n where n.application_id = p_to_application_id
      having count(*) > 0;
    end if;
  end loop;
  return v_id;
end
$fn$;

---------------------------------------------------------------------------
-- Delete with contents
---------------------------------------------------------------------------

-- Fills the temporary table summit_ide_delete with the rows to delete, and with the objects
-- that are kept (keep = true) because something else uses them too.
--   p_kind 'application': p_id; 'page': page p_id of application p_parent_id;
--   'region': region p_id on page p_parent_id
create or replace function summit_ide_plan_delete(p_kind text, p_id bigint, p_parent_id bigint) returns void
language plpgsql set client_min_messages = warning as $fn$
declare
  r record;
  v_count bigint;
  v_found bigint;
begin
  drop table if exists summit_ide_reference;
  create temp table summit_ide_reference on commit drop as select * from summit_ide_metadata_references();
  drop table if exists summit_ide_delete;
  create temp table summit_ide_delete (tab text, id bigint, keep boolean not null default false, primary key (tab, id)) on commit drop;

  if p_kind = 'application' then
    insert into summit_ide_delete select 'application', a.id from application a where a.id = p_id;
  elsif p_kind = 'page' then
    insert into summit_ide_delete select 'application_page', ap.id from application_page ap
     where ap.page_id = p_id and ap.application_id = p_parent_id;
  elsif p_kind = 'region' then
    insert into summit_ide_delete select 'page_region', pr.id from page_region pr
     where pr.region_id = p_id and pr.page_id = p_parent_id;
  end if;

  loop
    v_count := 0;
    for r in select * from summit_ide_reference ref where ref.kind = 'owner' loop
      execute format('insert into summit_ide_delete select %1$L, t.id from %1$I t join summit_ide_delete d on d.tab = %3$L and d.id = t.%2$I and not d.keep on conflict do nothing',
                     r.source_table, r.source_column, r.target_table);
      get diagnostics v_found = row_count;
      v_count := v_count + v_found;
    end loop;

    -- An object goes when no row that stays refers to it.
    for r in
      select ref.target_table,
             string_agg(format('select t.%1$I from %2$I t join summit_ide_delete d on d.tab = %2$L and d.id = t.id and not d.keep', ref.source_column, ref.source_table), ' union ')
               filter (where ref.kind = 'contains') as candidates,
             string_agg(case when ref.kind = 'contains'
                          then format(' and not exists (select 1 from %2$I t where t.%1$I = c.id and not exists (select 1 from summit_ide_delete d where d.tab = %2$L and d.id = t.id and not d.keep))', ref.source_column, ref.source_table)
                          else format(' and not exists (select 1 from %2$I t where t.%1$I = c.id)', ref.source_column, ref.source_table) end, '') as conditions
        from summit_ide_reference ref
       where ref.kind = 'contains' or (ref.kind = 'unknown' and ref.is_foreign_key)
       group by ref.target_table
      having count(*) filter (where ref.kind = 'contains') > 0
    loop
      execute format('insert into summit_ide_delete select distinct %1$L, c.id from (%2$s) c(id) where c.id is not null and not exists (select 1 from summit_ide_delete d where d.tab = %1$L and d.id = c.id)%3$s',
                     r.target_table, r.candidates, r.conditions);
      get diagnostics v_found = row_count;
      v_count := v_count + v_found;
    end loop;
    exit when v_count = 0;
  end loop;

  for r in select * from summit_ide_reference ref where ref.kind = 'contains' loop
    execute format('insert into summit_ide_delete select distinct %3$L, t.%1$I, true from %2$I t join summit_ide_delete d on d.tab = %2$L and d.id = t.id and not d.keep where t.%1$I is not null on conflict do nothing',
                   r.source_column, r.source_table, r.target_table);
  end loop;

  -- Navigation entries of the page, except those that hold others (summit_ide_run_delete).
  insert into summit_ide_delete
  select 'navigation_entry', n.id from navigation_entry n
   where (exists (select 1 from summit_ide_delete d where d.tab = 'page' and d.id = n.page_id and not d.keep)
          or (p_kind = 'page' and n.page_id = p_id and n.application_id = p_parent_id))
     and not exists (select 1 from navigation_entry c where c.parent_id = n.id)
  on conflict do nothing;
end
$fn$;

create or replace function summit_ide_run_delete(p_kind text, p_id bigint, p_parent_id bigint) returns void
language plpgsql as $fn$
declare
  r record;
begin
  perform summit_ide_plan_delete(p_kind, p_id, p_parent_id);

  -- What leads to a page that goes and is not deleted itself: an entry with entries below it
  -- becomes their heading, a breadcrumb starts at its own page.
  update navigation_entry n set page_id = null
   where (exists (select 1 from summit_ide_delete d where d.tab = 'page' and d.id = n.page_id and not d.keep)
          or (p_kind = 'page' and n.page_id = p_id and n.application_id = p_parent_id))
     and not exists (select 1 from summit_ide_delete d where d.tab = 'navigation_entry' and d.id = n.id);
  update page_breadcrumb b set parent_page_id = null
   where exists (select 1 from summit_ide_delete d where d.tab = 'page' and d.id = b.parent_page_id and not d.keep)
      or (p_kind = 'page' and b.parent_page_id = p_id
          and exists (select 1 from application_page ap where ap.page_id = b.page_id and ap.application_id = p_parent_id)
          and not exists (select 1 from application_page ap join application_page pp on pp.application_id = ap.application_id and pp.page_id = p_id
                           where ap.page_id = b.page_id and ap.application_id <> p_parent_id));

  for r in select m.table_name from summit_ide_metadata_tables() m
            where m.table_name in (select tab from summit_ide_delete where not keep) order by m.load_order desc loop
    execute format('delete from %1$I where id in (select id from summit_ide_delete where tab = %1$L and not keep)', r.table_name);
  end loop;
end
$fn$;

-- For the confirmation pages.
create function summit_ide_delete_summary(p_kind text, p_id bigint, p_parent_id bigint)
returns table (object_type text, deleted bigint, kept bigint)
language plpgsql as $fn$
begin
  perform summit_ide_plan_delete(p_kind, p_id, p_parent_id);
  return query
  select m.title, count(*) filter (where not d.keep), count(*) filter (where d.keep)
    from summit_ide_metadata_tables() m join summit_ide_delete d on d.tab = m.table_name
   where m.title is not null
   group by m.title, m.load_order
   order by m.load_order in (30, 50, 60), m.load_order; -- what people look for first
end
$fn$;

-- The IDE cannot remove itself, nor the application that comes with setup-backend.sql.
create or replace function summit_ide_is_protected(p_application_id bigint) returns boolean
language sql immutable as $fn$
  select p_application_id in (-20000, -1)
$fn$;

create or replace function summit_ide_check_confirmation(p_what text, p_name text, p_num bigint, p_confirm text) returns void
language plpgsql as $fn$
begin
  if btrim(coalesce(p_confirm, '')) = p_num::text or lower(btrim(coalesce(p_confirm, ''))) = lower(btrim(p_name)) then
    return;
  end if;
  raise exception 'Nothing was deleted. To confirm, enter the number of the % (%)%.', p_what, p_num,
    case when btrim(coalesce(p_name, '')) = '' then '' else ' or its name (' || p_name || ')' end;
end
$fn$;

-- p_confirm is the number or name of what is deleted.
create or replace function summit_ide_delete_application(p_application_id bigint, p_confirm text) returns bigint
language plpgsql as $fn$
declare
  a application;
begin
  select * into a from application where id = p_application_id;
  if not found then
    raise exception 'There is no application with id %.', p_application_id;
  end if;
  if summit_ide_is_protected(p_application_id) then
    raise exception 'Application "%" is a part of Summit and cannot be deleted.', a.name;
  end if;
  perform summit_ide_check_confirmation('application', a.name, a.application_num, p_confirm);
  perform summit_ide_run_delete('application', p_application_id, null);
  return p_application_id;
end
$fn$;

-- Removes the page from this application. Its contents go too, unless another application has the page.
create or replace function summit_ide_delete_page(p_page_id bigint, p_application_id bigint, p_confirm text) returns bigint
language plpgsql as $fn$
declare
  r record;
begin
  select p.name, ap.page_num into r from application_page ap join page p on p.id = ap.page_id
   where ap.page_id = p_page_id and ap.application_id = p_application_id order by ap.id limit 1;
  if not found then
    raise exception 'Application % has no page with id %.', p_application_id, p_page_id;
  end if;
  if summit_ide_is_protected(p_application_id) then
    raise exception 'Page "%" is a part of Summit and cannot be deleted.', r.name;
  end if;
  perform summit_ide_check_confirmation('page', r.name, r.page_num, p_confirm);
  perform summit_ide_run_delete('page', p_page_id, p_application_id);
  return p_page_id;
end
$fn$;

-- Removes the region from this page. Its contents go too, unless another page has the region.
create or replace function summit_ide_delete_region(p_region_id bigint, p_page_id bigint, p_confirm text) returns bigint
language plpgsql as $fn$
declare
  r record;
begin
  select rg.name, pr.region_num into r from page_region pr join region rg on rg.id = pr.region_id
   where pr.region_id = p_region_id and pr.page_id = p_page_id order by pr.id limit 1;
  if not found then
    raise exception 'Page % has no region with id %.', p_page_id, p_region_id;
  end if;
  if exists (select 1 from application_page ap where ap.page_id = p_page_id and summit_ide_is_protected(ap.application_id)) then
    raise exception 'Region "%" is a part of Summit and cannot be deleted.', r.name;
  end if;
  perform summit_ide_check_confirmation('region', r.name, r.region_num, p_confirm);
  perform summit_ide_run_delete('region', p_region_id, p_page_id);
  return p_region_id;
end
$fn$;

---------------------------------------------------------------------------
-- The pages
---------------------------------------------------------------------------

delete from navigation_entry where id between -29999 and -29000;
delete from page_breadcrumb where id between -29999 and -29000;
delete from field_conditional where id between -29999 and -29000;
delete from page_processing_conditional where id between -29999 and -29000;
delete from validation_conditional where id between -29999 and -29000;
delete from validation where id between -29999 and -29000;
delete from conditional where id between -29999 and -29000;
delete from page_processing_source_select where id between -29999 and -29000;
delete from page_processing_source where id between -29999 and -29000;
delete from page_processing where id between -29999 and -29000;
delete from field_label where id between -29999 and -29000;
delete from label where id between -29999 and -29000;
delete from field_source where id between -29999 and -29000;
delete from region_field where id between -29999 and -29000;
delete from field where id between -29999 and -29000;
delete from region_source where id between -29999 and -29000;
delete from source where id between -29999 and -29000;
delete from page_region where id between -29999 and -29000;
delete from region where id between -29999 and -29000;
delete from application_page where id between -29999 and -29000;
delete from page where id between -29999 and -29000;

insert into template (id, description, class_name, source) values
  -- Submits its value, so that it is still there when the form comes back with an error.
  (-29000, 'Input Item - Display Only', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="hidden" name="##__NAME__##" value="##__DATA__##" /><output id="##__ID__##">##__DATA__##</output>##__LABEL-RIGHT__##</div>'),
  (-29001, 'Input Item - Read-only TextArea', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<textarea name="##__NAME__##" id="##__ID__##" rows="24" cols="100" readonly="readonly" wrap="off" spellcheck="false">##__DATA__##</textarea>##__LABEL-RIGHT__##</div>')
on conflict (id) do update set description = excluded.description, class_name = excluded.class_name, source = excluded.source;

insert into page (id, template_id, name) values
  (-29000, -100, 'Copy application'),
  (-29100, -100, 'Export application'),
  (-29200, -100, 'Import application'),
  (-29300, -100, 'Delete application'),
  (-29400, -100, 'Copy page'),
  (-29500, -100, 'Delete page'),
  (-29600, -100, 'Delete region');

insert into application_page (id, application_id, page_id, page_num) values
  (-29000, -20000, -29000, 40),
  (-29100, -20000, -29100, 41),
  (-29200, -20000, -29200, 42),
  (-29300, -20000, -29300, 43),
  (-29400, -20000, -29400, 44),
  (-29500, -20000, -29500, 45),
  (-29600, -20000, -29600, 46);

insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  (-29000, -29000, -21100, 'select ''Copy'', CAST(:id as VARCHAR) as "id"'),
  (-29100, -29100, -21100, 'select ''Export'', CAST(:id as VARCHAR) as "id"'),
  (-29200, -29200, -21000, 'select ''Import application'''),
  (-29300, -29300, -21100, 'select ''Delete'', CAST(:id as VARCHAR) as "id"'),
  (-29400, -29400, -20102, 'select ''Copy'', CAST(:id as VARCHAR) as "id"'),
  (-29500, -29500, -20102, 'select ''Delete'', CAST(:id as VARCHAR) as "id"'),
  (-29600, -29600, -23100, 'select ''Delete'', CAST(:id as VARCHAR) as "id"');

insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-29000, -103, 'New application',        'body1', 'Form',   'static'),
  (-29100, -103, 'Export',                 'body1', 'Form',   'static'),
  (-29200, -103, 'Exported application',      'body1', 'Form',   'static'),
  (-29300, -102, 'What will be deleted',   'body1', 'Report', 'dml_report'),
  (-29310, -103, 'Confirm',                'body1', 'Form',   'static'),
  (-29400, -103, 'New page',               'body1', 'Form',   'static'),
  (-29500, -102, 'What will be deleted',   'body1', 'Report', 'dml_report'),
  (-29510, -103, 'Confirm',                'body1', 'Form',   'static'),
  (-29600, -102, 'What will be deleted',   'body1', 'Report', 'dml_report'),
  (-29610, -103, 'Confirm',                'body1', 'Form',   'static');

insert into page_region (id, page_id, region_id, region_num) values
  (-29000, -29000, -29000, 1),
  (-29100, -29100, -29100, 1),
  (-29200, -29200, -29200, 1),
  (-29300, -29300, -29300, 1),
  (-29310, -29300, -29310, 2),
  (-29400, -29400, -29400, 1),
  (-29500, -29500, -29500, 1),
  (-29510, -29500, -29510, 2),
  (-29600, -29600, -29600, 1),
  (-29610, -29600, -29610, 2);

-- The ids are in the URL and so in the fields of both regions; the report binds by field.
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  -- Copy application
  (-29000, -60,    'id',                 'static',     'NUMBER',   null),
  (-29001, -29000, 'copy_of',            'static',     'TEXT',     null),
  (-29002, -62,    'application_num',    'static',     'NUMBER',   null),
  (-29003, -61,    'name',               'static',     'TEXT',     null),
  (-29004, -80,    'Copy',               'static',     'SUBMIT',   null),
  -- Export application
  (-29100, -60,    'id',                 'static',     'NUMBER',   null),
  (-29101, -60,    'file_name',          'static',     'TEXT',     null),
  (-29102, -29000, 'application',        'static',     'TEXT',     null),
  (-29103, -29001, 'application_source', 'static',     'TEXT',     null),
  (-29104, -29000, 'command',            'static',     'TEXT',     null),
  (-29105, -81,    'Download',           'static',     'SUBMIT',   'static'),
  (-29106, -81,    'Copy to clipboard',  'static',     'SUBMIT',   'static'),
  -- Import application
  (-29200, -64,    'application_source', 'static',     'TEXT',     null),
  (-29201, -62,    'application_num',    'static',     'NUMBER',   null),
  (-29202, -61,    'name',               'static',     'TEXT',     null),
  (-29203, -80,    'Import',             'static',     'SUBMIT',   null),
  (-29204, -81,    'Load from file',     'static',     'SUBMIT',   'static'),
  -- Delete application
  (-29300, -60,    'id',                 'static',     'NUMBER',   null),
  (-29310, -60,    'id',                 'static',     'NUMBER',   null),
  (-29311, -29000, 'application',        'static',     'TEXT',     null),
  (-29312, -61,    'confirm',            'static',     'TEXT',     null),
  (-29313, -83,    'Delete',             'static',     'SUBMIT',   'static'),
  (-29314, -81,    'Cancel',             'static',     'SUBMIT',   'static'),
  -- Copy page
  (-29400, -60,    'id',                 'static',     'NUMBER',   null),
  (-29401, -60,    'applicationId',      'static',     'NUMBER',   null),
  (-29402, -29000, 'copy_of',            'static',     'TEXT',     null),
  (-29403, -63,    'to_application',     'dml_select', 'DROPDOWN', null),
  (-29404, -62,    'page_num',           'static',     'NUMBER',   null),
  (-29405, -61,    'name',               'static',     'TEXT',     null),
  (-29406, -80,    'Copy',               'static',     'SUBMIT',   null),
  -- Delete page
  (-29500, -60,    'id',                 'static',     'NUMBER',   null),
  (-29501, -60,    'applicationId',      'static',     'NUMBER',   null),
  (-29510, -60,    'id',                 'static',     'NUMBER',   null),
  (-29511, -60,    'applicationId',      'static',     'NUMBER',   null),
  (-29512, -29000, 'page',               'static',     'TEXT',     null),
  (-29513, -61,    'confirm',            'static',     'TEXT',     null),
  (-29514, -83,    'Delete',             'static',     'SUBMIT',   'static'),
  (-29515, -81,    'Cancel',             'static',     'SUBMIT',   'static'),
  -- Delete region
  (-29600, -60,    'id',                 'static',     'NUMBER',   null),
  (-29601, -60,    'pageId',             'static',     'NUMBER',   null),
  (-29610, -60,    'id',                 'static',     'NUMBER',   null),
  (-29611, -60,    'pageId',             'static',     'NUMBER',   null),
  (-29612, -29000, 'region',             'static',     'TEXT',     null),
  (-29613, -61,    'confirm',            'static',     'TEXT',     null),
  (-29614, -83,    'Delete',             'static',     'SUBMIT',   'static'),
  (-29615, -81,    'Cancel',             'static',     'SUBMIT',   'static');

-- A field belongs to the region with the closest id above its own.
insert into region_field (id, region_id, field_id, field_num)
select f.id, min(r.id), f.id, min(r.id) - f.id + 1
  from field f join region r on r.id between f.id and -29000
 where f.id between -29999 and -29000
 group by f.id;

insert into label (id, template_id, label_type_code, text) values
  (-29001, -1000, 'LEFT_OPT',  'Copy of'),
  (-29002, -1000, 'LEFT_MAND', 'Application Number'),
  (-29003, -1000, 'LEFT_OPT',  'Application Name'),
  (-29102, -1000, 'LEFT_OPT',  'Application'),
  (-29103, -1000, 'LEFT_OPT',  'Export'),
  (-29104, -1000, 'LEFT_OPT',  'From the command line'),
  (-29200, -1000, 'LEFT_MAND', 'Exported text'),
  (-29201, -1000, 'LEFT_OPT',  'Application Number (blank: as exported)'),
  (-29202, -1000, 'LEFT_OPT',  'Application Name (blank: as exported)'),
  (-29311, -1000, 'LEFT_OPT',  'Application'),
  (-29312, -1000, 'LEFT_MAND', 'Enter its number or name to confirm'),
  (-29402, -1000, 'LEFT_OPT',  'Copy of'),
  (-29403, -1000, 'LEFT_MAND', 'Into Application'),
  (-29404, -1000, 'LEFT_OPT',  'Page Number (blank: next free)'),
  (-29405, -1000, 'LEFT_OPT',  'Page Name'),
  (-29512, -1000, 'LEFT_OPT',  'Page'),
  (-29513, -1000, 'LEFT_MAND', 'Enter its number or name to confirm'),
  (-29612, -1000, 'LEFT_OPT',  'Region'),
  (-29613, -1000, 'LEFT_MAND', 'Enter its number or name to confirm');
insert into field_label (id, field_id, label_id) select id, id, id from label where id between -29999 and -29000;

-- Reports
insert into source (id, source) values
  (-29300, 'select object_type as "What", deleted as "Deleted", kept as "Kept, used elsewhere" from summit_ide_delete_summary(''application'', CAST(:id as BIGINT), CAST(null as BIGINT))'),
  (-29500, 'select object_type as "What", deleted as "Deleted", kept as "Kept, used elsewhere" from summit_ide_delete_summary(''page'', CAST(:id as BIGINT), CAST(:applicationId as BIGINT))'),
  (-29600, 'select object_type as "What", deleted as "Deleted", kept as "Kept, used elsewhere" from summit_ide_delete_summary(''region'', CAST(:id as BIGINT), CAST(:pageId as BIGINT))');
insert into region_source (id, region_id, source_id) values (-29300, -29300, -29300), (-29500, -29500, -29500), (-29600, -29600, -29600);

-- Buttons (JavaScript, or the question a delete button asks) and dropdown options
insert into source (id, source) values
  (-29105, 'Summit.Page.downloadText(document.getElementById(''-29103'').value, document.getElementById(''-29101'').value);'),
  (-29106, 'Summit.Page.copyText(document.getElementById(''-29103''), this);'),
  (-29204, 'Summit.Page.loadTextFile(document.getElementById(''-29200''));'),
  (-29313, 'Delete this application and everything listed above? This cannot be undone.'),
  (-29314, 'location.href=''##__CONTEXTPATH__##/run/-20000/-21100?id='' + document.getElementById(''-29310'').value;'),
  (-29403, 'select CAST(id as VARCHAR), summit_ide_title(name, application_num) from application order by name'),
  (-29514, 'Delete this page and everything listed above? This cannot be undone.'),
  (-29515, 'location.href=''##__CONTEXTPATH__##/run/-20000/-20102?id='' + document.getElementById(''-29510'').value;'),
  (-29614, 'Delete this region and everything listed above? This cannot be undone.'),
  (-29615, 'location.href=''##__CONTEXTPATH__##/run/-20000/-23100?id='' + document.getElementById(''-29610'').value;');
insert into field_source (id, field_id, source_id, flag_default_value)
select f.id, f.id, f.id, case when f.source_type_code = 'dml_select' then 'N' else 'Y' end
  from field f join source s on s.id = f.id
 where f.id between -29999 and -29000 and f.template_id in (-63, -81, -83);

-- GET: what the page is about, and suggestions. A page or region can be in several places, so say which.
insert into source (id, source) values
  (-29001, 'select a.id, summit_ide_title(a.name, a.application_num), summit_ide_next_application_num(), left(concat(''Copy of '', coalesce(a.name, CAST(a.application_num as VARCHAR))), 200) from application a where CAST(a.id as VARCHAR) = :id'),
  (-29101, 'select a.id, concat(''application-'', a.application_num, ''.json''), summit_ide_title(a.name, a.application_num), summit_ide_export_application(a.id), concat(''psql -tA -c "select summit_ide_export_application('', a.id, '')" > application-'', a.application_num, ''.json'') from application a where CAST(a.id as VARCHAR) = :id'),
  (-29301, 'select a.id, summit_ide_title(a.name, a.application_num) from application a where CAST(a.id as VARCHAR) = :id'),
  (-29401, 'select p.id, ap.application_id, summit_ide_title(p.name, ap.page_num), ap.application_id, left(concat(''Copy of '', coalesce(p.name, CAST(ap.page_num as VARCHAR))), 200) from page p join application_page ap on ap.page_id = p.id where CAST(p.id as VARCHAR) = :id and CAST(ap.application_id as VARCHAR) = :applicationId'),
  (-29501, 'select p.id, ap.application_id, concat(summit_ide_title(p.name, ap.page_num), '', in application '', summit_ide_title(a.name, a.application_num)) from page p join application_page ap on ap.page_id = p.id join application a on a.id = ap.application_id where CAST(p.id as VARCHAR) = :id and CAST(ap.application_id as VARCHAR) = :applicationId'),
  (-29601, 'select r.id, pr.page_id, concat(summit_ide_title(r.name, pr.region_num), '', on page '', coalesce(p.name, CAST(p.id as VARCHAR))) from region r join page_region pr on pr.region_id = r.id join page p on p.id = pr.page_id where CAST(r.id as VARCHAR) = :id and CAST(pr.page_id as VARCHAR) = :pageId');

-- POST: one function call. An exception it raises is what the user sees, with nothing changed.
insert into source (id, source) values
  (-29002, 'select summit_ide_copy_application(CAST(:id as BIGINT), :application_num, :name)'),
  (-29202, 'select summit_ide_import_application(:application_source, :application_num, :name)'),
  (-29302, 'select summit_ide_delete_application(CAST(:id as BIGINT), :confirm)'),
  (-29402, 'select summit_ide_copy_page(CAST(:id as BIGINT), CAST(:applicationId as BIGINT), CAST(:to_application as BIGINT), :page_num, :name)'),
  (-29502, 'select summit_ide_delete_page(CAST(:id as BIGINT), CAST(:applicationId as BIGINT), :confirm)'),
  (-29602, 'select summit_ide_delete_region(CAST(:id as BIGINT), CAST(:pageId as BIGINT), :confirm)');

-- Branches: to the form of the new object, or to the list the deleted one was in
insert into source (id, source) values
  (-29003, '/run/-20000/-21100?id=:id'),
  (-29203, '/run/-20000/-21100?id=:id'),
  (-29303, '/run/-20000/-21000'),
  (-29404, '/run/-20000/-20102?id=:id'),
  (-29503, '/run/-20000/-20002?applicationId=:applicationId'),
  (-29603, '/run/-20000/-23000?pageId=:pageId');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-29001, -29000, 'RENDER_PG1', 1, null),
  (-29002, -29000, 'POST1',      1, 'Application copied. This is the copy.'),
  (-29003, -29000, 'BRANCH1',    2, null),
  (-29101, -29100, 'RENDER_PG1', 1, null),
  (-29202, -29200, 'POST1',      1, 'Application imported.'),
  (-29203, -29200, 'BRANCH1',    2, null),
  (-29301, -29300, 'RENDER_PG1', 1, null),
  (-29302, -29300, 'POST1',      1, 'Application deleted.'),
  (-29303, -29300, 'BRANCH1',    2, null),
  (-29401, -29400, 'RENDER_PG1', 1, null),
  (-29402, -29400, 'POST1',      1, 'Page copied. This is the copy.'),
  (-29404, -29400, 'BRANCH1',    2, null),
  (-29501, -29500, 'RENDER_PG1', 1, null),
  (-29502, -29500, 'POST1',      1, 'Page deleted.'),
  (-29503, -29500, 'BRANCH1',    2, null),
  (-29601, -29600, 'RENDER_PG1', 1, null),
  (-29602, -29600, 'POST1',      1, 'Region deleted.'),
  (-29603, -29600, 'BRANCH1',    2, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
select id, id, id, case processing_type_code when 'RENDER_PG1' then 'dml_selrow' when 'POST1' then 'dml_selcel' else 'static' end
  from page_processing where id between -29999 and -29000;

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-29000, -29001, 0, 'id'),
  (-29001, -29001, 1, 'copy_of'),
  (-29002, -29001, 2, 'application_num'),
  (-29003, -29001, 3, 'name'),
  (-29004, -29002, 0, 'id'), -- the new application, for the branch
  (-29100, -29101, 0, 'id'),
  (-29101, -29101, 1, 'file_name'),
  (-29102, -29101, 2, 'application'),
  (-29103, -29101, 3, 'application_source'),
  (-29104, -29101, 4, 'command'),
  (-29200, -29202, 0, 'id'),
  (-29300, -29301, 0, 'id'),
  (-29301, -29301, 1, 'application'),
  (-29400, -29401, 0, 'id'),
  (-29401, -29401, 1, 'applicationId'),
  (-29402, -29401, 2, 'copy_of'),
  (-29403, -29401, 3, 'to_application'),
  (-29404, -29401, 4, 'name'),
  (-29405, -29402, 0, 'id'),
  (-29500, -29501, 0, 'id'),
  (-29501, -29501, 1, 'applicationId'),
  (-29502, -29501, 2, 'page'),
  (-29600, -29601, 0, 'id'),
  (-29601, -29601, 1, 'pageId'),
  (-29602, -29601, 2, 'region');

insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message) values
  (-29000, -29000, 'application_num not null', 1, 'NOT_NULL', 'application_num', 'Application Number is required.'),
  (-29200, -29200, 'export not null', 1, 'NOT_NULL', 'application_source', 'Paste an export, or load it from a file.');

COMMIT;
