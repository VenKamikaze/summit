/* Summit IDE (application -20000) - Page 4: Page create/edit form.
 *
 * Makes the old empty "Create New Page" stub (-20102) a real form.
 *
 * /run/-20000/-20102?pageParams=id:0,applicationId:<appId>  -> blank form, Save
 * /run/-20000/-20102?pageParams=id:<pageId>                 -> populated form, Update
 *
 * Reached from the page overview (-28000) with the page id (edit mode; the applicationId
 * is derived from the page id by the render query), and from the Create button of the
 * Pages-in-Application report (-20002) with id:0 plus the applicationId.
 *
 * This page owns the PAGE/APPLICATION_PAGE rows for -20102 (moved out of
 * summitdev-20241102.sql) - load that file first, then this one.
 * ID block for the new rows: -22000..-22099. Re-runnable.
 *
 * First multi-table insert in the IDE: Save creates PAGE and APPLICATION_PAGE
 * in one dml_modify source via a Postgres data-modifying CTE. Verified against
 * the runtime before committing to the approach:
 *  - the bind scraper (BindVarServiceImpl) is a plain :word regex, no SQL
 *    parsing, so the CTE syntax is invisible to it. The usual quoted-literal
 *    trap still applies: a bind is hidden if the next quoted literal starts
 *    with a non-word char - here the only literals after binds are sequence
 *    names ('application_page_seq'), which start with a word char. Checked.
 *  - dml_modify executes via NamedParameterJdbcTemplate.update(), which
 *    happily runs a WITH ... INSERT statement.
 * Standard bind rules apply (doc/ide-plan.md): page-processing binds are
 * always VARCHAR -> CAST(col as VARCHAR) = :bind / CAST(:bind as NUMERIC).
 */

START TRANSACTION;

-- Run button, see the end of this file
delete from field_conditional where id = -36101;
delete from conditional where id = -36101;
delete from field_source where id = -36101;
delete from region_field where id = -36101;
delete from field where id = -36101;
delete from source where id in (-36101, -36111);

-- Buttons to the pages of summitdev-20261224-ide-p9-lifecycle.sql, see the end of this file
delete from field_conditional where id in (-22050, -22051);
delete from conditional where id in (-22050, -22051, -22053);
delete from field_source where id in (-22050, -22051);
delete from region_field where id in (-22050, -22051);
delete from field where id in (-22050, -22051);
delete from source where id in (-22050, -22051, -22052, -22053);

delete from field_conditional where id in (-22000, -22001, -22002, -22003, -22009);
delete from page_processing_conditional where id in (-22000, -22001, -22002, -22003, -22004);
delete from validation_conditional where id in (-22000);
delete from validation where id in (-22000);
delete from conditional where id in (-22000, -22001, -22002, -22003, -22004, -22005, -22006, -22007, -22008, -22009);
delete from page_processing_source_select where id in (-22000, -22001, -22002, -22003, -22004, -22005);
delete from page_processing_source where id in (-22000, -22001, -22002, -22003, -22004, -22005);
delete from page_processing where id in (-22000, -22001, -22002, -22003, -22004, -22005);
delete from field_label where id in (-22000, -22001, -22002);
delete from label where id in (-22000, -22001, -22002);
delete from field_source where id in (-22001, -22007, -22009, -22003);
delete from region_field where id in (-22000, -22001, -22002, -22003, -22004, -22005, -22006, -22007, -22008, -22009);
delete from field where id in (-22000, -22001, -22002, -22003, -22004, -22005, -22006, -22007, -22008, -22009);
delete from source where id in (-22000, -22001, -22002, -22003, -22004, -22005, -22006, -22007, -22008, -22009, -22010, -22011, -22012, -22013, -22014, -22015, -22016, -22017, -22018);
delete from page_region where id = -22000;
delete from region where id = -22000;
delete from application_page where id = -20102;
delete from page where id = -20102;

-- The Save CTE generates ids from these sequences; make sure they are ahead
-- of every manually-inserted row (metadata ids are negative, test data isn't).
select setval('page_seq', greatest((select coalesce(max(id), 1) from page), 1));
select setval('application_page_seq', greatest((select coalesce(max(id), 1) from application_page), 1));

-- Page (template -100 = Summit Standard Page Style 1). Keeps the stub's id
-- -20102 because the pages report's links already target it.
insert into page (id, template_id, "name")
values (-20102, -100, 'Page settings');

insert into application_page (id, application_id, page_id, page_num)
values (-20102, -20000, -20102, 4);

-- Form region (template -103 = Summit - Internal Edit - Form Region)
insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-22000, -103, 'Page settings', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-22000, -20102, -22000, 1);

---------------------------------------------------------------------------
-- GET: populate the form fields from PAGE + APPLICATION_PAGE when :id is given
---------------------------------------------------------------------------

insert into source (id, "source")
values (-22000, 'select * from summit_ide_page(:id, :applicationId)');

insert into page_processing (id, page_id, processing_type_code, processing_num)
values (-22000, -20102, 'RENDER_PG1', 1);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-22000, -22000, -22000, 'dml_selrow');

-- Map result columns to fields by index; names must match the field names.
-- applicationId is populated from the join in edit mode (the row link only
-- passes id:), and from the pageParams in create mode.
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-22000, -22000, 0, 'id'),
       (-22001, -22000, 1, 'applicationId'),
       (-22002, -22000, 2, 'name'),
       (-22003, -22000, 3, 'page_num'),
       (-22004, -22000, 4, 'template_id');

---------------------------------------------------------------------------
-- Fields
---------------------------------------------------------------------------

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-22000, -60, 'id',            'static',     'NUMBER',   null),
  (-22001, -60, 'applicationId', 'static',     'NUMBER',   null),
  (-22002, -61, 'name',          'static',     'TEXT',     null),
  (-22003, -62, 'page_num',      'static',     'NUMBER',   'dml_selcel'),
  (-22004, -63, 'template_id',   'dml_select', 'DROPDOWN', null),
  (-22005, -80, 'Save',          'static',     'SUBMIT',   null),
  (-22006, -80, 'Update',        'static',     'SUBMIT',   null),
  (-22007, -81, 'Regions',       'static',     'SUBMIT',   'static'),
  (-22008, -83, 'Delete',        'static',     'SUBMIT',   null);

insert into region_field (id, region_id, field_id, field_num) values
  (-22000, -22000, -22000, 1),
  (-22001, -22000, -22001, 2),
  (-22002, -22000, -22002, 3),
  (-22003, -22000, -22003, 4),
  (-22004, -22000, -22004, 5),
  (-22005, -22000, -22005, 6),
  (-22006, -22000, -22006, 7),
  (-22007, -22000, -22007, 8),
  (-22008, -22000, -22008, 22);

-- Labels for the editable fields
insert into label (id, template_id, label_type_code, text, notes) values
  (-22000, -1000, 'LEFT_OPT',  'Page Name',     'Human readable page name'),
  (-22001, -1000, 'LEFT_MAND', 'Page Number',   'Page number within the application'),
  (-22002, -1000, 'LEFT_MAND', 'Page Template', 'Page-level template (class PageDto)');

insert into field_label (id, field_id, label_id) values
  (-22000, -22002, -22000),
  (-22001, -22003, -22001),
  (-22002, -22004, -22002);

-- Dropdown options: page-level templates from the TEMPLATE table.
-- Exactly two columns (key, display value), processed with dml_select.
insert into source (id, "source")
values (-22001, 'select id, description from template where class_name = ''org.awiki.kamikaze.summit.dto.render.PageDto'' or CAST(id as VARCHAR) = :template_id order by id desc');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-22001, -22004, -22001, 'N');

-- Regions button: navigate to the regions-on-page report (IDE page 5) for
-- this page. Element id '-22000' is the hidden id field.
insert into source (id, "source")
values (-22007, 'location.href=''##__CONTEXTPATH__##/run/-20000/-23000?pageParams=pageId:'' + document.getElementById(''-22000'').value;');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-22007, -22007, -22007, 'Y');

-- A new page gets the next free number
insert into source (id, "source")
values (-22018, 'select greatest(coalesce(max(page_num), 0), 0) + 1 from application_page where CAST(application_id as VARCHAR) = :applicationId');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-22003, -22003, -22018, 'Y');

---------------------------------------------------------------------------
-- POST: Save = INSERT into PAGE + APPLICATION_PAGE (one CTE), Update = both.
-- The Save CTE is run as dml_selcel so the generated page id is selected
-- back; the source_select row writes it into :id for the Save branch.
-- Both lock the application row, as everything that picks a page number does.
---------------------------------------------------------------------------

insert into source (id, "source") values
  (-22002, 'select summit_ide_save_page(:id, :applicationId, :name, :page_num, :template_id)');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-22001, -20102, 'POST1', 1, 'Page created.'),
  (-22002, -20102, 'POST1', 2, 'Page updated.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-22001, -22001, -22002, 'dml_selcel'),
  (-22002, -22002, -22002, 'dml_selcel');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-22005, -22001, 0, 'id');

-- Run the INSERT only for Save, the UPDATE only for Update.
insert into source (id, "source") values
  (-22004, 'select ''true'' where :REQUEST = ''Save'''),
  (-22005, 'select ''true'' where :REQUEST = ''Update''');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-22000, -22004, 'dml_selcel', 'TEXT_TRUE'),
  (-22001, -22005, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-22000, -22001, -22000),
  (-22001, -22002, -22001);

---------------------------------------------------------------------------
-- Delete: remove PAGE + APPLICATION_PAGE in one CTE. The button only shows
-- when the page has no regions, page processings or validations (bottom-up).
---------------------------------------------------------------------------

insert into source (id, "source") values
  (-22010, 'select summit_ide_delete_page(:id, :applicationId)'),
  (-22011, 'select ''true'' where :REQUEST = ''Delete''');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message)
values (-22004, -20102, 'POST1', 3, 'Page deleted.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-22004, -22004, -22010, 'dml_selcel');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-22005, -22011, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id)
values (-22003, -22004, -22005);

---------------------------------------------------------------------------
-- Validations: run on POST before any processing, gated to Save/Update.
---------------------------------------------------------------------------

insert into source (id, "source")
values (-22013, 'select ''true'' where :REQUEST in (''Save'', ''Update'')');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-22007, -22013, 'dml_selcel', 'TEXT_TRUE');

insert into validation (id, page_id, "name", validation_num, validation_type_code, field_name, error_message)
values (-22000, -20102, 'page_num not null', 1, 'NOT_NULL', 'page_num', 'Page Number is required.');

insert into validation_conditional (id, validation_id, conditional_id)
values (-22000, -22000, -22007);

---------------------------------------------------------------------------
-- Branches: after a Save or Update, land on the page overview (-28000, p8;
-- the POST1 write-back replaced :id with the generated id); after a Delete,
-- land back on the Pages-in-Application report. The :name variables in the
-- static URL templates substitute from the (post-write-back) submitted form.
---------------------------------------------------------------------------

insert into code_processing_type
select 'BRANCH1', 'Page Branch After Page POST Processing', 3
where not exists (select 1 from code_processing_type where code = 'BRANCH1');

insert into source (id, "source") values
  (-22008, 'select ''true'' where :REQUEST = ''Delete'''),
  (-22009, '/run/-20000/-20002?applicationId=:applicationId'),
  (-22014, '/run/-20000/-28000?applicationId=:applicationId&id=:id'),
  (-22015, 'select ''true'' where :REQUEST in (''Save'', ''Update'')');

insert into page_processing (id, page_id, processing_type_code, processing_num) values
  (-22005, -20102, 'BRANCH1', 4),
  (-22003, -20102, 'BRANCH1', 5);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-22005, -22005, -22014, 'static'),
  (-22003, -22003, -22009, 'static');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-22008, -22015, 'dml_selcel', 'TEXT_TRUE'),
  (-22004, -22008, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-22004, -22005, -22008),
  (-22002, -22003, -22004);

---------------------------------------------------------------------------
-- Conditional button display: Save when creating, Update + Regions when editing
---------------------------------------------------------------------------

-- Field conditional: binds come from the region's FIELDS (typed), so compare
-- the numeric column directly. id:0 in create mode matches no page.
insert into source (id, "source")
values (-22006, 'select 1 from page where id = :id');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-22002, -22006, 'dml_selcel', 'NOTEXISTS'),
  (-22003, -22006, 'dml_selcel', 'EXISTS');

-- Delete only shows when the page exists AND has no regions, page processings
-- or validations: deletes are bottom-up (no cascade) for now.
insert into source (id, "source")
values (-22012, 'select 1 from page p where p.id = :id and not exists (select 1 from page_region pr where pr.page_id = p.id) and not exists (select 1 from page_processing pp where pp.page_id = p.id) and not exists (select 1 from validation v where v.page_id = p.id) and summit_ide_delete_warning(''page'', p.id, summit_ide_to_id(CAST(:applicationId as VARCHAR))) is null');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-22006, -22012, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id) values
  (-22000, -22005, -22002),  -- Save    : shown when the page does not exist
  (-22001, -22006, -22003),  -- Update  : shown when the page exists
  (-22002, -22007, -22003),  -- Regions : shown when the page exists
  (-22003, -22008, -22006);  -- Delete  : shown when the page exists with no regions/processings/validations

---------------------------------------------------------------------------
-- Copy and delete with contents: the pages are in summitdev-20261224-ide-p9-lifecycle.sql
---------------------------------------------------------------------------

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-22050, -81, 'Copy', 'static', 'SUBMIT', 'static'),
  (-22051, -81, 'Delete with contents', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-22050, -22000, -22050, 20),
  (-22051, -22000, -22051, 21);

insert into source (id, "source") values
  (-22050, 'location.href=''##__CONTEXTPATH__##/run/-20000/-29400?id='' + document.getElementById(''-22000'').value + ''&applicationId='' + document.getElementById(''-22001'').value;'),
  (-22051, 'location.href=''##__CONTEXTPATH__##/run/-20000/-29500?id='' + document.getElementById(''-22000'').value + ''&applicationId='' + document.getElementById(''-22001'').value;');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-22050, -22050, -22050, 'Y'),
  (-22051, -22051, -22051, 'Y');

-- Delete with contents takes the place of Delete. Pages of the IDE cannot be deleted.
insert into source (id, "source")
values (-22052, 'select 1 from page p where p.id = :id and (exists (select 1 from page_region pr where pr.page_id = p.id) or exists (select 1 from page_processing pp where pp.page_id = p.id) or exists (select 1 from validation v where v.page_id = p.id) or summit_ide_delete_warning(''page'', p.id, summit_ide_to_id(CAST(:applicationId as VARCHAR))) is not null) and not exists (select 1 from application_page ap where ap.page_id = p.id and ap.application_id in (-20000, -1))');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-22051, -22052, 'dml_selcel', 'EXISTS');

-- A copy of an IDE page would be outside its access control (summit.ide.access).
insert into source (id, "source")
values (-22053, 'select 1 from page p where p.id = :id and not summit_ide_has_ide_page(''page'', p.id)');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-22053, -22053, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id) values
  (-22050, -22050, -22053),
  (-22051, -22051, -22051);

-- Instead of Delete: why it is not offered.
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-22009, -90, 'help_delete', 'dml_selcel', 'TEXT', null);

insert into region_field (id, region_id, field_id, field_num)
values (-22009, -22000, -22009, 30);

insert into source (id, "source") values
  (-22016, 'select coalesce(''To delete this page, first delete its '' || string_agg(what || '' ('' || n || '')'', '', '' order by what) || ''. Or choose Delete with contents.'', ''Without this page, more people can open others. Choose Delete with contents to see which.'') from (select ''regions'' as what, count(*) as n from page_region where CAST(page_id as VARCHAR) = :id union all select ''processing'', count(*) from page_processing where CAST(page_id as VARCHAR) = :id union all select ''validations'', count(*) from validation where CAST(page_id as VARCHAR) = :id) parts where n > 0'),
  (-22017, 'select 1 from page p where p.id = :id and (exists (select 1 from page_region pr where pr.page_id = p.id) or exists (select 1 from page_processing pp where pp.page_id = p.id) or exists (select 1 from validation v where v.page_id = p.id) or summit_ide_delete_warning(''page'', p.id, summit_ide_to_id(CAST(:applicationId as VARCHAR))) is not null) and not exists (select 1 from application_page ap where ap.page_id = p.id and ap.application_id in (-20000, -1))');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-22009, -22009, -22016, 'N');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-22009, -22017, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id)
values (-22009, -22009, -22009);

-- Run page: opens it in a new tab.
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-36101, -81, 'Run page', 'static', 'SUBMIT', 'dml_selcel');

insert into region_field (id, region_id, field_id, field_num)
values (-36101, -22000, -36101, 10);

insert into source (id, "source") values
  (-36101, 'select summit_ide_run_script(:id, null, :applicationId)'),
  (-36111, 'select 1 from page where id = :id');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-36101, -36101, -36101, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-36101, -36111, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id)
values (-36101, -36101, -36101);

COMMIT;
