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
 * Form fields: name, label, field_num, template dropdown (field templates = the two
 * render field DTO class_names), field-type dropdown (CODE_*), the source of the value or
 * the options, the default value, and when to show the field.
 *
 * Saving goes through summit_ide_save_field (summitdev-20261224-ide-p8-1-functions.sql), which
 * maintains FIELD, REGION_FIELD, the two FIELD_SOURCE rows (value or options, and default value),
 * the label and the display condition, and rejects SQL with errors unless the user chose
 * "Save without checking". The dropdowns have a 'none' option for what is optional.
 */

START TRANSACTION;

---------------------------------------------------------------------------
-- Deletes (children first), both pages
---------------------------------------------------------------------------

delete from field_conditional where id in (-24100, -24101, -24102);
delete from page_processing_conditional where id in (-24100, -24101, -24102, -24103, -24104);
delete from validation_conditional where id in (-24100, -24101);
delete from validation where id in (-24100, -24101);
delete from conditional where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107);
delete from page_processing_source_select where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24112, -24113, -24114);
delete from page_processing_source where id in (-24100, -24101, -24102, -24103, -24104, -24105);
delete from page_processing where id in (-24100, -24101, -24102, -24103, -24104, -24105);
delete from field_label where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24190, -24191, -24192, -24193, -24194);
delete from label where id in (-24100, -24101, -24102, -24103, -24104, -24105, -24106, -24190, -24191, -24192, -24193, -24194);
delete from field_source where id in (-24001, -24002, -24101, -24102, -24103, -24104, -24190, -24191, -24192, -24193, -24194, -24195, -24196, -24197, -24198);
delete from region_field where id in (-24000, -24001, -24002, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24180, -24181, -24182, -24183, -24184, -24185, -24186, -24187, -24188, -24189, -24190, -24191, -24192, -24193, -24194, -24195);
delete from field where id in (-24000, -24001, -24002, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24180, -24181, -24182, -24183, -24184, -24185, -24186, -24187, -24188, -24189, -24190, -24191, -24192, -24193, -24194, -24195);
delete from region_source where id in (-24000);
delete from source where id in (-24000, -24001, -24002, -24100, -24101, -24102, -24103, -24104, -24105, -24106, -24107, -24108, -24109, -24110, -24111, -24112, -24113, -24114, -24115, -24180, -24181, -24182, -24183, -24184, -24185, -24186, -24187, -24188, -24189, -24190, -24191, -24192, -24193, -24194, -24195);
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
-- First column MUST be aliased plain lowercase 'id' for row links.
insert into source (id, "source")
values (-24000, 'select f.id, f.name as "Field Name", rf.field_num as "Field Number", f.field_type_code as "Field Type" from region_field rf join field f on rf.field_id = f.id where rf.region_id = :regionId order by rf.field_num');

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
values (-24100, 'select * from summit_ide_field(:id, :regionId)');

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
       (-24114, -24100, 13, 'condition_source');

-- Fields
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-24100, -60, 'id',                       'static',     'NUMBER',   null),
  (-24101, -60, 'regionId',                 'static',     'NUMBER',   null),
  (-24102, -61, 'name',                     'static',     'TEXT',     null),
  (-24103, -62, 'field_num',                'static',     'NUMBER',   null),
  (-24104, -63, 'template_id',              'dml_select', 'DROPDOWN', null),
  (-24105, -63, 'field_type_code',          'dml_select', 'DROPDOWN', null),
  (-24106, -63, 'source_type_code',         'dml_select', 'DROPDOWN', null),
  (-24107, -63, 'default_source_type_code', 'dml_select', 'DROPDOWN', null),
  (-24108, -64, 'default_source',           'static',     'TEXT',     null),
  (-24109, -80, 'Save',                     'static',     'SUBMIT',   null),
  (-24110, -80, 'Update',                   'static',     'SUBMIT',   null),
  (-24111, -83, 'Delete',                   'static',     'SUBMIT',   null),
  (-24180, -61, 'label',                    'static',     'TEXT',     null),
  (-24181, -63, 'label_type_code',          'dml_select', 'DROPDOWN', null),
  (-24182, -64, 'source',                   'static',     'TEXT',     null),
  (-24183, -63, 'condition_type',           'dml_select', 'DROPDOWN', null),
  (-24184, -64, 'condition_source',         'static',     'TEXT',     null),
  (-24185, -84, 'Save without checking',    'static',     'SUBMIT',   null),
  (-24190, -90, 'help_name',                'static',     'TEXT',     'static'),
  (-24191, -90, 'help_label',               'static',     'TEXT',     'static'),
  (-24192, -90, 'help_type',                'static',     'TEXT',     'static'),
  (-24193, -90, 'help_source',              'static',     'TEXT',     'static'),
  (-24194, -90, 'help_default',             'static',     'TEXT',     'static'),
  (-24195, -90, 'help_condition',           'static',     'TEXT',     'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-24100, -24100, -24100, 1),
  (-24101, -24100, -24101, 2),
  (-24102, -24100, -24102, 3),
  (-24190, -24100, -24190, 4),
  (-24180, -24100, -24180, 5),
  (-24181, -24100, -24181, 6),
  (-24191, -24100, -24191, 7),
  (-24103, -24100, -24103, 8),
  (-24105, -24100, -24105, 9),
  (-24104, -24100, -24104, 10),
  (-24192, -24100, -24192, 11),
  (-24106, -24100, -24106, 12),
  (-24182, -24100, -24182, 13),
  (-24193, -24100, -24193, 14),
  (-24107, -24100, -24107, 15),
  (-24108, -24100, -24108, 16),
  (-24194, -24100, -24194, 17),
  (-24183, -24100, -24183, 18),
  (-24184, -24100, -24184, 19),
  (-24195, -24100, -24195, 20),
  (-24109, -24100, -24109, 21),
  (-24110, -24100, -24110, 22),
  (-24185, -24100, -24185, 23),
  (-24111, -24100, -24111, 24);

-- Labels
insert into label (id, template_id, label_type_code, text, notes) values
  (-24100, -1000, 'LEFT_OPT',  'Field Name',           'Also the bind variable / submitted parameter name'),
  (-24101, -1000, 'LEFT_OPT', 'Field Number',         'Render order within the region'),
  (-24102, -1000, 'LEFT_MAND', 'Field Template',       'Input item template; -80..-89 render as buttons'),
  (-24103, -1000, 'LEFT_MAND', 'Field Type',           'Drives bind variable typing (NUMBER -> numeric)'),
  (-24104, -1000, 'LEFT_OPT',  'Options or Value From', 'How the field value source is processed'),
  (-24105, -1000, 'LEFT_OPT',  'Default Value From',   'static if a default value is entered without a type'),
  (-24106, -1000, 'LEFT_OPT',  'Default Value Source', 'e.g. static text or button javascript'),
  (-24190, -1000, 'LEFT_OPT',  'Label',                'Text next to the field'),
  (-24191, -1000, 'LEFT_OPT',  'Label Type',           'Position, and whether the field is marked as required'),
  (-24192, -1000, 'LEFT_OPT',  'Options or Value Source', 'FIELD_SOURCE that is not a default value'),
  (-24193, -1000, 'LEFT_OPT',  'Show the Field',       'FIELD_CONDITIONAL'),
  (-24194, -1000, 'LEFT_OPT',  'Condition Query',      'Source of the FIELD_CONDITIONAL');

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
  (-24194, -24184, -24194);

-- Dropdown option sources (two columns, bind-free).
-- Field templates = the two render field DTO classes (this also excludes the
-- old dto.entry.FieldDto template id 13).
insert into source (id, "source") values
  (-24101, 'select id, description from template where class_name in (''org.awiki.kamikaze.summit.dto.render.FieldDto'', ''org.awiki.kamikaze.summit.dto.render.DropDownFieldDto'') or CAST(id as VARCHAR) = :template_id order by case id when -61 then 0 else 1 end, id desc'),
  (-24102, 'select code, description from code_field_type order by sort_order'),
  (-24103, 'select ''static'', ''Fixed text'' union all select ''dml_select'', ''Query of several rows (drop-down options)'' union all select ''dml_selcel'', ''Query of a single value'' union all select code, description from code_source_type where code = :source_type_code and code not in (''static'', ''dml_select'', ''dml_selcel'')'),
  (-24104, 'select ''none'', ''(none)'' union all select ''static'', ''Fixed text'' union all select ''dml_selcel'', ''Query of a single value'' union all select code, description from code_source_type where code = :default_source_type_code and code not in (''static'', ''dml_selcel'')'),
  (-24181, 'select code, description from code_label_type order by sort_order'),
  (-24183, 'select ''none'', ''Always'' union all select ''EXISTS'', ''Only if the query below finds a row'' union all select ''NOTEXISTS'', ''Only if the query below finds no row'' union all select ''TEXT_TRUE'', ''Only if the query below returns the text true''');

-- Help texts
insert into source (id, "source") values
  (-24190, 'Queries of this page get the value as :name. Use letters, digits and underscores, such as customer_id. The name of a button is also its text.'),
  (-24191, 'Leave the label blank for a hidden field or a button. A mandatory label only marks the field: add a validation to the page to require a value.'),
  (-24192, 'A Whole Number field is a number in report queries and field conditions; everything else is text. A drop-down or a button needs both the type and a template for it.'),
  (-24193, 'For a drop-down: a query with two columns, the value to store and the text to show, for example: select id, name from country order by name. For another field: leave it blank, unless a query or text should always decide the value. Queries can use :name for a parameter or field of the page.'),
  (-24194, 'The value if nothing else sets one. Also the script of a JavaScript button, the address a report row opens (template Link table rows to URL, without the id at the end), the text of a Help text, and the question of a button with confirmation.'),
  (-24195, 'For example, show a Delete button only for an existing row: select 1 from customer where id = :id. This needs :id to be a Whole Number field; for a text field write CAST(id as VARCHAR) = :id.');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-24101, -24104, -24101, 'N'),
  (-24102, -24105, -24102, 'N'),
  (-24103, -24106, -24103, 'N'),
  (-24104, -24107, -24104, 'N'),
  (-24190, -24181, -24181, 'N'),
  (-24191, -24183, -24183, 'N'),
  (-24192, -24190, -24190, 'Y'),
  (-24193, -24191, -24191, 'Y'),
  (-24194, -24192, -24192, 'Y'),
  (-24195, -24193, -24193, 'Y'),
  (-24196, -24194, -24194, 'Y'),
  (-24197, -24195, -24195, 'Y');

-- POST: Save and Update are one function, that returns the id of the field. The
-- source_select row writes it into :id for the Save branch.
insert into source (id, "source") values
  (-24105, 'select summit_ide_save_field(:REQUEST, :id, :regionId, :name, :field_num, :template_id, :field_type_code, :source_type_code, :source, :default_source_type_code, :default_source, :label, :label_type_code, :condition_type, :condition_source)');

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
-- Field name is validated even though its label is optional: it is the bind
-- variable / submitted parameter name, so it is functionally required.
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
