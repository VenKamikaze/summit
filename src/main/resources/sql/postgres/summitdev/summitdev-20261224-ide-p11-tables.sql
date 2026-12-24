/* Summit IDE (application -20000) - Page 11: tables. Create one from a short description of its
 * columns or from spreadsheet data, look at the existing ones, add a column.
 *
 * /run/-20000/-31000?applicationId=<appId>  -> new table: columns -> review the statement -> create
 * /run/-20000/-31100?applicationId=<appId>  -> spreadsheet data -> the page above, columns filled in
 * /run/-20000/-31200                        -> the tables of this database
 * /run/-20000/-31300?table=<oid>            -> one table: columns, add a column
 *
 * After creating a table, the "pages from a table" wizard (page -26000) opens with it.
 *
 * What a developer types never becomes SQL by itself: summit_ide_parse_columns reads it into a fixed
 * set of types, names go through quote_ident and values through quote_literal. Everything runs with
 * the rights of the application's database user. There is no way to drop a table here on purpose.
 *
 * ID block: -31000..-31399. Re-runnable. Load summitdev-20241102.sql (application -20000) first.
 * The functions of summitdev-20261224-ide-p7-wizard.sql are needed when these run, not to load
 * this file: that one is loaded later (file name order), so functions that use them are PL/pgSQL.
 */

START TRANSACTION;

-- A table being designed, between two requests: too large for a URL. Deleted once the table exists,
-- or after a week. Only the IDE uses these two, so unlike Summit's own tables they are created here.
create table if not exists summit_ide_draft
(
  id uuid primary key,
  created_at timestamp not null default localtimestamp,
  application_id bigint,
  table_name text not null,
  columns text not null,       -- as typed
  statement text not null,     -- what was shown for review; nothing else is ever run
  data_columns int,            -- null without data
  data_summary text
);
alter table summit_ide_draft
  add column if not exists notes text,           -- to consider at the next review
  add column if not exists data text,            -- as pasted, to correct it
  add column if not exists first_row text,
  add column if not exists guessed_columns text; -- before the developer changed them

create table if not exists summit_ide_draft_row
(
  draft_id uuid not null references summit_ide_draft(id) on delete cascade,
  row_num int not null,        -- as in the spreadsheet, counting the row with the names
  cells text[] not null,
  primary key (draft_id, row_num)
);

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------

-- "Order Date", "orderDate" and "Größe (cm)" become order_date, order_date and groesse_cm.
-- Null if nothing is left.
create or replace function summit_ide_sql_name(p_name text) returns text
language sql immutable as $fn$
  select nullif(case when n ~ '^[0-9]' then 'c_' || n else n end, '')
    from (select left(trim(both '_' from regexp_replace(lower(regexp_replace(
                   regexp_replace(normalize(replace(replace(replace(replace(replace(replace(replace(p_name,
                     'ä', 'ae'), 'ö', 'oe'), 'ü', 'ue'), 'Ä', 'Ae'), 'Ö', 'Oe'), 'Ü', 'Ue'), 'ß', 'ss'), NFKD), '[\u0300-\u036f]', '', 'g'),
                   '([a-z0-9])([A-Z])', '\1_\2', 'g')), '[^a-z0-9]+', '_', 'g')), 58)) x(n)
$fn$;

-- What to call it on a page: the name as typed, with capitals if it has none.
create or replace function summit_ide_typed_label(p_name text) returns text
language plpgsql immutable as $fn$
begin
  return case when p_name = lower(p_name) and p_name ~ '^[[:alnum:]_ ]+$' then summit_ide_label(p_name)
              else left(trim(regexp_replace(p_name, '\s+', ' ', 'g')), 180) end;
end
$fn$;

create or replace function summit_ide_url_encode(p_value text) returns text
language sql immutable as $fn$
  select coalesce(string_agg(case when chr(b) ~ '[A-Za-z0-9_.~-]' then chr(b) else '%' || upper(lpad(to_hex(b), 2, '0')) end, '' order by i), '')
    from (select i, get_byte(convert_to(p_value, 'UTF8'), i) as b from generate_series(0, octet_length(convert_to(p_value, 'UTF8')) - 1) i) x
$fn$;

---------------------------------------------------------------------------
-- The column format
---------------------------------------------------------------------------

drop function if exists summit_ide_parse_type(text);
drop function if exists summit_ide_parse_columns(text, text, int);

-- Reads what follows a column's name: a type and any of required, unique, default <value>.
-- kind is null if this is no type; problem is set if it is one with a mistake in it.
--   kind   text | integer | number | date | timestamp | time | boolean | choice | reference | key | skip
--   format how data is written: dmy | mdy (dates), comma (decimals); null for the usual way
--   empty_text  what the data has instead of an empty cell
create function summit_ide_parse_type(p_text text, out kind text, out sql_type text, out format text, out choices text[],
                                      out ref text, out required boolean, out is_unique boolean, out default_text text, out empty_text text, out problem text)
language plpgsql immutable as $fn$
declare
  v text := trim(regexp_replace(p_text, '\s+', ' ', 'g'));
  v_choice constant boolean := v ~* '^(one of|choice of)\M';
  -- In a list of choices, a word that stands on its own between commas is a choice.
  v_before constant text := case when v_choice then '[^,: ] ' else '(?:^|[ ,])' end;
  m text[];
begin
  required := false;
  is_unique := false;
  loop
    v := rtrim(v, ' ,;');
    if default_text is null and v ~* (v_before || 'default$') then
      kind := 'text';
      problem := '"default" needs a value after it';
      return;
    elsif empty_text is null and v ~* (v_before || 'empty ?: ?("[^"]+"|[^" ,]+)$') then
      m := regexp_match(v, '^(.*)\mempty ?: ?("[^"]+"|[^" ,]+)$', 'i');
      v := m[1];
      empty_text := trim(both '"' from m[2]);
    elsif v ~* (v_before || '(required|mandatory|not null)$') then
      required := true;
      v := regexp_replace(v, '(required|mandatory|not null)$', '', 'i');
    elsif v ~* (v_before || '(optional|not required)$') then
      v := regexp_replace(v, '(optional|not required)$', '', 'i');
    elsif v ~* (v_before || 'unique$') then
      is_unique := true;
      v := regexp_replace(v, 'unique$', '', 'i');
    elsif default_text is null and v ~* (v_before || 'default +(''([^'']|'''')*''|"([^"]|"")*"|[^''"].*)$') then
      m := coalesce(regexp_match(v, '^([^''"]*)\mdefault +(''(?:[^'']|'''')*''|"(?:[^"]|"")*")$', 'i'),
                    regexp_match(v, '^(.*)\mdefault +([^ ].*)$', 'i'));
      v := m[1];
      default_text := case left(m[2], 1) when '''' then replace(substr(m[2], 2, length(m[2]) - 2), '''''', '''')
                                         when '"' then replace(substr(m[2], 2, length(m[2]) - 2), '""', '"') else m[2] end;
    else
      exit;
    end if;
  end loop;

  if v = '' or v ~* '^(short text|text|string|varchar)$' then
    kind := 'text'; sql_type := 'varchar(255)';
  elsif v ~* '^(long text|longtext|memo|multi-?line text)$' then
    kind := 'text'; sql_type := 'text';
  elsif v ~* '^(text|string|varchar|char) ?\([^()]*\)$' then
    kind := 'text';
    m := regexp_match(v, '\( *([0-9]{1,5}) *\)$');
    if m is null or CAST(m[1] as int) not between 1 and 10000 then
      problem := 'the length of a text has to be between 1 and 10000. Use "long text" for longer ones';
    else
      sql_type := format('varchar(%s)', CAST(m[1] as int));
    end if;
  elsif v ~* '^(whole number|integer|int)$' then
    kind := 'integer'; sql_type := 'integer';
  elsif v ~* '^(big whole number|big number|bigint)$' then
    kind := 'integer'; sql_type := 'bigint';
  elsif v ~* '^(number|numeric|decimal|money)( ?\([^()]*\))?( (with )?decimal comma)?$' then
    kind := 'number';
    format := case when v ~* 'comma$' then 'comma' end;
    if position('(' in v) = 0 then
      sql_type := case when v ~* '^money' then 'numeric(12,2)' else 'numeric' end;
    else
      m := regexp_match(v, '\( *([0-9]{1,3}) *(?:, *([0-9]{1,3}) *)?\)');
      if m is null or CAST(m[1] as int) not between 1 and 100 or CAST(coalesce(m[2], '0') as int) > CAST(m[1] as int) then
        problem := 'write the size of a number as in number(10,2): up to 10 digits (100 at most), 2 of them decimals';
      else
        sql_type := format('numeric(%s,%s)', CAST(m[1] as int), CAST(coalesce(m[2], '0') as int));
      end if;
    end if;
  elsif v ~* '^date( ?\(?(dd[/.-]mm|mm[/.-]dd)[/.-]yyyy\)?)?$' then
    kind := 'date'; sql_type := 'date';
    format := case when v ~* 'dd[/.-]mm' then 'dmy' when v ~* 'mm[/.-]dd' then 'mdy' end;
  elsif v ~* '^(date and time|date time|datetime|timestamp)( ?\(?(dd[/.-]mm|mm[/.-]dd)[/.-]yyyy( hh:mm)?\)?)?$' then
    kind := 'timestamp'; sql_type := 'timestamp';
    format := case when v ~* 'dd[/.-]mm' then 'dmy' when v ~* 'mm[/.-]dd' then 'mdy' end;
  elsif v ~* '^time$' then
    kind := 'time'; sql_type := 'time';
  elsif v ~* '^(yes ?/ ?no|true ?/ ?false|boolean|bool)$' then
    kind := 'boolean'; sql_type := 'boolean';
  elsif v_choice then
    kind := 'choice';
    select array_agg(c order by n) into choices
      from (select x.n, case left(x.i[1], 1) when '"' then replace(trim(both '"' from x.i[1]), '""', '"')
                                             when '''' then replace(trim(both '''' from x.i[1]), '''''', '''') else trim(x.i[1]) end as c
              from regexp_matches(regexp_replace(v, '^(one of|choice of) ?:? ?', '', 'i'),
                                  '("(?:[^"]|"")*"|''(?:[^'']|'''')*''|[^, ][^,]*)', 'g') with ordinality x(i, n)) y
     where c <> '';
    if choices is null then
      problem := 'list the choices, for example: one of: new, paid, shipped';
    elsif cardinality(choices) > 200 then
      problem := 'there can be at most 200 choices. Make a table of them and use a reference (->) instead';
    elsif cardinality(choices) > (select count(distinct c) from unnest(choices) c) then
      problem := 'a choice is listed twice';
    elsif exists (select 1 from unnest(choices) c where octet_length(c) > 63) then
      problem := 'a choice can be at most 63 characters long';
    end if;
  elsif v ~* '^(->|references|reference to) ?' then
    kind := 'reference';
    ref := trim(both ' "' from regexp_replace(regexp_replace(v, '^(->|references|reference to) ?', '', 'i'), '\([^()]*\)$', ''));
    if ref = '' then
      problem := 'name the table it refers to, for example: customer -> customer';
    end if;
  elsif v ~* '^(key|skip)$' then
    kind := lower(v);
    if required or is_unique or default_text is not null or empty_text is not null then
      problem := format('nothing can follow "%s"', kind);
    end if;
  end if;
end
$fn$;

-- How a value of the type is written. The database accepts more, but not always as it was meant:
-- 1/2/2026 depends on a setting, and it drops the time zone of 2026-12-31 14:30+02.
create or replace function summit_ide_value_pattern(p_kind text) returns text
language sql immutable as $fn$
  select case p_kind when 'integer' then '^[+-]?\d+$' when 'key' then '^\+?\d+$' when 'number' then '^[+-]?(\d+\.?\d*|\.\d+)$'
                     when 'date' then '^\d{4}-\d{1,2}-\d{1,2}$' when 'time' then '^\d{1,2}:\d\d(:\d\d(\.\d+)?)?( ?[AaPp][Mm])?$'
                     when 'timestamp' then '^\d{4}-\d{1,2}-\d{1,2}([ T]+\d{1,2}:\d\d(:\d\d(\.\d+)?)?( ?[AaPp][Mm])?)?$' else '' end
$fn$;

-- The default as SQL: a literal of the column's type or the current date or time.
-- Null if it is not a value of that type.
create or replace function summit_ide_default_sql(p_kind text, p_type text, p_choices text[], p_value text) returns text
language plpgsql stable as $fn$
declare
  v_value text;
begin
  if p_kind = 'text' then
    return case when p_type = 'text' or length(p_value) <= CAST(substring(p_type from '\d+') as int) then quote_literal(p_value) end;
  elsif p_kind = 'choice' then
    return case when p_value = any (p_choices) then quote_literal(p_value) end;
  elsif p_kind = 'date' and lower(p_value) in ('today', 'now') then
    return 'current_date';
  elsif p_kind = 'timestamp' and lower(p_value) in ('today', 'now') then
    return 'localtimestamp(0)';
  elsif p_kind = 'time' and lower(p_value) = 'now' then
    return 'localtime(0)';
  elsif p_value !~ summit_ide_value_pattern(p_kind) then
    return null;
  end if;
  v_value := summit_clean_input(p_type, p_value);
  if p_kind = 'number' and CAST(v_value as numeric) <> CAST(p_value as numeric) then
    return null; -- 1.239 as number(10,2) would be rounded
  end if;
  return case when p_kind in ('integer', 'number', 'boolean') then v_value else quote_literal(v_value) end;
end
$fn$;

-- One row per line that is not blank, except those marked skip. Raises an exception that lists
-- every mistake with its line number.
--   p_data_columns  number of columns of the data to load: line n describes column n. Null without data.
--   note            what the line may have been meant as instead
create function summit_ide_parse_columns(p_table text, p_columns text, p_data_columns int)
returns table (position_num int, col text, label text, kind text, sql_type text, format text, choices text[],
               ref_oid oid, required boolean, is_unique boolean, default_sql text, empty_text text, note text)
language plpgsql stable as $fn$
declare
  v_problems text[] := '{}';
  v_taken text[] := '{}';
  v_taken_lines bigint[] := '{}';
  v_line record;
  v_text text;
  v_name text;
  v_words text[];
  v_type record;
  v_ref record;
  m text[];
begin
  position_num := 0;
  for v_line in select n, trim(regexp_replace(t, '\s+', ' ', 'g')) as t from regexp_split_to_table(p_columns, '\r\n?|\n') with ordinality x(t, n) loop
    continue when v_line.t in ('', ',');
    position_num := position_num + 1;
    v_text := regexp_replace(v_line.t, '^([^:"]*?) ?(->|=>|→) ?', '\1 -> ');

    m := regexp_match(v_text, '^"((?:[^"]|"")*)" ?:? ?(.*)$');
    note := null;
    if m is null and v_text !~* '^[^:]*\m((one|choice) of|empty) ?:' then
      m := regexp_match(v_text, '^([^:"]*[^:"0-9]): ?(.*)$'); -- not the colon of 10:30
    end if;
    if m is not null then
      v_name := case when v_text like '"%' then replace(m[1], '""', '"') else m[1] end;
      v_type := summit_ide_parse_type(m[2]);
    else
      -- The name is as short as possible: up to the first word from which on the line is a type.
      -- A single word is a text column, but several without a type are more likely a mistake.
      v_words := string_to_array(v_text, ' ');
      for i in 1 .. cardinality(v_words) loop
        exit when i = cardinality(v_words) and i > 1;
        v_type := summit_ide_parse_type(array_to_string(v_words[i + 1 :], ' '));
        if v_type.kind is not null then
          v_name := array_to_string(v_words[1 : i], ' ');
          m := regexp_match(v_text, '^((?:.* )?(phone|telephone|mobile|cell|fax|order|invoice|account|customer|serial|house|room|part|item|article|product|tracking|reference'
            || '|card|passport|licen[cs]e|member|employee|staff|vat|tax|policy|case|ticket|batch|contract|flight|registration|postal|security|contact) number)(?:$|[ ,;])', 'i');
          if m is null then
            m := regexp_match(v_text, '^((?:.* )?(order|due|start|end|birth|invoice|delivery|shipping|expiry|payment) (date|time))(?:$|[ ,;])', 'i');
          end if;
          if m is not null and array_length(string_to_array(m[1], ' '), 1) = i + 1 then
            note := format('Line %s is a column "%s" for a %s. If its name is "%s", write: "%4$s" %5$s', v_line.n, v_name, lower(v_words[i + 1]), m[1],
              case when lower(v_words[i + 1]) = 'number' then 'text' else lower(v_words[i + 1]) end);
          end if;
          exit;
        end if;
      end loop;
    end if;
    if v_text not like '"%' then
      v_name := coalesce(nullif(rtrim(ltrim(v_name, ' -*•'), ' ,-=;'), ''), v_name); -- as in a list, or name = text
    end if;

    if v_type.kind is null then
      v_problems := v_problems || format('Line %s: no type recognised in "%s". Write one of the types listed below after the name, as in "price number".', v_line.n, left(v_line.t, 80));
      continue;
    elsif v_type.problem is not null then
      v_problems := v_problems || format('Line %s: %s.', v_line.n, v_type.problem);
      continue;
    end if;

    kind := v_type.kind;
    continue when kind = 'skip' and p_data_columns is not null;
    col := summit_ide_sql_name(v_name);
    label := summit_ide_typed_label(v_name);
    sql_type := v_type.sql_type;
    format := v_type.format;
    choices := v_type.choices;
    required := v_type.required;
    is_unique := v_type.is_unique;
    default_sql := null;
    empty_text := v_type.empty_text;
    ref_oid := null;

    if kind = 'key' then
      if p_data_columns is null then
        v_problems := v_problems || format('Line %s: leave this out, a key column "id" is added by itself.', v_line.n);
        continue;
      elsif 'id' = any (v_taken) then
        v_problems := v_problems || format('Line %s: there can only be one key.', v_line.n);
        continue;
      end if;
      col := 'id'; label := 'Id'; sql_type := 'bigint'; required := true; is_unique := true;
    elsif kind = 'skip' then
      v_problems := v_problems || format('Line %s: "skip" leaves out a column of the data to load, but there is none. Delete the line.', v_line.n);
      continue;
    elsif col = 'id' then
      v_problems := v_problems || format('Line %s: a key column "id" is added by itself. Leave this out or use another name.', v_line.n);
      continue;
    elsif col is null then
      v_problems := v_problems || format('Line %s: the name "%s" has no letters from A to Z or digits, which the database needs.', v_line.n, left(v_name, 60));
      continue;
    elsif col in ('ctid', 'xmin', 'xmax', 'cmin', 'cmax', 'tableoid') then
      v_problems := v_problems || format('Line %s: the database reserves the name "%s". Use another one.', v_line.n, col);
      continue;
    end if;
    if empty_text is not null and p_data_columns is null then
      v_problems := v_problems || format('Line %s: "empty:" says how data to load is written, but there is none.', v_line.n);
      continue;
    end if;
    if col = any (v_taken) then
      v_problems := v_problems || format('Line %s: the column "%s" is already on line %s.', v_line.n, col, v_taken_lines[array_position(v_taken, col)]);
      continue;
    end if;
    v_taken := v_taken || col;
    v_taken_lines := v_taken_lines || v_line.n;

    if kind = 'reference' then
      select t.table_oid, format_type(a.atttypid, a.atttypmod) as key_type into v_ref
        from summit_ide_tables() t left join pg_attribute a on a.attrelid = t.table_oid and a.attnum = t.pk_attnum
       where t.table_name in (v_type.ref, summit_ide_sql_name(v_type.ref)) or t.table_key = v_type.ref
       order by t.table_key = v_type.ref desc, t.table_name = v_type.ref desc, pg_table_is_visible(t.table_oid) desc limit 1;
      if v_type.default_text is not null then
        v_problems := v_problems || format('Line %s: a reference cannot have a default.', v_line.n);
      elsif v_ref.table_oid is null and summit_ide_sql_name(v_type.ref) = p_table then
        if p_data_columns is not null then
          v_problems := v_problems || format('Line %s: rows that refer to other rows of the same table cannot be loaded. Load this column as "whole number".', v_line.n);
        end if;
        sql_type := 'bigint'; -- to itself: ref_oid stays null
      elsif v_ref.table_oid is null then
        v_problems := v_problems || format('Line %s: there is no table "%s"%s.', v_line.n, left(v_type.ref, 60),
          coalesce((select ' to refer to. There are: ' || string_agg(x.table_key, ', ')
                      from (select table_key from summit_ide_tables() where pk_attnum is not null order by 1 limit 8) x), '. Create it first'));
      elsif v_ref.key_type is null or not has_table_privilege(v_ref.table_oid, 'REFERENCES') then
        v_problems := v_problems || format('Line %s: "%s" cannot be referred to: it has no single-column primary key, or you have no right to.', v_line.n, left(v_type.ref, 60));
      else
        ref_oid := v_ref.table_oid;
        sql_type := v_ref.key_type;
      end if;
    elsif v_type.default_text is not null then
      default_sql := summit_ide_default_sql(kind, sql_type, choices, v_type.default_text);
      if default_sql is null then
        v_problems := v_problems || format('Line %s: the default "%s" is not %s.', v_line.n, left(v_type.default_text, 60),
          case kind when 'text' then 'short enough' when 'choice' then 'one of the choices' when 'integer' then 'a whole number (in range)'
                    when 'number' then 'a number that fits ' || replace(sql_type, 'numeric', 'number') when 'boolean' then 'yes or no' when 'date' then 'a date like 2026-12-31, or today'
                    when 'timestamp' then 'a date and time like 2026-12-31 14:30, or now' else 'a time like 14:30, or now' end);
      end if;
    end if;
    return next;
  end loop;

  if position_num = 0 then
    v_problems := v_problems || 'Describe at least one column.'::text;
  elsif position_num <> p_data_columns then
    v_problems := format('The data has %s columns, but %s are described. Every column of the data needs its line, in the same order; to leave one out, write "skip" as its type.',
      p_data_columns, position_num) || v_problems;
  elsif position_num > 200 then
    v_problems := v_problems || 'A table can have at most 200 columns.'::text;
  elsif cardinality(v_problems) = 0 and cardinality(v_taken) = 0 then
    v_problems := v_problems || 'Every column is left out.'::text;
  end if;
  if cardinality(v_problems) > 0 then
    raise exception '%', array_to_string(v_problems[1 : 10], E'\n')
      || case when cardinality(v_problems) > 10 then format(E'\n... and %s more.', cardinality(v_problems) - 10) else '' end;
  end if;
end
$fn$;

---------------------------------------------------------------------------
-- The statement
---------------------------------------------------------------------------

-- The name for a new table, or an exception that says why not.
create or replace function summit_ide_new_table_name(p_name text) returns text
language plpgsql stable as $fn$
declare
  v_name constant text := summit_ide_sql_name(p_name);
begin
  if coalesce(trim(p_name), '') = '' then
    raise exception 'Table Name is required.';
  elsif length(p_name) > 180 then
    raise exception 'Table Name can be at most 180 characters.';
  elsif v_name is null then
    raise exception 'The table name "%" has no letters from A to Z or digits, which the database needs.', p_name;
  elsif v_name ~ '^(summit|spring_session|pg)(_|$)' then
    raise exception 'Names like "%" are reserved for Summit and the database. Use another table name.', v_name;
  elsif exists (select 1 from pg_get_keywords() where word = v_name and catcode in ('R', 'T')) then
    raise exception '"%" is a word of the SQL language. Use another table name, for example "%s".', v_name, v_name;
  elsif to_regclass(quote_ident(v_name)) is not null and not exists (select 1 from summit_ide_tables() where table_oid = to_regclass(quote_ident(v_name))) then
    raise exception 'The name "%" is used by Summit itself or by something else in the database. Use another table name.', v_name;
  elsif to_regclass(quote_ident(v_name)) is not null then
    raise exception 'There is already a table "%". Use another name, or create pages for the existing table.', v_name;
  elsif to_regtype(quote_ident(v_name)) is not null then
    raise exception 'The database already uses the name "%" for a type. Use another table name.', v_name;
  elsif not has_schema_privilege(current_schema(), 'CREATE') then
    raise exception 'The database user "%" may not create tables in the schema "%".', current_user, current_schema();
  end if;
  return v_name;
end
$fn$;

-- The definition of one column, as in create table and alter table ... add column.
create or replace function summit_ide_column_sql(p_table text, p_col text, p_kind text, p_type text, p_ref oid,
                                                 p_required boolean, p_unique boolean, p_default text) returns text
language plpgsql stable as $fn$
begin
  return quote_ident(p_col) || ' ' || case p_kind when 'key' then 'bigint generated by default as identity primary key'
                                                  when 'choice' then quote_ident(summit_ide_choice_type(p_table, p_col)) else p_type end
    || case when p_default is not null then ' default ' || p_default else '' end
    || case when p_required and p_kind <> 'key' then ' not null' else '' end
    || case when p_unique and p_kind <> 'key' then ' unique' else '' end
    || case when p_kind = 'reference' then ' references ' || coalesce(p_ref::regclass::text || (
         select format(' (%I)', a.attname) from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0]
          where i.indrelid = p_ref and i.indisprimary), quote_ident(p_table) || ' (id)') else '' end;
end
$fn$;

-- Choices are stored in an enum type of their own, which forms show as a dropdown.
create or replace function summit_ide_choice_type(p_table text, p_col text) returns text
language plpgsql stable as $fn$
declare
  v_base constant text := left(p_table, 30) || '_' || case when length(p_col) > 28 then left(p_col, 22) || '_' || left(md5(p_col), 5) else p_col end;
  v_name text := v_base;
  v_n int := 1;
begin
  while to_regtype(quote_ident(v_name)) is not null or to_regclass(quote_ident(v_name)) is not null loop
    v_n := v_n + 1;
    v_name := v_base || '_' || v_n;
  end loop;
  return v_name;
end
$fn$;

-- Statements that create the enum type a column needs, and that keep a label the column name does not say.
create or replace function summit_ide_choice_sql(p_table text, p_col text, p_choices text[]) returns text
language plpgsql stable as $fn$
begin
  return format(E'create type %I as enum (%s);\n\n', summit_ide_choice_type(p_table, p_col),
    (select string_agg(quote_literal(c), ', ' order by n) from unnest(p_choices) with ordinality x(c, n)));
end
$fn$;

create or replace function summit_ide_label_sql(p_table text, p_col text, p_label text) returns text
language plpgsql stable as $fn$
begin
  -- The wizard reads this back, see summit_ide_form_columns.
  return case when p_label = summit_ide_label(p_col) then '' else format(E'\n\ncomment on column %s.%I is %L;', p_table, p_col, 'Label: ' || p_label) end;
end
$fn$;

create or replace function summit_ide_create_table_sql(p_table_name text, p_columns text, p_data_columns int) returns text
language plpgsql stable as $fn$
declare
  v_table constant text := summit_ide_new_table_name(p_table_name);
  v_types text;
  v_cols text;
  v_labels text;
  v_key boolean;
begin
  select string_agg(summit_ide_choice_sql(v_table, c.col, c.choices), '' order by c.position_num) filter (where c.kind = 'choice'),
         string_agg('  ' || summit_ide_column_sql(v_table, c.col, c.kind, c.sql_type, c.ref_oid, c.required, c.is_unique, c.default_sql), E',\n' order by c.kind <> 'key', c.position_num),
         string_agg(summit_ide_label_sql(quote_ident(v_table), c.col, c.label), '' order by c.position_num),
         bool_or(c.kind = 'key')
    into v_types, v_cols, v_labels, v_key
    from summit_ide_parse_columns(v_table, p_columns, p_data_columns) c;
  return concat(v_types, format(E'create table %I (\n', v_table),
    case when not v_key then E'  id bigint generated by default as identity primary key,\n' end, v_cols, E'\n);', v_labels);
end
$fn$;

---------------------------------------------------------------------------
-- Data from a spreadsheet
---------------------------------------------------------------------------

-- Cells of a line ended by p_separator (a single character) or a line break. Text in quotes may
-- contain both, and quotes written twice.
create or replace function summit_ide_split_data(p_data text, p_separator text) returns table (row_num int, cells text[], bad_cell int)
language sql immutable as $fn$
  with matched as (
    select x.n, x.m, 1 + count(*) filter (where x.m[3] = E'\n') over (order by x.n rows between unbounded preceding and 1 preceding) as r
      from regexp_matches(regexp_replace(p_data, '\n+$', '') || E'\n',
             format('(?: *"([^"]*(?:""[^"]*)*)" *|([^%1$s\n]*))([%1$s\n])', p_separator), 'g') with ordinality x(m, n)),
  numbered as (select r, n, m, row_number() over (partition by r order by n) as c from matched)
  select CAST(r as int), array_agg(coalesce(replace(m[1], '""', '"'), m[2]) order by n), CAST(min(c) filter (where ltrim(m[2]) like '"%') as int)
    from numbered group by r
$fn$;

-- The cell without surrounding blanks; null if nothing is left.
create or replace function summit_ide_cell(p_cell text) returns text
language sql immutable as $fn$ select nullif(btrim(p_cell, E' \t\r\n\u00a0'), '') $fn$;

-- What the column format calls the type that all values of a column of the data have. Text unless
-- that is certain: 007, 1/2/2026, 1,5 and 1,234 stay as they are.
create or replace function summit_ide_guess_type(p_draft uuid, p_column int, p_first_row int) returns text
language plpgsql stable as $fn$
declare
  s record;
begin
  select count(v) as n, bool_and(v ~ '^-?(0|[1-9]\d{0,17})$') as ints, bool_and(v ~ '^-?(0|[1-9]\d{0,29})(\.\d{1,30})?$') as numbers,
         -- 1,234 alone could be a decimal comma; 1,234.50 is not
         bool_and(v ~ '^-?((0|[1-9]\d{0,29})|[1-9]\d{0,2}(,\d{3})+)(\.\d{1,30})?$') and bool_or(v ~ ',.*\.') as grouped,
         bool_and(v ~ '^\d{4}-\d\d-\d\d$') as dates, bool_and(v ~ '^\d{4}-\d\d-\d\d[ T]\d\d:\d\d(:\d\d(\.\d{1,6})?)?$') as timestamps,
         bool_and(lower(v) in ('yes', 'no')) or bool_and(lower(v) in ('true', 'false')) as booleans,
         max(length(v)) as longest, bool_or(v ~ '\n') as has_lines
    into s from (select summit_ide_cell(cells[p_column]) as v from summit_ide_draft_row where draft_id = p_draft and row_num >= p_first_row) x;
  if s.n = 0 then
    return 'text';
  elsif s.booleans then
    return 'yes/no';
  elsif s.ints then
    return (select case when max(abs(CAST(summit_ide_cell(cells[p_column]) as bigint))) > 2000000000 then 'big whole number' else 'whole number' end
              from summit_ide_draft_row where draft_id = p_draft and row_num >= p_first_row);
  elsif s.numbers or s.grouped then
    return 'number';
  elsif (s.dates or s.timestamps) and not exists ( -- no 2026-02-30
      select 1 from summit_ide_draft_row where draft_id = p_draft and row_num >= p_first_row
         and summit_valid_input('timestamp', summit_ide_cell(cells[p_column])) = 'false') then
    return case when s.dates then 'date' else 'date and time' end;
  end if;
  return case when s.longest > 255 or s.has_lines then 'long text' else 'text' end;
end
$fn$;

-- Raises the first of p_problems, which are 'row|text', in the order of the rows.
create or replace function summit_ide_raise_rows(p_problems text[], p_end text) returns void
language plpgsql stable as $fn$
begin
  if cardinality(p_problems) > 0 then
    raise exception '%', (select string_agg(t, E'\n' order by n) from (
        select substr(p, position('|' in p) + 1) as t, row_number() over (order by CAST(split_part(p, '|', 1) as int), o) as n
          from unnest(p_problems) with ordinality x(p, o) order by n limit 10) y)
      || case when cardinality(p_problems) > 10 then E'\n... and more.' else '' end || E'\n' || p_end;
  end if;
end
$fn$;

-- Stores pasted data as a draft with guessed columns, and returns the draft's id.
--   p_first_row  names | data | detect
--   p_replaces   the draft whose data this corrects, or blank. Changes to the columns are kept if they
--                were made to the same guess.
drop function if exists summit_ide_draft_from_data(text, text, text, text);
create or replace function summit_ide_draft_from_data(p_application_id text, p_table_name text, p_data text, p_first_row text, p_replaces text) returns text
language plpgsql as $fn$
declare
  v_max_length constant int := 1000000;
  v_max_rows constant int := 10000;
  v_max_columns constant int := 100;
  v_draft constant uuid := gen_random_uuid();
  v_data text := regexp_replace(ltrim(p_data, E'\ufeff'), '\r\n?', E'\n', 'g');
  v_separator text;
  v_sample text;
  v_names text[];
  v_count int;
  v_name_count int;
  v_hint text;
  v_first int;
  v_rows int;
  v_old summit_ide_draft;
  v_for_names int := 0;
  v_for_data int := 0;
  v_notes text;
  v_lines text := '';
  v_name text;
  v_taken text[] := '{}';
  v_type text;
begin
  perform summit_ide_new_table_name(p_table_name);
  if coalesce(summit_ide_cell(v_data), '') = '' then
    raise exception 'Paste the data first, or choose a file.';
  elsif length(v_data) > v_max_length then
    raise exception 'This is too much data to paste: % characters, and at most % are possible. Create the table from the first rows and load the rest with a database tool such as psql.',
      to_char(length(v_data), 'FM999,999,999'), to_char(v_max_length, 'FM999,999,999');
  end if;

  -- The separator is the character that splits the first line into most cells; a tab always wins,
  -- because nobody types one.
  v_sample := split_part(ltrim(regexp_replace(left(v_data, 100000), '"[^"]*"', '', 'g'), E'\n'), E'\n', 1);
  select s into v_separator from unnest(array[E'\t', ';', ',', '|']) with ordinality x(s, n)
   where position(s in v_sample) > 0
   order by s = E'\t' desc, length(v_sample) - length(replace(v_sample, s, '')) desc, n limit 1;
  v_separator := coalesce(v_separator, ',');
  v_hint := format('The cells are separated by %s; text that contains one has to be in quotes. Nothing was created.', summit_ide_separator_name(v_separator));

  insert into summit_ide_draft (id, table_name, columns, statement) values (v_draft, p_table_name, '', '');
  -- Blank rows are left out, but counted.
  insert into summit_ide_draft_row (draft_id, row_num, cells)
  select v_draft, d.row_num, d.cells from summit_ide_split_data(v_data, v_separator) d
   where d.bad_cell is null and exists (select 1 from unnest(d.cells) c where summit_ide_cell(c) is not null);
  perform summit_ide_raise_rows(array(
    select format('%s|Row %s, cell %s: the quotes do not match. Text that starts with a quote has to end with one, and a quote inside it is written twice.', d.row_num, d.row_num, d.bad_cell)
      from summit_ide_split_data(v_data, v_separator) d where d.bad_cell is not null order by d.row_num limit 11), 'Nothing was created.');

  select min(row_num), count(*) into v_first, v_rows from summit_ide_draft_row where draft_id = v_draft;
  select cells into v_names from summit_ide_draft_row where draft_id = v_draft and row_num = v_first;
  -- Cells to the right of the last one that has any content are not a column.
  select max(i) into v_count from summit_ide_draft_row r, generate_subscripts(r.cells, 1) i
   where r.draft_id = v_draft and summit_ide_cell(r.cells[i]) is not null;
  if v_rows > v_max_rows + 1 then
    raise exception 'This is too much data to paste: % rows, and at most % are possible. Create the table from the first rows and load the rest with a database tool such as psql.',
      to_char(v_rows, 'FM999,999,999'), to_char(v_max_rows, 'FM999,999,999');
  end if;

  select max(i) into v_name_count from generate_subscripts(v_names, 1) i where summit_ide_cell(v_names[i]) is not null;
  if p_first_row = 'detect' and v_rows > 1 then
    if v_count > 2 and (select count(summit_ide_cell(c)) from unnest(v_names) c) = 1 then
      raise exception 'Row % has only one cell with content. If it is a title, delete it, so that the names of the columns come first. If not, choose what the first row is.', v_first;
    end if;
    -- Text above numbers or dates is a name. A number, date or yes/no is data, but a year can be the
    -- name of a column that has other numbers. Anything else says nothing, and then names are likelier.
    select count(*) filter (where x.is_text and x.rest_type not in ('text', 'long text') or x.is_year and not x.rest_years) as for_names,
           count(*) filter (where not x.is_text and not (x.is_year and not x.rest_years)) as for_data into v_for_names, v_for_data
      from (select n.v !~* '^([+-]?[\d.,]+%?|\d+[-/.]\d+[-/.]\d+.*|yes|no|true|false)$' as is_text, n.v ~ '^(19|20)\d\d$' as is_year,
                   summit_ide_guess_type(v_draft, n.i, v_first + 1) as rest_type,
                   (select bool_and(summit_ide_cell(r.cells[n.i]) ~ '^(19|20)\d\d$') from summit_ide_draft_row r where r.draft_id = v_draft and r.row_num > v_first) as rest_years
              from (select i, summit_ide_cell(v_names[i]) as v from generate_series(1, v_name_count) i) n where n.v is not null) x;
  end if;
  if p_first_row = 'names' or (p_first_row = 'detect' and v_rows > 1
      and (v_for_data = 0 or v_for_names >= v_for_data)) then
    if v_rows = 1 then
      raise exception 'There is only one row. Paste the rows below the names as well, or choose that the first row is data.';
    end if;
    if cardinality(v_names) >= v_count then
      v_name_count := v_count; -- the last names are blank, not missing
    end if;
    perform summit_ide_raise_rows(array(
      select format('%s|Row %1$s has %s cells, but there are only %s names in row %s.', r.row_num, x.n, v_name_count, v_first)
        from summit_ide_draft_row r
        cross join lateral (select max(i) as n from generate_subscripts(r.cells, 1) i where summit_ide_cell(r.cells[i]) is not null) x
       where r.draft_id = v_draft and x.n > v_name_count order by r.row_num limit 11), v_hint);
  else
    v_names := null;
    if p_first_row = 'detect' then
      v_notes := 'The first row looks like data, so the columns have no names yet: change them below. If it does have the names, press Correct the Data and choose "Has the column names".';
    end if;
  end if;
  if v_count > v_max_columns then
    raise exception 'The data has % columns, and at most % are possible.', v_count, v_max_columns;
  end if;
  perform summit_ide_raise_rows(array(
    select format('%s|Row %1$s has only %s of %s cells.', row_num, cardinality(cells), v_count)
      from summit_ide_draft_row where draft_id = v_draft and cardinality(cells) < v_count order by row_num limit 11), v_hint);

  for i in 1 .. v_count loop
    v_type := summit_ide_guess_type(v_draft, i, v_first + case when v_names is null then 0 else 1 end);
    v_name := coalesce(regexp_replace(summit_ide_cell(v_names[i]), '\s+', ' ', 'g'), 'Column ' || i);
    if summit_ide_sql_name(v_name) = 'id' and not ('id' = any (v_taken)) and v_type like '%whole number'
        and (select count(distinct CAST(summit_ide_cell(cells[i]) as bigint)) = count(*) and min(CAST(summit_ide_cell(cells[i]) as bigint)) > 0
               from summit_ide_draft_row where draft_id = v_draft and row_num > v_first) then
      v_type := 'key'; -- other data may refer to these numbers
    elsif summit_ide_sql_name(v_name) in ('id', 'ctid', 'xmin', 'xmax', 'cmin', 'cmax', 'tableoid') then
      v_name := 'Original ' || v_name;
    elsif summit_ide_sql_name(v_name) is null then
      v_name := 'Column ' || i || ' ' || v_name; -- without A to Z; the label still has it
    end if;
    v_name := left(v_name, 100);
    declare
      v_base constant text := v_name;
      v_n int := 2;
    begin
      while summit_ide_sql_name(v_name) = any (v_taken) loop
        v_name := left(v_base, 50) || ' ' || v_n;
        v_n := v_n + 1;
      end loop;
    end;
    v_taken := v_taken || summit_ide_sql_name(v_name);
    v_lines := v_lines || case when v_name ~ '^[A-Za-z0-9_]+$' then v_name else '"' || replace(v_name, '"', '""') || '"' end || ' ' || v_type || E'\n';
  end loop;

  v_lines := rtrim(v_lines, E'\n');
  if v_names is not null then
    delete from summit_ide_draft_row where draft_id = v_draft and row_num = v_first;
  end if;
  if trim(p_replaces) <> '' then
    select * into v_old from summit_ide_draft where CAST(id as text) = p_replaces and guessed_columns = v_lines;
    delete from summit_ide_draft where CAST(id as text) = p_replaces;
  end if;
  update summit_ide_draft
     set columns = coalesce(v_old.columns, v_lines), guessed_columns = v_lines, data_columns = v_count, application_id = summit_ide_draft_application(p_application_id),
         statement = summit_ide_create_table_sql(p_table_name, coalesce(v_old.columns, v_lines), v_count),
         notes = v_notes, data = v_data, first_row = p_first_row,
         data_summary = concat((select concat(count(*), case when count(*) = 1 then ' row' else ' rows' end) from summit_ide_draft_row where draft_id = v_draft),
           ' with ', v_count, case when v_count = 1 then ' cell, ' when v_rows - case when v_names is null then 0 else 1 end = 1 then ' cells, ' else ' cells each, ' end,
           case when v_count > 1 then 'separated by ' || summit_ide_separator_name(v_separator) || '; ' end,
           case when v_names is null then 'the first row is data' else 'the first row has the names' end,
           (select E'\n\n' || string_agg(left(array_to_string(array(select coalesce(regexp_replace(c, '\s+', ' ', 'g'), '') from unnest(cells) c), ' | '), 200), E'\n' order by row_num)
              from (select * from summit_ide_draft_row where draft_id = v_draft order by row_num limit 5) r))
   where id = v_draft;
  delete from summit_ide_draft where created_at < localtimestamp - interval '7 days';
  return CAST(v_draft as text);
end
$fn$;

create or replace function summit_ide_separator_name(p_separator text) returns text
language sql immutable as $fn$
  select case p_separator when E'\t' then 'tabs' when ';' then 'semicolons' when ',' then 'commas' else 'vertical bars' end
$fn$;

-- The application a table is made for; null for a new one.
create or replace function summit_ide_draft_application(p_application_id text) returns bigint
language plpgsql stable as $fn$
declare
  v_id bigint;
begin
  if coalesce(trim(p_application_id), '') = '' then
    return null;
  end if;
  select id into v_id from application where CAST(id as VARCHAR) = trim(p_application_id) and id not in (-1, -20000);
  if v_id is null then
    raise exception 'This application does not exist. Choose another one, or a new application.';
  end if;
  return v_id;
end
$fn$;

-- Inserts the draft's rows into the table just created for it.
create or replace function summit_ide_load_data(p_draft uuid, p_table text, p_columns text, p_data_columns int) returns void
language plpgsql set enable_nestloop = off as $fn$ -- the planner knows nothing about rows this new
declare
  c record;
  v_from text := 'summit_ide_draft_row r';
  v_cell text;
  v_value text; -- the cell as text that the type accepts, whatever it looks like in the data
  v_wrong text;
  v_reason text;
  v_ref_key text;
  v_ref_display text;
  v_problems text[] := '{}';
  v_found text[];
  v_all_valid boolean;
  v_cols text[] := '{}';
  v_values text[] := '{}';
begin
  for c in select p.*, format_type(a.atttypid, a.atttypmod) as stored_type
             from summit_ide_parse_columns(p_table, p_columns, p_data_columns) p
             join pg_attribute a on a.attrelid = to_regclass(quote_ident(p_table)) and a.attname = p.col order by p.position_num loop
    v_cell := format('summit_ide_cell(r.cells[%s])', c.position_num);
    if c.empty_text is not null then
      v_cell := format('nullif(%s, %L)', v_cell, c.empty_text);
    end if;
    v_value := case c.format
      when 'dmy' then format('regexp_replace(%s, ''^(\d{1,2})[./-](\d{1,2})[./-](\d{4}),?(.*)$'', ''\3-\2-\1\4'')', v_cell)
      when 'mdy' then format('regexp_replace(%s, ''^(\d{1,2})[./-](\d{1,2})[./-](\d{4}),?(.*)$'', ''\3-\1-\2\4'')', v_cell)
      when 'comma' then format('case when %1$s ~ ''^[+-]?\d{1,3}(\.\d{3})*(,\d*)?$'' or %1$s ~ ''^[+-]?\d+(,\d*)?$'' then translate(%1$s, '',.'', ''.'') else ''?'' end', v_cell)
      else case when c.kind in ('integer', 'number') -- 1,234.50
                then format('case when %1$s ~ ''^[+-]?\d{1,3}(,\d{3})+(\.\d*)?$'' then replace(%1$s, '','', '''') else %1$s end', v_cell) else v_cell end end;
    case c.kind
      when 'text' then
        v_wrong := case when c.sql_type = 'text' then 'false' else format('length(r.cells[%s]) > %s', c.position_num, substring(c.sql_type from '\d+')) end;
        v_reason := format('is too long, the column takes %s characters', substring(c.sql_type from '\d+'));
      when 'choice' then
        v_wrong := format('not (%s = any (%L::text[]))', v_cell, c.choices);
        v_reason := 'is not one of the choices';
      when 'reference' then
        select quote_ident(a.attname), quote_ident(summit_ide_display_column(c.ref_oid, a.attnum)) into v_ref_key, v_ref_display
          from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0] where i.indrelid = c.ref_oid and i.indisprimary;
        -- By key, or else by the name that forms and reports show for the row.
        -- Each distinct value is looked up once.
        v_from := v_from || format(' left join (select d.v, coalesce(k.k, n.k) as k from (select distinct %5$s as v from summit_ide_draft_row r where r.draft_id = %4$L) d'
          || ' left join (select CAST(%1$s as text) as k from %3$s) k on k.k = d.v'
          || ' left join (select CAST(%2$s as text) as v, min(CAST(%1$s as text)) as k from %3$s group by 1 having count(*) = 1) n on n.v = d.v) m%6$s on m%6$s.v = %5$s',
          v_ref_key, v_ref_display, c.ref_oid::regclass, p_draft, v_cell, c.position_num);
        v_value := format('m%s.k', c.position_num);
        v_wrong := v_value || ' is null';
        v_reason := format('is not the key or the name of exactly one row of %s', c.ref_oid::regclass);
      else
        v_wrong := format('case when %1$s !~ %2$L or summit_clean_input(%3$L, %1$s) is null then true else %4$s end', v_value, summit_ide_value_pattern(c.kind), c.stored_type,
          -- 1.239 as number(10,2) would be rounded
          case when c.kind = 'number' then format('CAST(%s as numeric) <> CAST(%1$s as %s)', v_value, c.stored_type) else 'false' end);
        v_reason := case c.kind when 'integer' then 'is not a whole number (in range)' when 'key' then 'is not a whole number that can be a key'
          when 'number' then case when c.stored_type = 'numeric' then 'is not a number' else format('is not a number that fits %s', replace(c.stored_type, 'numeric', 'number')) end
            || case when c.format = 'comma' then ' written with a decimal comma' else '' end
          when 'date' then case c.format when 'dmy' then 'is not a date written as 31/12/2026' when 'mdy' then 'is not a date written as 12/31/2026'
                           else 'is not a date written as 2026-12-31' end
          when 'timestamp' then format('is not a date and time written as %s 14:30, without a time zone',
                                       case c.format when 'dmy' then '31/12/2026' when 'mdy' then '12/31/2026' else '2026-12-31' end) when 'time' then 'is not a time written as 14:30'
          else 'is not yes or no' end;
    end case;

    execute format('select array(select concat(r.row_num, ''|Row '', r.row_num, '', '', %L, '': "'', left(%s, 60), ''" '', %L, ''.'') from %s where r.draft_id = %L and %2$s is not null and %6$s order by r.row_num limit 11)',
                   c.label, v_cell, v_reason, v_from, p_draft, v_wrong) into v_found;
    v_all_valid := cardinality(v_found) = 0;
    v_problems := v_problems || v_found;
    if c.required and c.default_sql is null then
      execute format('select array(select concat(r.row_num, ''|Row '', r.row_num, '', '', %L, '': is empty, but the column is required.'')'
                  || ' from summit_ide_draft_row r where r.draft_id = %L and %s is null order by r.row_num limit 11)', c.label, p_draft, v_cell) into v_found;
      v_problems := v_problems || v_found;
    end if;
    if c.is_unique and v_all_valid then
      execute format('select array(select concat(max(x.n), ''|Row '', max(x.n), '', '', %L, '': "'', left(min(x.v), 60), ''" is already in row '', min(x.n), '', but the column is unique.'')'
                  || ' from (select r.row_num as n, %s as v from %s where r.draft_id = %L) x where x.v is not null group by CAST(x.v as %s) having count(*) > 1 order by max(x.n) limit 11)',
                  c.label, case when c.kind = 'text' then format('case when %s is not null then r.cells[%s] end', v_cell, c.position_num) else v_value end, v_from, p_draft, c.stored_type) into v_found;
      v_problems := v_problems || v_found;
    end if;

    v_cols := v_cols || quote_ident(c.col);
    -- Text is stored as it is, without a cast that would shorten it.
    v_value := case when c.kind = 'text' then format('case when %s is not null then r.cells[%s] end', v_cell, c.position_num)
                    else format('CAST(%s as %s)', v_value, c.stored_type) end;
    v_values := v_values || case when c.default_sql is null then v_value else format('coalesce(%s, %s)', v_value, c.default_sql) end;
  end loop;
  perform summit_ide_raise_rows(v_problems, 'Nothing was created. Correct the data or the type of the column.');

  execute format('insert into %I (%s) select %s from %s where r.draft_id = %L order by r.row_num',
    p_table, array_to_string(v_cols, ', '), array_to_string(v_values, ', '), v_from, p_draft);
  if 'id' = any (v_cols) then
    execute format('select setval(pg_get_serial_sequence(%L, ''id''), max(id)) from %1$I', p_table);
  end if;
end
$fn$;

---------------------------------------------------------------------------
-- What the pages call
---------------------------------------------------------------------------

-- Review: stores the draft and shows the statement. Create Table: runs it, provided that it is still
-- the one that was shown; otherwise shows the new one. Returns the page to go to.
create or replace function summit_ide_submit_table(p_request text, p_draft text, p_application_id text, p_table_name text, p_columns text) returns text
language plpgsql as $fn$
declare
  d summit_ide_draft;
  v_application bigint := summit_ide_draft_application(p_application_id);
  v_table text;
  v_statement text;
  v_notes text;
  v_label constant text := summit_ide_typed_label(p_table_name);
begin
  if trim(p_draft) <> '' then
    select * into d from summit_ide_draft where CAST(id as text) = p_draft for update;
    if d.id is null and p_request = 'Create Table' then -- Review starts a new one
      raise exception '%', summit_ide_draft_gone();
    end if;
  end if;
  v_table := summit_ide_new_table_name(p_table_name);
  if length(p_columns) > 100000 then
    raise exception 'The description of the columns is too long.';
  end if;
  v_statement := summit_ide_create_table_sql(p_table_name, p_columns, d.data_columns);
  select string_agg(note, E'\n' order by position_num) into v_notes from summit_ide_parse_columns(v_table, p_columns, d.data_columns);
  if p_request = 'Create Table' then -- shown only if it is not created
    v_notes := concat_ws(E'\n', 'Nothing was created yet, because the statement has changed. Check it below, then press Create Table again.', v_notes);
  end if;

  if d.id is null then
    delete from summit_ide_draft where created_at < localtimestamp - interval '7 days';
    insert into summit_ide_draft (id, application_id, table_name, columns, statement, notes)
    values (gen_random_uuid(), v_application, p_table_name, p_columns, v_statement, v_notes) returning * into d;
  elsif p_request <> 'Create Table' or d.statement <> v_statement then
    update summit_ide_draft set application_id = v_application, table_name = p_table_name, columns = p_columns, statement = v_statement, notes = v_notes where id = d.id;
  else
    begin
      execute v_statement;
    exception when others then -- someone else was faster, or a right is missing
      raise exception 'The table could not be created: %.', sqlerrm;
    end;
    if d.data_columns is not null then
      perform summit_ide_load_data(d.id, v_table, p_columns, d.data_columns);
      execute format('analyze %I', v_table);
    end if;
    delete from summit_ide_draft where id = d.id;
    if v_application is null then
      insert into application (id, application_num, name)
      select summit_ide_next_id('application'), greatest(coalesce(max(application_num), 0), 99) + 1, v_label from application returning id into v_application;
    end if;
    return format('/run/-20000/-26000?applicationId=%s&table_name=%s&page_name=%s', v_application,
      summit_ide_url_encode(quote_ident(v_table)), summit_ide_url_encode(v_label));
  end if;
  return '/run/-20000/-31000?draft=' || d.id;
end
$fn$;

create or replace function summit_ide_draft_gone() returns text
language sql immutable as $fn$
  select 'This draft is gone: the table was created already, or the draft is more than a week old. See Tables, or start again.'
$fn$;

-- Up to 10000 rows are counted; above that the database's estimate is good enough.
create or replace function summit_ide_row_count(p_table oid) returns text
language plpgsql stable as $fn$
declare
  v_count bigint;
  v_estimate bigint;
begin
  execute format('select count(*) from (select 1 from %s limit 10001) x', p_table::regclass) into v_count;
  if v_count <= 10000 then
    return CAST(v_count as text);
  end if;
  select CAST(reltuples as bigint) into v_estimate from pg_class where oid = p_table;
  return case when v_estimate > 10000 then 'about ' || v_estimate else 'more than 10000' end;
exception when others then
  return 'unknown'; -- a view that fails must not take the list with it
end
$fn$;

-- The type in the words of the column format; the database's own name for the others.
create or replace function summit_ide_type_words(p_type oid, p_typmod int) returns text
language sql stable as $fn$
  select case when t.typtype = 'e' then 'one of: ' || (select string_agg(e.enumlabel, ', ' order by e.enumsortorder) from pg_enum e where e.enumtypid = t.oid)
              else case t.typname when 'varchar' then 'text' || case when p_typmod > 4 then format('(%s)', p_typmod - 4) else '' end when 'text' then 'long text'
                     when 'int4' then 'whole number' when 'int8' then 'big whole number' when 'numeric' then replace(format_type(p_type, p_typmod), 'numeric', 'number')
                     when 'bool' then 'yes/no' when 'timestamp' then 'date and time' else format_type(p_type, p_typmod) end end
    from pg_type t where t.oid = p_type
$fn$;

-- The statement that adds a column to a table, or an exception that says why not.
create or replace function summit_ide_add_column_sql(p_table text, p_column text) returns text
language plpgsql stable as $fn$
declare
  t record;
  c record;
  v_has_rows boolean;
begin
  select x.table_key, x.table_name, k.relkind, pg_has_role(k.relowner, 'USAGE') as is_owner, x.table_oid into t
    from summit_ide_tables() x join pg_class k on k.oid = x.table_oid where CAST(x.table_oid as text) = p_table;
  if t.table_oid is null then
    raise exception 'This table does not exist (any more).';
  elsif t.relkind not in ('r', 'p') then
    raise exception '"%" is not a table but a view or a foreign table, so columns cannot be added.', t.table_key;
  elsif not t.is_owner then
    raise exception 'The database user "%" does not own the table "%", so it cannot add columns.', current_user, t.table_key;
  elsif coalesce(trim(p_column), '') = '' then
    raise exception 'Describe the new column first, for example: price number(10,2)';
  elsif trim(p_column) ~ '[\r\n]' then
    raise exception 'Add one column at a time.';
  end if;
  select * into c from summit_ide_parse_columns(t.table_name, p_column, null);
  if exists (select 1 from pg_attribute a where a.attrelid = t.table_oid and a.attname = c.col and not a.attisdropped) then
    raise exception 'The table already has a column "%".', c.col;
  end if;
  execute format('select exists (select 1 from %s)', t.table_key) into v_has_rows;
  if v_has_rows and c.required and c.default_sql is null then
    raise exception 'The table already has rows, which would have no value in a required column. Give it a default, or leave out "required".';
  elsif v_has_rows and c.is_unique and c.default_sql is not null then
    raise exception 'The table already has rows, which would all get the same value in a unique column. Leave out the default.';
  end if;
  return concat(case when c.kind = 'choice' then summit_ide_choice_sql(t.table_name, c.col, c.choices) end,
    'alter table ', t.table_key, ' add column ', summit_ide_column_sql(t.table_name, c.col, c.kind, c.sql_type, c.ref_oid, c.required, c.is_unique, c.default_sql), ';',
    summit_ide_label_sql(t.table_key, c.col, c.label));
end
$fn$;

-- The same to show on the page: null instead of an exception. What is wrong was said on submit.
create or replace function summit_ide_add_column_preview(p_table text, p_column text) returns text
language plpgsql stable as $fn$
begin
  return summit_ide_add_column_sql(p_table, p_column);
exception when raise_exception then
  return null;
end
$fn$;

-- Review only checks. Add Column runs the statement if it is the one that was shown (p_shown is
-- the column text it was shown for). Returns the page to go to.
create or replace function summit_ide_submit_column(p_request text, p_table text, p_column text, p_shown text) returns text
language plpgsql as $fn$
declare
  v_statement constant text := summit_ide_add_column_sql(p_table, p_column);
begin
  if p_request = 'Add Column' and p_column = p_shown then
    begin
      execute v_statement;
    exception when others then
      raise exception 'The column could not be added: %.', sqlerrm;
    end;
    return '/run/-20000/-31300?table=' || p_table;
  end if;
  return format('/run/-20000/-31300?table=%s&column=%s', p_table, summit_ide_url_encode(p_column));
end
$fn$;

create or replace function summit_ide_table_list() returns table (table_oid bigint, table_name text, kind text, column_count bigint, row_count text, key_column text)
language plpgsql stable as $fn$
begin
  return query
    select CAST(t.table_oid as bigint), t.table_key, case when c.relkind in ('v', 'm') then 'View' else 'Table' end,
           (select count(*) from pg_attribute a where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped), summit_ide_row_count(c.oid),
           (select a.attname::text from pg_attribute a where a.attrelid = c.oid and a.attnum = t.pk_attnum)
      from summit_ide_tables() t join pg_class c on c.oid = t.table_oid;
end
$fn$;

create or replace function summit_ide_table_columns(p_table numeric)
returns table (column_num int, column_name text, type_words text, is_required text, default_value text, refers_to text, description text)
language plpgsql stable as $fn$
begin
  return query
    select CAST(a.attnum as int), a.attname::text, summit_ide_type_words(a.atttypid, a.atttypmod), case when a.attnotnull then 'Yes' end,
           case when a.attidentity <> '' then 'generated' else pg_get_expr(d.adbin, d.adrelid) end,
           (select string_agg(k.confrelid::regclass::text, ', ') from pg_constraint k where k.conrelid = a.attrelid and k.contype = 'f' and k.conkey = array[a.attnum]),
           regexp_replace(col_description(a.attrelid, a.attnum), '^Label: ', '')
      from summit_ide_tables() t
      join pg_attribute a on a.attrelid = t.table_oid and a.attnum > 0 and not a.attisdropped
      left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
     where CAST(t.table_oid as bigint) = p_table;
end
$fn$;

---------------------------------------------------------------------------
-- The pages: remove their previous rows, children first
---------------------------------------------------------------------------

delete from navigation_entry where id between -31399 and -31000;
delete from page_breadcrumb where id between -31399 and -31000;
delete from field_conditional where id between -31399 and -31000;
delete from page_processing_conditional where id between -31399 and -31000;
delete from conditional where id between -31399 and -31000;
delete from page_processing_source_select where id between -31399 and -31000;
delete from page_processing_source where id between -31399 and -31000;
delete from page_processing where id between -31399 and -31000;
delete from field_label where id between -31399 and -31000;
delete from label where id between -31399 and -31000;
delete from field_source where id between -31399 and -31000;
delete from region_field where id between -31399 and -31000;
delete from field where id between -31399 and -31000;
delete from region_source where id between -31399 and -31000;
delete from source where id between -31399 and -31000;
delete from page_region where id between -31399 and -31000;
delete from region where id between -31399 and -31000;
delete from application_page where id between -31399 and -31000;
delete from page where id between -31399 and -31000;

-- Not deleted first: pages of other applications may use them.
insert into template (id, parent_id, description, class_name, source) values
  (-31000, null, 'IDE - Text shown as it is', 'org.awiki.kamikaze.summit.dto.render.FieldDto',
   '<div class="field">##__LABEL-LEFT__##<pre class="summit-code" id="##__ID__##">##__DATA__##</pre></div>'),
  (-31001, null, 'IDE - HTML from the field source', 'org.awiki.kamikaze.summit.dto.render.FieldDto',
   '<div class="field">##__LABEL-LEFT__##<div class="summit-field-html" id="##__ID__##">##__DATA__##</div></div>'),
  (-31004, null, 'IDE - Warning, if there is any text', 'org.awiki.kamikaze.summit.dto.render.FieldDto',
   '<div class="field"><div class="summit-warning" id="##__ID__##">##__DATA__##</div></div>'),
  (-31002, null, 'IDE - Column descriptions', 'org.awiki.kamikaze.summit.dto.render.FieldDto',
   '<div class="field">##__LABEL-LEFT__##<textarea class="summit-code" name="##__NAME__##" id="##__ID__##" rows="12" cols="80"##__ATTRIBUTES__## spellcheck="false" placeholder="name text required&#10;price number(10,2)&#10;ordered on date default today&#10;status one of: new, paid, shipped">
##__DATA__##</textarea>##__FIELD-ERROR__####__HELP__##</div>'),
  (-31003, null, 'IDE - Spreadsheet data', 'org.awiki.kamikaze.summit.dto.render.FieldDto',
   '<div class="field">##__LABEL-LEFT__##<textarea class="summit-code" name="##__NAME__##" id="##__ID__##" rows="14" cols="80"##__ATTRIBUTES__## spellcheck="false" wrap="off" placeholder="Copy the cells in your spreadsheet, with their column names, and paste them here">
##__DATA__##</textarea>##__FIELD-ERROR__####__HELP__##</div>')
on conflict (id) do update set description = excluded.description, class_name = excluded.class_name, source = excluded.source;

insert into page (id, template_id, "name") values
  (-31000, -100, 'Create Table'),
  (-31100, -100, 'Create Table from a Spreadsheet'),
  (-31200, -100, 'Tables'),
  (-31300, -100, 'Table');

insert into application_page (id, application_id, page_id, page_num) values
  (-31000, -20000, -31000, 31),
  (-31100, -20000, -31100, 32),
  (-31200, -20000, -31200, 30),
  (-31300, -20000, -31300, 33);

insert into navigation_entry (id, application_id, navigation_num, label, page_id)
values (-31200, -20000, 20, 'Tables', -31200);

insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  (-31000, -31000, -31200, 'select ''New table'''),
  (-31100, -31100, -31200, 'select ''From a spreadsheet'''),
  (-31200, -31200, null,   'select ''Tables'''),
  (-31300, -31300, -31200, 'select coalesce((select table_key from summit_ide_tables() where CAST(table_oid as VARCHAR) = :table), ''Table not found'')');

---------------------------------------------------------------------------
-- Page -31000: describe the columns, review the statement, create the table.
-- Without a draft it is an empty form; Review stores one and comes back with it.
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-31000, -103, 'Create Table', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-31000, -31000, -31000, 1);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-31000, -60,    'draft',            'static',     'TEXT',     null),
  (-31001, -60,    'result',           'static',     'TEXT',     null),    -- receives the page to go to
  (-31002, -61,    'table_name',       'static',     'TEXT',     null),
  (-31003, -63,    'applicationId',    'dml_select', 'DROPDOWN', null),
  (-31004, -31002, 'columns',          'static',     'TEXT',     null),
  (-31005, -31001, 'help',             'static',     'TEXT',     'static'),
  (-31006, -31000, 'data_summary',     'static',     'TEXT',     null),
  (-31007, -31000, 'statement',        'static',     'TEXT',     null),
  (-31008, -80,    'Review',           'static',     'SUBMIT',   null),
  (-31009, -80,    'Create Table',     'static',     'SUBMIT',   null),
  (-31010, -81,    'From a Spreadsheet', 'static',   'SUBMIT',   'static'),
  (-31011, -81,    'Correct the Data', 'static',     'SUBMIT',   'static'),
  (-31012, -81,    'Cancel',           'static',     'SUBMIT',   'static'),
  (-31013, -31004, 'notes',            'static',     'TEXT',     null);

insert into region_field (id, region_id, field_id, field_num)
select id, -31000, id, case when id = -31013 then 0 else -31000 - id + 1 end from field where id between -31013 and -31000;

insert into label (id, template_id, label_type_code, text, notes) values
  (-31002, -1000, 'LEFT_MAND', 'Table Name',  'Any name: "Customer Orders" becomes the table customer_orders'),
  (-31003, -1000, 'LEFT_OPT',  'Application', 'The application that gets the pages for this table'),
  (-31004, -1000, 'LEFT_MAND', 'Columns',     'One per line: a name, then its type'),
  (-31005, -1000, 'LEFT_OPT',  'Types',       'What can follow a column name'),
  (-31006, -1000, 'LEFT_OPT',  'Data',        'What was read, and its first rows'),
  (-31007, -1000, 'LEFT_OPT',  'Statement',   'What Create Table is going to run');

insert into field_label (id, field_id, label_id)
select id, id, id from label where id between -31007 and -31002;

insert into source (id, "source") values
  (-31003, 'select k, v from (select 0 as n, '''' as k, ''New application, named after the table'' as v union all select 1, CAST(id as VARCHAR), concat(application_num, '' - '', name) from application where id not in (-1, -20000)) o order by n, v'),
  (-31005, $html$<details class="summit-help"><summary>Types and examples</summary><table>
<tr><td><code>"Phone number" text</code></td><td>a name in quotes; without them, <code>Phone number</code> is a column phone for a number</td></tr>
<tr><td><code>name</code> or <code>name text</code></td><td>a line of text, up to 255 characters; <code>text(20)</code> for another limit</td></tr>
<tr><td><code>notes long text</code></td><td>several lines, no limit</td></tr>
<tr><td><code>quantity whole number</code></td><td>also <code>big whole number</code></td></tr>
<tr><td><code>price number(10,2)</code></td><td>up to 10 digits, 2 of them decimals; <code>number</code> without a limit; <code>money</code> is <code>number(12,2)</code></td></tr>
<tr><td><code>ordered on date</code></td><td>also <code>date and time</code> and <code>time</code></td></tr>
<tr><td><code>active yes/no</code></td><td></td></tr>
<tr><td><code>status one of: new, paid, shipped</code></td><td>a dropdown with these choices</td></tr>
<tr><td><code>customer -&gt; customer</code></td><td>a row of the table customer</td></tr>
</table><p>After the type: <code>required</code>, <code>unique</code>, <code>default 0</code>, or <code>default today</code> and <code>default now</code> for dates and times.
A generated key <code>id</code> is always added.</p>
<p>For data from a spreadsheet, line 1 is the first column of the data, and so on. Also possible there: <code>skip</code> to leave the column out, <code>date dd/mm/yyyy</code>,
<code>date mm/dd/yyyy</code>, <code>date and time dd/mm/yyyy</code> and <code>number decimal comma</code> for how it is written, <code>empty: N/A</code> after the type
for what stands in empty cells, and <code>key</code> to use the column as the <code>id</code>.</p></details>
<script type="text/javascript">if(!document.getElementById('-31000').value) { document.querySelector('.summit-help').open = true; }</script>$html$),
  (-31010, 'location.href=''##__CONTEXTPATH__##/run/-20000/-31100?applicationId='' + document.getElementById(''-31003'').value;'),
  (-31011, 'location.href=''##__CONTEXTPATH__##/run/-20000/-31100?draft='' + document.getElementById(''-31000'').value;'),
  (-31012, 'location.href=''##__CONTEXTPATH__##/run/-20000/-31200'';');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-31003, -31003, -31003, 'N'),
  (-31005, -31005, -31005, 'Y'),
  (-31010, -31010, -31010, 'Y'),
  (-31011, -31011, -31011, 'Y'),
  (-31012, -31012, -31012, 'Y');

insert into source (id, "source") values
  (-31020, 'select 1 where length(:data_summary) > 0'),
  (-31021, 'select 1 where length(:statement) > 0'),
  (-31022, 'select 1 where length(:notes) > 0'),
  (-31030, 'select CAST(d.id as VARCHAR), d.table_name, CAST(d.application_id as VARCHAR), d.columns, d.data_summary, d.statement, case when d.id is null and length(:draft) > 0 then summit_ide_draft_gone() else d.notes end from (select 1) one left join summit_ide_draft d on CAST(d.id as VARCHAR) = :draft'),
  (-31031, 'select summit_ide_submit_table(:REQUEST, :draft, :applicationId, :table_name, :columns)'),
  (-31032, 'select CAST(:result as VARCHAR)'),
  (-31033, 'select 1'),
  (-31040, 'select ''true'' where :REQUEST in (''Review'', ''Create Table'')'),
  (-31041, 'select ''true'' where :REQUEST = ''Review'''),
  (-31042, 'select ''true'' where :REQUEST = ''Create Table'' and not exists (select 1 from summit_ide_draft where CAST(id as VARCHAR) = :draft)');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-31020, -31020, 'dml_selcel', 'EXISTS'),
  (-31021, -31021, 'dml_selcel', 'EXISTS'),
  (-31022, -31022, 'dml_selcel', 'EXISTS'),
  (-31023, -31020, 'dml_selcel', 'NOTEXISTS'),
  (-31040, -31040, 'dml_selcel', 'TEXT_TRUE'),
  (-31041, -31041, 'dml_selcel', 'TEXT_TRUE'),
  (-31042, -31042, 'dml_selcel', 'TEXT_TRUE');

insert into field_conditional (id, field_id, conditional_id) values
  (-31006, -31006, -31020),
  (-31007, -31007, -31021),
  (-31009, -31009, -31021),
  (-31010, -31010, -31023),
  (-31011, -31011, -31020),
  (-31013, -31013, -31022);

-- The first POST1 does the work; the others only say what it did. The draft is gone
-- if the table was created; otherwise its notes say why not.
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-31030, -31000, 'RENDER_PG1', 1, null),
  (-31031, -31000, 'POST1',      1, null),
  (-31032, -31000, 'POST1',      2, 'Check the statement below, then create the table.'),
  (-31033, -31000, 'POST1',      3, 'Table created. Now choose the pages for it.'),
  (-31035, -31000, 'BRANCH1',    4, null);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-31030, -31030, -31030, 'dml_selrow'),
  (-31031, -31031, -31031, 'dml_selcel'),
  (-31032, -31032, -31033, 'dml_selcel'),
  (-31033, -31033, -31033, 'dml_selcel'),
  (-31035, -31035, -31032, 'dml_selcel');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-31030, -31030, 0, 'draft'),
  (-31031, -31030, 1, 'table_name'),
  (-31032, -31030, 2, 'applicationId'),
  (-31033, -31030, 3, 'columns'),
  (-31034, -31030, 4, 'data_summary'),
  (-31035, -31030, 5, 'statement'),
  (-31037, -31030, 6, 'notes'),
  (-31036, -31031, 0, 'result');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-31031, -31031, -31040),
  (-31032, -31032, -31041),
  (-31033, -31033, -31042),
  (-31035, -31035, -31040);

---------------------------------------------------------------------------
-- Page -31100: paste or choose the data. Continue makes a draft of it.
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-31100, -103, 'Create Table from a Spreadsheet', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-31100, -31100, -31100, 1);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-31100, -60,    'draft',         'static',     'TEXT',     null),    -- the one to correct; receives the new one
  (-31101, -61,    'table_name',    'static',     'TEXT',     null),
  (-31102, -63,    'applicationId', 'dml_select', 'DROPDOWN', null),
  (-31103, -31001, 'file',          'static',     'TEXT',     'static'),
  (-31104, -31003, 'data',          'static',     'TEXT',     null),
  (-31105, -63,    'first_row',     'dml_select', 'DROPDOWN', null),
  (-31106, -80,    'Continue',      'static',     'SUBMIT',   null),
  (-31107, -81,    'Cancel',        'static',     'SUBMIT',   'static');

insert into region_field (id, region_id, field_id, field_num)
select id, -31100, id, -31100 - id + 1 from field where id between -31107 and -31100;

insert into label (id, template_id, label_type_code, text, notes) values
  (-31101, -1000, 'LEFT_MAND', 'Table Name',  'Any name: "Customer Orders" becomes the table customer_orders'),
  (-31102, -1000, 'LEFT_OPT',  'Application', 'The application that gets the pages for this table'),
  (-31103, -1000, 'LEFT_OPT',  'File',        'Fills in the data below'),
  (-31104, -1000, 'LEFT_MAND', 'Data',        'Cells copied from a spreadsheet, or CSV text'),
  (-31105, -1000, 'LEFT_OPT',  'First Row',   'Does the first row have the names of the columns?');

insert into field_label (id, field_id, label_id)
select id, id, id from label where id between -31105 and -31101;

-- The file is read in the browser. Files that are not UTF-8 are most likely from Excel on Windows.
insert into source (id, "source") values
  (-31103, $html$<input type="file" accept=".csv,.tsv,.tab,.txt" aria-label="File with the data" />
<span class="summit-field-note">CSV or tab-separated, up to 1,000,000 characters and 10,000 rows. Save an Excel file as CSV first, or copy its cells and paste them below.</span>
<script type="text/javascript">
$(function() { // the fields below come later in the page
  var file = document.getElementById('-31103').querySelector('input');
  var data = document.getElementById('-31104');
  var name = document.getElementById('-31101');
  var MAX = 1000000;
  file.addEventListener('change', function() {
    var chosen = file.files[0];
    if(!chosen) { return; }
    var refuse = function(reason) { file.value = ''; alert(reason); };
    if(chosen.size > 4 * MAX) { return refuse('This file is too large: at most 1,000,000 characters are possible.'); }
    chosen.arrayBuffer().then(function(buffer) {
      var bytes = new Uint8Array(buffer), text;
      if((bytes[0] === 0x50 && bytes[1] === 0x4B) || (bytes[0] === 0xD0 && bytes[1] === 0xCF)) { return refuse('This is a spreadsheet file. Open it in your spreadsheet program and save it as CSV, or copy the cells and paste them.'); }
      if(bytes[0] === 0xFF && bytes[1] === 0xFE) { text = new TextDecoder('utf-16le').decode(buffer); }
      else {
        try { text = new TextDecoder('utf-8', { fatal: true }).decode(buffer); }
        catch(e) { text = new TextDecoder('windows-1252').decode(buffer); }
      }
      data.value = text;
      if(!name.value) { name.value = chosen.name.replace(/\.[^.]*$/, ''); }
    });
  });
  data.form.addEventListener('submit', function(event) {
    if(data.value.length > MAX) {
      event.preventDefault();
      alert('This is too much data: ' + data.value.length.toLocaleString('en') + ' characters, and at most 1,000,000 are possible. Create the table from the first rows and load the rest with a database tool.');
    }
  });
});
</script>$html$),
  (-31105, 'select k, v from (values (1, ''detect'', ''Find out''), (2, ''names'', ''Has the column names''), (3, ''data'', ''Is data already'')) o(n, k, v) order by n'),
  (-31107, 'location.href=''##__CONTEXTPATH__##/run/-20000/-31200'';'),
  (-31130, 'select summit_ide_draft_from_data(:applicationId, :table_name, :data, :first_row, :draft)'),
  (-31131, '/run/-20000/-31000?draft=:draft'),
  (-31132, 'select table_name, CAST(application_id as VARCHAR), data, first_row from summit_ide_draft where CAST(id as VARCHAR) = :draft'),
  (-31140, 'select ''true'' where :REQUEST = ''Continue''');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-31102, -31102, -31003, 'N'),
  (-31103, -31103, -31103, 'Y'),
  (-31105, -31105, -31105, 'N'),
  (-31107, -31107, -31107, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-31140, -31140, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-31130, -31100, 'POST1',   1, 'Check the names and types of the columns and press Review if you change them. Then create the table with its data.'),
  (-31131, -31100, 'BRANCH1', 2, null),
  (-31132, -31100, 'RENDER_PG1', 1, null);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-31130, -31130, -31130, 'dml_selcel'),
  (-31131, -31131, -31131, 'static'),
  (-31132, -31132, -31132, 'dml_selrow');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-31130, -31130, 0, 'draft'),
  (-31131, -31132, 0, 'table_name'),
  (-31132, -31132, 1, 'applicationId'),
  (-31133, -31132, 2, 'data'),
  (-31134, -31132, 3, 'first_row');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-31130, -31130, -31140),
  (-31131, -31131, -31140);

---------------------------------------------------------------------------
-- Page -31200: the tables
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-31200, -200, 'Tables', 'body1', 'Report', 'dml_report');

insert into page_region (id, page_id, region_id, region_num)
values (-31200, -31200, -31200, 1);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-31200, -50, 'tables-sprt-link',   'static', 'TEXT',   'static'),
  (-31201, -81, 'Create Table',       'static', 'SUBMIT', 'static'),
  (-31202, -81, 'From a Spreadsheet', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num)
select id, -31200, id, -31200 - id + 1 from field where id between -31202 and -31200;

insert into source (id, "source") values
  (-31200, '##__CONTEXTPATH__##/run/-20000/-31300?table='),
  (-31201, 'location.href=''##__CONTEXTPATH__##/run/-20000/-31000'';'),
  (-31202, 'location.href=''##__CONTEXTPATH__##/run/-20000/-31100'';'),
  (-31210, 'select table_oid as _id, table_name as "Table", kind as "Kind", column_count as "Columns", row_count as "Rows", key_column as "Key" from summit_ide_table_list() x order by table_name, table_oid');

insert into field_source (id, field_id, source_id, flag_default_value)
select id, id, id, 'Y' from field where id between -31202 and -31200;

insert into region_source (id, region_id, source_id)
values (-31200, -31200, -31210);

---------------------------------------------------------------------------
-- Page -31300: the columns of one table (table=<oid>), and a form to add one.
-- column holds the description under review, shown the one its statement was shown for.
---------------------------------------------------------------------------

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code) values
  (-31300, -200, 'Columns',      'body1', 'Report', 'dml_report'),
  (-31310, -103, 'Add a Column', 'body1', 'Form',   'static');

insert into page_region (id, page_id, region_id, region_num) values
  (-31300, -31300, -31300, 1),
  (-31310, -31300, -31310, 2);

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-31300, -60,    'table',                  'static', 'NUMBER', null),
  (-31301, -60,    'table_key',              'static', 'TEXT',   null),
  (-31302, -81,    'Create Report and Form', 'static', 'SUBMIT', 'static'),
  (-31310, -60,    'table',                  'static', 'NUMBER', null),
  (-31311, -60,    'shown',                  'static', 'TEXT',   null),
  (-31312, -60,    'result',                 'static', 'TEXT',   null),
  (-31313, -61,    'column',                 'static', 'TEXT',   null),
  (-31314, -31000, 'statement',              'static', 'TEXT',   null),
  (-31315, -80,    'Review',                 'static', 'SUBMIT', null),
  (-31316, -80,    'Add Column',             'static', 'SUBMIT', null);

insert into region_field (id, region_id, field_id, field_num)
select id, case when id > -31310 then -31300 else -31310 end, id, -31300 - id + 1 from field where id between -31316 and -31300;

insert into label (id, template_id, label_type_code, text, notes) values
  (-31313, -1000, 'LEFT_MAND', 'Column',    'A name and a type as on Create Table, for example: price number(10,2) default 0'),
  (-31314, -1000, 'LEFT_OPT',  'Statement', 'What Add Column is going to run');

insert into field_label (id, field_id, label_id) values
  (-31313, -31313, -31313),
  (-31314, -31314, -31314);

insert into source (id, "source") values
  (-31300, 'select column_name as "Column", type_words as "Type", is_required as "Required", default_value as "Default", refers_to as "Refers To", description as "Label or Comment" from summit_ide_table_columns(:table) x order by column_num'),
  (-31302, 'location.href=''##__CONTEXTPATH__##/run/-20000/-26000?table_name='' + encodeURIComponent(document.getElementById(''-31301'').value);'),
  (-31320, 'select 1 where length(:statement) > 0'),
  (-31321, 'select 1 where length(:table_key) > 0'),
  (-31330, 'select x.table_key, x.stmt, case when x.stmt is not null then CAST(:column as VARCHAR) end from (select (select table_key from summit_ide_tables() where CAST(table_oid as VARCHAR) = :table) as table_key, summit_ide_add_column_preview(:table, :column) as stmt) x'),
  (-31331, 'select summit_ide_submit_column(:REQUEST, :table, :column, :shown)'),
  (-31332, 'select CAST(:result as VARCHAR)'),
  (-31340, 'select ''true'' where :REQUEST in (''Review'', ''Add Column'')'),
  (-31341, 'select ''true'' where :REQUEST = ''Add Column'' and :column = :shown'),
  (-31342, 'select ''true'' where :REQUEST = ''Review'' or (:REQUEST = ''Add Column'' and :column <> :shown)');

insert into region_source (id, region_id, source_id)
values (-31300, -31300, -31300);

insert into field_source (id, field_id, source_id, flag_default_value)
values (-31302, -31302, -31302, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-31320, -31320, 'dml_selcel', 'EXISTS'),
  (-31321, -31321, 'dml_selcel', 'EXISTS'),
  (-31340, -31340, 'dml_selcel', 'TEXT_TRUE'),
  (-31341, -31341, 'dml_selcel', 'TEXT_TRUE'),
  (-31342, -31342, 'dml_selcel', 'TEXT_TRUE');

insert into field_conditional (id, field_id, conditional_id) values
  (-31302, -31302, -31321),
  (-31314, -31314, -31320),
  (-31316, -31316, -31320);

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-31330, -31300, 'RENDER_PG1', 1, null),
  (-31331, -31300, 'POST1',      1, null),
  (-31332, -31300, 'POST1',      2, 'Column added. Pages that exist already do not show it yet: add a field and extend their queries, or create new pages.'),
  (-31333, -31300, 'POST1',      3, 'Check the statement below, then press Add Column.'),
  (-31334, -31300, 'BRANCH1',    4, null);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-31330, -31330, -31330, 'dml_selrow'),
  (-31331, -31331, -31331, 'dml_selcel'),
  (-31332, -31332, -31033, 'dml_selcel'),
  (-31333, -31333, -31033, 'dml_selcel'),
  (-31334, -31334, -31332, 'dml_selcel');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-31330, -31330, 0, 'table_key'),
  (-31331, -31330, 1, 'statement'),
  (-31332, -31330, 2, 'shown'),
  (-31333, -31331, 0, 'result');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-31331, -31331, -31340),
  (-31332, -31332, -31341),
  (-31333, -31333, -31342),
  (-31334, -31334, -31340);

COMMIT;
