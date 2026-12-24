/* Summit IDE (application -20000) - Page 8, part 1: functions shared by the forms that
 * maintain what a page does (processing, validations, conditions) and by the region and
 * field forms (p5, p6): checking SQL, and storing sources and conditions.
 *
 * Only functions, re-runnable. The pages call them from their metadata with text binds.
 * An exception raised here rolls back the submit; the user sees its message.
 */

START TRANSACTION;

---------------------------------------------------------------------------
-- Small helpers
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

-- A submitted whole number; null if left blank.
create or replace function summit_ide_whole_number(p_label text, p_value text) returns bigint
language plpgsql immutable as $fn$
begin
  if trim(coalesce(p_value, '')) = '' then
    return null;
  end if;
  if trim(p_value) !~ '^-?\d{1,18}$' then
    raise exception '% must be a whole number.', p_label;
  end if;
  return trim(p_value)::bigint;
end
$fn$;

-- 'Save, Update' -> {Save,Update}. A blank item stays as an empty string.
create or replace function summit_ide_split(p_list text) returns text[]
language sql immutable as $fn$
  select case when trim(coalesce(p_list, '')) = '' then '{}'
              else (select array_agg(trim(item) order by n) from unnest(string_to_array(p_list, ',')) with ordinality t(item, n)) end
$fn$;

-- The fields and buttons of a page, by name, as the bind variables of its sources see them.
create or replace function summit_ide_page_fields(p_page_id bigint)
returns table (name text, is_button boolean, is_submit boolean, is_number boolean)
language sql stable as $fn$
  select f.name, bool_or(f.template_id between -89 and -80), bool_or(f.template_id between -89 and -80 and f.template_id <> -81), bool_or(f.field_type_code = 'NUMBER')
    from page_region pr
    join region_field rf on rf.region_id = pr.region_id
    join field f on f.id = rf.field_id
   where pr.page_id = p_page_id and f.template_id not in (-50, -90)
   group by f.name
   order by min(pr.region_num), min(rf.field_num)
$fn$;

---------------------------------------------------------------------------
-- Checking SQL without running it
---------------------------------------------------------------------------

-- Splits SQL into literals, quoted identifiers, comments, casts, :binds and the rest.
-- Must agree with BindVarServiceImpl on what is a bind variable.
create or replace function summit_ide_sql_tokens(p_sql text) returns table (n bigint, token text)
language sql immutable as $fn$
  select t.n, t.m[1]
    from regexp_matches(p_sql, $re$('(?:[^']|'')*'|"[^"]*"|--[^\n]*|/\*(?:[^*]|\*+[^*/])*\*+/|::|:\w+|[^'":/-]+|.)$re$, 'g') with ordinality t(m, n)
$fn$;

create or replace function summit_ide_sql_binds(p_sql text) returns text[]
language sql immutable as $fn$
  select coalesce(array_agg(distinct substr(token, 2)), '{}') from summit_ide_sql_tokens(p_sql) where token ~ '^:\w'
$fn$;

/* The error Postgres reports for a statement, or null if there is none.
 *
 * p_kind          the source type: dml_modify must not return rows, any other type must.
 * p_number_binds  binds with a numeric value.
 * p_text_binds    binds with a text value; null means all others. Any other bind gets an
 *                 untyped null, because its type is not known yet.
 *
 * The statement is NEVER executed: it is the text of the body of a function that is only
 * created, for which Postgres parses the statements and looks up their tables, columns and
 * types. That holds for DDL, data-modifying CTEs and several statements in one source too,
 * unlike for EXPLAIN or PREPARE followed by the text. The function itself is rolled back.
 */
create or replace function summit_ide_sql_error(p_sql text, p_kind text, p_number_binds text[] default '{}', p_text_binds text[] default null)
returns text language plpgsql as $fn$
declare
  v_body text;
  v_message text;
  v_detail text;
  v_hint text;
  v_returns_rows boolean := false;
begin
  select string_agg(case when token !~ '^:\w' then token
                         when substr(token, 2) = any (p_number_binds) then 'CAST(NULL as NUMERIC)'
                         when p_text_binds is null or substr(token, 2) = any (p_text_binds) then 'CAST(NULL as VARCHAR)'
                         else 'NULL' end, '' order by n)
    into v_body from summit_ide_sql_tokens(p_sql);

  perform set_config('check_function_bodies', 'on', true);
  begin
    execute format('create function pg_temp.summit_ide_check() returns void language sql as %L', v_body);
    begin
      execute format('create or replace function pg_temp.summit_ide_check_rows() returns setof record language sql as %L', v_body);
      v_returns_rows := true;
    exception when invalid_function_definition then
      null;
    end;
    raise exception using errcode = 'SMT01'; -- drop the functions again
  exception
    when sqlstate 'SMT01' then
      null;
    when others then
      get stacked diagnostics v_message = message_text, v_detail = pg_exception_detail, v_hint = pg_exception_hint;
      v_message := upper(left(v_message, 1)) || substr(v_message, 2) || '.';
      if v_message like 'Operator does not exist%character varying%' then
        v_hint := 'Submitted values and page parameters are text. Compare a number with CAST(column as VARCHAR) = :name, and store one with CAST(:name as NUMERIC).';
      end if;
      return concat_ws(' ', v_message, nullif(v_detail, ''), nullif(v_hint, ''));
  end;

  if p_kind = 'dml_modify' and v_returns_rows then
    return 'This statement returns rows, but the chosen type is for statements that only change data. Choose "Query: a single value".';
  elsif p_kind <> 'dml_modify' and not v_returns_rows then
    return 'This statement returns no rows. A query is needed here: SELECT, or WITH ... SELECT.';
  end if;
  return null;
end
$fn$;

-- Rejects the submit if the statement has an error. See summit_ide_sql_error.
create or replace function summit_ide_assert_sql(p_label text, p_sql text, p_kind text, p_number_binds text[] default '{}', p_text_binds text[] default null)
returns void language plpgsql as $fn$
declare
  v_error text;
begin
  if trim(coalesce(p_sql, '')) = '' then
    raise exception '% is required.', p_label;
  end if;
  v_error := summit_ide_sql_error(p_sql, p_kind, p_number_binds, p_text_binds);
  if v_error is not null then
    raise exception E'%: %\nNothing was saved. Correct it, or choose "Save without checking" if it is meant to work later, for example because the table does not exist yet.', p_label, v_error;
  end if;
end
$fn$;

-- Rejects binds in the sources of a submitted page that are not a field of that page.
create or replace function summit_ide_assert_binds(p_page_id bigint, p_label text, p_sql text) returns void
language plpgsql as $fn$
declare
  v_unknown text;
begin
  select string_agg(':' || b, ', ') into v_unknown from unnest(summit_ide_sql_binds(p_sql)) b
   where b <> 'REQUEST' and b !~ '^\d+$'
     and not exists (select 1 from summit_ide_page_fields(p_page_id) f where f.name = b and not f.is_button);
  if v_unknown is not null then
    raise exception E'%: % is not a field of this page.\nNothing was saved. Correct it, or choose "Save without checking" if you will add the field later.', p_label, v_unknown;
  end if;
end
$fn$;

---------------------------------------------------------------------------
-- Storing sources and conditions. Hand-written metadata may share one SOURCE
-- or CONDITIONAL row between several owners: a shared row is never changed or
-- deleted, the edited owner gets its own copy.
---------------------------------------------------------------------------

create or replace function summit_ide_source_users(p_source_id bigint) returns bigint
language sql stable as $fn$
  select (select count(*) from region_source where source_id = p_source_id)
       + (select count(*) from field_source where source_id = p_source_id)
       + (select count(*) from page_processing_source where source_id = p_source_id)
       + (select count(*) from conditional where source_id = p_source_id)
       + (select count(*) from validation where source_id = p_source_id)
$fn$;

create or replace function summit_ide_conditional_users(p_conditional_id bigint) returns bigint
language sql stable as $fn$
  select (select count(*) from page_processing_conditional where conditional_id = p_conditional_id)
       + (select count(*) from validation_conditional where conditional_id = p_conditional_id)
       + (select count(*) from field_conditional where conditional_id = p_conditional_id)
       + (select count(*) from region_conditional where conditional_id = p_conditional_id)
       + (select count(*) from label_conditional where conditional_id = p_conditional_id)
$fn$;

-- Stores the text in the owner's current source, or in a new one. Returns the id to link to.
create or replace function summit_ide_put_source(p_source_id bigint, p_text text) returns bigint
language plpgsql as $fn$
declare
  v_id bigint;
begin
  update source set source = p_text where id = p_source_id and summit_ide_source_users(id) = 1 returning id into v_id;
  if v_id is null then
    insert into source (id, source) values (summit_ide_next_id('source'), p_text) returning id into v_id;
  end if;
  return v_id;
end
$fn$;

-- Call these after the link to the row is gone.
create or replace function summit_ide_drop_source(p_source_id bigint) returns void
language sql as $fn$
  delete from source where id = p_source_id and summit_ide_source_users(id) = 0
$fn$;

create or replace function summit_ide_drop_conditional(p_conditional_id bigint) returns void
language plpgsql as $fn$
declare
  v_source bigint;
begin
  delete from conditional where id = p_conditional_id and summit_ide_conditional_users(id) = 0 returning source_id into v_source;
  perform summit_ide_drop_source(v_source);
end
$fn$;

-- As summit_ide_put_source, for a condition.
create or replace function summit_ide_put_conditional(p_conditional_id bigint, p_type text, p_sql text) returns bigint
language plpgsql as $fn$
declare
  -- A single-value query fails on more than one row, which EXISTS should not care about.
  v_source_type text := case when p_type = 'TEXT_TRUE' then 'dml_selcel' else 'dml_selrow' end;
  v_id bigint;
  v_old_source bigint;
  v_new_source bigint;
begin
  select id, source_id into v_id, v_old_source from conditional
   where id = p_conditional_id and summit_ide_conditional_users(id) = 1;
  v_new_source := summit_ide_put_source(v_old_source, p_sql);
  if v_id is null then
    insert into conditional (id, source_id, source_type_code, conditional_type_code)
    values (summit_ide_next_id('conditional'), v_new_source, v_source_type, p_type) returning id into v_id;
  else
    update conditional set source_id = v_new_source, source_type_code = v_source_type, conditional_type_code = p_type where id = v_id;
  end if;
  return v_id;
end
$fn$;

---------------------------------------------------------------------------
-- "Run when button pressed" and the advanced condition are two inputs on the
-- forms, but a processing or validation has one CONDITIONAL. With both, the
-- query is wrapped. summit_ide_condition_parts is the inverse; it shows a
-- hand-written condition it does not recognise as an advanced condition.
---------------------------------------------------------------------------

create or replace function summit_ide_condition(p_buttons text[], p_type text, p_sql text, out type text, out sql text)
language plpgsql immutable as $fn$
declare
  v_sql text := regexp_replace(coalesce(p_sql, ''), '[\s;]+$', '');
begin
  if cardinality(p_buttons) = 0 then
    if p_type <> 'none' then
      type := p_type;
      sql := v_sql;
    end if;
    return;
  end if;
  type := 'TEXT_TRUE';
  sql := 'select ''true'' where :REQUEST in (' || (select string_agg(quote_literal(b), ', ' order by n) from unnest(p_buttons) with ordinality t(b, n)) || ')'
    || case p_type when 'none' then ''
                   when 'EXISTS' then E' and exists (\n' || v_sql || E'\n)'
                   when 'NOTEXISTS' then E' and not exists (\n' || v_sql || E'\n)'
                   else E' and (\n' || v_sql || E'\n) = ''true''' end;
end
$fn$;

create or replace function summit_ide_condition_parts(p_type text, p_sql text, out buttons text, out type text, out sql text)
language plpgsql immutable as $fn$
declare
  v_names constant text := $re$'(?:[^']|'')*'(?:\s*,\s*'(?:[^']|'')*')*$re$;
  m text[];
begin
  type := coalesce(p_type, 'none');
  sql := p_sql;
  if p_type is distinct from 'TEXT_TRUE' then
    return;
  end if;
  m := regexp_match(p_sql, $re$^\s*select\s+'true'\s+where\s+:REQUEST\s*(?:=\s*('(?:[^']|'')*')|in\s*\(\s*($re$ || v_names || $re$)\s*\))\s*$$re$, 'i');
  if m is not null then
    type := 'none';
    sql := null;
    m := array[coalesce(m[1], m[2])];
  else
    m := regexp_match(p_sql, $re$^select 'true' where :REQUEST in \(($re$ || v_names || $re$)\) and (exists |not exists |)\(\n(.*)\n\)( = 'true')?$$re$);
    if m is null or (m[2] = '') <> (m[4] is not null) then
      return;
    end if;
    type := case m[2] when 'exists ' then 'EXISTS' when 'not exists ' then 'NOTEXISTS' else 'TEXT_TRUE' end;
    sql := m[3];
  end if;
  select string_agg(replace(x[1], '''''', ''''), ', ') into buttons from regexp_matches(m[1], $re$'((?:[^']|'')*)'$re$, 'g') x;
end
$fn$;

-- Shared by the processing and validation forms: checks the two inputs and returns the condition to store.
create or replace function summit_ide_checked_condition(p_page_id bigint, p_check boolean, p_buttons text, p_type text, p_sql text, out type text, out sql text)
language plpgsql as $fn$
declare
  v_buttons text[] := array_remove(summit_ide_split(p_buttons), '');
  v_unknown text;
begin
  if p_type not in ('none', 'TEXT_TRUE', 'EXISTS', 'NOTEXISTS') then
    raise exception 'Unknown condition type %.', p_type;
  end if;
  if p_type = 'none' and trim(coalesce(p_sql, '')) <> '' then
    raise exception 'Choose how to use the condition query, or clear it.';
  end if;
  if p_type <> 'none' and trim(coalesce(p_sql, '')) = '' then
    raise exception 'Condition query is required for this condition.';
  end if;
  if p_check then
    select string_agg(b, ', ') into v_unknown from unnest(v_buttons) b
     where not exists (select 1 from summit_ide_page_fields(p_page_id) f where f.name = b and f.is_submit);
    if v_unknown is not null then
      raise exception E'Run when button pressed: this page has no button % that submits it.\nNothing was saved. Correct it, or choose "Save without checking" if you will add the button later.', v_unknown;
    end if;
    if p_type <> 'none' then
      perform summit_ide_assert_sql('Condition query', p_sql, 'dml_selcel');
    end if;
  end if;
  select c.type, c.sql into type, sql from summit_ide_condition(v_buttons, p_type, p_sql) c;
end
$fn$;

---------------------------------------------------------------------------
-- Regions and fields (forms p5 and p6)
---------------------------------------------------------------------------

-- Bind variables get their type from the fields of the region. The fields are usually added
-- after the query, so a bind without a field is not an error.
create or replace function summit_ide_check_region(p_id text, p_region_type text, p_source_type text, p_sql text) returns void
language plpgsql as $fn$
begin
  if p_region_type <> 'Report' or p_source_type <> 'dml_report' then
    return;
  end if;
  perform summit_ide_assert_sql('Region Source', p_sql, p_source_type,
    (select coalesce(array_agg(f.name::text), '{}') from region_field rf join field f on f.id = rf.field_id
      where rf.region_id::text = p_id and f.field_type_code = 'NUMBER'),
    (select coalesce(array_agg(f.name::text), '{}') from region_field rf join field f on f.id = rf.field_id
      where rf.region_id::text = p_id and f.field_type_code <> 'NUMBER'));
end
$fn$;

create or replace function summit_ide_field(p_id text)
returns table (id bigint, region_id bigint, name text, field_num bigint, template_id bigint, field_type_code text, source_type_code text,
  source text, default_source_type_code text, default_source text, label text, label_type_code text, condition_type text, condition_source text)
language sql stable as $fn$
  select f.id, rf.region_id, f.name, rf.field_num, f.template_id, f.field_type_code, f.source_type_code,
         s.source, coalesce(f.default_source_type_code, 'none'), ds.source, l.text, coalesce(l.label_type_code, 'LEFT_OPT'),
         coalesce(c.conditional_type_code, 'none'), cs.source
    from field f
    join region_field rf on rf.field_id = f.id
    left join lateral (select x.source from field_source fs join source x on x.id = fs.source_id
                        where fs.field_id = f.id and fs.flag_default_value is distinct from 'Y' order by fs.id limit 1) s on true
    left join lateral (select x.source from field_source fs join source x on x.id = fs.source_id
                        where fs.field_id = f.id and fs.flag_default_value = 'Y' order by fs.id limit 1) ds on true
    left join lateral (select x.text, x.label_type_code from field_label fl join label x on x.id = fl.label_id
                        where fl.field_id = f.id order by fl.id limit 1) l on true
    left join field_conditional fc on fc.field_id = f.id
    left join conditional c on c.id = fc.conditional_id
    left join source cs on cs.id = c.source_id
   where f.id::text = p_id
   order by rf.id limit 1
$fn$;

-- Sets, replaces or (if blank) removes the value source or the default value source of a field.
create or replace function summit_ide_put_field_source(p_field_id bigint, p_default boolean, p_text text) returns void
language plpgsql as $fn$
declare
  v_link bigint;
  v_old bigint;
  v_new bigint;
begin
  select id, source_id into v_link, v_old from field_source
   where field_id = p_field_id and (flag_default_value is not distinct from 'Y') = p_default order by id limit 1;
  if coalesce(p_text, '') = '' then
    delete from field_source where id = v_link;
  else
    v_new := summit_ide_put_source(v_old, p_text);
    if v_link is null then
      insert into field_source (id, field_id, source_id, flag_default_value)
      values (summit_ide_next_id('field_source'), p_field_id, v_new, case when p_default then 'Y' else 'N' end);
    else
      update field_source set source_id = v_new where id = v_link;
    end if;
  end if;
  perform summit_ide_drop_source(v_old);
end
$fn$;

-- Creates or updates a field with everything that belongs to it. Returns its id.
create or replace function summit_ide_save_field(p_request text, p_id text, p_region_id text, p_name text, p_num text, p_template_id text,
  p_type text, p_source_type text, p_source text, p_default_type text, p_default text, p_label text, p_label_type text,
  p_condition_type text, p_condition_sql text)
returns text language plpgsql as $fn$
declare
  v_check boolean := p_request <> 'Save without checking';
  v_num bigint := summit_ide_whole_number('Field Number', p_num);
  v_template bigint := p_template_id::bigint;
  v_source text := case when trim(coalesce(p_source, '')) <> '' then p_source end;
  v_source_type text := p_source_type;
  v_default_type text := nullif(p_default_type, 'none');
  v_page bigint;
  v_id bigint;
  v_label bigint;
  v_link bigint;
  v_old bigint;
  v_new bigint;
begin
  if (p_type = 'DROPDOWN') <> exists (select 1 from template where id = v_template and class_name like '%.DropDownFieldDto') then
    raise exception 'A drop-down needs both the drop-down Field Type and the drop-down Field Template.';
  end if;
  if (p_type = 'SUBMIT') <> (v_template between -89 and -80) then
    raise exception 'A button needs both the button Field Type and a button Field Template.';
  end if;
  -- The only types that render: a drop-down needs a list of rows, everything else one value.
  if p_type = 'DROPDOWN' then
    v_source_type := 'dml_select';
    if v_check then
      perform summit_ide_assert_sql('Options or Value Source', v_source, v_source_type);
    end if;
  elsif v_source is null then
    v_source_type := 'static';
  elsif v_source_type not in ('static', 'dml_selcel') then
    raise exception 'Only a drop-down can have a query for several rows. Use a single value query or static text.';
  elsif v_check and v_source_type <> 'static' then
    perform summit_ide_assert_sql('Options or Value Source', v_source, v_source_type);
  end if;

  if trim(coalesce(p_default, '')) = '' then
    v_default_type := null;
  elsif v_default_type is null then
    v_default_type := 'static';
  elsif v_default_type not in ('static', 'dml_selcel') then
    raise exception 'A default value is static text or a query for a single value.';
  elsif v_check and v_default_type <> 'static' then
    perform summit_ide_assert_sql('Default Value Source', p_default, v_default_type);
  end if;
  if p_type = 'DROPDOWN' and v_default_type is not null then
    raise exception 'A default value is not supported for a drop-down: its first option is selected unless the page sets a value.';
  end if;

  if p_condition_type = 'none' and trim(coalesce(p_condition_sql, '')) <> '' then
    raise exception 'Choose when to show the field, or clear the condition query.';
  elsif p_condition_type <> 'none' and trim(coalesce(p_condition_sql, '')) = '' then
    raise exception 'Condition Query is required to show the field depending on a condition.';
  elsif p_condition_type <> 'none' and v_check then
    select min(page_id) into v_page from page_region where region_id::text = p_region_id;
    perform summit_ide_assert_sql('Condition Query', p_condition_sql, 'dml_selcel',
      (select coalesce(array_agg(name), '{}') from summit_ide_page_fields(v_page) where is_number));
  end if;

  update field set template_id = v_template, name = trim(p_name), field_type_code = p_type, source_type_code = v_source_type,
         default_source_type_code = v_default_type
   where id::text = p_id returning id into v_id;
  if v_id is null then
    v_id := summit_ide_next_id('field');
    insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code)
    values (v_id, v_template, trim(p_name), v_source_type, p_type, v_default_type);
    insert into region_field (id, region_id, field_id, field_num)
    values (summit_ide_next_id('region_field'), p_region_id::bigint, v_id, v_num);
  else
    update region_field set field_num = v_num where field_id = v_id and region_id::text = p_region_id;
  end if;

  perform summit_ide_put_field_source(v_id, false, v_source);
  perform summit_ide_put_field_source(v_id, true, case when v_default_type is not null then p_default end);

  select id, label_id into v_link, v_label from field_label where field_id = v_id order by id limit 1;
  if trim(coalesce(p_label, '')) = '' then
    delete from field_label where id = v_link;
    delete from label l where id = v_label and not exists (select 1 from field_label where label_id = l.id)
       and not exists (select 1 from label_conditional where label_id = l.id);
  elsif v_link is null then
    v_label := summit_ide_next_id('label');
    insert into label (id, template_id, label_type_code, text) values (v_label, -1000, p_label_type, trim(p_label));
    insert into field_label (id, field_id, label_id) values (summit_ide_next_id('field_label'), v_id, v_label);
  else
    update label set text = trim(p_label), label_type_code = p_label_type where id = v_label;
  end if;

  select id, conditional_id into v_link, v_old from field_conditional where field_id = v_id order by id limit 1;
  if p_condition_type = 'none' then
    delete from field_conditional where id = v_link;
  else
    v_new := summit_ide_put_conditional(v_old, p_condition_type, p_condition_sql);
    if v_link is null then
      insert into field_conditional (id, field_id, conditional_id) values (summit_ide_next_id('field_conditional'), v_id, v_new);
    else
      update field_conditional set conditional_id = v_new where id = v_link;
    end if;
  end if;
  perform summit_ide_drop_conditional(v_old);
  return v_id::text;
end
$fn$;

create or replace function summit_ide_delete_field(p_id text) returns void
language plpgsql as $fn$
declare
  v_id bigint;
  v_sources bigint[];
  v_conditionals bigint[];
  v_labels bigint[];
begin
  select id into v_id from field where id::text = p_id;
  with gone as (delete from field_source where field_id = v_id returning source_id) select array_agg(source_id) into v_sources from gone;
  with gone as (delete from field_conditional where field_id = v_id returning conditional_id) select array_agg(conditional_id) into v_conditionals from gone;
  with gone as (delete from field_label where field_id = v_id returning label_id) select array_agg(label_id) into v_labels from gone;
  delete from region_field where field_id = v_id;
  delete from field where id = v_id;
  delete from label l where id = any (v_labels) and not exists (select 1 from field_label where label_id = l.id)
     and not exists (select 1 from label_conditional where label_id = l.id);
  perform summit_ide_drop_source(s) from unnest(v_sources) s;
  perform summit_ide_drop_conditional(c) from unnest(v_conditionals) c;
end
$fn$;

commit;
