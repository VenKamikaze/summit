/* Summit IDE (application -20000) - Page 5: Regions-on-page report + region
 * create/edit form.
 *
 * Report:  /run/-20000/-23000?pageParams=pageId:<pageId>
 *   Reached from the page form's (-20102) Regions button. Row click -> region
 *   form in edit mode (id:), Create button -> create mode (id:0,pageId:<id>).
 * Form:    /run/-20000/-23100?pageParams=id:0,pageId:<pageId>  (create)
 *          /run/-20000/-23100?pageParams=id:<regionId>         (edit)
 *          With applicationId:<id> it leads back to a page of several applications in that one.
 *
 * ID blocks: report -23000..-23099, form -23100..-23199. Re-runnable.
 *
 * Save creates REGION + PAGE_REGION + SOURCE + REGION_SOURCE in one
 * dml_modify data-modifying CTE (4 tables; the page form's 2-table CTE
 * pattern from summitdev-20260702-ide-p4-page-form.sql, extended). Update
 * updates REGION, PAGE_REGION.region_num and the linked SOURCE in one CTE.
 * All quoted literals that follow binds are sequence names (word-char start),
 * so the bind scraper sees every bind - see doc/ide-plan.md.
 *
 * First-pass limitations (documented, not bugs):
 *  - A SOURCE row is always created on Save, even when empty (e.g. for a
 *    static Form region that doesn't need one). Harmless: form region source
 *    processing is unimplemented ("Found a Form ! FIXME" noise).
 *  - Update only touches a SOURCE reachable via REGION_SOURCE; editing a
 *    hand-authored region that has no REGION_SOURCE link leaves the source
 *    field unsaved (0 rows updated).
 *  - Region type / source type are chosen independently; picking Report +
 *    static (or a report source whose binds have no matching fields) produces
 *    a region that won't render - same freedom (and rope) as hand-written SQL.
 */

START TRANSACTION;

-- Run button, see the end of this file
delete from field_conditional where id = -36102;
delete from conditional where id = -36102;
delete from field_source where id = -36102;
delete from region_field where id = -36102;
delete from field where id = -36102;
delete from source where id in (-36102, -36112);

-- Buttons to the pages of summitdev-20261224-ide-p9-lifecycle.sql, see the end of this file
delete from field_conditional where id in (-23150);
delete from conditional where id in (-23150);
delete from field_source where id in (-23150);
delete from region_field where id in (-23150);
delete from field where id in (-23150);
delete from source where id in (-23150, -23151);

-- Content, width and display condition of a region: ids -34000 to -34099
delete from field_label where id between -34099 and -34000;
delete from label where id between -34099 and -34000;
delete from field_source where id between -34099 and -34000;
delete from page_processing_source_select where id between -34099 and -34000;
delete from region_field where id between -34099 and -34000;
delete from field where id between -34099 and -34000;
delete from source where id between -34099 and -34000;

-- Textarea field template for the multi-line SQL source. Owned by
-- setup-backend.sql on fresh databases; created here if missing so this file
-- can be applied to existing databases. Insert-if-missing rather than
-- delete-and-insert because fields outside this file may reference it later.
insert into template
select -64, null, 'Input Item - TextArea', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<textarea name="##__NAME__##" id="##__ID__##" rows="10" cols="80">
##__DATA__##</textarea>##__LABEL-RIGHT__##</div>'
 where not exists (select 1 from template where id = -64);

---------------------------------------------------------------------------
-- Deletes (children first), both pages
---------------------------------------------------------------------------

delete from field_conditional where id in (-23100, -23101, -23102, -23103, -23194);
delete from page_processing_conditional where id in (-23100, -23101, -23102, -23103, -23104, -23190);
delete from validation_conditional where id in (-23100);
delete from validation where id in (-23100);
delete from conditional where id in (-23100, -23101, -23102, -23103, -23104, -23105, -23106, -23107, -23108, -23190, -23194);
delete from page_processing_source_select where id in (-23100, -23101, -23102, -23103, -23104, -23105, -23106, -23107, -23108, -23109);
delete from page_processing_source where id in (-23100, -23101, -23102, -23103, -23104, -23105, -23190);
delete from page_processing where id in (-23100, -23101, -23102, -23103, -23104, -23105, -23190);
delete from field_label where id in (-23100, -23101, -23102, -23103, -23104, -23105, -23106);
delete from label where id in (-23100, -23101, -23102, -23103, -23104, -23105, -23106);
delete from field_source where id in (-23001, -23002, -23101, -23102, -23103, -23104, -23105, -23191, -23192, -23193, -23194);
delete from region_field where id in (-23000, -23001, -23002, -23100, -23101, -23102, -23103, -23104, -23105, -23106, -23107, -23108, -23109, -23110, -23111, -23112, -23190, -23191, -23192, -23193, -23194, -23195);
delete from field where id in (-23000, -23001, -23002, -23100, -23101, -23102, -23103, -23104, -23105, -23106, -23107, -23108, -23109, -23110, -23111, -23112, -23190, -23191, -23192, -23193, -23194, -23195);
delete from region_source where id in (-23000);
delete from source where id in (-23000, -23001, -23002, -23100, -23101, -23102, -23103, -23104, -23105, -23106, -23107, -23108, -23109, -23110, -23112, -23113, -23114, -23115, -23116, -23117, -23118, -23190, -23191, -23192, -23193, -23194, -23195, -23196);
delete from page_region where id in (-23000, -23100);
delete from region where id in (-23000, -23100);
delete from application_page where id in (-23000, -23100);
delete from page where id in (-23000, -23100);

-- The Save CTE generates ids from these sequences.
select setval('region_seq',        greatest((select coalesce(max(id), 1) from region), 1));
select setval('page_region_seq',   greatest((select coalesce(max(id), 1) from page_region), 1));
select setval('source_seq',        greatest((select coalesce(max(id), 1) from source), 1));
select setval('region_source_seq', greatest((select coalesce(max(id), 1) from region_source), 1));

---------------------------------------------------------------------------
-- Page -23000: Regions-on-page report
---------------------------------------------------------------------------

insert into page (id, template_id, "name")
values (-23000, -100, 'Regions');

insert into application_page (id, application_id, page_id, page_num)
values (-23000, -20000, -23000, 5);

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-23000, -200, 'Regions', 'body1', 'Report', 'dml_report');

insert into page_region (id, page_id, region_id, region_num)
values (-23000, -23000, -23000, 1);

-- Report source: binds come from the region's FIELDS (pageId is a NUMBER
-- field -> numeric bind), so compare the numeric column directly.
-- The column _id is the key for the row links, and not shown.
insert into source (id, "source")
values (-23000, 'select r.id as _id, r.name as "Region Name", pr.region_num as "Region Number", r.code_region_type as "Region Type" from page_region pr join region r on pr.region_id = r.id where pr.page_id = :pageId order by pr.region_num, pr.id');

insert into region_source (id, region_id, source_id)
values (-23000, -23000, -23000);

-- Hidden field holding the page id from the request parameter
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-23000, -60, 'pageId', 'static', 'NUMBER', null);

insert into region_field (id, region_id, field_id, field_num)
values (-23000, -23000, -23000, 1);

-- Row link -> region form in edit mode (the form derives pageId from the
-- region id, so only id: is passed)
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-23001, -50, 'regions-sprt-link', 'static', 'TEXT', 'dml_selcel');

insert into region_field (id, region_id, field_id, field_num)
values (-23001, -23000, -23001, 2);

insert into source (id, "source")
values (-23001, 'select ''-23100?pageParams=pageId:'' || :pageId || '',id:''');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-23001, -23001, -23001, 'Y');

-- Create button -> region form in create mode
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-23002, -81, 'Create', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num)
values (-23002, -23000, -23002, 3);

insert into source (id, "source")
values (-23002, 'location.href=''##__CONTEXTPATH__##/run/-20000/-23100?pageParams=id:0,pageId:'' + document.getElementById(''-23000'').value;');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-23002, -23002, -23002, 'Y');

---------------------------------------------------------------------------
-- Page -23100: Region create/edit form
---------------------------------------------------------------------------

insert into page (id, template_id, "name")
values (-23100, -100, 'Region settings');

insert into application_page (id, application_id, page_id, page_num)
values (-23100, -20000, -23100, 6);

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-23100, -103, 'Region settings', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num)
values (-23100, -23100, -23100, 1);

-- GET: populate the form from REGION + PAGE_REGION + (optional) SOURCE.
insert into source (id, "source")
values (-23100, 'select * from summit_ide_region(:id, :pageId)');

insert into page_processing (id, page_id, processing_type_code, processing_num)
values (-23100, -23100, 'RENDER_PG1', 1);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-23100, -23100, -23100, 'dml_selrow');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-23100, -23100, 0, 'id'),
       (-23101, -23100, 1, 'pageId'),
       (-23102, -23100, 2, 'name'),
       (-23103, -23100, 3, 'region_num'),
       (-23104, -23100, 4, 'template_id'),
       (-23105, -23100, 5, 'code_region_position'),
       (-23106, -23100, 6, 'code_region_type'),
       (-23107, -23100, 7, 'source_type_code'),
       (-23108, -23100, 8, 'source'),
       (-34000, -23100, 9, 'width'),
       (-34001, -23100, 10, 'content'),
       (-34002, -23100, 11, 'chart_type'),
       (-34003, -23100, 12, 'condition_type'),
       (-34004, -23100, 13, 'condition_source');

-- Fields
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-23100, -60, 'id',                   'static',     'NUMBER',   null),
  (-23101, -60, 'pageId',               'static',     'NUMBER',   null),
  (-23195, -60, 'applicationId',        'static',     'NUMBER',   null),
  (-23102, -61, 'name',                 'static',     'TEXT',     null),
  (-23103, -62, 'region_num',           'static',     'NUMBER',   null),
  (-23104, -63, 'template_id',          'dml_select', 'DROPDOWN', null),
  (-23105, -63, 'code_region_position', 'dml_select', 'DROPDOWN', null),
  (-23106, -63, 'code_region_type',     'dml_select', 'DROPDOWN', null),
  (-23107, -63, 'source_type_code',     'dml_select', 'DROPDOWN', null),
  (-23108, -64, 'source',               'static',     'TEXT',     null),
  (-23109, -80, 'Save',                 'static',     'SUBMIT',   null),
  (-23110, -80, 'Update',               'static',     'SUBMIT',   null),
  (-23111, -81, 'Fields',               'static',     'SUBMIT',   'static'),
  (-23112, -83, 'Delete',               'static',     'SUBMIT',   null),
  (-23190, -84, 'Save without checking', 'static',    'SUBMIT',   null),
  (-23191, -90, 'help_type',            'static',     'TEXT',     'static'),
  (-23192, -90, 'help_source',          'static',     'TEXT',     'static'),
  (-23193, -90, 'help_number',          'static',     'TEXT',     'static'),
  (-34000, -63, 'width',                'dml_select', 'DROPDOWN', null),
  (-34001, -64, 'content',              'static',     'TEXT',     null),
  (-34002, -63, 'chart_type',           'dml_select', 'DROPDOWN', null),
  (-34003, -63, 'condition_type',       'dml_select', 'DROPDOWN', null),
  (-34004, -64, 'condition_source',     'static',     'TEXT',     null),
  (-34005, -90, 'help_content',         'static',     'TEXT',     'static'),
  (-34006, -90, 'help_condition',       'static',     'TEXT',     'static'),
  (-34007, -122, 'region_types',        'dml_selcel', 'TEXT',     null);

insert into region_field (id, region_id, field_id, field_num) values
  (-23100, -23100, -23100, 1),
  (-23195, -23100, -23195, 1),
  (-23101, -23100, -23101, 2),
  (-23102, -23100, -23102, 3),
  (-23106, -23100, -23106, 4),
  (-23191, -23100, -23191, 5),
  (-34002, -23100, -34002, 6),
  (-34001, -23100, -34001, 7),
  (-34005, -23100, -34005, 8),
  (-23108, -23100, -23108, 9),
  (-23192, -23100, -23192, 10),
  (-23103, -23100, -23103, 11),
  (-23193, -23100, -23193, 12),
  (-34000, -23100, -34000, 13),
  (-34003, -23100, -34003, 14),
  (-34004, -23100, -34004, 15),
  (-34006, -23100, -34006, 16),
  (-23104, -23100, -23104, 17),
  (-23105, -23100, -23105, 18),
  (-23107, -23100, -23107, 19),
  (-34007, -23100, -34007, 20),
  (-23109, -23100, -23109, 21),
  (-23110, -23100, -23110, 22),
  (-23190, -23100, -23190, 23),
  (-23111, -23100, -23111, 24),
  (-23112, -23100, -23112, 26);

-- Labels
insert into label (id, template_id, label_type_code, text, notes) values
  (-23100, -1000, 'LEFT_OPT',  'Region Name',         'Human readable region name'),
  (-23101, -1000, 'LEFT_OPT', 'Region Number',       'Render order within the page'),
  (-23102, -1000, 'LEFT_MAND', 'Region Template',     'Must fit the region type'),
  (-23103, -1000, 'LEFT_MAND', 'Position',            'Template position slot'),
  (-23104, -1000, 'LEFT_MAND', 'Region Type',         'Report, form, text or chart'),
  (-23105, -1000, 'LEFT_MAND', 'Source Type',         'How the region source is processed'),
  (-23106, -1000, 'LEFT_OPT',  'Region Source (SQL)', 'e.g. the report query; the key as _id for row links'),
  (-34000, -1000, 'LEFT_MAND', 'Width', 'On a wide screen'),
  (-34001, -1000, 'LEFT_OPT',  'Text', 'HTML of a text region'),
  (-34002, -1000, 'LEFT_MAND', 'Chart Type', null),
  (-34003, -1000, 'LEFT_MAND', 'Show the Region', null),
  (-34004, -1000, 'LEFT_OPT',  'Condition Query', null);

insert into field_label (id, field_id, label_id) values
  (-23100, -23102, -23100),
  (-23101, -23103, -23101),
  (-23102, -23104, -23102),
  (-23103, -23105, -23103),
  (-23104, -23106, -23104),
  (-23105, -23107, -23105),
  (-23106, -23108, -23106),
  (-34000, -34000, -34000),
  (-34001, -34001, -34001),
  (-34002, -34002, -34002),
  (-34003, -34003, -34003),
  (-34004, -34004, -34004);

-- Dropdown option sources (two columns: key, display value; bind-free SQL -
-- the dropdown processor passes no bind variables).
-- Region templates have no common class_name (-200 is SourceProcessorResultTable,
-- -103 is EditRegionDto), so list the usable ones explicitly.
insert into source (id, "source") values
  (-23101, 'select ''auto'', ''Standard for the type'' union all select CAST(id as VARCHAR), label from (select id, case id when -200 then ''Report'' when -102 then ''Report without search'' when -103 then ''Form'' when -120 then ''Text'' when -121 then ''Chart'' else description end as label from template where id in (-200, -102, -103, -120, -121) or CAST(id as VARCHAR) = :template_id order by id = -103, id) t'),
  (-23102, 'select code, description from code_region_position order by sort_order'),
  (-23103, 'select code, description from code_region_type order by sort_order'),
  (-23104, 'select ''auto'', ''Standard for the type'' union all select ''dml_report'', ''Query (report)'' union all select ''static'', ''None (form)'' union all select code, description from code_source_type where code = :source_type_code and code not in (''dml_report'', ''static'')'),
  (-34000, 'select ''full'', ''Full width'' union all select ''half'', ''Half'' union all select ''third'', ''One third'' union all select ''twothirds'', ''Two thirds'''),
  (-34002, 'select ''bar'', ''Bars'' union all select ''line'', ''Lines'' union all select ''number'', ''Single numbers'''),
  (-34003, 'select ''none'', ''Always'' union all select code, case code when ''EXISTS'' then ''If the query finds a row'' when ''NOTEXISTS'' then ''If the query finds no row'' when ''TEXT_TRUE'' then ''If the query returns true'' else description end from code_conditional_type'),
  (-34007, 'select summit_ide_region_types()');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-23101, -23104, -23101, 'N'),
  (-23102, -23105, -23102, 'N'),
  (-23103, -23106, -23103, 'N'),
  (-23104, -23107, -23104, 'N'),
  (-34000, -34000, -34000, 'N'),
  (-34002, -34002, -34002, 'N'),
  (-34003, -34003, -34003, 'N'),
  (-34007, -34007, -34007, 'N');

-- Fields button: navigate to the fields-on-region report (IDE page 6) for
-- this region. Element id '-23100' is the hidden id field.
insert into source (id, "source")
values (-23110, 'location.href=''##__CONTEXTPATH__##/run/-20000/-24000?pageParams=regionId:'' + document.getElementById(''-23100'').value;');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-23105, -23111, -23110, 'Y');

-- Help texts
insert into source (id, "source") values
  (-23191, 'A report shows the rows of a query. A form holds fields and buttons, and gets its values from a processing of the page. A text is written by you, and can show values of one row. A chart draws the numbers of a query. The standard template and source type fit the region type.'),
  (-23192, 'Only for a report: a query, whose column aliases are the headings. To open a page when a row is clicked, the query must have the key of the row with the alias _id, which is not shown, for example: select id as _id, name as "Name" from customer order by name, id. Write :shopId for the value of a (hidden) field shopId of this region; add that field after saving. To compare it with a number column, give it the data type Number; with a text field write CAST(shop_id as VARCHAR) = :shopId.'),
  (-23193, 'Regions show from top to bottom in the order of their numbers. Leave it blank to add this one at the end. Regions that are not full width stand next to each other if they fit; on a phone, all have the full width.'),
  (-34005, 'Only for a text region: HTML, or plain text with blank lines between paragraphs. {{name}} is the value of the column name in the first row of the region source, always shown as text. &#35;&#35;__CONTEXTPATH__&#35;&#35; starts the address of a page: &lt;a href="&#35;&#35;__CONTEXTPATH__&#35;&#35;/run/1/2"&gt;Orders&lt;/a&gt;.'),
  (-34006, 'The region is only shown if the condition is met; otherwise its queries do not run and its data and form cannot be used. This is no protection if the condition only compares parameters: anyone can change them in the address, so :role = ''admin'' hides nothing from anybody. Use :APP_USER for that, the user who is logged in to the application, for example if the query finds a row: select 1 from application_user_role r join application_user u on u.id = r.user_id where u.application_id = 1 and u.username = :APP_USER and r.role_name = ''manager'', with the id of the application. Write :shopId for the page parameter shopId. All parameters are text, and null if missing: compare a number with CAST(id as VARCHAR) = :shopId. The fields of the region cannot be used, because they are not known yet. After a submit only the fields of the submitted form are known: every form of the page needs a hidden field for each parameter that a condition on the page uses. A processing runs for all forms of the page, so one that belongs to this form needs its own condition.');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-23191, -23191, -23191, 'Y'),
  (-23192, -23192, -23192, 'Y'),
  (-23193, -23193, -23193, 'Y'),
  (-34005, -34005, -34005, 'Y'),
  (-34006, -34006, -34006, 'Y');

-- POST: Save = one CTE inserting REGION + PAGE_REGION + SOURCE + REGION_SOURCE,
--       Update = one CTE updating REGION, PAGE_REGION.region_num and SOURCE.
-- The Save CTE is run as dml_selcel so the generated region id is selected
-- back; the source_select row writes it into :id for the Save branch.
insert into source (id, "source") values
  (-23105, 'select summit_ide_save_region(:REQUEST, :id, :pageId, :name, :region_num, :template_id, :code_region_position, :code_region_type, :source_type_code, :source, :width, :content, :chart_type, :condition_type, :condition_source)');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-23101, -23100, 'POST1', 1, 'Region created.'),
  (-23102, -23100, 'POST1', 2, 'Region updated.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-23101, -23101, -23105, 'dml_selcel'),
  (-23102, -23102, -23105, 'dml_selcel');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-23109, -23101, 0, 'id');

insert into source (id, "source") values
  (-23107, 'select ''true'' where :REQUEST = ''Save'' or (:REQUEST = ''Save without checking'' and not exists (select 1 from region where CAST(id as VARCHAR) = :id))'),
  (-23108, 'select ''true'' where :REQUEST = ''Update'' or (:REQUEST = ''Save without checking'' and exists (select 1 from region where CAST(id as VARCHAR) = :id))');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-23100, -23107, 'dml_selcel', 'TEXT_TRUE'),
  (-23101, -23108, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-23100, -23101, -23100),
  (-23101, -23102, -23101);

---------------------------------------------------------------------------
-- Delete: remove REGION + PAGE_REGION + REGION_SOURCE (+ its SOURCE rows) in
-- one CTE. The button only shows when the region has no fields (bottom-up).
---------------------------------------------------------------------------

insert into source (id, "source") values
  (-23114, 'select summit_ide_delete_region(:id, :pageId)'),
  (-23115, 'select ''true'' where :REQUEST = ''Delete''');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message)
values (-23104, -23100, 'POST1', 3, 'Region deleted.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-23104, -23104, -23114, 'dml_selcel');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-23105, -23115, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id)
values (-23103, -23104, -23105);

---------------------------------------------------------------------------
-- Branches: after a Save, land on the NEW region's edit page (the POST1
-- write-back replaced :id with the generated id); after an Update or Delete,
-- land on the page overview (-28000, p8). The :name variables in the static
-- URL templates substitute from the (post-write-back) submitted form.
---------------------------------------------------------------------------

insert into code_processing_type
select 'BRANCH1', 'Page Branch After Page POST Processing', 3
where not exists (select 1 from code_processing_type where code = 'BRANCH1');

insert into source (id, "source") values
  (-23112, 'select ''true'' where :REQUEST in (''Update'', ''Delete'')'),
  (-23113, '/run/-20000/-28000?applicationId=:applicationId&id=:pageId'),
  (-23118, '/run/-20000/-23100?applicationId=:applicationId&id=:id');

insert into page_processing (id, page_id, processing_type_code, processing_num) values
  (-23105, -23100, 'BRANCH1', 4),
  (-23103, -23100, 'BRANCH1', 5);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-23105, -23105, -23118, 'static'),
  (-23103, -23103, -23113, 'static');

-- The Save branch is first, and also takes any other button that is not Update or Delete.
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-23108, -23112, 'dml_selcel', 'NOTEXISTS'),
  (-23104, -23112, 'dml_selcel', 'TEXT_TRUE');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-23104, -23105, -23108),
  (-23102, -23103, -23104);

-- Conditional button display: Save when creating, Update + Fields when editing.
insert into source (id, "source")
values (-23109, 'select 1 from region where id = :id');

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-23102, -23109, 'dml_selcel', 'NOTEXISTS'),
  (-23103, -23109, 'dml_selcel', 'EXISTS');

-- Delete only shows when the region exists AND has no fields: deletes are
-- bottom-up (no cascade to fields) for now.
insert into source (id, "source")
values (-23116, 'select 1 from region r where r.id = :id and not exists (select 1 from region_field rf where rf.region_id = r.id) and summit_ide_delete_warning(''region'', r.id, summit_ide_to_id(CAST(:pageId as VARCHAR))) is null');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-23106, -23116, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id) values
  (-23100, -23109, -23102),  -- Save   : shown when the region does not exist
  (-23101, -23110, -23103),  -- Update : shown when the region exists
  (-23102, -23111, -23103),  -- Fields : shown when the region exists
  (-23103, -23112, -23106);  -- Delete : shown when the region exists and has no fields

---------------------------------------------------------------------------
-- Delete with contents: the pages are in summitdev-20261224-ide-p9-lifecycle.sql
---------------------------------------------------------------------------

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-23150, -81, 'Delete with contents', 'static', 'SUBMIT', 'static');

insert into region_field (id, region_id, field_id, field_num) values
  (-23150, -23100, -23150, 27);

insert into source (id, "source") values
  (-23150, 'location.href=''##__CONTEXTPATH__##/run/-20000/-29600?id='' + document.getElementById(''-23100'').value + ''&pageId='' + document.getElementById(''-23101'').value;');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-23150, -23150, -23150, 'Y');

-- Takes the place of Delete when there are fields. Regions of the IDE cannot be deleted.
insert into source (id, "source")
values (-23151, 'select 1 from region r where r.id = :id and (exists (select 1 from region_field rf where rf.region_id = r.id) or summit_ide_delete_warning(''region'', r.id, summit_ide_to_id(CAST(:pageId as VARCHAR))) is not null) and not exists (select 1 from page_region pr join application_page ap on ap.page_id = pr.page_id where pr.region_id = r.id and ap.application_id in (-20000, -1))');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-23150, -23151, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id)
values (-23150, -23150, -23150);

-- Instead of Delete: why it is not offered.
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-23194, -90, 'help_delete', 'dml_selcel', 'TEXT', null);

insert into region_field (id, region_id, field_id, field_num)
values (-23194, -23100, -23194, 30);

insert into source (id, "source") values
  (-23195, 'select case when count(*) > 0 then ''To delete this region, first delete its fields and buttons ('' || count(*) || ''). Or choose Delete with contents.'' else ''Without this region here, more people can open other pages. Choose Delete with contents to see which.'' end from region_field where CAST(region_id as VARCHAR) = :id'),
  (-23196, 'select 1 from region r where r.id = :id and (exists (select 1 from region_field rf where rf.region_id = r.id) or summit_ide_delete_warning(''region'', r.id, summit_ide_to_id(CAST(:pageId as VARCHAR))) is not null) and not exists (select 1 from page_region pr join application_page ap on ap.page_id = pr.page_id where pr.region_id = r.id and ap.application_id in (-20000, -1))');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-23194, -23194, -23195, 'N');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-23194, -23196, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id)
values (-23194, -23194, -23194);

-- Run page: opens it in a new tab.
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-36102, -81, 'Run page', 'static', 'SUBMIT', 'dml_selcel');

insert into region_field (id, region_id, field_id, field_num)
values (-36102, -23100, -36102, 25);

insert into source (id, "source") values
  (-36102, 'select summit_ide_run_script(:pageId, :id)'),
  (-36112, 'select 1 from region where id = :id');

insert into field_source (id, field_id, source_id, flag_default_value)
values (-36102, -36102, -36102, 'Y');

insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-36102, -36112, 'dml_selcel', 'EXISTS');

insert into field_conditional (id, field_id, conditional_id)
values (-36102, -36102, -36102);

COMMIT;
