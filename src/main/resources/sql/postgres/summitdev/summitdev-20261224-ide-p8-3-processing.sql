/* Summit IDE (application -20000) - Page 8, part 3: processing form.
 *
 * /run/-20000/-28100?pageParams=id:0,pageId:<pageId>   (create)
 * /run/-20000/-28100?pageParams=id:<processingId>      (edit)
 *
 * PAGE_PROCESSING with its source, result fields and condition. A processing with several
 * sources (only possible by hand) shows and changes the first one.
 * Needs summitdev-20261224-ide-p8-1-functions.sql.
 */

START TRANSACTION;

create or replace function summit_ide_processing(p_id text)
returns table (id bigint, page_id bigint, processing_type_code text, processing_num bigint, source_type_code text, source text,
  select_fields text, success_message text, buttons text, condition_type text, condition_source text)
language sql stable as $fn$
  select pp.id, pp.page_id, pp.processing_type_code, pp.processing_num, pps.source_type_code, s.source,
         (select string_agg(coalesce(x.field_name, ''), ', ' order by i)
            from generate_series(0, (select max(field_index) from page_processing_source_select where page_processing_source_id = pps.id)) i
            left join page_processing_source_select x on x.page_processing_source_id = pps.id and x.field_index = i),
         pp.success_message, cp.buttons, cp.type, cp.sql
    from page_processing pp
    left join lateral (select * from page_processing_source x where x.page_processing_id = pp.id order by x.id limit 1) pps on true
    left join source s on s.id = pps.source_id
    left join lateral (select * from page_processing_conditional x where x.page_processing_id = pp.id order by x.id limit 1) ppc on true
    left join conditional c on c.id = ppc.conditional_id
    left join source cs on cs.id = c.source_id
    cross join lateral summit_ide_condition_parts(c.conditional_type_code, cs.source) cp
   where pp.id::text = p_id
$fn$;

-- Creates or updates a processing. Returns its id.
create or replace function summit_ide_save_processing(p_request text, p_id text, p_page_id text, p_type text, p_num text, p_source_type text,
  p_source text, p_select text, p_message text, p_buttons text, p_condition_type text, p_condition_sql text)
returns text language plpgsql as $fn$
declare
  v_check boolean := p_request <> 'Save without checking';
  v_page bigint := p_page_id::bigint;
  v_num bigint := summit_ide_whole_number('Order', p_num);
  v_select text[] := summit_ide_split(p_select);
  v_source text := p_source;
  v_condition record;
  v_unknown text;
  v_id bigint;
  v_link bigint;
  v_old bigint;
  v_new bigint;
  v_names text[] := (select coalesce(array_agg(name), '{}') from summit_ide_page_fields(p_page_id::bigint) where not is_button);
  shown record;
begin
  select * into shown from summit_ide_processing(p_id);
  if trim(coalesce(p_source, '')) = '' then
    raise exception 'SQL or address is required.';
  end if;
  if p_source_type = 'static' then
    v_source := trim(p_source);
  end if;
  if p_type = 'BRANCH1' then
    if p_source_type not in ('static', 'dml_selcel') then
      raise exception 'To go to another page, use an address, or a query for a single value that returns the address.';
    end if;
    if p_source_type = 'static' and v_source !~* '^(/|https?://)' then
      raise exception 'The address of a page starts with a slash, for example /run/<application id>/<page id>.';
    end if;
    if trim(coalesce(p_message, '')) <> '' then
      raise exception 'Success message: going to another page has no message. Enter it for the processing that changes the data.';
    end if;
  end if;
  if p_type = 'RENDER_PG1' and trim(coalesce(p_buttons, '')) <> '' then
    raise exception 'Run when button pressed: no button is pressed when the page opens. Leave it blank, or choose to run when a button is pressed.';
  end if;
  if cardinality(v_select) > 0 and (p_type = 'BRANCH1' or p_source_type = 'dml_modify') then
    raise exception 'Result fields are only for a query. Leave them blank here.';
  end if;
  if cardinality(v_select) > 1 and p_source_type <> 'dml_selrow' then
    raise exception 'Result fields: a single value fills one field. To fill several, query one row.';
  end if;

  if v_check then
    if p_source_type <> 'static' then
      perform summit_ide_assert_sql('SQL', p_source, p_source_type);
    end if;
    if p_type <> 'RENDER_PG1' then
      if p_source_type <> 'static' or p_type = 'BRANCH1' then
        perform summit_ide_assert_binds(v_page, 'SQL or address', p_source);
      end if;
      perform summit_ide_assert_binds(v_page, 'Condition query', p_condition_sql);
    end if;
    if p_source_type = 'dml_selrow' and cardinality(v_select) = 0 then
      raise exception 'Result fields are required: list the fields that get the columns of the row.';
    end if;
    select s.item into v_unknown from unnest(v_select) s(item) where s.item <> '' and s.item <> all (v_names) limit 1;
    if v_unknown is not null then
      raise exception E'Result fields: % is not a field of this page.%\nNothing was saved. Correct it, or choose "Save without checking" if you will add the field later.',
        v_unknown, summit_ide_suggestion(v_unknown, v_names);
    end if;
  end if;
  v_condition := summit_ide_checked_condition(v_page, v_check, p_buttons, p_condition_type, p_condition_sql);

  if shown.id is not null and shown.processing_type_code = p_type and shown.processing_num is not distinct from v_num and shown.source_type_code = p_source_type
     and summit_ide_same(shown.source, p_source) and summit_ide_same(shown.select_fields, p_select) and summit_ide_same(shown.success_message, p_message)
     and summit_ide_same(shown.buttons, p_buttons) and shown.condition_type = p_condition_type and summit_ide_same(shown.condition_source, p_condition_sql) then
    return p_id;
  end if;
  if v_num is null then
    select coalesce(max(processing_num), 0) + 1 into v_num from page_processing
     where page_id = v_page and processing_type_code = p_type and id::text <> p_id;
  end if;
  update page_processing set processing_type_code = p_type, processing_num = v_num, success_message = nullif(trim(p_message), '')
   where id::text = p_id returning id into v_id;
  if v_id is null then
    v_id := summit_ide_next_id('page_processing');
    insert into page_processing (id, page_id, processing_type_code, processing_num, success_message)
    values (v_id, v_page, p_type, v_num, nullif(trim(p_message), ''));
  end if;

  select id, source_id into v_link, v_old from page_processing_source where page_processing_id = v_id order by id limit 1;
  v_new := summit_ide_put_source(v_old, v_source);
  if v_link is null then
    v_link := summit_ide_next_id('page_processing_source');
    insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values (v_link, v_id, v_new, p_source_type);
  else
    update page_processing_source set source_id = v_new, source_type_code = p_source_type where id = v_link;
  end if;
  perform summit_ide_drop_source(v_old);

  delete from page_processing_source_select x where page_processing_source_id = v_link and coalesce(v_select[x.field_index + 1], '') = '';
  update page_processing_source_select x set field_name = v_select[x.field_index + 1]
   where page_processing_source_id = v_link and field_name is distinct from v_select[x.field_index + 1];
  insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
  select summit_ide_next_id('page_processing_source_select'), v_link, n - 1, name
    from unnest(v_select) with ordinality t(name, n)
   where name <> '' and not exists (select 1 from page_processing_source_select where page_processing_source_id = v_link and field_index = n - 1);

  if shown.id is not null and summit_ide_split(shown.buttons) = summit_ide_split(p_buttons) and shown.condition_type = p_condition_type
     and summit_ide_same(shown.condition_source, p_condition_sql) then
    return v_id::text;
  end if;
  v_link := null;
  v_old := null;
  select id, conditional_id into v_link, v_old from page_processing_conditional where page_processing_id = v_id order by id limit 1;
  if v_condition.type is null then
    delete from page_processing_conditional where id = v_link;
  else
    v_new := summit_ide_put_conditional(v_old, v_condition.type, v_condition.sql);
    if v_link is null then
      insert into page_processing_conditional (id, page_processing_id, conditional_id)
      values (summit_ide_next_id('page_processing_conditional'), v_id, v_new);
    else
      update page_processing_conditional set conditional_id = v_new where id = v_link;
    end if;
  end if;
  perform summit_ide_drop_conditional(v_old);
  return v_id::text;
end
$fn$;

create or replace function summit_ide_delete_processing(p_id text) returns void
language plpgsql as $fn$
declare
  v_id bigint;
  v_sources bigint[];
  v_conditionals bigint[];
begin
  select id into v_id from page_processing where id::text = p_id;
  delete from page_processing_source_select where page_processing_source_id in (select id from page_processing_source where page_processing_id = v_id);
  with gone as (delete from page_processing_source where page_processing_id = v_id returning source_id) select array_agg(source_id) into v_sources from gone;
  with gone as (delete from page_processing_conditional where page_processing_id = v_id returning conditional_id) select array_agg(conditional_id) into v_conditionals from gone;
  delete from page_processing where id = v_id;
  perform summit_ide_drop_source(s) from unnest(v_sources) s;
  perform summit_ide_drop_conditional(c) from unnest(v_conditionals) c;
end
$fn$;

---------------------------------------------------------------------------
-- Metadata: ids -28199..-28100
---------------------------------------------------------------------------

delete from validation_conditional where id between -28199 and -28100;
delete from validation where id between -28199 and -28100;
delete from page_processing_conditional where id between -28199 and -28100;
delete from page_processing_source_select where id between -28199 and -28100;
delete from page_processing_source where id between -28199 and -28100;
delete from page_processing where id between -28199 and -28100;
delete from field_conditional where id between -28199 and -28100;
delete from conditional where id between -28199 and -28100;
delete from field_label where id between -28199 and -28100;
delete from label where id between -28199 and -28100;
delete from field_source where id between -28199 and -28100;
delete from region_field where id between -28199 and -28100;
delete from field where id between -28199 and -28100;
delete from region_source where id between -28199 and -28100;
delete from page_region where id between -28199 and -28100;
delete from region where id between -28199 and -28100;
delete from source where id between -28199 and -28100;
delete from application_page where id between -28199 and -28100;
delete from page where id between -28199 and -28100;

-- Page -28100: Processing
insert into page (id, template_id, name) values
  (-28100, -100, 'Processing');
insert into application_page (id, application_id, page_id, page_num) values
  (-28100, -20000, -28100, 21);
insert into source (id, source) values
  (-28100, 'select ''RENDER_PG1'', ''When the page opens, to fill its fields'' union all select ''POST1'', ''When a button is pressed, to process the input'' union all select ''BRANCH1'', ''After that, to go to another page'''),
  (-28101, 'Several of the same kind run from the lowest to the highest number. Of those that go to another page only the first that applies is used. Leave it blank to add this one at the end.'),
  (-28103, 'Write :name for the value of the field called name. Values are text: compare a number with CAST(id as VARCHAR) = :id and store one with CAST(NULLIF(:price, '''') as NUMERIC), which makes a blank null. When the page opens, :name is the parameter it was opened with. '),
  (-28102, 'select code, label from (values (''dml_selrow'', ''Query one row, and put its columns in fields'', 1), (''dml_modify'', ''Insert, update or delete rows'', 2), (''dml_selcel'', ''Query a single value'', 3), (''static'', ''Fixed text, or the address of a page'', 4)) t(code, label, n) union all select code, description from code_source_type where code = :source_type_code and code not in (''dml_selrow'', ''dml_modify'', ''dml_selcel'', ''static'')'),
  (-28118, 'select ''An address looks like /run/<application id>/<page id>?id=:id. Pages of this application:'' || coalesce(string_agg(E''\n'' || url || ''  '' || name, '''' order by application_id, page_num, page_id), '' none yet'') from (select ap.application_id, ap.page_num, ap.page_id, ''/run/'' || ap.application_id || ''/'' || ap.page_id as url, coalesce(p.name, '''') as name from application_page ap join page p on p.id = ap.page_id where ap.application_id in (select application_id from application_page where page_id = CAST(:pageId as BIGINT))) pages'),
  (-28104, 'select ''Only for a query: the fields that get its columns, in order, separated by commas (leave one empty to skip that column). Fields on this page: '' || coalesce(string_agg(name, '', ''), ''none yet'') || ''.'' from summit_ide_page_fields(CAST(:pageId as BIGINT)) where not is_button'),
  (-28105, 'Shown on the next page after this has run, for example: Customer saved.'),
  (-28106, 'select ''Buttons on this page: '' || coalesce(string_agg(name, '', ''), ''none yet'') || ''. Separate several names with commas. Leave it blank to run for every button, or when the page opens.'' from summit_ide_page_fields(CAST(:pageId as BIGINT)) where is_submit'),
  (-28107, 'select ''none'', ''(no further condition)'' union all select ''EXISTS'', ''Only if the query below finds a row'' union all select ''NOTEXISTS'', ''Only if the query below finds no row'' union all select ''TEXT_TRUE'', ''Only if the query below returns the text true'''),
  (-28108, 'Optional. It can use the same :names as the query above, and they are text here too: write CAST(id as VARCHAR) = :id. For "returns the text true", write for example: select ''true'' from customer where CAST(id as VARCHAR) = :id and active'),
  (-28109, 'select 1 from page_processing where id = :id'),
  (-28110, 'Delete this processing? The page will no longer do this.'),
  (-28111, 'select * from summit_ide_processing(:id)'),
  (-28112, 'select summit_ide_save_processing(:REQUEST, :id, :pageId, :processing_type_code, :processing_num, :source_type_code, :source, :select_fields, :success_message, :buttons, :condition_type, :condition_source)'),
  (-28113, 'select ''true'' where :REQUEST = ''Save'' or (:REQUEST = ''Save without checking'' and not exists (select 1 from page_processing where CAST(id as VARCHAR) = :id))'),
  (-28114, 'select ''true'' where :REQUEST = ''Update'' or (:REQUEST = ''Save without checking'' and exists (select 1 from page_processing where CAST(id as VARCHAR) = :id))'),
  (-28115, 'select summit_ide_delete_processing(:id)'),
  (-28116, 'select ''true'' where :REQUEST = ''Delete'''),
  (-28117, '/run/-20000/-28000?id=:pageId');
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-28100, -103, 'Processing', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values
  (-28100, -28100, -28100, 1);
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-28100, -60, 'id', 'static', 'NUMBER', null),
  (-28101, -60, 'pageId', 'static', 'NUMBER', null),
  (-28102, -63, 'processing_type_code', 'dml_select', 'DROPDOWN', null),
  (-28103, -62, 'processing_num', 'static', 'NUMBER', null),
  (-28104, -90, 'help_order', 'static', 'TEXT', 'static'),
  (-28105, -63, 'source_type_code', 'dml_select', 'DROPDOWN', null),
  (-28106, -64, 'source', 'static', 'TEXT', null),
  (-28107, -90, 'help_source', 'static', 'TEXT', 'static'),
  (-28108, -61, 'select_fields', 'static', 'TEXT', null),
  (-28109, -90, 'help_select', 'dml_selcel', 'TEXT', null),
  (-28110, -61, 'success_message', 'static', 'TEXT', null),
  (-28111, -90, 'help_message', 'static', 'TEXT', 'static'),
  (-28112, -61, 'buttons', 'static', 'TEXT', null),
  (-28113, -90, 'help_buttons', 'dml_selcel', 'TEXT', null),
  (-28114, -63, 'condition_type', 'dml_select', 'DROPDOWN', null),
  (-28115, -64, 'condition_source', 'static', 'TEXT', null),
  (-28116, -90, 'help_condition', 'static', 'TEXT', 'static'),
  (-28121, -90, 'help_pages', 'dml_selcel', 'TEXT', null),
  (-28117, -80, 'Save', 'static', 'SUBMIT', null),
  (-28118, -80, 'Update', 'static', 'SUBMIT', null),
  (-28119, -84, 'Save without checking', 'static', 'SUBMIT', null),
  (-28120, -83, 'Delete', 'static', 'SUBMIT', 'static');
insert into region_field (id, region_id, field_id, field_num) values
  (-28100, -28100, -28100, 1),
  (-28101, -28100, -28101, 2),
  (-28102, -28100, -28102, 3),
  (-28103, -28100, -28103, 4),
  (-28104, -28100, -28104, 5),
  (-28105, -28100, -28105, 6),
  (-28106, -28100, -28106, 7),
  (-28107, -28100, -28107, 8),
  (-28121, -28100, -28121, 9),
  (-28108, -28100, -28108, 10),
  (-28109, -28100, -28109, 11),
  (-28110, -28100, -28110, 12),
  (-28111, -28100, -28111, 13),
  (-28112, -28100, -28112, 14),
  (-28113, -28100, -28113, 15),
  (-28114, -28100, -28114, 16),
  (-28115, -28100, -28115, 17),
  (-28116, -28100, -28116, 18),
  (-28117, -28100, -28117, 19),
  (-28118, -28100, -28118, 20),
  (-28119, -28100, -28119, 21),
  (-28120, -28100, -28120, 22);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-28100, -28102, -28100, 'N'),
  (-28101, -28104, -28101, 'Y'),
  (-28102, -28105, -28102, 'N'),
  (-28103, -28107, -28103, 'Y'),
  (-28104, -28109, -28104, 'N'),
  (-28105, -28111, -28105, 'Y'),
  (-28106, -28113, -28106, 'N'),
  (-28107, -28114, -28107, 'N'),
  (-28108, -28116, -28108, 'Y'),
  (-28109, -28120, -28110, 'Y'),
  (-28110, -28121, -28118, 'N');
insert into label (id, template_id, label_type_code, text) values
  (-28100, -1000, 'LEFT_MAND', 'Runs'),
  (-28101, -1000, 'LEFT_OPT', 'Order'),
  (-28102, -1000, 'LEFT_MAND', 'Does'),
  (-28103, -1000, 'LEFT_MAND', 'SQL or address'),
  (-28104, -1000, 'LEFT_OPT', 'Result fields'),
  (-28105, -1000, 'LEFT_OPT', 'Success message'),
  (-28106, -1000, 'LEFT_OPT', 'Run when button pressed'),
  (-28107, -1000, 'LEFT_OPT', 'Further condition'),
  (-28108, -1000, 'LEFT_OPT', 'Condition query');
insert into field_label (id, field_id, label_id) values
  (-28100, -28102, -28100),
  (-28101, -28103, -28101),
  (-28102, -28105, -28102),
  (-28103, -28106, -28103),
  (-28104, -28108, -28104),
  (-28105, -28110, -28105),
  (-28106, -28112, -28106),
  (-28107, -28114, -28107),
  (-28108, -28115, -28108);
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-28100, -28109, 'dml_selcel', 'NOTEXISTS'),
  (-28101, -28109, 'dml_selcel', 'EXISTS'),
  (-28102, -28109, 'dml_selcel', 'EXISTS'),
  (-28103, -28113, 'dml_selcel', 'TEXT_TRUE'),
  (-28104, -28114, 'dml_selcel', 'TEXT_TRUE'),
  (-28105, -28116, 'dml_selcel', 'TEXT_TRUE');
insert into field_conditional (id, field_id, conditional_id) values
  (-28100, -28117, -28100),
  (-28101, -28118, -28101),
  (-28102, -28120, -28102);
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-28100, -28100, 'RENDER_PG1', 1, null),
  (-28101, -28100, 'POST1', 1, 'Processing created.'),
  (-28102, -28100, 'POST1', 2, 'Processing updated.'),
  (-28103, -28100, 'POST1', 3, 'Processing deleted.'),
  (-28104, -28100, 'BRANCH1', 1, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-28100, -28100, -28111, 'dml_selrow'),
  (-28101, -28101, -28112, 'dml_selcel'),
  (-28102, -28102, -28112, 'dml_selcel'),
  (-28103, -28103, -28115, 'dml_selcel'),
  (-28104, -28104, -28117, 'static');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-28100, -28100, 0, 'id'),
  (-28101, -28100, 1, 'pageId'),
  (-28102, -28100, 2, 'processing_type_code'),
  (-28103, -28100, 3, 'processing_num'),
  (-28104, -28100, 4, 'source_type_code'),
  (-28105, -28100, 5, 'source'),
  (-28106, -28100, 6, 'select_fields'),
  (-28107, -28100, 7, 'success_message'),
  (-28108, -28100, 8, 'buttons'),
  (-28109, -28100, 9, 'condition_type'),
  (-28110, -28100, 10, 'condition_source');
insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-28100, -28101, -28103),
  (-28101, -28102, -28104),
  (-28102, -28103, -28105);

commit;
