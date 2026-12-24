START TRANSACTION;

-- ids from -10000 down to -19999 are used for testing. Keep the deletes inside
-- that block: ids <= -20000 belong to the Summit IDE (see summitdev/).
-- (LABEL -20007/-20008 below predate that split; they are removed by exact id.)

-- The demo of the input items at the end of this file has the ids -30999..-30200.

delete from validation_conditional where id between -30999 and -30200;
delete from validation where id between -30999 and -30200;
delete from field_conditional where id between -30999 and -30200;
delete from page_processing_conditional where id between -30999 and -30200;
delete from conditional where id between -30999 and -30200;
delete from page_processing_source_select where id between -30999 and -30200;
delete from page_processing_source where id between -30999 and -30200;
delete from page_processing where id between -30999 and -30200;
delete from field_label where id between -30999 and -30200;
delete from label where id between -30999 and -30200;
delete from field_source where id between -30999 and -30200;
delete from application_page where id between -30999 and -30200;
delete from page_region where id between -30999 and -30200;
delete from page where id between -30999 and -30200;
delete from region_source where id between -30999 and -30200;
delete from region_field where id between -30999 and -30200;
delete from region where id between -30999 and -30200;
delete from source where id between -30999 and -30200;
delete from field where id between -30999 and -30200;

-- The demo dashboard has the ids -34299..-34200.
delete from region_conditional where id between -34299 and -34200;
delete from conditional where id between -34299 and -34200;
delete from field_source where id between -34299 and -34200;
delete from application_page where id between -34299 and -34200;
delete from page_region where id between -34299 and -34200;
delete from page where id between -34299 and -34200;
delete from region_source where id between -34299 and -34200;
delete from region_field where id between -34299 and -34200;
delete from region where id between -34299 and -34200;
delete from source where id between -34299 and -34200;
delete from field where id between -34299 and -34200;

delete from field_conditional where id between -19999 and -10000;
delete from page_processing_conditional where id between -19999 and -10000;
delete from conditional where id between -19999 and -10000;
delete from page_processing_source_select where id between -19999 and -10000;
delete from page_processing_source where id between -19999 and -10000;
delete from page_processing where id between -19999 and -10000;
delete from field_label where id between -19999 and -10000;
delete from label where id in (-20007, -20008);
delete from field_source where id between -19999 and -10000;
delete from application_page where id between -19999 and -10000;
delete from application where id between -19999 and -10000;
delete from page_region where id between -19999 and -10000;
delete from page where id between -19999 and -10000;
delete from region_source where id between -19999 and -10000;
delete from region_field where id between -19999 and -10000;
delete from region where id between -19999 and -10000;
delete from source where id between -19999 and -10000;
delete from field where id between -19999 and -10000;
delete from template where id between -19999 and -10000;

commit;

START TRANSACTION;

insert into application select -10000, -10000, 'Summit - Test Application';

insert into page (select -10000, -100, 'Summit - Internal Edit - Form Page' from template where class_name = 'org.awiki.kamikaze.summit.dto.edit.EditPageDto');

insert into application_page (select -10000, id, (select id from page where name = 'Summit - Internal Edit - Form Page'), 1 from application where name = 'Summit - Test Application');

insert into region  (select -10000, id, 'Summit - Internal Edit - Edit CodeSourceType Form', 'body1', 'Form', 'static' from template where class_name = 'org.awiki.kamikaze.summit.dto.edit.EditRegionDto' and description like 'Summit - Internal Edit - Form Region');

insert into page_region select -10000, (select id from page where name like 'Summit - Internal Edit - Form Page'), id, id from region where name like 'Summit - Internal Edit - Edit CodeSourceType Form';

--Retrieving values on PAGE_PROCESSING on GET is below

-- Populate fields on page with this source
insert into source values (-10000, 'select CODE HIDDENCODE, CODE, DESCRIPTION, SORT_ORDER, SOURCE_IDENTIFIER from CODE_SOURCE_TYPE where CODE = :code');

-- Create the PageProcessing so it gets executed before regions are rendered, then link to the source above
insert into PAGE_PROCESSING (select -10000, id, 'RENDER_PG1', 1 from PAGE where name like 'Summit - Internal Edit - Form Page');
insert into PAGE_PROCESSING_SOURCE values (-10000, -10000, -10000, 'dml_selrow');
-- Link each fieldname to the resultset columns in the corresponding source by column index.
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10000, -10000, 0, 'code');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10001, -10000, 1, 'code');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10002, -10000, 2, 'description');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10003, -10000, 3, 'sort_order');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10004, -10000, 4, 'source_identifier');

-- Create the fields, make sure the names correspond with the names in PAGE_PROCESSING_SOURCE_SELECT or we won't get values populated.
-- not best approach? will put this in the template for the form instead. insert into FIELD values (-10000, -60, '__SUBMITTED_FORM_ID__', 'static', 'TEXT', null, null);
--                     ID, TEMPLATE_ID, NAME, SOURCE_TYPE_CODE, FIELD_TYPE_CODE, DEFAULT_SOURCE_TYPE_CODE, NOTES
insert into FIELD values (-10013, -60, 'hiddencode', 'static', 'TEXT', null, null);
insert into FIELD values (-10001, -61, 'code', 'static', 'TEXT', null, null);
insert into FIELD values (-10002, -61, 'description', 'static', 'TEXT', null, null);
insert into FIELD values (-10003, -62, 'sort_order', 'static', 'NUMBER', null, null);
insert into FIELD values (-10004, -61, 'source_identifier', 'static', 'TEXT', null, null);
insert into FIELD values (-10005, -80, 'Save', 'static', 'SUBMIT', null, null);
insert into FIELD values (-10006, -80, 'Update', 'static', 'SUBMIT', null, null);


-- Attach the fields to the region
--insert into REGION_FIELD values (-10000, -10000, -10000, 1);
insert into REGION_FIELD values (-10001, -10000, -10001, 2);
insert into REGION_FIELD values (-10002, -10000, -10002, 3);
insert into REGION_FIELD values (-10003, -10000, -10003, 4);
insert into REGION_FIELD values (-10004, -10000, -10004, 5);
insert into REGION_FIELD values (-10005, -10000, -10005, 6);
insert into REGION_FIELD values (-10006, -10000, -10006, 7);
insert into REGION_FIELD values (-10013, -10000, -10013, 8);

--Writing values using PAGE_PROCESSING on POST is below.

-- The source bind values must match the field names that the values are submitted as.
insert into source values (-10001, 'insert into CODE_SOURCE_TYPE values (:code, :description, CAST(:sort_order as NUMERIC), :source_identifier)'); -- TODO dynamically handle field types rather than needing a CAST
insert into source values (-10006, 'update CODE_SOURCE_TYPE set code=:code, description=:description, sort_order=CAST(:sort_order as NUMERIC), source_identifier=:source_identifier where code = :hiddencode'); -- TODO dynamically handle field types rather than needing a CAST, TODO also need a checksummed field (for e.g. hiddencode), TODO document how this all works.

-- Create the PageProcessing so it gets executed on a POST, then link to the source above
-- This is for 'Save' (INSERT)
insert into PAGE_PROCESSING (select -10001, id, 'POST1', 1 from PAGE where name like 'Summit - Internal Edit - Form Page');
insert into PAGE_PROCESSING_SOURCE values (-10001, -10001, -10001, 'dml_modify');
-- This is for 'Update' (UPDATE)
insert into PAGE_PROCESSING (select -10003, id, 'POST1', 2 from PAGE where name like 'Summit - Internal Edit - Form Page');
insert into PAGE_PROCESSING_SOURCE values (-10003, -10003, -10006, 'dml_modify');

-- Conditional processing of insert above.
insert into source values (-10002, 'select ''true'' where :REQUEST = ''Save''');
insert into CONDITIONAL values (-10000, -10002, 'dml_selcel', 'TEXT_TRUE');
insert into PAGE_PROCESSING_CONDITIONAL values (-10000, -10001, -10000); -- links it to the PAGE_PROCESSING
-- Conditional processing of update above.
insert into source values (-10007, 'select ''true'' where :REQUEST = ''Update''');
insert into CONDITIONAL values (-10003, -10007, 'dml_selcel', 'TEXT_TRUE');
insert into PAGE_PROCESSING_CONDITIONAL values (-10001, -10003, -10003); -- links the conditional for running the update statement 

-- Conditional display of submit button 'Save' (FIELD -10005).
--   If the code wanted does not exist, then display the 'Save' button
insert into source values (-10003, 'select 1 from CODE_SOURCE_TYPE where code = :code');
insert into CONDITIONAL values (-10001, -10003, 'dml_selcel', 'NOTEXISTS');
insert into FIELD_CONDITIONAL values (-10001, -10005, -10001);

-- Conditional display of submit button 'Update' (FIELD -10006)
--   If the code wanted does exist, then display the 'Update' button
insert into source values (-10004, 'select 1 from CODE_SOURCE_TYPE where code = :code');
insert into CONDITIONAL values (-10002, -10004, 'dml_selcel', 'EXISTS');
insert into FIELD_CONDITIONAL values (-10002, -10006, -10002);

commit;

--Dropdown test, separate page. 
-- Page 101, separate test
insert into page (select -10001, -100, 'Summit - Internal Edit - Form Page2' from template where class_name = 'org.awiki.kamikaze.summit.dto.edit.EditPageDto');

insert into application_page (select -10001, id, (select id from page where name = 'Summit - Internal Edit - Form Page2'), 1 from application where name = 'Summit - Test Application');

insert into region  (select -10001, id, 'Summit - Internal Edit - Edit CodeSourceType Form2', 'body1', 'Form', 'static' from template where class_name = 'org.awiki.kamikaze.summit.dto.edit.EditRegionDto' and description like 'Summit - Internal Edit - Form Region');

insert into page_region select -10001, (select id from page where name like 'Summit - Internal Edit - Form Page2'), id, id from region where name like 'Summit - Internal Edit - Edit CodeSourceType Form2';

--Retrieving values on PAGE_PROCESSING on GET is below

-- Populate fields on page with this source
insert into source values (-10005, 'select CODE, DESCRIPTION, SORT_ORDER, SOURCE_IDENTIFIER from CODE_SOURCE_TYPE where CODE = :code');

-- Create the PageProcessing so it gets executed before regions are rendered, then link to the source above
insert into PAGE_PROCESSING (select -10002, id, 'RENDER_PG1', 1 from PAGE where name like 'Summit - Internal Edit - Form Page2');
insert into PAGE_PROCESSING_SOURCE values (-10002, -10002, -10005, 'dml_selrow');

-- Link each fieldname to the resultset columns in the corresponding source by column index.
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10005, -10002, 0, 'code');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10006, -10002, 1, 'description');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10007, -10002, 2, 'sort_order');
insert into PAGE_PROCESSING_SOURCE_SELECT values (-10008, -10002, 3, 'source_identifier');

insert into FIELD values (-10007, -63, 'code', 'dml_select', 'DROPDOWN', null, null);
insert into FIELD values (-10008, -61, 'description', 'static', 'TEXT', null, null);
insert into FIELD values (-10009, -62, 'sort_order', 'static', 'NUMBER', null, null);
insert into FIELD values (-10010, -61, 'source_identifier', 'static', 'TEXT', null, null);
insert into FIELD values (-10011, -80, 'Save', 'static', 'SUBMIT', null, null);
insert into FIELD values (-10012, -80, 'Update', 'static', 'SUBMIT', null, null);

insert into REGION_FIELD values (-10007, -10001, -10007, 2);
insert into REGION_FIELD values (-10008, -10001, -10008, 3);
insert into REGION_FIELD values (-10009, -10001, -10009, 4);
insert into REGION_FIELD values (-10010, -10001, -10010, 5);
insert into REGION_FIELD values (-10011, -10001, -10011, 6);
insert into REGION_FIELD values (-10012, -10001, -10012, 7);


insert into SOURCE values (-10008, 'select CODE, DESCRIPTION from CODE_SOURCE_TYPE');
insert into FIELD_SOURCE values (-10007,-10007,-10008,'N');

insert into LABEL (ID, TEMPLATE_ID, LABEL_TYPE_CODE, TEXT, NOTES) values (-20007, -1000, 'LEFT_MAND', 'Code', 'The type of field');
insert into LABEL (ID, TEMPLATE_ID, LABEL_TYPE_CODE, TEXT, NOTES) values (-20008, -1000, 'LEFT_OPT', 'Description', 'The human readable field description');

insert into FIELD_LABEL (ID, FIELD_ID, LABEL_ID) values (-10007, -10007, -20007);
insert into FIELD_LABEL (ID, FIELD_ID, LABEL_ID) values (-10008, -10008, -20008);


commit;

START TRANSACTION;

/* Every input item on one form, with a report to open it from:
 *   /run/-10000/-30200 (report), /run/-10000/-30210?pageParams=id:0 (form)
 * See "Input items" in doc/metadata-authoring-guide.md.
 */

create table if not exists DEMO_ITEM
(
  ID bigint generated by default as identity primary key,
  TITLE character varying(40) not null,
  NOTES text,
  QUANTITY bigint,
  PRICE numeric(10,2),
  DUE_DATE date,
  STARTS_AT timestamp,
  IS_ACTIVE character varying(1),
  IS_FEATURED boolean,
  CATEGORY character varying(20),
  PRIORITY integer,
  EMAIL character varying(200),
  WEBSITE character varying(400),
  ACCESS_CODE_HASH character varying(64),
  CREATED_AT timestamp with time zone not null default now()
);

insert into demo_item (title, notes, quantity, price, due_date, starts_at, is_active, is_featured, category, priority, email, website)
select 'Winter jacket', E'First line\nSecond line', 3, 129.95, '2027-01-15', '2027-01-15 09:30', 'Y', true, 'clothing', 1, 'shop@example.com', 'https://example.com/jacket'
where not exists (select 1 from demo_item);

insert into page (id, template_id, "name") values
  (-30200, -100, 'Input items'),
  (-30210, -100, 'Input item');
insert into application_page (id, application_id, page_id, page_num) values
  (-30200, -10000, -30200, 30),
  (-30210, -10000, -30210, 31);

insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code) values
  (-30200, -200, 'Input items', 'body1', 'Report', 'dml_report'),
  (-30210, -103, 'Input item', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values
  (-30200, -30200, -30200, 1),
  (-30210, -30210, -30210, 1);

-- Report
insert into source (id, "source") values
  (-30200, 'select id as _id, title as "Title", due_date as "Due", price as "Price", case when is_active = ''Y'' then ''Yes'' else ''No'' end as "Active" from demo_item order by id'),
  (-30201, '##__CONTEXTPATH__##/run/-10000/-30210?pageParams=id:'),
  (-30202, 'location.href=''##__CONTEXTPATH__##/run/-10000/-30210?pageParams=id:0'';');
insert into region_source (id, region_id, source_id) values (-30200, -30200, -30200);
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-30201, -50, 'items-sprt-link', 'static', 'TEXT', 'static'),
  (-30202, -81, 'Create', 'static', 'SUBMIT', 'static');
insert into region_field (id, region_id, field_id, field_num) values
  (-30201, -30200, -30201, 1),
  (-30202, -30200, -30202, 2);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-30201, -30201, -30201, 'Y'),
  (-30202, -30202, -30202, 'Y');

-- Form

insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code, help_text, placeholder, max_length) values
  (-30210, -60, 'id', 'static', 'NUMBER', null, null, null, null),
  (-30211, -61, 'title', 'static', 'TEXT', null, 'Up to 40 characters.', 'e.g. Winter jacket', 40),
  (-30212, -64, 'notes', 'static', 'TEXT', null, null, null, null),
  (-30213, -62, 'quantity', 'static', 'NUMBER', 'static', null, null, null),
  (-30214, -74, 'price', 'static', 'NUMBER', null, null, '0.00', null),
  (-30215, -65, 'due_date', 'static', 'TEXT', null, null, null, null),
  (-30216, -66, 'starts_at', 'static', 'TEXT', null, 'Also takes seconds if the value has them.', null, null),
  (-30217, -67, 'is_active', 'static', 'TEXT', 'static', 'Y or N in the database.', null, null),
  (-30218, -67, 'is_featured', 'static', 'TEXT', null, null, null, null),
  (-30219, -63, 'category', 'dml_select', 'DROPDOWN', null, null, null, null),
  (-30220, -68, 'priority', 'dml_select', 'DROPDOWN', 'dml_select', 'With a default value.', null, null),
  (-30221, -72, 'email', 'static', 'TEXT', null, null, 'name@example.com', null),
  (-30222, -73, 'website', 'static', 'TEXT', null, null, 'https://example.com/', null),
  (-30223, -71, 'access_code', 'static', 'TEXT', null, 'Never shown again. Leave it empty to keep the current one.', null, null),
  (-30224, -69, 'access_code_set', 'static', 'TEXT', 'static', 'Whether there is an access code.', null, null),
  (-30225, -70, 'created_at', 'static', 'TEXT', 'static', null, null, null),
  (-30230, -80, 'Save', 'static', 'SUBMIT', null, null, null, null),
  (-30231, -80, 'Update', 'static', 'SUBMIT', null, null, null, null),
  (-30232, -83, 'Delete', 'static', 'SUBMIT', null, null, null, null);

insert into region_field (id, region_id, field_id, field_num) values
  (-30210, -30210, -30210, 1),
  (-30211, -30210, -30211, 2),
  (-30212, -30210, -30212, 3),
  (-30213, -30210, -30213, 4),
  (-30214, -30210, -30214, 5),
  (-30215, -30210, -30215, 6),
  (-30216, -30210, -30216, 7),
  (-30217, -30210, -30217, 8),
  (-30218, -30210, -30218, 9),
  (-30219, -30210, -30219, 10),
  (-30220, -30210, -30220, 11),
  (-30221, -30210, -30221, 12),
  (-30222, -30210, -30222, 13),
  (-30223, -30210, -30223, 14),
  (-30224, -30210, -30224, 15),
  (-30225, -30210, -30225, 16),
  (-30230, -30210, -30230, 30),
  (-30231, -30210, -30231, 31),
  (-30232, -30210, -30232, 32);

insert into label (id, template_id, label_type_code, text) values
  (-30211, -1000, 'LEFT_MAND', 'Text'),
  (-30212, -1000, 'LEFT_OPT', 'Text area'),
  (-30213, -1000, 'LEFT_OPT', 'Whole number'),
  (-30214, -1000, 'LEFT_OPT', 'Decimal number'),
  (-30215, -1000, 'LEFT_OPT', 'Date'),
  (-30216, -1000, 'LEFT_OPT', 'Date and time'),
  (-30217, -1000, 'LEFT_OPT', 'Checkbox'),
  (-30218, -1000, 'LEFT_OPT', 'Checkbox, boolean column'),
  (-30219, -1000, 'LEFT_OPT', 'Drop-down'),
  (-30220, -1000, 'LEFT_OPT', 'Radio group'),
  (-30221, -1000, 'LEFT_OPT', 'Email'),
  (-30222, -1000, 'LEFT_OPT', 'URL'),
  (-30223, -1000, 'LEFT_OPT', 'Password'),
  (-30224, -1000, 'LEFT_OPT', 'Display only'),
  (-30225, -1000, 'LEFT_OPT', 'Display only, submitted');

insert into field_label (id, field_id, label_id)
select id, id, id from label where id between -30229 and -30210;

-- Default values, and the options of the drop-down and the radio group
insert into source (id, "source") values
  (-30243, '1'),
  (-30247, 'Y'),
  (-30279, 'select '''', ''(none)'' union all select ''clothing'', ''Clothing'' union all select ''tools'', ''Tools'''),
  (-30250, 'select ''2'', '''''),
  (-30280, 'select ''1'', ''High'' union all select ''2'', ''Normal'' union all select ''3'', ''Low'''),
  (-30254, 'No'),
  (-30255, '(when saved)');

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-30243, -30213, -30243, 'Y'),
  (-30247, -30217, -30247, 'Y'),
  (-30279, -30219, -30279, 'N'),
  (-30250, -30220, -30250, 'Y'),
  (-30280, -30220, -30280, 'N'),
  (-30254, -30224, -30254, 'Y'),
  (-30255, -30225, -30255, 'Y');

-- GET and POST processing. A real application should store passwords with crypt() of pgcrypto.
insert into source (id, "source") values
  (-30300, 'select id, title, notes, quantity, price, due_date, starts_at, is_active, is_featured, category, priority, email, website, case when access_code_hash is null then ''No'' else ''Yes'' end, created_at from demo_item where CAST(id as VARCHAR) = :id'),
  (-30301, 'with new_row as (insert into demo_item (title, notes, quantity, price, due_date, starts_at, is_active, is_featured, category, priority, email, website, access_code_hash) values (:title, NULLIF(:notes, ''''), CAST(NULLIF(:quantity, '''') as BIGINT), CAST(NULLIF(:price, '''') as NUMERIC), CAST(NULLIF(:due_date, '''') as DATE), CAST(NULLIF(:starts_at, '''') as TIMESTAMP), :is_active, CAST(:is_featured as BOOLEAN), NULLIF(:category, ''''), CAST(NULLIF(:priority, '''') as INTEGER), NULLIF(:email, ''''), NULLIF(:website, ''''), encode(sha256(convert_to(NULLIF(:access_code, ''''), ''UTF8'')), ''hex'')) returning id) select id from new_row'),
  (-30302, 'update demo_item set title = :title, notes = NULLIF(:notes, ''''), quantity = CAST(NULLIF(:quantity, '''') as BIGINT), price = CAST(NULLIF(:price, '''') as NUMERIC), due_date = CAST(NULLIF(:due_date, '''') as DATE), starts_at = CAST(NULLIF(:starts_at, '''') as TIMESTAMP), is_active = :is_active, is_featured = CAST(:is_featured as BOOLEAN), category = NULLIF(:category, ''''), priority = CAST(NULLIF(:priority, '''') as INTEGER), email = NULLIF(:email, ''''), website = NULLIF(:website, ''''), access_code_hash = coalesce(encode(sha256(convert_to(NULLIF(:access_code, ''''), ''UTF8'')), ''hex''), access_code_hash) where CAST(id as VARCHAR) = :id'),
  (-30303, 'delete from demo_item where CAST(id as VARCHAR) = :id'),
  (-30304, 'select ''true'' where :REQUEST = ''Save'''),
  (-30305, 'select ''true'' where :REQUEST = ''Update'''),
  (-30306, 'select ''true'' where :REQUEST = ''Delete'''),
  (-30307, 'select ''true'' where :REQUEST in (''Save'', ''Update'')'),
  (-30308, '/run/-10000/-30210?id=:id'),
  (-30309, '/run/-10000/-30200'),
  (-30310, 'select 1 from demo_item where id = :id'),
  (-30311, 'select 1 where CAST(CAST(NULLIF(:starts_at, '''') as TIMESTAMP) as DATE) > CAST(NULLIF(:due_date, '''') as DATE)');
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-30304, -30304, 'dml_selcel', 'TEXT_TRUE'),
  (-30305, -30305, 'dml_selcel', 'TEXT_TRUE'),
  (-30306, -30306, 'dml_selcel', 'TEXT_TRUE'),
  (-30307, -30307, 'dml_selcel', 'TEXT_TRUE'),
  (-30308, -30304, 'dml_selcel', 'TEXT_TRUE'),
  (-30310, -30310, 'dml_selcel', 'NOTEXISTS'),
  (-30311, -30310, 'dml_selcel', 'EXISTS'),
  (-30312, -30310, 'dml_selcel', 'EXISTS'),
  (-30313, -30307, 'dml_selcel', 'TEXT_TRUE');
insert into field_conditional (id, field_id, conditional_id) values
  (-30310, -30230, -30310),
  (-30311, -30231, -30311),
  (-30312, -30232, -30312);
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-30300, -30210, 'RENDER_PG1', 1, null),
  (-30301, -30210, 'POST1', 1, 'Item created.'),
  (-30302, -30210, 'POST1', 2, 'Item updated.'),
  (-30303, -30210, 'POST1', 3, 'Item deleted.'),
  (-30304, -30210, 'BRANCH1', 4, null),
  (-30305, -30210, 'BRANCH1', 5, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-30300, -30300, -30300, 'dml_selrow'),
  (-30301, -30301, -30301, 'dml_selcel'),
  (-30302, -30302, -30302, 'dml_modify'),
  (-30303, -30303, -30303, 'dml_modify'),
  (-30304, -30304, -30308, 'static'),
  (-30305, -30305, -30309, 'static');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-30300, -30300, 0, 'id'),
  (-30301, -30300, 1, 'title'),
  (-30302, -30300, 2, 'notes'),
  (-30303, -30300, 3, 'quantity'),
  (-30304, -30300, 4, 'price'),
  (-30305, -30300, 5, 'due_date'),
  (-30306, -30300, 6, 'starts_at'),
  (-30307, -30300, 7, 'is_active'),
  (-30308, -30300, 8, 'is_featured'),
  (-30309, -30300, 9, 'category'),
  (-30310, -30300, 10, 'priority'),
  (-30311, -30300, 11, 'email'),
  (-30312, -30300, 12, 'website'),
  (-30313, -30300, 13, 'access_code_set'),
  (-30314, -30300, 14, 'created_at'),
  (-30320, -30301, 0, 'id');
insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-30301, -30301, -30304),
  (-30302, -30302, -30305),
  (-30303, -30303, -30306),
  (-30304, -30304, -30308);
insert into validation (id, page_id, "name", validation_num, validation_type_code, field_name, source_id, source_type_code, error_message) values
  (-30300, -30210, 'title not null', 1, 'NOT_NULL', 'title', null, null, 'Text is required.'),
  (-30301, -30210, 'start not after date', 2, 'NOTEXISTS', 'due_date', -30311, 'dml_selcel', 'Date must not be before the start.');
insert into validation_conditional (id, validation_id, conditional_id) values
  (-30300, -30300, -30307),
  (-30301, -30301, -30313);

---------------------------------------------------------------------------
-- Demo of the region types, widths and display conditions: /run/-10000/-34200
---------------------------------------------------------------------------

create table if not exists demo_order (
  id bigint generated by default as identity primary key,
  ordered_on date not null,
  status character varying(20) not null,
  amount numeric(10,2) not null
);

insert into demo_order (ordered_on, status, amount)
select date '2026-01-01' + CAST(333 * sqrt(n / 180.0) as INTEGER),
       case when n > 168 then 'Open' when n % 11 = 0 then 'Returned' when n > 150 then 'Packed' else 'Delivered' end,
       20 + (n * 37) % 160 + 0.5 * (n % 2)
  from generate_series(1, 180) n
 where not exists (select 1 from demo_order);

insert into page (id, template_id, name) values (-34200, -100, 'Shop dashboard');
insert into application_page (id, application_id, page_id, page_num) values (-34200, -10000, -34200, 32);

insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code, content, chart_type) values
  (-34200, -120, 'Today', 'body1', 'Text', 'dml_selrow',
   '<p><strong>{{open_orders}} orders</strong> are waiting to be packed. The oldest is from {{oldest}}.</p>
<p>Look at the orders that are <a href="?status=Open">open</a>, <a href="?status=Packed">packed</a> or <a href="?status=Returned">returned</a>.</p>', null),
  (-34201, -121, 'This year', 'body1', 'Chart', 'dml_select', null, 'number'),
  (-34202, -200, 'Orders with this status', 'body1', 'Report', 'dml_report', null, null),
  (-34203, -121, 'Orders per month', 'body1', 'Chart', 'dml_select', null, 'line'),
  (-34204, -121, 'Revenue per status', 'body1', 'Chart', 'dml_select', null, 'bar');
insert into page_region (id, page_id, region_id, region_num, width) values
  (-34200, -34200, -34200, 1, 'half'),
  (-34201, -34200, -34201, 2, 'half'),
  (-34202, -34200, -34202, 3, null),
  (-34203, -34200, -34203, 4, 'twothirds'),
  (-34204, -34200, -34204, 5, 'third');

insert into source (id, source) values
  (-34200, 'select count(*) as open_orders, min(ordered_on) as oldest from demo_order where status = ''Open'''),
  (-34201, 'select count(*) as "Orders", sum(amount) as "Revenue", avg(amount) as "Average order" from demo_order'),
  (-34202, 'select id as _id, ordered_on as "Date", amount as "Amount" from demo_order where status = :status order by ordered_on, id'),
  (-34203, 'select date_trunc(''month'', ordered_on) as "Month", count(*) as "Orders", count(*) filter (where status = ''Returned'') as "Returned" from demo_order group by 1 order by 1'),
  (-34204, 'select status as "Status", sum(amount) as "Revenue" from demo_order group by status order by 2 desc'),
  -- The report is only shown for a status that has orders: a condition gets the page parameters
  (-34205, 'select 1 from demo_order where status = :status');
insert into region_source (id, region_id, source_id)
select id, id, id from region where id between -34299 and -34200;
insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-34202, -34205, 'dml_selrow', 'EXISTS');
insert into region_conditional (id, region_id, conditional_id) values (-34202, -34202, -34202);

insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-34202, -60, 'status', 'static', 'TEXT', null);
insert into region_field (id, region_id, field_id, field_num) values (-34202, -34202, -34202, 1);

commit;
