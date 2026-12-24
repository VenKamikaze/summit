/* Summit IDE (application -20000) - Page 8, part 4: validation form.
 *
 * /run/-20000/-28200?pageParams=id:0,pageId:<pageId>   (create)
 * /run/-20000/-28200?pageParams=id:<validationId>      (edit)
 *
 * Needs summitdev-20261224-ide-p8-1-functions.sql.
 */

START TRANSACTION;

create or replace function summit_ide_validation(p_id text)
returns table (id bigint, page_id bigint, name text, validation_num bigint, validation_type_code text, field_name text, source text,
  error_message text, buttons text, condition_type text, condition_source text)
language sql stable as $fn$
  select v.id, v.page_id, v.name, v.validation_num, v.validation_type_code, coalesce(v.field_name, ''), s.source, v.error_message, cp.buttons, cp.type, cp.sql
    from validation v
    left join source s on s.id = v.source_id
    left join lateral (select * from validation_conditional x where x.validation_id = v.id order by x.id limit 1) vc on true
    left join conditional c on c.id = vc.conditional_id
    left join source cs on cs.id = c.source_id
    cross join lateral summit_ide_condition_parts(c.conditional_type_code, cs.source) cp
   where v.id::text = p_id
$fn$;

-- Creates or updates a validation. Returns its id.
create or replace function summit_ide_save_validation(p_request text, p_id text, p_page_id text, p_name text, p_num text, p_type text,
  p_field text, p_source text, p_message text, p_buttons text, p_condition_type text, p_condition_sql text)
returns text language plpgsql as $fn$
declare
  v_check boolean := p_request <> 'Save without checking';
  v_page bigint := p_page_id::bigint;
  v_num bigint := summit_ide_whole_number('Order', p_num);
  v_field text := nullif(trim(p_field), '');
  v_message text := nullif(trim(p_message), '');
  v_name text := nullif(trim(p_name), '');
  -- A single-value query fails on more than one row, which EXISTS should not care about.
  v_source_type text := case p_type when 'NOT_NULL' then null when 'TEXT_TRUE' then 'dml_selcel' else 'dml_selrow' end;
  v_condition record;
  v_id bigint;
  v_link bigint;
  v_old bigint;
  v_source bigint;
  v_new bigint;
  shown record;
begin
  select * into shown from summit_ide_validation(p_id);
  if p_type = 'NOT_NULL' then
    if v_field is null then
      raise exception 'Field is required: choose the field that must be filled in.';
    end if;
    if trim(coalesce(p_source, '')) <> '' then
      raise exception 'Query: "The field is filled in" does not use a query. Clear it, or choose another check.';
    end if;
    v_message := coalesce(v_message, (select coalesce(max(l.text), v_field) from page_region pr join region_field rf on rf.region_id = pr.region_id
      join field f on f.id = rf.field_id join field_label fl on fl.field_id = f.id join label l on l.id = fl.label_id
      where pr.page_id = v_page and f.name = v_field) || ' is required.');
  else
    if trim(coalesce(p_source, '')) = '' then
      raise exception 'Query is required for this check.';
    end if;
    if v_check then
      perform summit_ide_assert_sql('Query', p_source, v_source_type);
      perform summit_ide_assert_binds(v_page, 'Query', p_source);
    end if;
  end if;
  if v_message is null then
    raise exception 'Error message is required.';
  end if;
  if v_check then
    perform summit_ide_assert_binds(v_page, 'Condition query', p_condition_sql);
  end if;
  v_condition := summit_ide_checked_condition(v_page, v_check, p_buttons, p_condition_type, p_condition_sql);

  if shown.id is not null and summit_ide_same(shown.name, p_name) and shown.validation_num is not distinct from v_num and shown.validation_type_code = p_type
     and summit_ide_same(shown.field_name, p_field) and summit_ide_same(shown.source, p_source) and summit_ide_same(shown.error_message, p_message)
     and summit_ide_same(shown.buttons, p_buttons) and shown.condition_type = p_condition_type and summit_ide_same(shown.condition_source, p_condition_sql) then
    return p_id;
  end if;
  if v_num is null then
    select coalesce(max(validation_num), 0) + 1 into v_num from validation where page_id = v_page and id::text <> p_id;
  end if;
  v_name := left(coalesce(v_name, case when p_type = 'NOT_NULL' then v_field || ' is filled in' else v_message end), 200);

  select id, source_id into v_id, v_old from validation where id::text = p_id;
  v_source := case when p_type <> 'NOT_NULL' then summit_ide_put_source(v_old, p_source) end;
  if v_id is null then
    v_id := summit_ide_next_id('validation');
    insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message, source_id, source_type_code)
    values (v_id, v_page, v_name, v_num, p_type, v_field, v_message, v_source, v_source_type);
  else
    update validation set name = v_name, validation_num = v_num, validation_type_code = p_type, field_name = v_field, error_message = v_message,
           source_id = v_source, source_type_code = v_source_type
     where id = v_id;
  end if;
  perform summit_ide_drop_source(v_old);

  if shown.id is not null and summit_ide_split(shown.buttons) = summit_ide_split(p_buttons) and shown.condition_type = p_condition_type
     and summit_ide_same(shown.condition_source, p_condition_sql) then
    return v_id::text;
  end if;
  v_old := null;
  select id, conditional_id into v_link, v_old from validation_conditional where validation_id = v_id order by id limit 1;
  if v_condition.type is null then
    delete from validation_conditional where id = v_link;
  else
    v_new := summit_ide_put_conditional(v_old, v_condition.type, v_condition.sql);
    if v_link is null then
      insert into validation_conditional (id, validation_id, conditional_id) values (summit_ide_next_id('validation_conditional'), v_id, v_new);
    else
      update validation_conditional set conditional_id = v_new where id = v_link;
    end if;
  end if;
  perform summit_ide_drop_conditional(v_old);
  return v_id::text;
end
$fn$;

create or replace function summit_ide_delete_validation(p_id text) returns void
language plpgsql as $fn$
declare
  v_id bigint;
  v_source bigint;
  v_conditionals bigint[];
begin
  select id into v_id from validation where id::text = p_id;
  with gone as (delete from validation_conditional where validation_id = v_id returning conditional_id) select array_agg(conditional_id) into v_conditionals from gone;
  delete from validation where id = v_id returning source_id into v_source;
  perform summit_ide_drop_source(v_source);
  perform summit_ide_drop_conditional(c) from unnest(v_conditionals) c;
end
$fn$;

---------------------------------------------------------------------------
-- Metadata: ids -28299..-28200
---------------------------------------------------------------------------

delete from validation_conditional where id between -28299 and -28200;
delete from validation where id between -28299 and -28200;
delete from page_processing_conditional where id between -28299 and -28200;
delete from page_processing_source_select where id between -28299 and -28200;
delete from page_processing_source where id between -28299 and -28200;
delete from page_processing where id between -28299 and -28200;
delete from field_conditional where id between -28299 and -28200;
delete from conditional where id between -28299 and -28200;
delete from field_label where id between -28299 and -28200;
delete from label where id between -28299 and -28200;
delete from field_source where id between -28299 and -28200;
delete from region_field where id between -28299 and -28200;
delete from field where id between -28299 and -28200;
delete from region_source where id between -28299 and -28200;
delete from page_region where id between -28299 and -28200;
delete from region where id between -28299 and -28200;
delete from source where id between -28299 and -28200;
delete from application_page where id between -28299 and -28200;
delete from page where id between -28299 and -28200;

-- Page -28200: Validation
insert into page (id, template_id, name) values
  (-28200, -100, 'Validation');
insert into application_page (id, application_id, page_id, page_num) values
  (-28200, -20000, -28200, 22);
insert into source (id, source) values
  (-28200, 'select ''NOT_NULL'', ''The field is filled in'' union all select ''NOTEXISTS'', ''The query finds no row'' union all select ''EXISTS'', ''The query finds a row'' union all select ''TEXT_TRUE'', ''The query returns the text true'''),
  (-28201, 'select '''', ''(none)'' union all select name, name from summit_ide_page_fields(CAST(:pageId as BIGINT)) where is_input union all select :field_name, :field_name || '' (not on this page)'' where :field_name <> '''' and not exists (select 1 from summit_ide_page_fields(CAST(:pageId as BIGINT)) where name = :field_name)'),
  (-28202, 'The field to check. Only needed for "is filled in".'),
  (-28203, 'Not for "is filled in". Write :name for the entered value of a field, which is always text. For example, to reject a name that is taken: select 1 from customer where name = :name and CAST(id as VARCHAR) <> :id'),
  (-28204, 'What the user sees if the input is not accepted. Leave it blank for "... is required." if a field must be filled in.'),
  (-28205, 'Only shown here in the IDE. Leave it blank to choose one automatically.'),
  (-28206, 'All validations run, and their messages show in this order. Leave it blank to add this one at the end.'),
  (-28207, 'select ''Buttons on this page: '' || coalesce(string_agg(name, '', ''), ''none yet'') || ''. Separate several names with commas. Name the buttons that save, so that for example Delete still works on incomplete input. Leave it blank to check for every button.'' from summit_ide_page_fields(CAST(:pageId as BIGINT)) where is_submit'),
  (-28208, 'select ''none'', ''(no further condition)'' union all select ''EXISTS'', ''Only if the query below finds a row'' union all select ''NOTEXISTS'', ''Only if the query below finds no row'' union all select ''TEXT_TRUE'', ''Only if the query below returns the text true'''),
  (-28209, 'Optional. It can use the same :names as the query above, and they are text here too: write CAST(id as VARCHAR) = :id. For "returns the text true", write for example: select ''true'' from customer where CAST(id as VARCHAR) = :id and active'),
  (-28210, 'select 1 from validation where id = :id'),
  (-28211, 'Delete this validation? The input will no longer be checked.'),
  (-28212, 'select * from summit_ide_validation(:id)'),
  (-28213, 'select summit_ide_save_validation(:REQUEST, :id, :pageId, :name, :validation_num, :validation_type_code, :field_name, :source, :error_message, :buttons, :condition_type, :condition_source)'),
  (-28214, 'select ''true'' where :REQUEST = ''Save'' or (:REQUEST = ''Save without checking'' and not exists (select 1 from validation where CAST(id as VARCHAR) = :id))'),
  (-28215, 'select ''true'' where :REQUEST = ''Update'' or (:REQUEST = ''Save without checking'' and exists (select 1 from validation where CAST(id as VARCHAR) = :id))'),
  (-28216, 'select summit_ide_delete_validation(:id)'),
  (-28217, 'select ''true'' where :REQUEST = ''Delete'''),
  (-28218, '/run/-20000/-28000?id=:pageId');
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-28200, -103, 'Validation', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values
  (-28200, -28200, -28200, 1);
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-28200, -60, 'id', 'static', 'NUMBER', null),
  (-28201, -60, 'pageId', 'static', 'NUMBER', null),
  (-28202, -63, 'validation_type_code', 'dml_select', 'DROPDOWN', null),
  (-28203, -63, 'field_name', 'dml_select', 'DROPDOWN', null),
  (-28204, -90, 'help_field', 'static', 'TEXT', 'static'),
  (-28205, -64, 'source', 'static', 'TEXT', null),
  (-28206, -90, 'help_source', 'static', 'TEXT', 'static'),
  (-28207, -61, 'error_message', 'static', 'TEXT', null),
  (-28208, -90, 'help_message', 'static', 'TEXT', 'static'),
  (-28209, -61, 'name', 'static', 'TEXT', null),
  (-28210, -90, 'help_name', 'static', 'TEXT', 'static'),
  (-28211, -62, 'validation_num', 'static', 'NUMBER', null),
  (-28212, -90, 'help_order', 'static', 'TEXT', 'static'),
  (-28213, -61, 'buttons', 'static', 'TEXT', null),
  (-28214, -90, 'help_buttons', 'dml_selcel', 'TEXT', null),
  (-28215, -63, 'condition_type', 'dml_select', 'DROPDOWN', null),
  (-28216, -64, 'condition_source', 'static', 'TEXT', null),
  (-28217, -90, 'help_condition', 'static', 'TEXT', 'static'),
  (-28218, -80, 'Save', 'static', 'SUBMIT', null),
  (-28219, -80, 'Update', 'static', 'SUBMIT', null),
  (-28220, -84, 'Save without checking', 'static', 'SUBMIT', null),
  (-28221, -83, 'Delete', 'static', 'SUBMIT', 'static');
insert into region_field (id, region_id, field_id, field_num) values
  (-28200, -28200, -28200, 1),
  (-28201, -28200, -28201, 2),
  (-28202, -28200, -28202, 3),
  (-28203, -28200, -28203, 4),
  (-28204, -28200, -28204, 5),
  (-28205, -28200, -28205, 6),
  (-28206, -28200, -28206, 7),
  (-28207, -28200, -28207, 8),
  (-28208, -28200, -28208, 9),
  (-28209, -28200, -28209, 10),
  (-28210, -28200, -28210, 11),
  (-28211, -28200, -28211, 12),
  (-28212, -28200, -28212, 13),
  (-28213, -28200, -28213, 14),
  (-28214, -28200, -28214, 15),
  (-28215, -28200, -28215, 16),
  (-28216, -28200, -28216, 17),
  (-28217, -28200, -28217, 18),
  (-28218, -28200, -28218, 19),
  (-28219, -28200, -28219, 20),
  (-28220, -28200, -28220, 21),
  (-28221, -28200, -28221, 22);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-28200, -28202, -28200, 'N'),
  (-28201, -28203, -28201, 'N'),
  (-28202, -28204, -28202, 'Y'),
  (-28203, -28206, -28203, 'Y'),
  (-28204, -28208, -28204, 'Y'),
  (-28205, -28210, -28205, 'Y'),
  (-28206, -28212, -28206, 'Y'),
  (-28207, -28214, -28207, 'N'),
  (-28208, -28215, -28208, 'N'),
  (-28209, -28217, -28209, 'Y'),
  (-28210, -28221, -28211, 'Y');
insert into label (id, template_id, label_type_code, text) values
  (-28200, -1000, 'LEFT_MAND', 'Input is accepted if'),
  (-28201, -1000, 'LEFT_OPT', 'Field'),
  (-28202, -1000, 'LEFT_OPT', 'Query'),
  (-28203, -1000, 'LEFT_OPT', 'Error message'),
  (-28204, -1000, 'LEFT_OPT', 'Name'),
  (-28205, -1000, 'LEFT_OPT', 'Order'),
  (-28206, -1000, 'LEFT_OPT', 'Run when button pressed'),
  (-28207, -1000, 'LEFT_OPT', 'Further condition'),
  (-28208, -1000, 'LEFT_OPT', 'Condition query');
insert into field_label (id, field_id, label_id) values
  (-28200, -28202, -28200),
  (-28201, -28203, -28201),
  (-28202, -28205, -28202),
  (-28203, -28207, -28203),
  (-28204, -28209, -28204),
  (-28205, -28211, -28205),
  (-28206, -28213, -28206),
  (-28207, -28215, -28207),
  (-28208, -28216, -28208);
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-28200, -28210, 'dml_selcel', 'NOTEXISTS'),
  (-28201, -28210, 'dml_selcel', 'EXISTS'),
  (-28202, -28210, 'dml_selcel', 'EXISTS'),
  (-28203, -28214, 'dml_selcel', 'TEXT_TRUE'),
  (-28204, -28215, 'dml_selcel', 'TEXT_TRUE'),
  (-28205, -28217, 'dml_selcel', 'TEXT_TRUE');
insert into field_conditional (id, field_id, conditional_id) values
  (-28200, -28218, -28200),
  (-28201, -28219, -28201),
  (-28202, -28221, -28202);
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-28200, -28200, 'RENDER_PG1', 1, null),
  (-28201, -28200, 'POST1', 1, 'Validation created.'),
  (-28202, -28200, 'POST1', 2, 'Validation updated.'),
  (-28203, -28200, 'POST1', 3, 'Validation deleted.'),
  (-28204, -28200, 'BRANCH1', 1, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-28200, -28200, -28212, 'dml_selrow'),
  (-28201, -28201, -28213, 'dml_selcel'),
  (-28202, -28202, -28213, 'dml_selcel'),
  (-28203, -28203, -28216, 'dml_selcel'),
  (-28204, -28204, -28218, 'static');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-28200, -28200, 0, 'id'),
  (-28201, -28200, 1, 'pageId'),
  (-28202, -28200, 2, 'name'),
  (-28203, -28200, 3, 'validation_num'),
  (-28204, -28200, 4, 'validation_type_code'),
  (-28205, -28200, 5, 'field_name'),
  (-28206, -28200, 6, 'source'),
  (-28207, -28200, 7, 'error_message'),
  (-28208, -28200, 8, 'buttons'),
  (-28209, -28200, 9, 'condition_type'),
  (-28210, -28200, 10, 'condition_source');
insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-28200, -28201, -28203),
  (-28201, -28202, -28204),
  (-28202, -28203, -28205);

commit;
