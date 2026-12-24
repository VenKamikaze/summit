/* Summit IDE (application -20000) - Page 8, part 1: functions shared by the forms that
 * maintain what a page does (processing, validations, conditions) and by the region and
 * field forms (p5, p6): checking SQL, and storing sources and conditions.
 *
 * Only functions, re-runnable; summit_ide_next_id is in summitdev-20261224-ide-p7-wizard.sql.
 * The pages call them from their metadata with text binds.
 * An exception raised here rolls back the submit; the user sees its message.
 */

START TRANSACTION;

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

-- Whether an input still has the value the form showed: a browser turns null into a blank and line
-- breaks into LF. What was not edited must not be written, see "Storing sources and conditions".
create or replace function summit_ide_same(p_shown text, p_input text) returns boolean
language sql immutable as $fn$
  select replace(coalesce(p_shown, ''), E'\r', '') = replace(coalesce(p_input, ''), E'\r', '')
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
-- A help text (-90) or display only item (-69) can show a value, but has no input that is submitted.
drop function if exists summit_ide_page_fields(bigint);
create function summit_ide_page_fields(p_page_id bigint)
returns table (name text, is_button boolean, is_submit boolean, is_number boolean, is_input boolean)
language sql stable as $fn$
  select f.name, bool_or(f.template_id between -89 and -80), bool_or(f.template_id between -89 and -80 and f.template_id <> -81),
         bool_or(f.field_type_code = 'NUMBER'), bool_or(f.template_id not between -89 and -80 and f.template_id not in (-69, -90))
    from page_region pr
    join region_field rf on rf.region_id = pr.region_id
    join field f on f.id = rf.field_id
   where pr.page_id = p_page_id and f.template_id <> -50
   group by f.name
   order by min(pr.region_num), min(rf.field_num)
$fn$;

-- Ends a message about a name that does not exist: what it could have been.
create or replace function summit_ide_suggestion(p_name text, p_names text[]) returns text
language sql immutable as $fn$
  select coalesce((select ' Did you mean ' || n || '? Upper and lower case matter.' from unnest(p_names) n where lower(n) = lower(p_name) and n <> p_name limit 1),
                  case when trim(p_name) ~ '[\s;]' then ' Separate several names with commas.' end, '')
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

-- The statement with typed nulls in place of its binds. An untyped null is used for a bind of
-- which the type is not known, and for p_untyped.
create or replace function summit_ide_sql_body(p_sql text, p_number_binds text[], p_text_binds text[], p_untyped text default null) returns text
language sql immutable as $fn$
  select string_agg(case when token !~ '^:\w' then token
                         when upper(token) = ':APP_USER' then 'CAST(NULL as VARCHAR)'
                         when substr(token, 2) = p_untyped then 'NULL'
                         when substr(token, 2) = any (p_number_binds) then 'CAST(NULL as NUMERIC)'
                         when p_text_binds is null or substr(token, 2) = any (p_text_binds) then 'CAST(NULL as VARCHAR)'
                         else 'NULL' end, '' order by n)
    from summit_ide_sql_tokens(p_sql)
$fn$;

/* Has Postgres check a statement; message is null if it has no error.
 *
 * The statement is NEVER executed: it is the text of the body of a function that is only
 * created, for which Postgres parses the statements and looks up their tables, columns and
 * types. That holds for DDL, data-modifying CTEs and several statements in one source too,
 * unlike for EXPLAIN or PREPARE followed by the text. The function itself is rolled back.
 */
create or replace function summit_ide_sql_analyse(p_body text, out message text, out detail text, out hint text, out returns_rows boolean)
language plpgsql as $fn$
begin
  returns_rows := false;
  perform set_config('check_function_bodies', 'on', true);
  begin
    execute format('create function pg_temp.summit_ide_check() returns void language sql as %L', p_body);
    begin
      execute format('create or replace function pg_temp.summit_ide_check_rows() returns setof record language sql as %L', p_body);
      returns_rows := true;
    exception when invalid_function_definition then
      null;
    end;
    raise exception using errcode = 'SMT01'; -- drop the functions again
  exception
    when sqlstate 'SMT01' then
      null;
    when others then
      get stacked diagnostics message = message_text, detail = pg_exception_detail, hint = pg_exception_hint;
  end;
end
$fn$;

/* The error in a statement with an advice, or null if there is none.
 *
 * p_kind          the source type: dml_modify must not return rows, any other type must.
 * p_number_binds  binds with a numeric value.
 * p_text_binds    binds with a text value; null means all others. The type of any other bind
 *                 is not known yet.
 * p_field_binds   the binds have the type of their field, as in the query of a region or the
 *                 condition of a field. Otherwise all are text.
 */
drop function if exists summit_ide_sql_error(text, text, text[], text[]);
create or replace function summit_ide_sql_error(p_sql text, p_kind text, p_number_binds text[] default '{}', p_text_binds text[] default null,
  p_field_binds boolean default false)
returns text language plpgsql as $fn$
declare
  v_result record;
  v_without record;
  v_bind text;
  v_type text;
  v_message text;
  v_advice text;
begin
  if exists (select 1 from summit_ide_sql_tokens(p_sql) where token !~ '^(''|"|--|/\*)' and token like '%?%') then
    return 'The operators ?, ?| and ?& cannot be used here, because the database driver takes the question mark for a parameter. Use the functions jsonb_exists(column, ''key''), jsonb_exists_any and jsonb_exists_all.';
  end if;
  select token into v_bind from summit_ide_sql_tokens(p_sql) where token ~ '^:\d' limit 1;
  if v_bind is not null then
    return format('%s is taken for the value of a field. In an array slice, put a space after the colon: [1 : 3].', v_bind);
  end if;

  v_result := summit_ide_sql_analyse(summit_ide_sql_body(p_sql, p_number_binds, p_text_binds));
  if v_result.message is null then
    if p_kind = 'dml_modify' and v_result.returns_rows then
      return 'This statement returns rows, but the chosen type is for statements that only change data. Choose "Query a single value".';
    elsif p_kind <> 'dml_modify' and not v_result.returns_rows then
      return 'This statement returns no rows. A query is needed here: SELECT, or WITH ... SELECT.';
    end if;
    return null;
  end if;

  -- Which bind it is about: the one without whose type the error is another one, or none.
  for v_bind in select substr(token, 2) from summit_ide_sql_tokens(p_sql) where token ~ '^:\w' group by token order by min(n) loop
    v_without := summit_ide_sql_analyse(summit_ide_sql_body(p_sql, p_number_binds, p_text_binds, v_bind));
    exit when v_without.message is distinct from v_result.message;
    v_bind := null;
  end loop;

  v_message := upper(left(v_result.message, 1)) || substr(v_result.message, 2) || '.';
  if v_bind is not null then
    v_type := coalesce(substring(v_message from 'is of type (.+) but expression'), substring(v_message from 'must be type (.+), not type'),
      substring(v_message from 'types character varying and (.+) cannot be matched'), substring(v_message from 'types (.+) and character varying cannot be matched'));
    if v_message ~ 'at or near "(CAST|NULL)"' and v_without.message ~ 'at or near "NULL"' then
      return format('Syntax error at or near ":%s".', v_bind);
    elsif v_bind = any (p_number_binds) then
      v_advice := format(':%1$s is a number, because its field has the data type Number. To compare it with text, write CAST(:%1$s as VARCHAR).', v_bind);
    elsif v_type is not null then
      v_advice := format(':%1$s is text. Write CAST(NULLIF(:%1$s, '''') as %2$s): blank becomes null.', v_bind, upper(v_type));
    elsif v_message like 'Operator does not exist%' and v_message !~* '\m(smallint|integer|bigint|numeric|real|double precision)\M' then
      v_advice := format(':%1$s is text, unlike the column. Compare CAST(column as VARCHAR) = :%1$s.', v_bind);
    elsif v_message like 'Operator does not exist%' and p_field_binds then
      v_advice := format(':%1$s is text. If it is a number, give the field %1$s the data type Number; otherwise compare CAST(column as VARCHAR) = :%1$s.', v_bind);
    elsif v_message like 'Operator does not exist%' then
      v_advice := format(':%1$s is text, like all values of a page here. Compare a number or date with CAST(column as VARCHAR) = :%1$s, and calculate with CAST(NULLIF(:%1$s, '''') as NUMERIC).', v_bind);
    elsif v_message like 'Function % does not exist.' then
      v_advice := format(':%1$s is text. If the function needs a number, write CAST(NULLIF(:%1$s, '''') as NUMERIC).', v_bind);
    end if;
  end if;
  return concat_ws(' ', v_message, nullif(v_result.detail, ''), coalesce(v_advice, nullif(v_result.hint, '')));
end
$fn$;

-- Rejects the submit if the statement has an error. See summit_ide_sql_error.
drop function if exists summit_ide_assert_sql(text, text, text, text[], text[]);
create or replace function summit_ide_assert_sql(p_label text, p_sql text, p_kind text, p_number_binds text[] default '{}', p_text_binds text[] default null,
  p_field_binds boolean default false)
returns void language plpgsql as $fn$
declare
  v_error text;
begin
  if trim(coalesce(p_sql, '')) = '' then
    raise exception '% is required.', p_label;
  end if;
  v_error := summit_ide_sql_error(p_sql, p_kind, p_number_binds, p_text_binds, p_field_binds);
  if v_error is not null then
    raise exception E'%: %\nNothing was saved. Correct it, or choose "Save without checking" if it is meant to work later, for example because the table does not exist yet.', p_label, v_error;
  end if;
end
$fn$;

/* The columns that a query returns, without running it: it only becomes a view, which is rolled back.
 * Call it after summit_ide_assert_sql, which rejects several statements. No rows if it cannot be told,
 * as for a query that changes data or has two columns of the same name.
 */
create or replace function summit_ide_sql_columns(p_sql text, p_number_binds text[] default '{}', p_text_binds text[] default null)
returns table (num bigint, name text, type_name text) language plpgsql as $fn$
declare
  v_names text[];
  v_types text[];
begin
  begin
    execute format(E'create temp view summit_ide_check_columns as select * from (%s\n) q',
      regexp_replace(summit_ide_sql_body(p_sql, p_number_binds, p_text_binds), ';\s*$', ''));
    select array_agg(a.attname::text order by a.attnum), array_agg(format_type(coalesce(nullif(t.typbasetype, 0), t.oid), null) order by a.attnum) into v_names, v_types
      from pg_attribute a join pg_type t on t.oid = a.atttypid
     where a.attrelid = 'pg_temp.summit_ide_check_columns'::regclass and a.attnum > 0;
    raise exception using errcode = 'SMT01'; -- drop the view again
  exception when others then
    null; -- the variables keep their values
  end;
  return query select n, c, t from unnest(v_names, v_types) with ordinality x(c, t, n);
end
$fn$;

-- Rejects a query that a chart cannot draw, or that lacks a column which the text shows. As RegionContentService does.
create or replace function summit_ide_assert_region_columns(p_type text, p_chart_type text, p_content text, p_sql text, p_number_binds text[], p_text_binds text[])
returns void language plpgsql as $fn$
declare
  v_names text[];
  v_types text[];
  v_unknown text;
  -- Without its field, the type of a bind is not known yet
  v_known boolean := summit_ide_sql_binds(regexp_replace(p_sql, ':APP_USER\M', '', 'gi')) <@ (p_number_binds || p_text_binds);
  v_end text := E'\nNothing was saved. Correct it, or choose "Save without checking".';
begin
  select array_agg(name order by num), array_agg(type_name order by num) into v_names, v_types from summit_ide_sql_columns(p_sql, p_number_binds, p_text_binds);
  if v_names is null then
    return;
  elsif p_type = 'Text' then
    select m[1] into v_unknown from regexp_matches(p_content, '\{\{\s*([^{}]+?)\s*\}\}', 'g') m where m[1] <> all (v_names) limit 1;
    if v_unknown is not null then
      raise exception 'Text: the query has no column % for {{%}}. It has: %.%', v_unknown, v_unknown, array_to_string(v_names, ', '), v_end;
    end if;
  elsif p_type = 'Chart' and p_chart_type <> 'number' then
    if cardinality(v_names) < 2 then
      raise exception 'Region Source: a chart needs a name in the first column, and a number in the second. This query has only one column.%', v_end;
    elsif cardinality(v_names) > 9 then
      raise exception 'Region Source: a chart can have at most 8 columns with numbers, or they could not be told apart. This query has %.%', cardinality(v_names) - 1, v_end;
    end if;
    select c || ' is ' || t || case when t = 'money' then ', and has to be cast to numeric' else ', and not a number' end into v_unknown
      from unnest(v_names, v_types) with ordinality x(c, t, n)
     where n > 1 and t not in ('smallint', 'integer', 'bigint', 'real', 'double precision', 'numeric') and (v_known or t not in ('text', 'character varying')) limit 1;
    if v_unknown is not null then
      raise exception 'Region Source: %. Only the first column of a chart can be a text or date.%', v_unknown, v_end;
    end if;
  end if;
end
$fn$;

/* When a region is shown, for the page overview. Names the parameters of its condition that a form of
 * the page lacks: after a submit of that form they are null.
 */
create or replace function summit_ide_region_shown(p_region_id bigint, p_page_id bigint) returns text
language sql stable as $fn$
  select case when count(distinct c.id) = 0 then 'Always' else 'On a condition' end
         || coalesce('. ' || string_agg(distinct format('Add a hidden field %s to the form %s: after a submit, only its own fields are known.', b, coalesce(f.name, f.id::text)), ' ') filter (where f.id is not null), '')
    from region_conditional rc
    join conditional c on c.id = rc.conditional_id
    left join source s on s.id = c.source_id
    left join lateral unnest(summit_ide_sql_binds(s.source)) b on upper(b) <> 'APP_USER' and b <> 'REQUEST'
    left join lateral (select r.id, r.name from page_region pr join region r on r.id = pr.region_id join template t on t.id = r.template_id
                        where pr.page_id = p_page_id and t.source like '%\_\_SUMMIT\_FORM\_ID\_\_%'
                          and not exists (select 1 from region_field rf join field x on x.id = rf.field_id
                                           where rf.region_id = r.id and x.name = b and x.template_id not between -89 and -80 and x.template_id not in (-50, -69, -90))) f on b is not null
   where rc.region_id = p_region_id
$fn$;

-- Rejects binds in the sources of a submitted page that are not a field of that page.
create or replace function summit_ide_assert_binds(p_page_id bigint, p_label text, p_sql text) returns void
language plpgsql as $fn$
declare
  v_names text[] := (select coalesce(array_agg(name), '{}') from summit_ide_page_fields(p_page_id) where is_input) || '{REQUEST,APP_USER}'::text[];
  v_unknown text;
begin
  select b into v_unknown from unnest(summit_ide_sql_binds(p_sql)) b where b <> all (v_names) and upper(b) <> 'APP_USER' and b !~ '^\d+$' limit 1;
  if v_unknown is not null then
    raise exception E'%: :% is not a field of this page.%\nNothing was saved. Correct it, or choose "Save without checking" if you will add the field later.',
      p_label, v_unknown, summit_ide_suggestion(v_unknown, v_names);
  end if;
end
$fn$;

---------------------------------------------------------------------------
-- Storing sources and conditions. Hand-written metadata may share one SOURCE
-- or CONDITIONAL row between several owners: a shared row is never changed or
-- deleted, the edited owner gets its own copy. Rows are only written if the
-- input was edited: an Update without edits leaves the metadata as it is, with
-- its ids, so that its SQL files can be loaded again.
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
  if exists (select 1 from source where id = p_source_id and summit_ide_same(source, p_text)) then
    return p_source_id;
  end if;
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

-- Call this after the link to the label is gone.
create or replace function summit_ide_drop_label(p_label_id bigint) returns void
language sql as $fn$
  delete from label l where id = p_label_id and not exists (select 1 from field_label where label_id = l.id)
     and not exists (select 1 from label_conditional where label_id = l.id)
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
  v_names text[];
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
    v_names := (select coalesce(array_agg(f.name), '{}') from summit_ide_page_fields(p_page_id) f where f.is_submit);
    select b into v_unknown from unnest(v_buttons) b where b <> all (v_names) limit 1;
    if v_unknown is not null then
      raise exception E'Run when button pressed: this page has no button % that submits it.%\nNothing was saved. Correct it, or choose "Save without checking" if you will add the button later.',
        v_unknown, summit_ide_suggestion(v_unknown, v_names);
    end if;
    if p_type <> 'none' then
      perform summit_ide_assert_sql('Condition query', p_sql, 'dml_selcel');
    end if;
  end if;
  select c.type, c.sql into type, sql from summit_ide_condition(v_buttons, p_type, p_sql) c;
end
$fn$;

-- After a button got another name: the conditions on it follow. One in a form the IDE does not
-- write, or SQL that compares :REQUEST itself, is not changed but refused if p_check.
create or replace function summit_ide_rename_button(p_field_id bigint, p_old text, p_new text, p_check boolean) returns void
language plpgsql as $fn$
declare
  v_page bigint;
  v_condition record;
  v_parts record;
  v_renamed record;
  v_new bigint;
  v_left text;
begin
  for v_page in select distinct pr.page_id from region_field rf join page_region pr on pr.region_id = rf.region_id where rf.field_id = p_field_id loop
    continue when exists (select 1 from summit_ide_page_fields(v_page) where name = p_old and is_submit);
    for v_condition in
      select c.id, c.source_id, c.conditional_type_code, s.source, count(*) as users
        from (select x.conditional_id from page_processing_conditional x join page_processing pp on pp.id = x.page_processing_id where pp.page_id = v_page
              union all
              select x.conditional_id from validation_conditional x join validation v on v.id = x.validation_id where v.page_id = v_page) o
        join conditional c on c.id = o.conditional_id
        join source s on s.id = c.source_id
       group by c.id, s.source
    loop
      v_parts := summit_ide_condition_parts(v_condition.conditional_type_code, v_condition.source);
      continue when p_old <> all (summit_ide_split(v_parts.buttons));
      v_renamed := summit_ide_condition(array_replace(summit_ide_split(v_parts.buttons), p_old, p_new), v_parts.type, v_parts.sql);
      if v_condition.users = summit_ide_conditional_users(v_condition.id) then
        v_new := summit_ide_put_source(v_condition.source_id, v_renamed.sql);
        update conditional set source_id = v_new where id = v_condition.id and source_id <> v_new;
      else -- another page uses it too
        v_new := summit_ide_put_conditional(v_condition.id, v_renamed.type, v_renamed.sql);
        update page_processing_conditional set conditional_id = v_new
         where conditional_id = v_condition.id and page_processing_id in (select id from page_processing where page_id = v_page);
        update validation_conditional set conditional_id = v_new
         where conditional_id = v_condition.id and validation_id in (select id from validation where page_id = v_page);
      end if;
    end loop;
    if p_check then
      select string_agg(owner, ', ') into v_left from (
        select 'processing ' || pp.processing_num || ' (' || coalesce(pp.success_message, pp.processing_type_code) || ')' as owner, s.source
          from page_processing pp join page_processing_source x on x.page_processing_id = pp.id join source s on s.id = x.source_id where pp.page_id = v_page
        union all
        select 'the condition of processing ' || pp.processing_num || ' (' || coalesce(pp.success_message, pp.processing_type_code) || ')', s.source
          from page_processing pp join page_processing_conditional x on x.page_processing_id = pp.id join conditional c on c.id = x.conditional_id
          join source s on s.id = c.source_id where pp.page_id = v_page
        union all
        select 'the condition of validation ' || v.name, s.source
          from validation v join validation_conditional x on x.validation_id = v.id join conditional c on c.id = x.conditional_id
          join source s on s.id = c.source_id where v.page_id = v_page) o
       where 'REQUEST' = any (summit_ide_sql_binds(source)) and position(quote_literal(p_old) in source) > 0;
      if v_left is not null then
        raise exception E'Field Name: the name of the button % is used in %.\nNothing was saved. Change it there first, or choose "Save without checking" to change it afterwards.', p_old, v_left;
      end if;
    end if;
  end loop;
end
$fn$;

---------------------------------------------------------------------------
-- Pages, regions and fields (forms p4, p5 and p6)
---------------------------------------------------------------------------

-- A page can be in several applications, a region on several pages and a field in several regions.
-- The forms show and change the number in the one they were opened from, else in the first one.
create or replace function summit_ide_page(p_id text, p_application_id text)
returns table (id bigint, application_id bigint, name text, page_num bigint, template_id bigint)
language sql stable as $fn$
  select p.id, ap.application_id, p.name, ap.page_num, p.template_id
    from page p join application_page ap on ap.page_id = p.id
   where p.id::text = p_id
   order by ap.application_id::text is distinct from p_application_id, ap.id limit 1
$fn$;

-- Creates or updates a page. Returns its id.
create or replace function summit_ide_save_page(p_id text, p_application_id text, p_name text, p_num text, p_template_id text) returns text
language plpgsql as $fn$
declare
  v_num bigint := summit_ide_whole_number('Page Number', p_num);
  v_id bigint;
  shown record;
begin
  select * into shown from summit_ide_page(p_id, p_application_id);
  -- Others that pick a page number for the application wait, so that no two get the same one.
  perform 1 from application where id = coalesce(shown.application_id, p_application_id::bigint) for no key update;
  if shown.id is null then
    v_id := summit_ide_next_id('page');
    insert into page (id, template_id, name) values (v_id, p_template_id::bigint, p_name);
    insert into application_page (id, application_id, page_id, page_num)
    values (summit_ide_next_id('application_page'), p_application_id::bigint, v_id, v_num);
    return v_id::text;
  end if;
  update page set template_id = p_template_id::bigint, name = p_name
   where id = shown.id and not (summit_ide_same(template_id::text, p_template_id) and summit_ide_same(name, p_name));
  update application_page set page_num = v_num
   where page_id = shown.id and application_id = shown.application_id and page_num is distinct from v_num;
  return shown.id::text;
end
$fn$;

-- Takes the page out of the application, and deletes it if no other application has it, with
-- what only it uses: summit_ide_run_delete is in summitdev-20261224-ide-p9-lifecycle.sql.
-- Delete on the forms asks without saying what becomes open to more people; Delete with contents (p9) does.
create or replace function summit_ide_assert_nothing_opens(p_kind text, p_id bigint, p_parent_id bigint) returns void
language plpgsql as $fn$
declare
  v_warning text := summit_ide_delete_warning(p_kind, p_id, p_parent_id);
begin
  if v_warning is not null then
    raise exception 'Nothing was deleted. % To delete it all the same, choose Delete with contents.', v_warning;
  end if;
end
$fn$;

create or replace function summit_ide_delete_page(p_id text, p_application_id text) returns void
language plpgsql as $fn$
begin
  perform summit_ide_assert_nothing_opens('page', id, application_id) from summit_ide_page(p_id, p_application_id);
  perform summit_ide_run_delete('page', id, application_id) from summit_ide_page(p_id, p_application_id);
end
$fn$;

drop function if exists summit_ide_region(text, text);
create or replace function summit_ide_region(p_id text, p_page_id text)
returns table (id bigint, page_id bigint, name text, region_num bigint, template_id bigint, code_region_position text, code_region_type text,
  source_type_code text, source text, width text, content text, chart_type text, condition_type text, condition_source text)
language sql stable as $fn$
  select r.id, pr.page_id, r.name, pr.region_num, r.template_id, r.code_region_position, r.code_region_type, r.source_type_code, s.source,
         coalesce(pr.width, 'full'), r.content, coalesce(r.chart_type, 'bar'), coalesce(c.conditional_type_code, 'none'), cs.source
    from region r
    join page_region pr on pr.region_id = r.id
    left join lateral (select x.source from region_source rs join source x on x.id = rs.source_id where rs.region_id = r.id order by rs.id limit 1) s on true
    left join lateral (select conditional_id from region_conditional where region_id = r.id order by id limit 1) rc on true
    left join conditional c on c.id = rc.conditional_id
    left join source cs on cs.id = c.source_id
   where r.id::text = p_id
   order by pr.page_id::text is distinct from p_page_id, pr.id limit 1
$fn$;

/* Creates or updates a region. Returns its id.
 * 'auto' for the template or source type stands for what the region type needs. They also
 * follow a change of the region type, unless they were changed with it. The source type of a
 * text or chart region is always the only one that works.
 */
drop function if exists summit_ide_save_region(text, text, text, text, text, text, text, text, text, text);
create or replace function summit_ide_save_region(p_request text, p_id text, p_page_id text, p_name text, p_num text, p_template_id text,
  p_position text, p_type text, p_source_type text, p_source text, p_width text default 'full', p_content text default null,
  p_chart_type text default 'bar', p_condition_type text default 'none', p_condition_sql text default null)
returns text language plpgsql as $fn$
declare
  v_check boolean := p_request <> 'Save without checking';
  v_num bigint := summit_ide_whole_number('Region Number', p_num);
  v_source text := case when trim(coalesce(p_source, '')) <> '' then p_source end;
  v_template bigint;
  v_source_type text;
  v_content text := case when trim(coalesce(p_content, '')) <> '' then p_content end;
  v_template_type text;
  v_new_type boolean;
  v_id bigint;
  v_link bigint;
  v_old bigint;
  v_new bigint;
  v_number_binds text[];
  v_text_binds text[];
  shown record;
begin
  select * into shown from summit_ide_region(p_id, p_page_id);
  v_id := shown.id;
  v_new_type := v_id is not null and shown.code_region_type is distinct from p_type;
  v_template := case when p_template_id <> 'auto' and not (v_new_type and shown.template_id::text = p_template_id) then p_template_id::bigint
                     else case p_type when 'Report' then -200 when 'Text' then -120 when 'Chart' then -121 else -103 end end;
  v_source_type := case when p_type = 'Chart' then 'dml_select'
                        when p_type = 'Text' then case when v_source is null then 'static' else 'dml_selrow' end
                        when p_source_type <> 'auto' and not (v_new_type and shown.source_type_code = p_source_type) then p_source_type
                        when p_type = 'Report' then 'dml_report' else 'static' end;

  if v_id is null or v_new_type or shown.template_id <> v_template or shown.source_type_code <> v_source_type then
    select case when class_name like '%.SourceProcessorResultTable' then 'Report' when source like '%Summit.Chart.initialiseRegion%' then 'Chart'
                when id = -120 then 'Text' when source like '%<form%' then 'Form' when p_type <> 'Report' then p_type end
      into v_template_type from template where id = v_template;
    if v_template_type is distinct from p_type then
      raise exception 'Region Template: a % needs a % template. Choose "Standard for the type".', lower(p_type), lower(p_type);
    end if;
    if (p_type = 'Report') <> (v_source_type = 'dml_report') then
      raise exception 'Source Type: %. Choose "Standard for the type".',
        case p_type when 'Report' then 'a report needs the source type for reports' else 'only a report has a query' end;
    end if;
  end if;
  if p_type = 'Form' and v_source is not null and not (not v_new_type and summit_ide_same(shown.source, p_source)) then
    raise exception 'Region Source: a form does not show a query. Clear it, or choose the region type for a report. A form gets its values from a processing of the page.';
  end if;
  -- Bind variables get their type from the fields of the region. The fields are usually added
  -- after the query, so a bind without a field is not an error.
  if v_check and (p_type in ('Report', 'Chart') or (p_type = 'Text' and v_source is not null)) then
    select coalesce(array_agg(f.name::text) filter (where f.field_type_code = 'NUMBER'), '{}'), coalesce(array_agg(f.name::text) filter (where f.field_type_code <> 'NUMBER'), '{}')
      into v_number_binds, v_text_binds from region_field rf join field f on f.id = rf.field_id where rf.region_id = v_id;
    perform summit_ide_assert_sql('Region Source', p_source, v_source_type, v_number_binds, v_text_binds, true);
    perform summit_ide_assert_region_columns(p_type, p_chart_type, v_content, p_source, v_number_binds, v_text_binds);
  end if;

  if p_type <> 'Text' and v_content is not null and not (not v_new_type and summit_ide_same(shown.content, p_content)) then
    raise exception 'Text: only a text region shows this. Clear it, or choose the region type for a text.';
  elsif p_type = 'Text' and v_check and v_content is null then
    raise exception 'Text is required.';
  elsif p_type = 'Text' and v_check and v_source is null and v_content ~ '\{\{[^{}]+\}\}' then
    raise exception 'Text: % stands for a column of the query of this region, but there is no query. Add one as Region Source, for example: select 1 as %.',
      substring(v_content from '\{\{[^{}]+\}\}'), quote_ident(trim(substring(v_content from '\{\{([^{}]+)\}\}')));
  end if;
  if p_width not in ('full', 'half', 'third', 'twothirds') then
    raise exception 'Width: unknown width %.', p_width;
  elsif p_type = 'Chart' and p_chart_type not in ('bar', 'line', 'number') then
    raise exception 'Chart Type: unknown type %.', p_chart_type;
  end if;

  if p_condition_type not in ('none', 'TEXT_TRUE', 'EXISTS', 'NOTEXISTS') then
    raise exception 'Show the Region: unknown condition type %.', p_condition_type;
  elsif p_condition_type = 'none' and trim(coalesce(p_condition_sql, '')) <> '' then
    raise exception 'Show the Region: choose when, or clear the condition query.';
  elsif p_condition_type <> 'none' and trim(coalesce(p_condition_sql, '')) = '' then
    raise exception 'Condition Query is required to show the region depending on a condition.';
  elsif p_condition_type <> 'none' and v_check then
    perform summit_ide_assert_sql('Condition Query', p_condition_sql, 'dml_selcel');
  end if;

  if v_num is null then
    select coalesce(max(region_num), 0) + 1 into v_num from page_region where page_id::text = p_page_id and region_id is distinct from v_id;
  end if;
  if v_id is null then
    v_id := summit_ide_next_id('region');
    insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code, content, chart_type)
    values (v_id, v_template, p_name, p_position, p_type, v_source_type, v_content, case when p_type = 'Chart' then p_chart_type end);
    insert into page_region (id, page_id, region_id, region_num, width)
    values (summit_ide_next_id('page_region'), p_page_id::bigint, v_id, v_num, nullif(p_width, 'full'));
  else
    update region r set template_id = v_template, name = case when summit_ide_same(r.name, p_name) then r.name else p_name end,
           code_region_position = p_position, code_region_type = p_type, source_type_code = v_source_type,
           content = case when summit_ide_same(r.content, p_content) then r.content else v_content end,
           -- Another region type keeps the chart type, in case it becomes a chart again
           chart_type = case when p_type = 'Chart' and shown.chart_type is distinct from p_chart_type then p_chart_type else r.chart_type end
     where id = v_id;
    update page_region set region_num = v_num, width = case when shown.width = p_width then width else nullif(p_width, 'full') end
     where region_id = v_id and page_id = shown.page_id and (region_num is distinct from v_num or shown.width <> p_width);
  end if;

  if coalesce(shown.condition_type, 'none') <> p_condition_type or not summit_ide_same(shown.condition_source, p_condition_sql) then
    select id, conditional_id into v_link, v_old from region_conditional where region_id = v_id order by id limit 1;
    if p_condition_type = 'none' then
      delete from region_conditional where id = v_link;
    else
      v_new := summit_ide_put_conditional(v_old, p_condition_type, p_condition_sql);
      if v_link is null then
        insert into region_conditional (id, region_id, conditional_id) values (summit_ide_next_id('region_conditional'), v_id, v_new);
      else
        update region_conditional set conditional_id = v_new where id = v_link;
      end if;
    end if;
    perform summit_ide_drop_conditional(v_old);
    v_link := null;
    v_old := null;
  end if;

  select id, source_id into v_link, v_old from region_source where region_id = v_id order by id limit 1;
  if v_link is not null and summit_ide_same(shown.source, p_source) then
    return v_id::text;
  elsif v_source is null then
    delete from region_source where id = v_link;
  else
    v_new := summit_ide_put_source(v_old, v_source);
    if v_link is null then
      insert into region_source (id, region_id, source_id) values (summit_ide_next_id('region_source'), v_id, v_new);
    else
      update region_source set source_id = v_new where id = v_link;
    end if;
  end if;
  perform summit_ide_drop_source(v_old);
  return v_id::text;
end
$fn$;

-- Takes the region off the page, and deletes it if no other page has it.
create or replace function summit_ide_delete_region(p_id text, p_page_id text) returns void
language plpgsql as $fn$
begin
  perform summit_ide_assert_nothing_opens('region', id, page_id) from summit_ide_region(p_id, p_page_id);
  perform summit_ide_run_delete('region', id, page_id) from summit_ide_region(p_id, p_page_id);
end
$fn$;

drop function if exists summit_ide_check_region(text, text, text, text);

drop function if exists summit_ide_field(text);
create or replace function summit_ide_field(p_id text, p_region_id text default null)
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
    left join lateral (select conditional_id from field_conditional where field_id = f.id order by id limit 1) fc on true
    left join conditional c on c.id = fc.conditional_id
    left join source cs on cs.id = c.source_id
   where f.id::text = p_id
   order by rf.region_id::text is distinct from p_region_id, rf.id limit 1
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
  v_item text;
  v_type text := p_type;
  v_needed_type text; -- the only data type that the item type can have, if there is only one
  v_source text := case when trim(coalesce(p_source, '')) <> '' then p_source end;
  v_source_type text := p_source_type;
  v_default_type text := nullif(p_default_type, 'none');
  v_page bigint;
  v_id bigint;
  v_label bigint;
  v_link bigint;
  v_old bigint;
  v_new bigint;
  shown record;
begin
  select * into shown from summit_ide_field(p_id, p_region_id);
  select description, case when class_name like '%.DropDownFieldDto' then 'DROPDOWN' when id between -89 and -80 then 'SUBMIT' end
    into v_item, v_needed_type from template where id = v_template;
  if v_type = 'TEXT' then
    v_type := coalesce(v_needed_type, v_type); -- the form preselects TEXT
  elsif v_type is distinct from v_needed_type and v_needed_type is not null then
    raise exception 'Data Type: choose "%" for the Item Type "%".', (select description from code_field_type where code = v_needed_type), v_item;
  elsif v_needed_type is null and v_type in ('DROPDOWN', 'SUBMIT') then
    raise exception 'Data Type: the Item Type "%" is not %. Choose "Text Field" or "Number" as Data Type, or another Item Type.',
      v_item, case v_type when 'SUBMIT' then 'a button' else 'a drop-down or a radio group' end;
  end if;
  -- The only types that render: a drop-down needs a list of rows, everything else one value.
  if v_type = 'DROPDOWN' then
    v_source_type := 'dml_select';
    if v_check then
      perform summit_ide_assert_sql('Options or Value Source', v_source, v_source_type);
    end if;
  elsif v_source is null then
    v_source_type := 'static';
  elsif v_source_type not in ('static', 'dml_selcel') then
    raise exception 'Options or Value From: only a drop-down can have a query for several rows. Use a single value query or static text.';
  elsif v_check and v_source_type <> 'static' then
    perform summit_ide_assert_sql('Options or Value Source', v_source, v_source_type);
  end if;

  if trim(coalesce(p_default, '')) = '' then
    v_default_type := null;
  elsif v_default_type is null then
    v_default_type := 'static';
  elsif v_default_type not in ('static', 'dml_selcel') and v_default_type is distinct from shown.default_source_type_code then
    raise exception 'Default Value From: a default value is static text or a query for a single value.';
  elsif v_check and v_default_type <> 'static' then
    perform summit_ide_assert_sql('Default Value Source', p_default, v_default_type);
  end if;

  if p_condition_type = 'none' and trim(coalesce(p_condition_sql, '')) <> '' then
    raise exception 'Show the Field: choose when, or clear the condition query.';
  elsif p_condition_type <> 'none' and trim(coalesce(p_condition_sql, '')) = '' then
    raise exception 'Condition Query is required to show the field depending on a condition.';
  elsif p_condition_type <> 'none' and v_check then
    select min(page_id) into v_page from page_region where region_id::text = p_region_id;
    perform summit_ide_assert_sql('Condition Query', p_condition_sql, 'dml_selcel',
      (select coalesce(array_agg(name), '{}') from summit_ide_page_fields(v_page) where is_number), null, true);
  end if;

  if shown.id is not null and summit_ide_same(shown.name, p_name) and shown.field_num is not distinct from v_num and shown.template_id = v_template
     and shown.field_type_code = v_type and shown.source_type_code = p_source_type and summit_ide_same(shown.source, p_source)
     and shown.default_source_type_code = p_default_type and summit_ide_same(shown.default_source, p_default)
     and summit_ide_same(shown.label, p_label) and shown.label_type_code = p_label_type
     and shown.condition_type = p_condition_type and summit_ide_same(shown.condition_source, p_condition_sql) then
    return p_id;
  end if;
  if v_num is null then
    select coalesce(max(field_num), 0) + 1 into v_num from region_field where region_id::text = p_region_id and field_id is distinct from shown.id;
  end if;

  update field set template_id = v_template, name = trim(p_name), field_type_code = v_type, source_type_code = v_source_type,
         default_source_type_code = v_default_type
   where id = shown.id returning id into v_id;
  if v_id is null then
    v_id := summit_ide_next_id('field');
    insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code)
    values (v_id, v_template, trim(p_name), v_source_type, v_type, v_default_type);
    insert into region_field (id, region_id, field_id, field_num)
    values (summit_ide_next_id('region_field'), p_region_id::bigint, v_id, v_num);
  else
    update region_field set field_num = v_num where field_id = v_id and region_id = shown.region_id;
    if shown.name <> trim(p_name) and shown.template_id between -89 and -80 and shown.template_id <> -81 then
      perform summit_ide_rename_button(v_id, shown.name, trim(p_name), v_check);
    end if;
  end if;

  perform summit_ide_put_field_source(v_id, false, v_source);
  perform summit_ide_put_field_source(v_id, true, case when v_default_type is not null then p_default end);

  if shown.id is null or not summit_ide_same(shown.label, p_label) or shown.label_type_code <> p_label_type then
    select id, label_id into v_link, v_old from field_label where field_id = v_id order by id limit 1;
    if trim(coalesce(p_label, '')) = '' then
      delete from field_label where id = v_link;
    elsif v_link is not null and (select count(*) from field_label where label_id = v_old) = 1
          and not exists (select 1 from label_conditional where label_id = v_old) then
      update label set text = trim(p_label), label_type_code = p_label_type where id = v_old;
    else -- new, or a copy of a shared label
      v_label := summit_ide_next_id('label');
      insert into label (id, template_id, label_type_code, text, notes)
      values (v_label, coalesce((select template_id from label where id = v_old), -1000), p_label_type, trim(p_label), (select notes from label where id = v_old));
      if v_link is null then
        insert into field_label (id, field_id, label_id) values (summit_ide_next_id('field_label'), v_id, v_label);
      else
        update field_label set label_id = v_label where id = v_link;
      end if;
    end if;
    perform summit_ide_drop_label(v_old);
  end if;

  if shown.id is null or shown.condition_type <> p_condition_type or not summit_ide_same(shown.condition_source, p_condition_sql) then
    v_link := null;
    v_old := null;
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
  end if;
  return v_id::text;
end
$fn$;

-- Takes the field out of the region, and deletes it if no other region has it.
drop function if exists summit_ide_delete_field(text);
create or replace function summit_ide_delete_field(p_id text, p_region_id text default null) returns void
language plpgsql as $fn$
begin
  perform summit_ide_run_delete('field', id, region_id) from summit_ide_field(p_id, p_region_id);
end
$fn$;

commit;
