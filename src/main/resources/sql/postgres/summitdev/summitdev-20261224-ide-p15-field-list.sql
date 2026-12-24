/* Summit IDE (application -20000) - Page 15: all fields of a region as a list.
 *
 * /run/-20000/-36000?regionId=<regionId>
 *   Reached from the fields report (-24000, p6). One field per line, as name | label | item type:
 *   moving lines moves the fields, editing them changes labels and item types, and new lines are
 *   new fields. Fields are not deleted here: a line that is lost by accident must not lose its field.
 *
 * Also has summit_ide_run_script for the Run page buttons of p4, p5 and p6.
 * Needs summitdev-20261224-ide-p8-1-functions.sql and p8-2 (used when they are called).
 *
 * ID block: -36000..-36099. Re-runnable: deletes its own rows first.
 */

START TRANSACTION;

-- The item type as the developer writes it in the list.
create or replace function summit_ide_item_name(p_description text) returns text
language sql immutable as $fn$
  select regexp_replace(p_description, '^Input Item - ', '')
$fn$;

-- The script of a button that opens a page in a new tab: the given page, or that of the region.
-- Without a page, or if it is gone, the button does nothing.
create or replace function summit_ide_run_script(p_page_id text, p_region_id text, p_application_id text default null) returns text
language plpgsql stable as $fn$
begin
  return coalesce((select 'window.open(' || quote_literal(o.run_url) || ');'
                     from summit_ide_page_overview(coalesce(nullif(p_page_id, ''),
                            (select pr.page_id::text from page_region pr where pr.region_id::text = p_region_id order by pr.page_id limit 1)), p_application_id) o), '');
end
$fn$;

create or replace function summit_ide_field_lines(p_region_id text) returns text
language sql stable as $fn$
  select string_agg(concat_ws(' | ', f.name, coalesce(regexp_replace(l.text, '\s+', ' ', 'g'), ''), summit_ide_item_name(t.description)), E'\n' order by rf.field_num, rf.id)
    from region_field rf
    join field f on f.id = rf.field_id
    join template t on t.id = f.template_id
    left join lateral (select x.text from field_label fl join label x on x.id = fl.label_id where fl.field_id = f.id order by fl.id limit 1) l on true
   where rf.region_id::text = p_region_id
$fn$;

-- The item type that is meant by a text, null if there is none.
create or replace function summit_ide_find_item(p_name text) returns bigint
language sql stable as $fn$
  select t.id from template t
   where t.id between -89 and -50 and t.class_name in ('org.awiki.kamikaze.summit.dto.render.FieldDto', 'org.awiki.kamikaze.summit.dto.render.DropDownFieldDto')
     and lower(summit_ide_item_name(t.description)) = coalesce((select v.item from (values
           ('drop-down', 'dropdown'), ('long text', 'textarea'), ('text area', 'textarea'), ('decimal', 'decimal number'), ('whole number', 'number'),
           ('timestamp', 'date and time'), ('yes/no', 'checkbox'), ('radio', 'radio group'), ('button', 'basic submit'), ('submit', 'basic submit'),
           ('javascript', 'javascript button')) v(word, item) where v.word = lower(trim(p_name))), lower(trim(p_name)))
   order by t.id desc limit 1
$fn$;

drop function if exists summit_ide_save_field_lines(text, text); -- without p_original

/* Applies the lines. Everything goes through summit_ide_save_field, as in the field form.
 * p_original: the lines as the form showed them first. If they are different by now, somebody else
 * changed the fields, and saving would undo that. */
create or replace function summit_ide_save_field_lines(p_region_id text, p_original text, p_lines text) returns text
language plpgsql as $fn$
declare
  v_line text;
  v_parts text[];
  v_name text;
  v_label text;
  v_type text;
  v_template bigint;
  v_id bigint;
  v_ids bigint[] := '{}';
  v_missing text;
  n bigint;
  shown record;
begin
  perform 1 from region where id::text = p_region_id for update; -- one after the other
  if not found then
    raise exception 'This region no longer exists.';
  end if;
  if regexp_replace(coalesce(p_original, ''), '\r\n?', E'\n', 'g') <> coalesce(summit_ide_field_lines(p_region_id), '') then
    raise exception 'The fields were changed since you opened this list, so nothing is saved. Open the list again in another tab, and repeat your changes there.';
  end if;
  for v_line, n in select x, i from regexp_split_to_table(p_lines, '\r?\n') with ordinality t(x, i) where trim(x) <> '' order by i loop
    v_parts := string_to_array(v_line, '|');
    v_name := trim(v_parts[1]);
    -- A label can have a | itself.
    v_label := trim(array_to_string(v_parts[2 : greatest(cardinality(v_parts) - 1, 2)], '|'));
    v_type := case when cardinality(v_parts) > 2 then trim(v_parts[cardinality(v_parts)]) else '' end;
    if v_name = '' then
      raise exception 'Line %: start with the name of the field, then | and its label, then | and its item type.', n;
    elsif length(v_name) > 200 or length(v_label) > 4000 then
      raise exception 'Line %: a name can have up to 200 characters, and a label up to 4000.', n;
    end if;
    v_template := null;
    if v_type <> '' then
      v_template := summit_ide_find_item(v_type);
    end if;

    v_id := null;
    select f.id into v_id from region_field rf join field f on f.id = rf.field_id
     where rf.region_id::text = p_region_id and f.name = v_name and f.id <> all (v_ids) order by rf.field_num, rf.id limit 1;
    if v_id is null and exists (select 1 from field where id = any (v_ids) and name = v_name) then
      raise exception 'Line %: there are more lines for "%" than fields.', n, v_name;
    end if;
    select * into shown from summit_ide_field(v_id::text, p_region_id);
    if v_id is not null then
      if v_type = '' or lower(v_type) = (select lower(summit_ide_item_name(description)) from template where id = shown.template_id) then
        v_template := shown.template_id;
      end if;
    elsif v_type = '' then
      v_template := -61;
    end if;
    if v_template is null then
      raise exception 'Line %: "%" is not an item type. See the types below.', n, v_type;
    elsif v_template is distinct from shown.template_id and (select class_name from template where id = v_template) like '%.DropDownFieldDto' then
      raise exception 'Line %: a drop-down or a radio group needs a query for its options. Create it with the Create button of the fields, or choose Text here and change it there.', n;
    end if;

    begin
      if v_id is null then
        if v_name !~ '^\w+$' and v_template not between -89 and -80 then
          raise exception 'Use only letters, digits and underscores in the name "%".', v_name;
        end if;
        v_id := summit_ide_save_field('Save', '0', p_region_id, v_name, null, v_template::text, 'TEXT', 'static', null, 'none', null,
          v_label, 'LEFT_OPT', 'none', null)::bigint;
        if v_template in (-62, -74) then
          update field set field_type_code = 'NUMBER' where id = v_id;
        end if;
      elsif v_template <> shown.template_id or v_label <> trim(coalesce(regexp_replace(shown.label, '\s+', ' ', 'g'), '')) then
        perform summit_ide_save_field('Save without checking', v_id::text, p_region_id, shown.name, shown.field_num::text, v_template::text,
          case when v_template = shown.template_id then shown.field_type_code when v_template in (-62, -74) then 'NUMBER'
            when v_template in (-60, -69, -70) and shown.field_type_code = 'NUMBER' then 'NUMBER' else 'TEXT' end, -- queries compare it with numbers
          shown.source_type_code, shown.source, shown.default_source_type_code, shown.default_source, v_label, shown.label_type_code,
          shown.condition_type, shown.condition_source);
      end if;
    exception when raise_exception then
      raise exception 'Line %: %', n, sqlerrm;
    end;
    v_ids := v_ids || v_id;
  end loop;

  select string_agg(f.name, ', ' order by rf.field_num, rf.id) into v_missing
    from region_field rf join field f on f.id = rf.field_id where rf.region_id::text = p_region_id and f.id <> all (v_ids);
  if v_missing is not null then
    raise exception 'There is no line for: %. Put it back; to delete or rename a field, open it from the list of fields.', v_missing;
  end if;

  -- The numbers stay as they are if they give this order already.
  if exists (select 1 from (select rf.field_num, lag(rf.field_num) over (order by t.i) as previous
                              from unnest(v_ids) with ordinality t(id, i) join region_field rf on rf.field_id = t.id and rf.region_id::text = p_region_id) x
              where x.field_num is null or x.field_num <= x.previous) then
    update region_field rf set field_num = t.i from unnest(v_ids) with ordinality t(id, i)
     where rf.field_id = t.id and rf.region_id::text = p_region_id and rf.field_num is distinct from t.i;
  end if;
  return p_region_id;
end
$fn$;

---------------------------------------------------------------------------
-- Metadata
---------------------------------------------------------------------------

delete from page_breadcrumb where id between -36099 and -36000;
delete from validation_conditional where id between -36099 and -36000;
delete from validation where id between -36099 and -36000;
delete from page_processing_conditional where id between -36099 and -36000;
delete from page_processing_source_select where id between -36099 and -36000;
delete from page_processing_source where id between -36099 and -36000;
delete from page_processing where id between -36099 and -36000;
delete from field_conditional where id between -36099 and -36000;
delete from conditional where id between -36099 and -36000;
delete from field_label where id between -36099 and -36000;
delete from label where id between -36099 and -36000;
delete from field_source where id between -36099 and -36000;
delete from region_field where id between -36099 and -36000;
delete from field where id between -36099 and -36000;
delete from region_source where id between -36099 and -36000;
delete from page_region where id between -36099 and -36000;
delete from region where id between -36099 and -36000;
delete from source where id between -36099 and -36000;
delete from application_page where id between -36099 and -36000;
delete from page where id between -36099 and -36000;

insert into page (id, template_id, name) values
  (-36000, -100, 'Fields as a list');
insert into application_page (id, application_id, page_id, page_num) values
  (-36000, -20000, -36000, 60);
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-36000, -103, 'Fields as a list', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values
  (-36000, -36000, -36000, 1);
insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  (-36000, -36000, -24000, 'select ''As a list'', (select CAST(x.id as VARCHAR) from region x where CAST(x.id as VARCHAR) = :regionId) as "regionId"');

insert into source (id, source) values
  (-36000, 'select :regionId, summit_ide_field_lines(:regionId), summit_ide_field_lines(:regionId)'),
  (-36001, 'select summit_ide_save_field_lines(:regionId, :original, :fields)'),
  (-36002, '/run/-20000/-24000?regionId=:regionId'),
  (-36003, 'location.href=''##__CONTEXTPATH__##/run/-20000/-24000?regionId='' + document.getElementById(''-36000'').value;'),
  (-36004, 'Item types: Text (also if you leave it out), TextArea, Number, Decimal Number, Date, Date and Time, Checkbox, Display Only, Email, URL, Password, Hidden, and for buttons Basic Submit or Submit, secondary.
For example, to add three fields:
serial_number | Serial number
bought_on | Bought on | Date
notes | Notes | TextArea');
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code, help_text) values
  (-36000, -60, 'regionId', 'static', 'NUMBER', null, null),
  (-36001, -64, 'fields',   'static', 'TEXT',   null, 'One field per line: name | label | item type. Move a line to move the field, change its label or type, or add lines for new fields. To rename or delete a field, open it.'),
  (-36002, -90, 'types',    'static', 'TEXT',   'static', null),
  (-36003, -80, 'Save',     'static', 'SUBMIT', null, null),
  (-36004, -81, 'Cancel',   'static', 'SUBMIT', 'static', null),
  (-36005, -60, 'original', 'static', 'TEXT',   null, null);
insert into region_field (id, region_id, field_id, field_num) values
  (-36000, -36000, -36000, 1),
  (-36001, -36000, -36001, 2),
  (-36002, -36000, -36002, 3),
  (-36003, -36000, -36003, 4),
  (-36004, -36000, -36004, 5),
  (-36005, -36000, -36005, 6);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-36000, -36002, -36004, 'Y'),
  (-36001, -36004, -36003, 'Y');
insert into label (id, template_id, label_type_code, text) values
  (-36000, -1000, 'LEFT_MAND', 'Fields');
insert into field_label (id, field_id, label_id) values
  (-36000, -36001, -36000);

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-36000, -36000, 'RENDER_PG1', 1, null),
  (-36001, -36000, 'POST1', 2, 'Fields saved.'),
  (-36002, -36000, 'BRANCH1', 3, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-36000, -36000, -36000, 'dml_selrow'),
  (-36001, -36001, -36001, 'dml_selcel'),
  (-36002, -36002, -36002, 'static');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-36000, -36000, 0, 'regionId'),
  (-36001, -36000, 1, 'fields'),
  (-36002, -36000, 2, 'original');
insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message) values
  (-36000, -36000, 'fields not null', 1, 'NOT_NULL', 'fields', 'Fields is required.');

COMMIT;
