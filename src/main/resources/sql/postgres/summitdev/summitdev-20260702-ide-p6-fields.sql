/* Summit IDE (application -20000) - Page 6: Fields-on-region report + field
 * create/edit form.
 *
 * Report:  /run/-20000/-24000?pageParams=regionId:<regionId>
 *   Reached from the region form's (-23100) Fields button. Row click -> field
 *   form in edit mode (id:), Create button -> create mode (id:0,regionId:<id>).
 * Form:    /run/-20000/-24100?pageParams=id:0,regionId:<regionId>  (create)
 *          /run/-20000/-24100?pageParams=id:<fieldId>              (edit)
 *
 * ID blocks: report -24000..-24099, form -24100..-24199. Re-runnable.
 *
 * Form fields, in groups: the field (name, label, field_num), its input (template dropdown =
 * the two render field DTO class_names, field-type dropdown (CODE_*), help text and other
 * settings of the input), its value (source of the value or the options, default value), and
 * when to show it.
 *
 * Saving goes through summit_ide_save_field (summitdev-20261224-ide-p8-1-functions.sql), which
 * maintains FIELD, REGION_FIELD, the two FIELD_SOURCE rows (value or options, and default value),
 * the label and the display condition, and rejects SQL with errors unless the user chose
 * "Save without checking". It returns the id of the field for summit_ide_save_field_input below,
 * which stores the settings of the input. The dropdowns have a 'none' option for what is optional.
 */

START TRANSACTION;

-- The number of columns of a query, null if that is unknown because it has an error. The query is
-- not run: it is the text of a view that is only created, and rolled back.
create or replace function summit_ide_column_count(p_sql text) returns bigint
language plpgsql as $fn$
declare
  v_query text;
  v_count bigint;
begin
  select regexp_replace(string_agg(case when token ~ '^:\w' then 'NULL' else token end, '' order by n), '[\s;]+$', '')
    into v_query from summit_ide_sql_tokens(p_sql);
  begin
    execute format(E'create temporary view summit_ide_check as select q.* from (\n%s\n) q(a, b)', v_query);
    select count(*) into v_count from pg_attribute where attrelid = 'pg_temp.summit_ide_check'::regclass and attnum > 0;
    raise exception using errcode = 'SMT01'; -- drop the view again
  exception
    when sqlstate 'SMT01' then return v_count;
    when invalid_column_reference then return 1; -- it has less than a and b
    when others then return null;
  end;
end
$fn$;

-- Stores the settings of the input of a field that was just saved. Returns its id.
create or replace function summit_ide_save_field_input(p_id text, p_help text, p_placeholder text, p_max_length text,
  p_checked text, p_unchecked text)
returns text language plpgsql as $fn$
declare
  v_max_length bigint := summit_ide_whole_number('Maximum Length', p_max_length);
  v_checked text := nullif(p_checked, '');
  v_unchecked text := nullif(p_unchecked, '');
  v_type text;
  v_item text;
  v_input text;
begin
  select f.field_type_code, t.description, substring(t.source from 'type="([a-z-]+)"') into v_type, v_item, v_input
    from field f join template t on t.id = f.template_id where f.id::text = p_id;
  if v_type = 'NUMBER' and v_input in ('date', 'datetime-local', 'email', 'url', 'password') then
    raise exception 'Data Type: the Item Type "%" needs the Data Type "Text Field", because its value is not a number.', v_item;
  elsif v_type = 'DROPDOWN' and exists (select 1 from summit_ide_field(p_id) f where summit_ide_column_count(f.source) <> 2) then
    raise exception 'Options or Value Source: The query needs two columns, the value to store and the text to show.';
  elsif v_type = 'NUMBER' and v_input = 'checkbox'
      and not (coalesce(v_checked, 'Y') ~ '^-?\d+(\.\d+)?$' and coalesce(v_unchecked, 'N') ~ '^-?\d+(\.\d+)?$') then
    raise exception 'Checked Value: a checkbox with the Data Type Number needs numbers as Checked Value and Unchecked Value, such as 1 and 0. Or choose the Data Type "Text Field".';
  end if;
  if v_max_length not between 1 and 1000000 then
    raise exception 'Maximum Length must be from 1 to 1000000.';
  end if;
  if coalesce(v_checked, 'Y') = coalesce(v_unchecked, 'N') then
    raise exception 'Checked Value and Unchecked Value must differ.';
  end if;

  -- What was not edited stays as it is stored, line breaks and spaces included.
  update field set help_text = case when summit_ide_same(help_text, p_help) then help_text else nullif(trim(p_help), '') end,
         placeholder = case when summit_ide_same(placeholder, p_placeholder) then placeholder else nullif(p_placeholder, '') end,
         max_length = v_max_length,
         checked_value = case when summit_ide_same(checked_value, p_checked) then checked_value else v_checked end,
         unchecked_value = case when summit_ide_same(unchecked_value, p_unchecked) then unchecked_value else v_unchecked end
   where id::text = p_id
     and not (summit_ide_same(help_text, p_help) and summit_ide_same(placeholder, p_placeholder) and max_length is not distinct from v_max_length
              and summit_ide_same(checked_value, p_checked) and summit_ide_same(unchecked_value, p_unchecked));
  return p_id;
end
$fn$;

---------------------------------------------------------------------------
-- Deletes (children first), both pages
---------------------------------------------------------------------------

delete from field_conditional where id in (-24003, -24100, -24101, -24102);
delete from page_processing_conditional where id in (-24100, -24101, -24102, -24103, -24104);
delete from validation_conditional where id in (-24100, -24101);
delete from validation where id in (-24100, -24101);
delete from conditional where id in (-24003, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107);
delete from page_processing_source_select where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24112, -24113, -24114, -24115, -24116, -24117, -24118, -24119);
delete from page_processing_source where id in (-24100, -24101, -24102, -24103, -24104, -24105);
delete from page_processing where id in (-24100, -24101, -24102, -24103, -24104, -24105);
delete from field_label where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24190, -24191, -24192, -24193, -24194, -30100, -30101, -30102, -30103, -30104);
delete from label where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24190, -24191, -24192, -24193, -24194, -30100, -30101, -30102, -30103, -30104);
delete from field_source where id in (-24003, -24004, -24199, -24001, -24002, -24101, -24102, -24103, -24104, -24190, -24191, -24192, -24193, -24194, -24195, -24196, -24197, -24198, -30105, -30106, -30107, -30108);
delete from region_field where id in (-24003, -24004, -24199, -24000, -24001, -24002, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24180, -24181, -24182, -24183, -24184, -24185, -24186, -24187, -24188, -24189, -24190, -24191, -24192, -24193, -24194, -24195, -30100, -30101, -30102, -30103, -30104, -30105, -30106, -30107, -30108);
delete from field where id in (-24003, -24004, -24199, -24000, -24001, -24002, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24180, -24181, -24182, -24183, -24184, -24185, -24186, -24187, -24188, -24189, -24190, -24191, -24192, -24193, -24194, -24195, -30100, -30101, -30102, -30103, -30104, -30105, -30106, -30107, -30108);
delete from region_source where id in (-24000);
delete from source where id in (-24005, -24003, -24004, -24199, -24000, -24001, -24002, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24112, -24113, -24114, -24115, -24180, -24181, -24182, -24183, -24184, -24185, -24186, -24187, -24188, -24189, -24190, -24191, -24192, -24193, -24194, -24195, -30105, -30106, -30107, -30108);
delete from page_region where id in (-24000, -24100);
delete from region where id in (-24000, -24100);
delete from application_page where id in (-24000, -24100);
delete from page where id in (-24000, -24100);

-- The Save CTE generates ids from these sequences.
select setval('field_seq',        greatest((select coalesce(max(id), 1) from field), 1));
select setval('region_field_seq', greatest((select coalesce(max(id), 1) from region_field), 1));
select setval('source_seq',       greatest((select coalesce(max(id), 1) from source), 1));
select setval('field_source_seq', greatest((select coalesce(max(id), 1) from field_source), 1));

---------------------------------------------------------------------------
-- Page -24000: Fields-on-region report
---------------------------------------------------------------------------

insert into page (id, template_id, "name")
values (-24000, -100, 'Fields');

insert into application_page (id, application_id, page_id, page_num)
values (-24000, -20000, -24000, 7);

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-24000, -200, 'Fields', 'body1', 'Report', 'dml_report');

insert into page_region (id, page_id, region_id, region_num)
values (-24000, -24000, -24000, 1);

-- Report source: regionId is a NUMBER field -> numeric bind, compare directly.
-- The column _id is the key for the row links, and not shown.
insert into source (id, "source")
values (-24000, 'select f.id as _id, f.name as "Field Name", coalesce((select l.text from field_label fl join label l on l.id = fl.label_id where fl.field_id = f.id order by fl.id limit 1), '''') as "Label", regexp_replace(t.description, ''^Input Item - '', '''') as "Item Type", case when exists (select 1 from field_conditional fc where fc.field_id = f.id) then ''On a condition'' when f.template_id in (-50, -60) then ''Never'' else ''Always'' end as "Shown", rf.field_num as "Order" from region_field rf join field f on rf.field_id = f.id join template t on t.id = f.template_id where rf.region_id = :regionId order by rf.field_num, rf.id');

insert into region_source (id, region_id, source_id)
values (-24000, -24000, -24000);

-- Hidden field holding the region id from the request parameter
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-24000, -60, 'regionId', 'static', 'NUMBER', null);

insert into region_field (id, region_id, field_id, field_num)
values (-24000, -24000, -24000, 1);

-- Row link -> field form in edit mode (the form derives regionId from the
-- field id, so only id: is passed)
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-24001, -50, 'fields-sprt-link', 'static', 'TEXT', 'dml_selcel');

insert into region_field (id, region_id, field_id, field_num)
values (-24001, -24000, -24001, 2);

insert into source (id, "source")
values (-24001, 'select ''-24100?pageParams=regionId:'' || :regionId || '',id:''');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-24001, -24001, -24001, 'Y');

-- Create button -> field form in create mode
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-24002, -81, 'Create', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num)
values (-24002, -24000, -24002, 3);

insert into source (id, "source")
values (-24002, 'location.href=''##__CONTEXTPATH__##/run/-20000/-24100?pageParams=id:0,regionId:'' + document.getElementById(''-24000'').value;');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-24002, -24002, -24002, 'Y');

-- Edit as list button -> all fields on one page (-36000, p15); Run page button
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-24003, -81, 'Edit as list', 'static', 'SUBMIT', 'static'),
  (-24004, -81, 'Run page',     'static', 'SUBMIT', 'dml_selcel');

insert into region_field (id, region_id, field_id, field_num) values
  (-24003, -24000, -24003, 4),
  (-24004, -24000, -24004, 5);

insert into source (id, "source") values
  (-24003, 'location.href=''##__CONTEXTPATH__##/run/-20000/-36000?regionId='' + document.getElementById(''-24000'').value;'),
  (-24004, 'select summit_ide_run_script(null, :regionId)');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-24003, -24003, -24003, 'Y'),
  (-24004, -24004, -24004, 'Y');

-- Not for a text or chart region: it has only hidden fields for its query, no input
insert into source (id, "source")
values (-24005, 'select 1 from region where id = :regionId and coalesce(code_region_type, '''') not in (''Text'', ''Chart'')');
insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-24003, -24005, 'dml_selcel', 'EXISTS');
insert into field_conditional (id, field_id, conditional_id)
values (-24003, -24003, -24003);

---------------------------------------------------------------------------
-- Page -24100: Field create/edit form
---------------------------------------------------------------------------

insert into page (id, template_id, "name")
values (-24100, -100, 'Field settings');

insert into application_page (id, application_id, page_id, page_num)
values (-24100, -20000, -24100, 8);

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-24100, -103, 'Field settings', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-24100, -24100, -24100, 1);

-- GET: populate the form
insert into source (id, "source")
values (-24100, 'select f.*, i.help_text, i.placeholder, i.max_length, i.checked_value, i.unchecked_value from summit_ide_field(:id, :regionId) f join field i on i.id = f.id');

insert into page_processing (id, page_id, processing_type_code, processing_num)
values (-24100, -24100, 'RENDER_PG1', 1);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-24100, -24100, -24100, 'dml_selrow');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-24100, -24100, 0, 'id'),
       (-24101, -24100, 1, 'regionId'),
       (-24102, -24100, 2, 'name'),
       (-24103, -24100, 3, 'field_num'),
       (-24104, -24100, 4, 'template_id'),
       (-24105, -24100, 5, 'field_type_code'),
       (-24106, -24100, 6, 'source_type_code'),
       (-24110, -24100, 7, 'source'),
       (-24107, -24100, 8, 'default_source_type_code'),
       (-24108, -24100, 9, 'default_source'),
       (-24111, -24100, 10, 'label'),
       (-24112, -24100, 11, 'label_type_code'),
       (-24113, -24100, 12, 'condition_type'),
       (-24114, -24100, 13, 'condition_source'),
       (-24115, -24100, 14, 'help_text'),
       (-24116, -24100, 15, 'placeholder'),
       (-24117, -24100, 16, 'max_length'),
       (-24118, -24100, 17, 'checked_value'),
       (-24119, -24100, 18, 'unchecked_value');

-- Fields
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code, help_text, max_length) values
  (-24100, -60, 'id',                       'static',     'NUMBER',   null, null, null),
  (-24101, -60, 'regionId',                 'static',     'NUMBER',   null, null, null),

  (-24102, -61, 'name',                     'static',     'TEXT',     null, 'Queries of this page get the value as :name. Use letters, digits and underscores, such as customer_id. The name of a button is also its text.', null),
  (-24180, -61, 'label',                    'static',     'TEXT',     null, 'Leave it blank for a hidden field or a button.', null),
  (-24181, -63, 'label_type_code',          'dml_select', 'DROPDOWN', null, 'A mandatory label only marks the field: add a validation to the page to require a value.', null),
  (-24103, -62, 'field_num',                'static',     'NUMBER',   null, 'Fields show in the order of their numbers. Leave it blank to add this one at the end.', null),

  (-24104, -63, 'template_id',              'dml_select', 'DROPDOWN', null, 'What the user sees. It also sets the data type of a drop-down, a radio group or a button. Input Item - Number takes whole numbers, Decimal Number any. A value that the user should see but not change is Display Only.', null),
  (-24105, -63, 'field_type_code',          'dml_select', 'DROPDOWN', null, 'Text for most items, also for a date or a checkbox. Number only for a number: the user cannot submit anything else, and report queries and field conditions can compare it with a number column. A drop-down, a radio group and a button have a data type of their own.', null),
  (-30100, -61, 'help_text',                'static',     'TEXT',     null, 'Shown below the input, like this text.', 4000),
  (-30101, -61, 'placeholder',              'static',     'TEXT',     null, 'An example, shown while the input is empty.', 200),
  (-30102, -62, 'max_length',               'static',     'NUMBER',   null, 'Of a text. The browser stops typing here; to be sure, add a validation as well.', null),
  (-30103, -61, 'checked_value',            'static',     'TEXT',     null, 'What a checkbox submits if it is checked. Leave both blank for Y and N, which also work for a boolean column.', 200),
  (-30104, -61, 'unchecked_value',          'static',     'TEXT',     null, 'Also saved for a value that was never set (null), as soon as the form is saved. If that is a difference, use a radio group.', 200),

  (-24106, -63, 'source_type_code',         'dml_select', 'DROPDOWN', null, 'Of the source below. For a drop-down or a radio group it is always the query of several rows.', null),
  (-24182, -64, 'source',                   'static',     'TEXT',     null, 'For a drop-down or a radio group: a query with two columns, the value to store and the text to show, for example: select id, name from country order by name. A field that the user can fill in filters the report, if it is in a report region: its query can use :name, which is null while the filter is blank. For another item: leave it blank, unless a query or text should always decide the value. Queries can use :name for a parameter or field of the page.', null),
  (-24107, -63, 'default_source_type_code', 'dml_select', 'DROPDOWN', null, 'A default value is for new rows. A value that the page loads replaces it, even if that is blank.', null),
  (-24108, -64, 'default_source',           'static',     'TEXT',     null, 'For example N, or select current_date. For a drop-down, a radio group or a checkbox: the value to store, not the text to show. Also the script of a JavaScript button, the address a report row opens (item type Link table rows to URL, without the id at the end), the text of a Help text, and the question of a button with confirmation.', null),

  (-24183, -63, 'condition_type',           'dml_select', 'DROPDOWN', null, null, null),
  (-24184, -64, 'condition_source',         'static',     'TEXT',     null, 'For example, show a Delete button only for an existing row: select 1 from customer where id = :id. This needs :id to have the data type Number; for a text field write CAST(id as VARCHAR) = :id.', null),

  (-24109, -80, 'Save',                     'static',     'SUBMIT',   null, null, null),
  (-24110, -80, 'Update',                   'static',     'SUBMIT',   null, null, null),
  (-24185, -84, 'Save without checking',    'static',     'SUBMIT',   null, null, null),
  (-24199, -81, 'Run page',                 'static',     'SUBMIT',   'dml_selcel', null, null),
  (-24111, -83, 'Delete',                   'static',     'SUBMIT',   null, null, null),

  -- Headings of the groups
  (-30105, -90, 'group_field',              'static',     'TEXT',     'static', null, null),
  (-30106, -90, 'group_input',              'static',     'TEXT',     'static', null, null),
  (-30107, -90, 'group_value',              'static',     'TEXT',     'static', null, null),
  (-30108, -90, 'group_condition',          'static',     'TEXT',     'static', null, null);

insert into region_field (id, region_id, field_id, field_num)
select field_id, -24100, field_id, row_number() over (order by n)
  from unnest(array[-24100, -24101,
                    -30105, -24102, -24180, -24181, -24103,
                    -30106, -24104, -24105, -30100, -30101, -30102, -30103, -30104,
                    -30107, -24106, -24182, -24107, -24108,
                    -30108, -24183, -24184,
                    -24109, -24110, -24185, -24199, -24111]) with ordinality t(field_id, n);

-- Labels
insert into label (id, template_id, label_type_code, text, notes) values
  (-24100, -1000, 'LEFT_MAND', 'Field Name',           'Also the bind variable / submitted parameter name'),
  (-24101, -1000, 'LEFT_OPT',  'Field Number',         'Render order within the region'),
  (-24102, -1000, 'LEFT_MAND', 'Item Type',            'Input item template; -80..-89 render as buttons'),
  (-24103, -1000, 'LEFT_MAND', 'Data Type',            'Drives bind variable typing (NUMBER -> numeric)'),
  (-24104, -1000, 'LEFT_OPT',  'Options or Value From', 'How the field value source is processed'),
  (-24105, -1000, 'LEFT_OPT',  'Default Value From',   'static if a default value is entered without a type'),
  (-24106, -1000, 'LEFT_OPT',  'Default Value Source', 'e.g. static text or button javascript'),
  (-24190, -1000, 'LEFT_OPT',  'Label',                'Text next to the field'),
  (-24191, -1000, 'LEFT_OPT',  'Label Type',           'Position, and whether the field is marked as required'),
  (-24192, -1000, 'LEFT_OPT',  'Options or Value Source', 'FIELD_SOURCE that is not a default value'),
  (-24193, -1000, 'LEFT_OPT',  'Show the Field',       'FIELD_CONDITIONAL'),
  (-24194, -1000, 'LEFT_OPT',  'Condition Query',      'Source of the FIELD_CONDITIONAL'),
  (-30100, -1000, 'LEFT_OPT',  'Help Text',            null),
  (-30101, -1000, 'LEFT_OPT',  'Placeholder',          null),
  (-30102, -1000, 'LEFT_OPT',  'Maximum Length',       null),
  (-30103, -1000, 'LEFT_OPT',  'Checked Value',        'Y if null'),
  (-30104, -1000, 'LEFT_OPT',  'Unchecked Value',      'N if null');

insert into field_label (id, field_id, label_id) values
  (-24100, -24102, -24100),
  (-24101, -24103, -24101),
  (-24102, -24104, -24102),
  (-24103, -24105, -24103),
  (-24104, -24106, -24104),
  (-24105, -24107, -24105),
  (-24106, -24108, -24106),
  (-24190, -24180, -24190),
  (-24191, -24181, -24191),
  (-24192, -24182, -24192),
  (-24193, -24183, -24193),
  (-24194, -24184, -24194),
  (-30100, -30100, -30100),
  (-30101, -30101, -30101),
  (-30102, -30102, -30102),
  (-30103, -30103, -30103),
  (-30104, -30104, -30104);

-- Dropdown option sources (two columns, bind-free).
-- Field templates = the two render field DTO classes (this also excludes the
-- old dto.entry.FieldDto template id 13).
insert into source (id, "source") values
  (-24101, 'select id, description from template where class_name in (''org.awiki.kamikaze.summit.dto.render.FieldDto'', ''org.awiki.kamikaze.summit.dto.render.DropDownFieldDto'') and description not like ''IDE - %'' or CAST(id as VARCHAR) = :template_id order by case when id = -61 then 0 when id between -79 and -62 then 1 else 2 end, id desc'),
  (-24102, 'select code, description from code_field_type order by sort_order'),
  (-24103, 'select ''static'', ''Fixed text'' union all select ''dml_select'', ''Query of several rows (drop-down options)'' union all select ''dml_selcel'', ''Query of a single value'' union all select code, description from code_source_type where code = :source_type_code and code not in (''static'', ''dml_select'', ''dml_selcel'')'),
  (-24104, 'select ''none'', ''(none)'' union all select ''static'', ''Fixed text'' union all select ''dml_selcel'', ''Query of a single value'' union all select code, description from code_source_type where code = :default_source_type_code and code not in (''static'', ''dml_selcel'')'),
  (-24181, 'select code, description from code_label_type order by sort_order'),
  (-24183, 'select ''none'', ''Always'' union all select ''EXISTS'', ''Only if the query below finds a row'' union all select ''NOTEXISTS'', ''Only if the query below finds no row'' union all select ''TEXT_TRUE'', ''Only if the query below returns the text true''');

insert into source (id, "source") values
  (-30105, '<h3 class="field-group">Field</h3>'),
  (-30106, '<h3 class="field-group">Input</h3>'),
  (-30107, '<h3 class="field-group">Value</h3>'),
  (-30108, '<h3 class="field-group">Condition</h3>');

insert into source (id, "source") values
  (-24199, 'select summit_ide_run_script(null, :regionId)');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-24199, -24199, -24199, 'Y'),
  (-24101, -24104, -24101, 'N'),
  (-24102, -24105, -24102, 'N'),
  (-24103, -24106, -24103, 'N'),
  (-24104, -24107, -24104, 'N'),
  (-24190, -24181, -24181, 'N'),
  (-24191, -24183, -24183, 'N'),
  (-30105, -30105, -30105, 'Y'),
  (-30106, -30106, -30106, 'Y'),
  (-30107, -30107, -30107, 'Y'),
  (-30108, -30108, -30108, 'Y');

-- POST: Save and Update are one function, that returns the id of the field. The
-- source_select row writes it into :id for the Save branch.
insert into source (id, "source") values
  (-24105, 'select summit_ide_save_field_input(summit_ide_save_field(:REQUEST, :id, :regionId, :name, :field_num, :template_id, :field_type_code, :source_type_code, :source, :default_source_type_code, :default_source, :label, :label_type_code, :condition_type, :condition_source), :help_text, :placeholder, :max_length, :checked_value, :unchecked_value)');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-24101, -24100, 'POST1', 1, 'Field created.'),
  (-24102, -24100, 'POST1', 2, 'Field updated.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-24101, -24101, -24105, 'dml_selcel'),
  (-24102, -24102, -24105, 'dml_selcel');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-24109, -24101, 0, 'id');

insert into source (id, "source") values
  (-24107, 'select ''true'' where :REQUEST = ''Save'' or (:REQUEST = ''Save without checking'' and not exists (select 1 from field where CAST(id as VARCHAR) = :id))'),
  (-24108, 'select ''true'' where :REQUEST = ''Update'' or (:REQUEST = ''Save without checking'' and exists (select 1 from field where CAST(id as VARCHAR) = :id))');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-24100, -24107, 'dml_selcel', 'TEXT_TRUE'),
  (-24101, -24108, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-24100, -24101, -24100),
  (-24101, -24102, -24101);

---------------------------------------------------------------------------
-- Delete: fields are the leaf of the hierarchy, so this deletes everything
-- that belongs to the field.
---------------------------------------------------------------------------

insert into source (id, "source") values
  (-24112, 'select summit_ide_delete_field(:id, :regionId)'),
  (-24113, 'select ''true'' where :REQUEST = ''Delete''');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message)
values (-24104, -24100, 'POST1', 3, 'Field deleted.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-24104, -24104, -24112, 'dml_selcel');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-24105, -24113, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id)
values (-24103, -24104, -24105);

---------------------------------------------------------------------------
-- Validations: run on POST before any processing, gated to Save/Update.
---------------------------------------------------------------------------

insert into source (id, "source")
values (-24114, 'select ''true'' where :REQUEST <> ''Delete''');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-24106, -24114, 'dml_selcel', 'TEXT_TRUE');

insert into validation (id, page_id, "name", validation_num, validation_type_code, field_name, error_message) values
  (-24100, -24100, 'name not null',      1, 'NOT_NULL', 'name',      'Field Name is required.');

insert into validation_conditional (id, validation_id, conditional_id) values
  (-24100, -24100, -24106);

---------------------------------------------------------------------------
-- Branches: after a Save, land on the NEW field's edit page (the POST1
-- write-back replaced :id with the generated id); after an Update or Delete,
-- land back on the Fields-on-Region report. The :name variables in the
-- static URL templates substitute from the (post-write-back) submitted form.
---------------------------------------------------------------------------

insert into code_processing_type
select 'BRANCH1', 'Page Branch After Page POST Processing', 3
where not exists (select 1 from code_processing_type where code = 'BRANCH1');

insert into source (id, "source") values
  (-24110, 'select ''true'' where :REQUEST in (''Update'', ''Delete'')'),
  (-24111, '/run/-20000/-24000?regionId=:regionId'),
  (-24115, '/run/-20000/-24100?id=:id');

insert into page_processing (id, page_id, processing_type_code, processing_num) values
  (-24105, -24100, 'BRANCH1', 4),
  (-24103, -24100, 'BRANCH1', 5);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-24105, -24105, -24115, 'static'),
  (-24103, -24103, -24111, 'static');

-- The Save branch is first, and also takes any other button that is not Update or Delete.
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-24107, -24110, 'dml_selcel', 'NOTEXISTS'),
  (-24104, -24110, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-24104, -24105, -24107),
  (-24102, -24103, -24104);

-- Conditional button display: Save when creating, Update when editing.
insert into source (id, "source")
values (-24109, 'select 1 from field where id = :id');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-24102, -24109, 'dml_selcel', 'NOTEXISTS'),
  (-24103, -24109, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id) values
  (-24100, -24109, -24102),  -- Save   : shown when the field does not exist
  (-24101, -24110, -24103),  -- Update : shown when the field exists
  (-24102, -24111, -24103);  -- Delete : shown when the field exists (leaf, no gate needed)

COMMIT;
