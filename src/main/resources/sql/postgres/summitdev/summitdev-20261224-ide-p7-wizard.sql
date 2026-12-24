/* Summit IDE (application -20000) - Page 7: "pages from a table" wizard and quick start.
 *
 * /run/-20000/-26200                          -> quick start: new application from just a name
 * /run/-20000/-26000?applicationId=<appId>    -> choose a table, generate a report and/or form page
 * /run/-20000/-26100?applicationId=..&report_page=..&form_page=..  -> what was generated, with Run buttons
 *
 * The first half of this file is the generator: PL/pgSQL functions that write
 * the same metadata rows as doc/metadata-authoring-guide.md describes. The
 * generated pages have no link back to the wizard: afterwards they are ordinary
 * pages, edited with the other IDE forms. The only function they depend on is
 * summit_valid_input (type checks in their validations).
 *
 * The second half is the three pages. ID block: -26000..-26299. Re-runnable.
 * Load summitdev-20241102.sql (application -20000) first.
 */

START TRANSACTION;

---------------------------------------------------------------------------
-- Runtime helper for generated validations
---------------------------------------------------------------------------

-- Can this submitted value be stored as the given type? Blank counts as valid:
-- whether a value is required is a separate (NOT_NULL) validation. The type
-- comes first so that a quoted literal never follows the bind (scraper rule).
create or replace function summit_valid_input(p_type text, p_value text) returns text
language plpgsql stable as $fn$
begin
  if p_value is null or length(trim(p_value)) = 0 then
    return 'true';
  end if;
  perform p_type::regtype; -- rejects anything that is not a type name, before it goes into dynamic SQL
  begin
    execute format('select cast(%L as %s)', p_value, p_type);
    return 'true';
  exception when data_exception or integrity_constraint_violation then
    return 'false';
  end;
end
$fn$;

---------------------------------------------------------------------------
-- Generator: reading the database schema
---------------------------------------------------------------------------

drop function if exists summit_ide_form_columns(regclass, smallint);
drop function if exists summit_ide_tables();

-- Tables and views pages can be generated for, without Summit's own.
-- table_key is quoted and, when needed, schema-qualified: valid SQL as it is.
-- Names containing a single quote are left out, because the bind scraper is
-- misled by quotes in the generated SQL.
create function summit_ide_tables()
returns table (table_key text, table_oid oid, table_name text, pk_attnum smallint)
language sql stable as $fn$
  select c.oid::regclass::text, c.oid, c.relname::text,
         (select i.indkey[0] from pg_index i
           where i.indrelid = c.oid and i.indisprimary and i.indnkeyatts = 1)
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where c.relkind in ('r', 'p', 'v', 'm', 'f')
     and not c.relispartition
     and n.nspname not like 'pg\_%' and n.nspname <> 'information_schema'
     and has_schema_privilege(n.oid, 'USAGE') and has_table_privilege(c.oid, 'SELECT')
     and position('''' in c.oid::regclass::text) = 0
     and not exists (select 1 from pg_attribute a
                      where a.attrelid = c.oid and a.attnum > 0 and position('''' in a.attname) > 0)
     and not (n.oid = (select relnamespace from pg_class where oid = 'application'::regclass)
              and (c.relname like 'spring\_session%'
                   or c.relname in (
                     'application', 'application_page', 'application_schemas', 'code_conditional_type',
                     'code_field_type', 'code_label_type', 'code_processing_type', 'code_region_position',
                     'code_region_type', 'code_source_type', 'code_validation_type', 'conditional', 'field',
                     'field_conditional', 'field_label', 'field_source', 'label', 'label_conditional', 'page',
                     'page_processing', 'page_processing_conditional', 'page_processing_source',
                     'page_processing_source_select', 'page_region', 'region', 'region_conditional',
                     'region_field', 'region_source', 'source', 'source_metadata', 'source_metadata_cols',
                     'template', 'validation', 'validation_conditional', 'navigation_entry', 'page_breadcrumb')))
$fn$;

-- order_date, orderDate and "Order Date" all become 'Order Date'.
create or replace function summit_ide_label(p_name text) returns text
language sql immutable as $fn$
  select coalesce(nullif(left(initcap(trim(regexp_replace(
           regexp_replace(p_name, '([a-z0-9])([A-Z])', '\1 \2', 'g'), '[^[:alnum:]]+', ' ', 'g'))), 60), ''), 'Unnamed')
$fn$;

-- The column that best identifies a row to a person; the key itself if none does.
create or replace function summit_ide_display_column(p_table oid, p_key smallint) returns text
language sql stable as $fn$
  select a.attname::text
    from pg_attribute a join pg_type t on t.oid = a.atttypid
   where a.attrelid = p_table and a.attnum > 0 and not a.attisdropped
     and (a.attnum = p_key or t.typcategory = 'S')
   order by a.attnum = p_key,
            case when lower(a.attname) in ('name', 'title', 'label', 'full_name', 'fullname', 'display_name') then 1
                 when lower(a.attname) ~ '(name|title)$' then 2
                 when lower(a.attname) in ('description', 'email', 'username') then 3
                 else 4 end,
            a.attnotnull desc, a.attnum
   limit 1
$fn$;

-- One row per column that belongs on a page, in column order.
--   kind         text | textarea | integer | dropdown | other (text input, type-checked)
--   is_text      plain text: stored as submitted, without a cast or type check
--   on_form      false for columns the database fills in itself
--   default_sql  expression for the value a new row starts with, or null
--   options_sql  option source for a dropdown
--   ref_*        the referenced table of a foreign key, for joins and checks
create function summit_ide_form_columns(p_table regclass, p_pk smallint)
returns table (attnum smallint, col text, field_name text, label text, notes text, kind text, on_form boolean,
               type_name text, is_text boolean, required boolean, keeps_blank boolean, max_length int, default_sql text, options_sql text,
               ref_table text, ref_key text, ref_display text)
language plpgsql stable as $fn$
declare
  c record;
  -- Taken by the page itself: the hidden key, the buttons and the request parameters Summit reads.
  v_reserved constant text[] := array['id', 'save', 'update', 'delete', 'cancel', 'request', 'pageparams', '_csrf', '__summit_form_id__'];
  v_taken text[] := v_reserved;
  v_base text;
  v_n int;
  v_flag boolean;
  v_blank text; -- the option for no value
begin
  for c in
    select a.attnum, a.attname::text as attname, format_type(a.atttypid, a.atttypmod) as full_type,
           b.oid as base_oid, b.typname::text as typname, b.typcategory, b.typtype,
           case when t.typtype = 'd' then t.typtypmod else a.atttypmod end as typmod,
           a.attnotnull or t.typnotnull as is_required, a.attidentity <> '' as is_identity, a.attgenerated <> '' as is_computed,
           coalesce(pg_get_expr(d.adbin, d.adrelid), t.typdefault) as default_expr,
           col_description(a.attrelid, a.attnum) as description,
           fk.confrelid, fk.ref_attnum,
           (select ra.attname::text from pg_attribute ra where ra.attrelid = fk.confrelid and ra.attnum = fk.ref_attnum) as ref_col,
           exists (select 1 from pg_index i where i.indrelid = a.attrelid and i.indisunique
                      and i.indnkeyatts = 1 and i.indkey[0] = a.attnum) as is_unique
      from pg_attribute a
      join pg_type t on t.oid = a.atttypid
      join pg_type b on b.oid = case when t.typtype = 'd' then t.typbasetype else t.oid end
      left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
      left join lateral (select k.confrelid, k.confkey[1] as ref_attnum from pg_constraint k
                          where k.conrelid = a.attrelid and k.contype = 'f' and cardinality(k.conkey) = 1
                            and k.conkey[1] = a.attnum and has_table_privilege(k.confrelid, 'SELECT')
                          order by k.oid limit 1) fk on true
     where a.attrelid = p_table and a.attnum > 0 and not a.attisdropped
       and b.typname not in ('bytea', 'tsvector', 'tsquery') -- nothing a person can read or type
     order by a.attnum
  loop
    attnum := c.attnum;
    col := quote_ident(c.attname);
    type_name := c.full_type;
    is_text := c.full_type = 'text' or c.full_type like 'character%';
    label := summit_ide_label(case when c.confrelid is null then c.attname
                                   else coalesce(nullif(regexp_replace(c.attname, '(_id|Id|ID)$', ''), ''), c.attname) end);
    notes := coalesce(c.description, 'Column ' || c.attname);
    required := c.is_required;
    keeps_blank := false;
    v_blank := case when required then '- Select -' else '- None -' end;
    max_length := case when c.typname in ('varchar', 'bpchar') and c.typmod > 4 then c.typmod - 4 end;
    default_sql := null; options_sql := null; ref_table := null; ref_key := null; ref_display := null;

    -- Field names are also bind names, so only word characters survive.
    v_base := regexp_replace(c.attname, '[^A-Za-z0-9_]', '_', 'g');
    if v_base !~ '^[A-Za-z_]' then v_base := 'c_' || v_base; end if;
    if lower(v_base) = any (v_reserved) then v_base := v_base || '_value'; end if;
    field_name := v_base;
    v_n := 2;
    while lower(field_name) = any (v_taken) loop
      field_name := v_base || '_' || v_n;
      v_n := v_n + 1;
    end loop;
    v_taken := v_taken || lower(field_name);

    on_form := not c.is_computed and not c.is_identity and coalesce(c.default_expr, '') !~* 'nextval\s*\(';
    -- A key whose default is an expression (gen_random_uuid() and the like) is generated as well.
    if c.attnum = p_pk and c.confrelid is null and c.default_expr ~ '\(' then on_form := false; end if;

    if c.confrelid is not null then
      ref_table := c.confrelid::regclass::text;
      ref_key := quote_ident(c.ref_col);
      ref_display := quote_ident(summit_ide_display_column(c.confrelid, c.ref_attnum));
      -- A longer list is no use as a dropdown: type the key instead, checked by a validation.
      execute format('select count(*) > 1000 from (select 1 from %s limit 1001) x', ref_table) into v_flag;
      if not v_flag then
        options_sql := format('select k, v from (select 0 as n, '''' as k, %4$L as v union all'
          || ' select 1, CAST(r.%1$s as VARCHAR), coalesce(CAST(r.%2$s as VARCHAR), CAST(r.%1$s as VARCHAR)) from %3$s r) o order by n, v, k',
          ref_key, ref_display, ref_table, v_blank);
      end if;
    elsif c.typname = 'bool' then
      options_sql := format('select k, v from (values (0, '''', %L), (1, ''true'', ''Yes''), (2, ''false'', ''No'')) o(n, k, v) order by n', v_blank);
    elsif c.typtype = 'e' then
      options_sql := format('select k, v from (select 0 as n, '''' as k, %2$L as v union all'
        || ' select e.n, CAST(e.val as VARCHAR), CAST(e.val as VARCHAR) from unnest(enum_range(CAST(null as %1$s))) with ordinality e(val, n)) o order by n',
        format_type(c.base_oid, null), v_blank);
    end if;

    if options_sql is not null then
      kind := 'dropdown';
    elsif c.typname in ('int2', 'int4', 'int8') then
      kind := 'integer';
    elsif c.typname in ('json', 'jsonb', 'xml') then
      kind := 'textarea';
    elsif c.typcategory = 'S' then
      kind := case when max_length > 255 then 'textarea'
                   when max_length is not null or c.attnum = p_pk or c.is_unique or c.confrelid is not null then 'text'
                   when lower(c.attname) ~ '(name|title|label|code|e?mail|phone|mobile|url|website|status|type|category|city|state|country|postcode|zip|sku|ref|reference|number|color|colour|user|by|key)$' then 'text'
                   else 'textarea' end;
      if kind = 'text' then
        -- A single-line input would drop the line breaks of existing values.
        execute format('select exists (select 1 from (select %s as v from %s limit 1000) x where v ~ E''[\n\r]'')', col, p_table) into v_flag;
        if v_flag then kind := 'textarea'; end if;
      end if;
    else
      kind := 'other';
    end if;

    if on_form and c.default_expr is not null then
      if required and c.typcategory = 'S' and c.default_expr ~ '^''''(::[a-z ]+)?$' then
        required := false; -- not null default '': blank is a legitimate value
        keeps_blank := true;
      else
        default_sql := format('CAST(CAST((%s) as %s) as VARCHAR)', c.default_expr,
          case when c.typname in ('timestamp', 'timestamptz') then c.typname || '(0)' else c.full_type end);
      end if;
    end if;
    return next;
  end loop;
end
$fn$;

-- The sequence that feeds a key column without a default, found by the usual
-- naming conventions; null if there is none or the column needs none.
create or replace function summit_ide_key_sequence(p_table oid, p_pk smallint) returns text
language sql stable as $fn$
  select s.oid::regclass::text
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and a.attnum = p_pk and a.attidentity = '' and not a.atthasdef
     and a.atttypid in ('int2'::regtype, 'int4'::regtype, 'int8'::regtype, 'numeric'::regtype)
    join lateral unnest(array[c.relname || '_' || a.attname || '_seq', c.relname || '_seq',
                              case when lower(a.attname) <> 'id' then a.attname || '_seq' end]) with ordinality x(name, n) on true
    join pg_class s on s.relkind = 'S' and s.relnamespace = c.relnamespace and lower(s.relname) = lower(x.name)
   where c.oid = p_table
     and not exists (select 1 from pg_constraint k where k.conrelid = c.oid and k.contype = 'f' and k.conkey = array[p_pk])
   order by x.n limit 1
$fn$;

---------------------------------------------------------------------------
-- Generator: writing metadata rows
---------------------------------------------------------------------------

-- Next free id for a metadata table, from its own sequence if it has one and
-- from spare_seq otherwise. Skips ids that were inserted by hand.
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

create or replace function summit_ide_add_source(p_sql text) returns bigint
language sql as $fn$
  insert into source (id, source) values (summit_ide_next_id('source'), p_sql) returning id
$fn$;

create or replace function summit_ide_add_conditional(p_source_id bigint, p_type text) returns bigint
language sql as $fn$
  insert into conditional (id, source_id, source_type_code, conditional_type_code)
  values (summit_ide_next_id('conditional'), p_source_id, 'dml_selcel', p_type) returning id
$fn$;

create or replace function summit_ide_add_page(p_application_id bigint, p_name text) returns bigint
language plpgsql as $fn$
declare
  v_page bigint := summit_ide_next_id('page');
begin
  insert into page (id, template_id, name) values (v_page, -100, p_name);
  insert into application_page (id, application_id, page_id, page_num)
  select summit_ide_next_id('application_page'), p_application_id, v_page, greatest(coalesce(max(page_num), 0), 0) + 1
    from application_page where application_id = p_application_id;
  return v_page;
end
$fn$;

create or replace function summit_ide_add_region(p_page_id bigint, p_name text, p_template bigint, p_type text, p_source_type text, p_sql text)
returns bigint language plpgsql as $fn$
declare
  v_region bigint := summit_ide_next_id('region');
begin
  insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code)
  values (v_region, p_template, p_name, 'body1', p_type, p_source_type);
  insert into page_region (id, page_id, region_id, region_num)
  values (summit_ide_next_id('page_region'), p_page_id, v_region, 1);
  if p_sql is not null then
    insert into region_source (id, region_id, source_id)
    values (summit_ide_next_id('region_source'), v_region, summit_ide_add_source(p_sql));
  end if;
  return v_region;
end
$fn$;

-- p_static is the authored content of a button or row link; p_options the option query of a dropdown.
create or replace function summit_ide_add_field(p_region_id bigint, p_name text, p_template bigint, p_type text,
  p_static text default null, p_options text default null, p_conditional_id bigint default null)
returns bigint language plpgsql as $fn$
declare
  v_field bigint := summit_ide_next_id('field');
begin
  insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code)
  values (v_field, p_template, p_name, case when p_options is null then 'static' else 'dml_select' end, p_type,
          case when p_static is not null then 'static' end);
  insert into region_field (id, region_id, field_id, field_num)
  select summit_ide_next_id('region_field'), p_region_id, v_field, coalesce(max(field_num), 0) + 1
    from region_field where region_id = p_region_id;
  if coalesce(p_static, p_options) is not null then
    insert into field_source (id, field_id, source_id, flag_default_value)
    values (summit_ide_next_id('field_source'), v_field, summit_ide_add_source(coalesce(p_static, p_options)),
            case when p_static is null then 'N' else 'Y' end);
  end if;
  if p_conditional_id is not null then
    insert into field_conditional (id, field_id, conditional_id)
    values (summit_ide_next_id('field_conditional'), v_field, p_conditional_id);
  end if;
  return v_field;
end
$fn$;

create or replace function summit_ide_add_label(p_field_id bigint, p_text text, p_required boolean, p_notes text) returns void
language plpgsql as $fn$
declare
  v_label bigint := summit_ide_next_id('label');
begin
  insert into label (id, template_id, label_type_code, text, notes)
  values (v_label, -1000, case when p_required then 'LEFT_MAND' else 'LEFT_OPT' end, p_text, left(p_notes, 4000));
  insert into field_label (id, field_id, label_id) values (summit_ide_next_id('field_label'), p_field_id, v_label);
end
$fn$;

-- p_select: the fields that receive the selected columns, in column order.
create or replace function summit_ide_add_processing(p_page_id bigint, p_type text, p_sql text, p_source_type text,
  p_conditional_id bigint default null, p_message text default null, p_select text[] default '{}')
returns void language plpgsql as $fn$
declare
  v_processing bigint := summit_ide_next_id('page_processing');
  v_source bigint := summit_ide_next_id('page_processing_source');
begin
  insert into page_processing (id, page_id, processing_type_code, processing_num, success_message)
  select v_processing, p_page_id, p_type, coalesce(max(processing_num), 0) + 1, p_message
    from page_processing where page_id = p_page_id;
  insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
  values (v_source, v_processing, summit_ide_add_source(p_sql), p_source_type);
  insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
  select summit_ide_next_id('page_processing_source_select'), v_source, n - 1, name
    from unnest(p_select) with ordinality s(name, n);
  if p_conditional_id is not null then
    insert into page_processing_conditional (id, page_processing_id, conditional_id)
    values (summit_ide_next_id('page_processing_conditional'), v_processing, p_conditional_id);
  end if;
end
$fn$;

create or replace function summit_ide_add_validation(p_page_id bigint, p_type text, p_name text, p_field text, p_message text,
  p_sql text, p_conditional_id bigint)
returns void language plpgsql as $fn$
declare
  v_validation bigint := summit_ide_next_id('validation');
begin
  insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message, source_id, source_type_code)
  select v_validation, p_page_id, left(p_name, 200), coalesce(max(validation_num), 0) + 1, p_type, p_field, p_message,
         case when p_sql is not null then summit_ide_add_source(p_sql) end,
         case when p_sql is not null then 'dml_selcel' end
    from validation where page_id = p_page_id;
  insert into validation_conditional (id, validation_id, conditional_id)
  values (summit_ide_next_id('validation_conditional'), v_validation, p_conditional_id);
end
$fn$;

---------------------------------------------------------------------------
-- Generator: the pages
---------------------------------------------------------------------------

-- Report page. The key is aliased id for row links; foreign keys show the
-- referenced row's display column. Without a form page there are no links.
create or replace function summit_ide_generate_report(p_application_id bigint, p_table oid, p_pk smallint,
  p_page_id bigint, p_form_page_id bigint, p_name text, p_new_id text)
returns void language plpgsql as $fn$
declare
  c record;
  v_columns text := '';
  v_joins text := '';
  v_order text := '1';
  v_headings text[] := '{}';
  v_heading text;
  v_expr text;
  v_n int := 0;
  v_region bigint;
begin
  for c in select * from summit_ide_form_columns(p_table::regclass, p_pk) loop
    if c.attnum = p_pk then
      v_columns := format('t.%s as id', c.col) || case when v_columns = '' then '' else ', ' || v_columns end;
      v_order := 't.' || c.col;
      continue when c.ref_table is null;
    end if;
    v_expr := 't.' || c.col;
    if c.ref_table is not null then
      v_n := v_n + 1;
      v_joins := v_joins || format(' left join %1$s r%2$s on r%2$s.%3$s = t.%4$s', c.ref_table, v_n, c.ref_key, c.col);
      v_expr := format('coalesce(CAST(r%1$s.%2$s as VARCHAR), CAST(t.%3$s as VARCHAR))', v_n, c.ref_display, c.col);
    elsif c.type_name = 'boolean' then
      v_expr := format('case when %1$s then ''Yes'' when not %1$s then ''No'' end', v_expr);
    elsif c.type_name like 'timestamp%' then
      v_expr := format('CAST(date_trunc(''second'', %s) as VARCHAR)', v_expr);
    elsif c.kind = 'textarea' then
      v_expr := format('left(CAST(%s as VARCHAR), 100)', v_expr);
    end if;
    v_heading := c.label;
    while v_heading = any (v_headings) loop v_heading := v_heading || ' 2'; end loop;
    v_headings := v_headings || v_heading;
    v_columns := v_columns || case when v_columns = '' then '' else ', ' end || v_expr || ' as ' || format('"%s"', v_heading);
  end loop;

  v_region := summit_ide_add_region(p_page_id, p_name, -200, 'Report', 'dml_report',
    format('select %s from %s t%s order by %s', v_columns, p_table::regclass, v_joins, v_order));
  if p_form_page_id is not null then
    -- ?id= rather than pageParams=id:, where a comma would end the value (text keys).
    perform summit_ide_add_field(v_region, 'form-sprt-link', -50, 'TEXT',
      format('##__CONTEXTPATH__##/run/%s/%s?id=', p_application_id, p_form_page_id));
    perform summit_ide_add_field(v_region, 'Create', -81, 'SUBMIT',
      format('location.href=''##__CONTEXTPATH__##/run/%s/%s?id=%s'';', p_application_id, p_form_page_id, p_new_id));
  end if;
end
$fn$;

-- Form page. The hidden field id always holds the key the row was loaded with,
-- whatever the key column is called. A key the database cannot generate gets a
-- visible field of its own, which also makes it possible to change it.
create or replace function summit_ide_generate_form(p_application_id bigint, p_table oid, p_pk smallint,
  p_page_id bigint, p_report_page_id bigint, p_name text, p_new_id text)
returns void language plpgsql as $fn$
declare
  c record;
  u record;
  v_table text := p_table::regclass::text;
  v_pk text;
  v_pk_field text := 'id';
  v_pk_sequence text;
  v_key_match text;
  v_value text;
  v_select text;
  v_fields text[] := array['id'];
  v_defaults text := '';
  v_default_fields text[] := '{}';
  v_columns text := '';
  v_values text := '';
  v_sets text := '';
  v_children text := '';
  v_region bigint;
  v_field bigint;
  v_save bigint;
  v_change bigint;
  v_exists_source bigint;
  v_exists bigint;
  v_not_exists bigint;
  v_edit_url text := format('/run/%s/%s?id=', p_application_id, p_page_id);
  v_report_url text := format('/run/%s/%s', p_application_id, p_report_page_id);
begin
  select quote_ident(attname) into v_pk from pg_attribute where attrelid = p_table and attnum = p_pk;
  v_key_match := format('CAST(%s as VARCHAR) = :id', v_pk);
  v_select := format('CAST(%s as VARCHAR)', v_pk);

  v_region := summit_ide_add_region(p_page_id, p_name, -103, 'Form', 'static', null);
  -- TEXT whatever the key's type: its queries all compare it as VARCHAR.
  perform summit_ide_add_field(v_region, 'id', -60, 'TEXT');

  v_save := summit_ide_add_conditional(summit_ide_add_source('select ''true'' where :REQUEST = ''Save'''), 'TEXT_TRUE');
  v_change := summit_ide_add_conditional(summit_ide_add_source('select ''true'' where :REQUEST in (''Save'', ''Update'')'), 'TEXT_TRUE');

  v_pk_sequence := summit_ide_key_sequence(p_table, p_pk);

  for c in select * from summit_ide_form_columns(p_table::regclass, p_pk) loop
    if c.attnum = p_pk and c.on_form and v_pk_sequence is not null then
      -- The quoted sequence name has to come before every bind (scraper rule).
      v_columns := c.col || case when v_columns = '' then '' else ', ' || v_columns end;
      v_values := format('nextval(%L)', v_pk_sequence) || case when v_values = '' then '' else ', ' || v_values end;
      continue;
    end if;
    continue when not c.on_form;
    if c.attnum = p_pk then
      v_pk_field := c.field_name;
      if c.kind = 'integer' and c.default_sql is null then
        c.default_sql := format('(select CAST(coalesce(max(%s), 0) + 1 as VARCHAR) from %s)', c.col, v_table);
      end if;
    end if;

    v_field := summit_ide_add_field(v_region, c.field_name,
      case c.kind when 'dropdown' then -63 when 'textarea' then -64 when 'integer' then -62 else -61 end,
      case c.kind when 'dropdown' then 'DROPDOWN' when 'integer' then 'NUMBER' else 'TEXT' end,
      null, c.options_sql);
    perform summit_ide_add_label(v_field, c.label, c.required, c.notes);

    v_select := v_select || ', ' || case when c.type_name = 'text' or c.type_name like 'character varying%' then c.col
      else format('CAST(%s as VARCHAR)', c.col) end;
    v_fields := v_fields || c.field_name;
    if c.default_sql is not null then
      v_defaults := v_defaults || case when v_defaults = '' then '' else ', ' end || c.default_sql;
      v_default_fields := v_default_fields || c.field_name;
    end if;

    -- A blank value is stored as null. length() rather than NULLIF(:x, ''): scraper rule.
    v_value := case
      when c.is_text then ':' || c.field_name
      else format('CAST(:%s as %s)', c.field_name, c.type_name) end;
    if not c.required and not c.keeps_blank then
      v_value := format('case when length(trim(:%s)) > 0 then %s end', c.field_name, v_value);
    end if;
    v_columns := v_columns || case when v_columns = '' then '' else ', ' end || c.col;
    v_values := v_values || case when v_values = '' then '' else ', ' end || v_value;
    v_sets := v_sets || case when v_sets = '' then '' else ', ' end || c.col || ' = ' || v_value;

    if c.required then
      perform summit_ide_add_validation(p_page_id, 'NOT_NULL', c.field_name || ' not null', c.field_name,
        c.label || ' is required.', null, v_change);
    end if;
    if c.max_length is not null and c.kind <> 'dropdown' then
      perform summit_ide_add_validation(p_page_id, 'TEXT_TRUE', c.field_name || ' length', c.field_name,
        format('%s can be at most %s characters.', c.label, c.max_length),
        format('select ''true'' where length(:%s) <= %s', c.field_name, c.max_length), v_change);
    end if;
    if not c.is_text and c.kind <> 'dropdown' then
      perform summit_ide_add_validation(p_page_id, 'TEXT_TRUE', c.field_name || ' format', c.field_name,
        format('%s is not a valid %s.', c.label, case
          when c.kind = 'integer' then 'whole number'
          when c.type_name ~ '^(numeric|real|double)' then 'number'
          when c.type_name = 'date' then 'date (YYYY-MM-DD)'
          when c.type_name like 'timestamp%' then 'date and time (YYYY-MM-DD HH:MM:SS)'
          else c.type_name || ' value' end),
        format('select summit_valid_input(%L, :%s)', c.type_name, c.field_name), v_change);
    end if;
    if c.ref_table is not null and c.kind <> 'dropdown' then
      perform summit_ide_add_validation(p_page_id, 'TEXT_TRUE', c.field_name || ' exists', c.field_name,
        c.label || ' does not exist.',
        format('select ''true'' where length(trim(:%1$s)) = 0 or exists (select 1 from %2$s where CAST(%3$s as VARCHAR) = :%1$s)',
          c.field_name, c.ref_table, c.ref_key), v_change);
    end if;
  end loop;

  -- Unique keys whose columns are all on the form.
  for u in
    select string_agg(format('CAST(%s as VARCHAR) = :%s', f.col, f.field_name), ' and ' order by f.attnum) as matches,
           string_agg(f.label, ' and ' order by f.attnum) as labels, min(f.field_name) as field_name
      from pg_index i
      join lateral unnest(i.indkey[0:i.indnkeyatts - 1]) k(attnum) on true
      left join summit_ide_form_columns(p_table::regclass, p_pk) f
        on f.attnum = k.attnum and f.on_form and not (f.attnum = p_pk and v_pk_sequence is not null)
     where i.indrelid = p_table and i.indisunique and i.indpred is null and i.indexprs is null
     group by i.indexrelid having count(*) = count(f.attnum)
  loop
    perform summit_ide_add_validation(p_page_id, 'NOTEXISTS', u.field_name || ' unique', u.field_name,
      format('A record with this %s already exists.', u.labels),
      format('select 1 from %s where %s and CAST(%s as VARCHAR) <> :id', v_table, u.matches, v_pk), v_change);
  end loop;

  -- Delete is only offered while no other table refers to the row, unless the database cascades.
  select coalesce(string_agg(format(' and not exists (select 1 from %s c where %s)', k.conrelid::regclass,
           (select string_agg(format('c.%I = p.%I', ca.attname, pa.attname), ' and ')
              from unnest(k.conkey, k.confkey) x(child, parent)
              join pg_attribute ca on ca.attrelid = k.conrelid and ca.attnum = x.child
              join pg_attribute pa on pa.attrelid = k.confrelid and pa.attnum = x.parent)), '' order by k.oid), '')
    into v_children
    from pg_constraint k
   where k.confrelid = p_table and k.contype = 'f' and k.confdeltype in ('a', 'r') and k.conparentid = 0
     and has_table_privilege(k.conrelid, 'SELECT');

  v_exists_source := summit_ide_add_source(format('select 1 from %s where %s', v_table, v_key_match));
  v_exists := summit_ide_add_conditional(v_exists_source, 'EXISTS');
  v_not_exists := summit_ide_add_conditional(v_exists_source, 'NOTEXISTS');

  perform summit_ide_add_field(v_region, 'Save', -80, 'SUBMIT', null, null, v_not_exists);
  if v_sets <> '' then
    perform summit_ide_add_field(v_region, 'Update', -80, 'SUBMIT', null, null, v_exists);
  end if;
  -- -83 asks for confirmation first; databases without it get a plain submit button.
  perform summit_ide_add_field(v_region, 'Delete', coalesce((select id from template where id = -83), -80), 'SUBMIT', null, null,
    case when v_children = '' then v_exists
         else summit_ide_add_conditional(summit_ide_add_source(
                format('select 1 from %s p where CAST(p.%s as VARCHAR) = :id%s', v_table, v_pk, v_children)), 'EXISTS') end);
  if p_report_page_id is not null then
    perform summit_ide_add_field(v_region, 'Cancel', -81, 'SUBMIT',
      format('location.href=''##__CONTEXTPATH__##%s'';', v_report_url));
  end if;

  perform summit_ide_add_processing(p_page_id, 'RENDER_PG1',
    format('select %s from %s where %s', v_select, v_table, v_key_match), 'dml_selrow', null, null, v_fields);
  if v_defaults <> '' then
    -- A new row starts with the column defaults. In a processing of its own,
    -- so that the quoted literals of the defaults cannot hide the :id bind.
    perform summit_ide_add_processing(p_page_id, 'RENDER_PG1', 'select ' || v_defaults, 'dml_selrow', v_not_exists, null, v_default_fields);
  end if;

  perform summit_ide_add_processing(p_page_id, 'POST1',
    format('with new_row as (insert into %s %s returning %s) select CAST(%3$s as VARCHAR) from new_row', v_table,
      case when v_columns = '' then 'default values' else format('(%s) values (%s)', v_columns, v_values) end, v_pk),
    'dml_selcel', v_save, 'Record created.', array['id']);
  if v_sets <> '' then
    perform summit_ide_add_processing(p_page_id, 'POST1',
      format('update %s set %s where %s', v_table, v_sets, v_key_match), 'dml_modify',
      summit_ide_add_conditional(summit_ide_add_source('select ''true'' where :REQUEST = ''Update'''), 'TEXT_TRUE'), 'Record updated.');
  end if;
  perform summit_ide_add_processing(p_page_id, 'POST1',
    format('delete from %s where %s', v_table, v_key_match), 'dml_modify',
    summit_ide_add_conditional(summit_ide_add_source('select ''true'' where :REQUEST = ''Delete'''), 'TEXT_TRUE'), 'Record deleted.');

  perform summit_ide_add_processing(p_page_id, 'BRANCH1', v_edit_url || ':id', 'static', v_save);
  if p_report_page_id is not null then
    perform summit_ide_add_processing(p_page_id, 'BRANCH1', v_report_url, 'static',
      summit_ide_add_conditional(summit_ide_add_source('select ''true'' where :REQUEST in (''Update'', ''Delete'')'), 'TEXT_TRUE'));
  else
    -- No report to return to: an update stays on the row, a delete leaves an empty form.
    perform summit_ide_add_processing(p_page_id, 'BRANCH1', v_edit_url || ':' || v_pk_field, 'static', v_change);
    perform summit_ide_add_processing(p_page_id, 'BRANCH1', v_edit_url || p_new_id, 'static',
      summit_ide_add_conditional(summit_ide_add_source('select ''true'' where :REQUEST = ''Delete'''), 'TEXT_TRUE'));
  end if;

  -- Nothing to validate, no branch that uses it: do not leave an orphan behind.
  with unused as (
    delete from conditional cond where cond.id = v_change
       and not exists (select 1 from validation_conditional x where x.conditional_id = cond.id)
       and not exists (select 1 from page_processing_conditional x where x.conditional_id = cond.id)
    returning source_id)
  delete from source where id in (select source_id from unused);
end
$fn$;

-- Entry point. p_create: both | report | form. Returns the new page ids as
-- URL parameters: applicationId=..&report_page=..&form_page=..
create or replace function summit_ide_generate_pages(p_application_id bigint, p_table text, p_page_name text, p_create text) returns text
language plpgsql as $fn$
declare
  t record;
  v_name text;
  v_report bigint;
  v_form bigint;
  v_new_id text;
begin
  select * into t from summit_ide_tables() x where x.table_key = p_table;
  if not found then
    raise exception 'Unknown table: %', p_table;
  elsif p_create is null or p_create not in ('both', 'report', 'form') then
    raise exception 'Unknown choice of pages: %', p_create;
  elsif p_create <> 'report' and t.pk_attnum is null then
    raise exception 'Table % has no single-column primary key, so it can only have a report page', p_table;
  end if;

  v_name := left(coalesce(nullif(trim(p_page_name), ''), summit_ide_label(t.table_name)), 180);
  if p_create <> 'form' then
    v_report := summit_ide_add_page(p_application_id, v_name);
  end if;
  if p_create <> 'report' then
    v_form := summit_ide_add_page(p_application_id, case when p_create = 'form' then v_name else v_name || ' - Create / Edit' end);
    -- Create mode needs a key that no row has: 0 for generated keys, but a key
    -- that people type in could well be 0, so leave that blank.
    select case when f.on_form and summit_ide_key_sequence(t.table_oid, t.pk_attnum) is null then '' else '0' end into v_new_id
      from summit_ide_form_columns(t.table_oid::regclass, t.pk_attnum) f where f.attnum = t.pk_attnum;
    perform summit_ide_generate_form(p_application_id, t.table_oid, t.pk_attnum, v_form, v_report, v_name, v_new_id);
  end if;
  if v_report is not null then
    perform summit_ide_generate_report(p_application_id, t.table_oid, t.pk_attnum, v_report, v_form, v_name, v_new_id);
  end if;
  return format('applicationId=%s&report_page=%s&form_page=%s', p_application_id, coalesce(v_report, 0), coalesce(v_form, 0));
end
$fn$;

---------------------------------------------------------------------------
-- The three pages: remove their previous rows, children first
---------------------------------------------------------------------------

delete from field_conditional where id between -26299 and -26000;
delete from page_processing_conditional where id between -26299 and -26000;
delete from validation_conditional where id between -26299 and -26000;
delete from validation where id between -26299 and -26000;
delete from conditional where id between -26299 and -26000;
delete from page_processing_source_select where id between -26299 and -26000;
delete from page_processing_source where id between -26299 and -26000;
delete from page_processing where id between -26299 and -26000;
delete from field_label where id between -26299 and -26000;
delete from label where id between -26299 and -26000;
delete from field_source where id between -26299 and -26000;
delete from region_field where id between -26299 and -26000;
delete from field where id between -26299 and -26000;
delete from region_source where id between -26299 and -26000;
delete from source where id between -26299 and -26000;
delete from page_region where id between -26299 and -26000;
delete from region where id between -26299 and -26000;
delete from application_page where id between -26299 and -26000;
delete from page where id between -26299 and -26000;

insert into page (id, template_id, "name") values
  (-26000, -100, 'Create Pages from a Table'),
  (-26100, -100, 'Pages Created'),
  (-26200, -100, 'Create Application');

insert into application_page (id, application_id, page_id, page_num) values
  (-26000, -20000, -26000, 9),
  (-26100, -20000, -26100, 10),
  (-26200, -20000, -26200, 11);

---------------------------------------------------------------------------
-- Page -26000: choose a table and what to generate for it
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-26000, -103, 'Create Pages from a Table', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-26000, -26000, -26000, 1);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-26000, -60, 'result',        'static',     'TEXT',     null),    -- receives what was generated
  (-26001, -63, 'applicationId', 'dml_select', 'DROPDOWN', null),
  (-26002, -63, 'table_name',    'dml_select', 'DROPDOWN', null),
  (-26003, -61, 'page_name',     'static',     'TEXT',     null),
  (-26004, -63, 'create_what',   'dml_select', 'DROPDOWN', null),
  (-26005, -80, 'Generate',      'static',     'SUBMIT',   null),
  (-26006, -81, 'Cancel',        'static',     'SUBMIT',   'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-26000, -26000, -26000, 1),
  (-26001, -26000, -26001, 2),
  (-26002, -26000, -26002, 3),
  (-26003, -26000, -26003, 4),
  (-26004, -26000, -26004, 5),
  (-26005, -26000, -26005, 6),
  (-26006, -26000, -26006, 7);

insert into label (id, template_id, label_type_code, text, notes) values
  (-26001, -1000, 'LEFT_MAND', 'Application',               'The application that gets the new pages'),
  (-26002, -1000, 'LEFT_MAND', 'Table',                     'Tables and views of this database, without the ones of Summit itself'),
  (-26003, -1000, 'LEFT_OPT',  'Page Name',                 'Name of the report page, by default the table name; the form page adds to it'),
  (-26004, -1000, 'LEFT_MAND', 'Create',                    'A form needs a table with a single-column primary key');

insert into field_label (id, field_id, label_id) values
  (-26001, -26001, -26001),
  (-26002, -26002, -26002),
  (-26003, -26003, -26003),
  (-26004, -26004, -26004);

insert into source (id, "source") values
  (-26001, 'select k, v from (select 0 as n, '''' as k, ''- Select -'' as v union all select 1, CAST(id as VARCHAR), concat(application_num, '' - '', name) from application where id not in (-1, -20000)) o order by n, v'),
  (-26002, 'select k, v from (select 0 as n, '''' as k, ''- Select -'' as v union all select 1, table_key, concat(table_key, case when pk_attnum is null then '' (no single-column primary key: report only)'' end) from summit_ide_tables()) o order by n, v'),
  (-26004, 'select k, v from (values (1, ''both'', ''Report and form''), (2, ''report'', ''Report only''), (3, ''form'', ''Form only'')) o(n, k, v) order by n'),
  (-26006, 'var app = document.getElementById(''-26001'').value; location.href = app ? ''##__CONTEXTPATH__##/run/-20000/-20002?applicationId='' + app : ''##__CONTEXTPATH__##/run/-20000/-21000'';');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-26001, -26001, -26001, 'N'),
  (-26002, -26002, -26002, 'N'),
  (-26004, -26004, -26004, 'N'),
  (-26006, -26006, -26006, 'Y');

-- Everything below runs for the one submit button only.
insert into source (id, "source")
values (-26010, 'select ''true'' where :REQUEST = ''Generate''');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-26010, -26010, 'dml_selcel', 'TEXT_TRUE');

-- The later checks let a blank value pass, so that each mistake is reported once.
insert into source (id, "source") values
  (-26011, 'select ''true'' where length(:applicationId) = 0 or exists (select 1 from application where CAST(id as VARCHAR) = :applicationId and id not in (-1, -20000))'),
  (-26012, 'select ''true'' where length(:table_name) = 0 or exists (select 1 from summit_ide_tables() where table_key = :table_name)'),
  (-26013, 'select ''true'' where :create_what = ''report'' or not exists (select 1 from summit_ide_tables() where table_key = :table_name and pk_attnum is null)'),
  (-26014, 'select ''true'' where :create_what in (''both'', ''report'', ''form'')'),
  (-26015, 'select ''true'' where length(:page_name) <= 180');

insert into validation (id, page_id, "name", validation_num, validation_type_code, field_name, error_message, source_id, source_type_code) values
  (-26000, -26000, 'application not null', 1, 'NOT_NULL',  'applicationId', 'Choose the application that gets the new pages.', null, null),
  (-26001, -26000, 'application exists',   2, 'TEXT_TRUE', 'applicationId', 'This application does not exist.', -26011, 'dml_selcel'),
  (-26002, -26000, 'table not null',       3, 'NOT_NULL',  'table_name',    'Choose a table.', null, null),
  (-26003, -26000, 'table exists',         4, 'TEXT_TRUE', 'table_name',    'This table does not exist, or pages cannot be generated for it.', -26012, 'dml_selcel'),
  (-26004, -26000, 'form needs a key',     5, 'TEXT_TRUE', 'create_what',   'This table has no single-column primary key, so a form cannot tell its rows apart. Choose "Report only".', -26013, 'dml_selcel'),
  (-26005, -26000, 'known choice',         6, 'TEXT_TRUE', 'create_what',   'Choose what to create.', -26014, 'dml_selcel'),
  (-26006, -26000, 'page name length',     7, 'TEXT_TRUE', 'page_name',     'Page Name can be at most 180 characters.', -26015, 'dml_selcel');

insert into validation_conditional (id, validation_id, conditional_id) values
  (-26000, -26000, -26010),
  (-26001, -26001, -26010),
  (-26002, -26002, -26010),
  (-26003, -26003, -26010),
  (-26004, -26004, -26010),
  (-26005, -26005, -26010),
  (-26006, -26006, -26010);

-- The function returns the parameters of the result page; the branch adds the path.
insert into source (id, "source") values
  (-26020, 'select summit_ide_generate_pages(CAST(:applicationId as BIGINT), :table_name, :page_name, :create_what)'),
  (-26021, 'select concat(''/run/-20000/-26100?'', :result)');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-26000, -26000, 'POST1',   1, 'Pages created. Run them to see the result, or click one below to edit it.'),
  (-26001, -26000, 'BRANCH1', 2, null);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-26000, -26000, -26020, 'dml_selcel'),
  (-26001, -26001, -26021, 'dml_selcel');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-26000, -26000, 0, 'result');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-26000, -26000, -26010),
  (-26001, -26001, -26010);

---------------------------------------------------------------------------
-- Page -26100: the generated pages. A row opens the page in the IDE's page
-- form; the buttons run the pages. report_page / form_page are 0 if not made.
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-26100, -200, 'Pages Created', 'body1', 'Report', 'dml_report');

insert into page_region (id, page_id, region_id, region_num)
values (-26100, -26100, -26100, 1);

insert into source (id, "source") values
  (-26100, 'select p.id, p.name as "Page Name", ap.page_num as "Page Number", a.name as "Application" from application_page ap join page p on p.id = ap.page_id join application a on a.id = ap.application_id where ap.application_id = :applicationId and p.id in (:report_page, :form_page) order by ap.page_num'),
  (-26101, '##__CONTEXTPATH__##/run/-20000/-20102?pageParams=id:'),
  (-26105, 'location.href=''##__CONTEXTPATH__##/run/'' + document.getElementById(''-26102'').value + ''/'' + document.getElementById(''-26103'').value;'),
  (-26106, 'location.href=''##__CONTEXTPATH__##/run/'' + document.getElementById(''-26102'').value + ''/'' + document.getElementById(''-26104'').value + ''?id='';'),
  (-26107, 'location.href=''##__CONTEXTPATH__##/run/-20000/-26000?applicationId='' + document.getElementById(''-26102'').value;'),
  (-26108, 'location.href=''##__CONTEXTPATH__##/run/-20000/-20002?applicationId='' + document.getElementById(''-26102'').value;'),
  (-26110, 'select 1 from page where id = :report_page'),
  (-26111, 'select 1 from page where id = :form_page');

insert into region_source (id, region_id, source_id)
values (-26100, -26100, -26100);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-26101, -50, 'pages-sprt-link',   'static', 'TEXT',   'static'),
  (-26102, -60, 'applicationId',     'static', 'NUMBER', null),
  (-26103, -60, 'report_page',       'static', 'NUMBER', null),
  (-26104, -60, 'form_page',         'static', 'NUMBER', null),
  (-26105, -81, 'Run Report',        'static', 'SUBMIT', 'static'),
  (-26106, -81, 'Run Form',          'static', 'SUBMIT', 'static'),
  (-26107, -81, 'Add Another Table', 'static', 'SUBMIT', 'static'),
  (-26108, -81, 'All Pages',         'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-26101, -26100, -26101, 1),
  (-26102, -26100, -26102, 2),
  (-26103, -26100, -26103, 3),
  (-26104, -26100, -26104, 4),
  (-26105, -26100, -26105, 5),
  (-26106, -26100, -26106, 6),
  (-26107, -26100, -26107, 7),
  (-26108, -26100, -26108, 8);

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-26101, -26101, -26101, 'Y'),
  (-26105, -26105, -26105, 'Y'),
  (-26106, -26106, -26106, 'Y'),
  (-26107, -26107, -26107, 'Y'),
  (-26108, -26108, -26108, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-26110, -26110, 'dml_selcel', 'EXISTS'),
  (-26111, -26111, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id) values
  (-26105, -26105, -26110),
  (-26106, -26106, -26111);

---------------------------------------------------------------------------
-- Page -26200: quick start, an application from just a name
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-26200, -103, 'Create Application', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-26200, -26200, -26200, 1);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-26200, -60, 'id',                         'static', 'NUMBER', null),    -- receives the new application's id
  (-26201, -61, 'name',                       'static', 'TEXT',   null),
  (-26202, -80, 'Create and Choose a Table',  'static', 'SUBMIT', null),
  (-26203, -80, 'Create Empty',               'static', 'SUBMIT', null),
  (-26204, -81, 'Cancel',                     'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-26200, -26200, -26200, 1),
  (-26201, -26200, -26201, 2),
  (-26202, -26200, -26202, 3),
  (-26203, -26200, -26203, 4),
  (-26204, -26200, -26204, 5);

insert into label (id, template_id, label_type_code, text, notes)
values (-26201, -1000, 'LEFT_MAND', 'Application Name', 'The application number is generated');

insert into field_label (id, field_id, label_id)
values (-26201, -26201, -26201);

insert into source (id, "source") values
  (-26204, 'location.href=''##__CONTEXTPATH__##/run/-20000/-21000'';'),
  (-26210, 'select ''true'' where :REQUEST in (''Create and Choose a Table'', ''Create Empty'')'),
  (-26211, 'select ''true'' where :REQUEST = ''Create and Choose a Table'''),
  (-26212, 'select ''true'' where length(:name) <= 200'),
  (-26220, 'with new_app as (insert into application (id, application_num, name) select summit_ide_next_id(''application''), greatest(coalesce(max(application_num), 0), 99) + 1, :name from application returning id) select id from new_app'),
  (-26221, '/run/-20000/-26000?applicationId=:id'),
  (-26222, '/run/-20000/-21100?id=:id');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-26204, -26204, -26204, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-26210, -26210, 'dml_selcel', 'TEXT_TRUE'),
  (-26211, -26211, 'dml_selcel', 'TEXT_TRUE');

insert into validation (id, page_id, "name", validation_num, validation_type_code, field_name, error_message, source_id, source_type_code) values
  (-26200, -26200, 'name not null', 1, 'NOT_NULL',  'name', 'Application Name is required.', null, null),
  (-26201, -26200, 'name length',   2, 'TEXT_TRUE', 'name', 'Application Name can be at most 200 characters.', -26212, 'dml_selcel');

insert into validation_conditional (id, validation_id, conditional_id) values
  (-26200, -26200, -26210),
  (-26201, -26201, -26210);

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-26200, -26200, 'POST1',   1, 'Application created.'),
  (-26201, -26200, 'BRANCH1', 2, null),
  (-26202, -26200, 'BRANCH1', 3, null);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-26200, -26200, -26220, 'dml_selcel'),
  (-26201, -26201, -26221, 'static'),
  (-26202, -26202, -26222, 'static');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-26200, -26200, 0, 'id');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-26200, -26200, -26210),
  (-26201, -26201, -26211),
  (-26202, -26202, -26210);

COMMIT;
