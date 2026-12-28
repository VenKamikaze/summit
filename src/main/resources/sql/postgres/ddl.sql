
---------- tables - run as summit
create table CODE_SOURCE_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null,
  SOURCE_IDENTIFIER character varying(200) not null unique
);

---------- tables - run as summit
create table CODE_CONDITIONAL_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null
);

-- Validation types: NOT_NULL checks the submitted field value directly;
-- TEXT_TRUE/EXISTS/NOTEXISTS evaluate the validation source like a conditional.
create table CODE_VALIDATION_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null
);

/*
-- appears unused as of July 2017
create table CODE_FIELD_SOURCE_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null,
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE)
);
*/

create table CODE_REGION_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null,
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE)
);

create table CODE_REGION_POSITION
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null
);

-- Used by page processing regions.
--Specifies both the TYPE of processing, e.g. clear session state, redirect to page, run DML
create table CODE_PROCESSING_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null
);

-- use compared to CODE_PROCESSING_TYPE?
--create table CODE_PROCESSING_SOURCE_TYPE
--(
--  CODE character varying(10) primary key,
--  DESCRIPTION character varying(200) not null,
--  SORT_ORDER bigint not null,
--  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE)
--);

-- Contains codes representing the type of field added to a page
-- e.g. TEXT, INTEGER, DROP-DOWN, etc.
create table CODE_FIELD_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null
);

create table CODE_LABEL_TYPE
(
  CODE character varying(10) primary key,
  DESCRIPTION character varying(200) not null,
  SORT_ORDER bigint not null
);


------- Main tables

create table APPLICATION
(
  ID bigint primary key,
  APPLICATION_NUM bigint not null unique,
  NAME character varying(200),
  ACCESS_CODE character varying(10) not null default 'PUBLIC' constraint APPLICATION_ACCESS check (ACCESS_CODE in ('PUBLIC', 'LOGIN'))
);

-- how do we handle setting up the appropriate datasources per schema in an app?
-- maybe limit to one schema per app at this time.
create table APPLICATION_SCHEMAS
(
  ID bigint primary key,
  APPLICATION_ID bigint not null references APPLICATION(ID),
  SCHEMA_NAME character varying(30) not null
);


create table TEMPLATE
(
  ID bigint primary key,
  PARENT_ID bigint references TEMPLATE(ID),  -- used exclusively for items on a page that are sub-elements and do not have their own tables to represent them, e.g. the ROWS and CELLS within a table.
  DESCRIPTION character varying(255),
  CLASS_NAME character varying(4000) not null,
  --WAS: SOURCE character varying(32000),
  SOURCE text,
  MIME_TYPE character varying(255)  -- e.g. text/html, application/json, text/csv etc
);


/*
 Template instances:
  eg

  TEMPLATE_PAGE_INSTANCE (
  id,
  page_id references page.id
  template_id references template.id
  mimetype  -- e.g. text/html, application/json, text/csv etc
)


  TEMPLATE_REGION_INSTANCE (
  id,
  region_id references region.id
  template_id references template.id
  )


  TEMPLATE_FIELD_INSTANCE (
  id,
  field_id references field.id
  template_id references template.id
  )
*/


/*
 Template ideas:

 TEMPLATE (
  id,
  class_name,
  pre_element,
  post_element
)

 table itself, <table> </table>
 header row (needs its own class) <th> </th>
 row <tr></tr>
 cell <td></td>

 OR:
 TEMPLATE (
  id,
  class_name,
  source
)
 where source like:
 table itself, <table>#DATA#</table>
 header row (needs its own class) <th>#DATA#</th>
 row <tr>#DATA#</tr>
 cell <td>#DATA#</td>
  etc

*/

/* INSTANCES */
create table PAGE
(
  ID bigint primary key,
  TEMPLATE_ID bigint not null references TEMPLATE(ID),
  NAME character varying(200)
);

-- so pages could be shared across applications.
create table APPLICATION_PAGE
(
  ID bigint primary key,
  APPLICATION_ID bigint not null references APPLICATION(ID),
  PAGE_ID bigint not null references PAGE(ID),
  PAGE_NUM bigint not null,
  -- Who may open the page. Null: as the application.
  ACCESS_CODE character varying(10),
  ACCESS_ROLE character varying(100),
  constraint APPLICATION_PAGE_ACCESS
    check (coalesce(ACCESS_CODE, 'PUBLIC') in ('PUBLIC', 'LOGIN', 'ROLE') and (ACCESS_CODE is not distinct from 'ROLE') = (ACCESS_ROLE is not null))
);


-- e.g. actual source is stored in here
create table SOURCE
(
  ID bigint primary key,
  SOURCE text
  --WAS: SOURCE character varying(32000)
);


-- These metadata tables allow us to know the types that we can cast Bind Variables as
--  when dealing with user entered queries. Note that it is illegal for a bind variable
--  to be a text type and containing alphabetical characters, when binding to a column
--  that is expecting a Number type.
create table SOURCE_METADATA
(
  ID bigint primary key,
  SOURCE_ID bigint not null references SOURCE(ID),
  DATE_CREATED date,
  LAST_UPDATED date,
  UPDATED_BY character varying(200)
);

create table SOURCE_METADATA_COLS
(
  ID bigint primary key,
  SOURCE_METADATA_ID bigint not null references SOURCE_METADATA(ID),
  COLUMN_ORDER bigint not null,
  COLUMN_NAME character varying(200) not null, -- aliases and real columns
  COLUMN_TYPE bigint not null
);

-- e.g. the request processing objects on a page.
create table PAGE_PROCESSING
(
  ID bigint primary key,
  PAGE_ID bigint not null references PAGE(ID),
  PROCESSING_TYPE_CODE character varying(10) not null references CODE_PROCESSING_TYPE(CODE),
  PROCESSING_NUM bigint not null,
  SUCCESS_MESSAGE character varying(4000) -- APEX "process success message", shown after the post-POST redirect
);

create table PAGE_PROCESSING_SOURCE
(
  ID bigint primary key,
  PAGE_PROCESSING_ID bigint not null references PAGE_PROCESSING(ID),
  SOURCE_ID bigint not null references SOURCE(ID),
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE)
);

-- Used when we have a page_processing_source type of 'dml_selrow'
--   This contains the field names we wish to select values into
-- Note: it is order based on index, e.g. index 0 is the first field selected by the corresponding pageProcessingSource.source
--   FIELD_NAME must corresponding with a field name on the associated page.
create table PAGE_PROCESSING_SOURCE_SELECT
(
  ID bigint primary key,
  PAGE_PROCESSING_SOURCE_ID bigint not null references PAGE_PROCESSING_SOURCE(ID),
  FIELD_INDEX bigint not null,
  FIELD_NAME character varying(200) not null
);

-- e.g. each field in a region
-- Seems like this should not need SOURCE as a field since it joins off with FIELD_SOURCE?
create table FIELD
(
  ID bigint primary key,
  TEMPLATE_ID bigint not null references TEMPLATE(ID),
  NAME character varying(200) not null,
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE),
  FIELD_TYPE_CODE character varying(10) references CODE_FIELD_TYPE(CODE),
  DEFAULT_SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE),
  --WAS: SOURCE character varying(32000),
  --WAS: DEFAULT_SOURCE character varying(32000),
  -- Note: joins through FIELD_SOURCE to store source.
  NOTES character varying(4000),
  HELP_TEXT character varying(4000), -- shown below the input
  PLACEHOLDER character varying(200),
  MAX_LENGTH integer, -- enforced by the browser only
  CHECKED_VALUE character varying(200), -- of a checkbox, Y if null
  UNCHECKED_VALUE character varying(200) -- of a checkbox, N if null
  --added 2019-02-17, but was not used. maybe something to consider for future? PROCESSOR_CLASS character varying(4000)
  --HAS_LABEL character varying(1),
  --LABEL character varying(4000)
);

-- TODO: this seems like the better method than including Source on FIELD and REGION
create table FIELD_SOURCE
(
  ID bigint primary key,
  FIELD_ID bigint not null references FIELD(ID),
  SOURCE_ID bigint not null references SOURCE(ID),
  FLAG_DEFAULT_VALUE character varying(1)
);

create table LABEL
(
  ID bigint primary key,
  TEMPLATE_ID bigint not null references TEMPLATE(ID),
  LABEL_TYPE_CODE character varying(10) references CODE_LABEL_TYPE(CODE),
  TEXT character varying(4000),
  NOTES character varying(4000)
);

create table FIELD_LABEL
(
  ID bigint primary key,
  FIELD_ID bigint not null references FIELD(ID),
  LABEL_ID bigint not null references LABEL(ID)
);


-- Regions may be a report region, hence needing source.
create table REGION
(
  ID bigint primary key,
  TEMPLATE_ID bigint not null references TEMPLATE(ID),
  NAME character varying(1000),
  CODE_REGION_POSITION character varying(10) references CODE_REGION_POSITION(CODE),
  CODE_REGION_TYPE character varying(10) references CODE_REGION_TYPE(CODE),
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE),
  CONTENT text, -- the HTML of a text region; its source is an optional query for the {{column}}s in it
  CHART_TYPE character varying(10) check (CHART_TYPE in ('bar', 'line', 'number')) -- of a chart region, default bar
);

create table REGION_SOURCE
(
  ID bigint primary key,
  REGION_ID bigint not null references REGION(ID),
  SOURCE_ID bigint not null references SOURCE(ID)
);

create table PAGE_REGION
(
  ID bigint primary key,
  PAGE_ID bigint not null references PAGE(ID),
  REGION_ID bigint not null references REGION(ID),
  REGION_NUM bigint not null,
  WIDTH character varying(10) check (WIDTH in ('full', 'half', 'third', 'twothirds')) -- on a wide screen; null is full
);


create table REGION_FIELD
(
  ID bigint primary key,
  REGION_ID bigint references REGION(ID) not null,
  FIELD_ID bigint references FIELD(ID) not null,
  FIELD_NUM bigint not null
);

-- Whether the linked items should be processed or not
create table CONDITIONAL
(
  ID bigint primary key,
  SOURCE_ID bigint not null references SOURCE(ID),  
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE),
  CONDITIONAL_TYPE_CODE character varying(10) references CODE_CONDITIONAL_TYPE(CODE)
);

create table PAGE_PROCESSING_CONDITIONAL
(
  ID bigint primary key,
  PAGE_PROCESSING_ID bigint not null references PAGE_PROCESSING(ID),
  CONDITIONAL_ID bigint not null references CONDITIONAL(ID)
);

create table FIELD_CONDITIONAL
(
  ID bigint primary key,
  FIELD_ID bigint not null references FIELD(ID),
  CONDITIONAL_ID bigint not null references CONDITIONAL(ID)
);

create table REGION_CONDITIONAL
(
  ID bigint primary key,
  REGION_ID bigint not null references REGION(ID),
  CONDITIONAL_ID bigint not null references CONDITIONAL(ID)
);

create table LABEL_CONDITIONAL
(
  ID bigint primary key,
  LABEL_ID bigint not null references LABEL(ID),
  CONDITIONAL_ID bigint not null references CONDITIONAL(ID)
);

-- APEX-style page validations: run on POST before any POST1 processing; a
-- failure re-renders the page with the error message(s) in the notification
-- area. Added 2026-07-11 (existing databases: ddl-validations-20260711.sql).
create table VALIDATION
(
  ID bigint primary key,
  PAGE_ID bigint not null references PAGE(ID),
  NAME character varying(200) not null,
  VALIDATION_NUM bigint not null,
  VALIDATION_TYPE_CODE character varying(10) not null references CODE_VALIDATION_TYPE(CODE),
  FIELD_NAME character varying(200),
  ERROR_MESSAGE character varying(4000) not null,
  SOURCE_ID bigint references SOURCE(ID),
  SOURCE_TYPE_CODE character varying(10) references CODE_SOURCE_TYPE(CODE)
);

create table VALIDATION_CONDITIONAL
(
  ID bigint primary key,
  VALIDATION_ID bigint not null references VALIDATION(ID),
  CONDITIONAL_ID bigint not null references CONDITIONAL(ID)
);

-- Navigation of an application. An entry links to a page (without parameters) or
-- a URL, or neither if it only groups its children. An application without entries
-- lists its pages that need no parameters.
create table NAVIGATION_ENTRY
(
  ID bigint primary key,
  APPLICATION_ID bigint not null references APPLICATION(ID) on delete cascade,
  PARENT_ID bigint references NAVIGATION_ENTRY(ID) on delete cascade,
  NAVIGATION_NUM bigint not null,
  LABEL character varying(200) not null,
  PAGE_ID bigint, -- PAGE(ID), see summit_delete_page_links
  URL character varying(4000)
);

-- Where a page sits in its application. SOURCE is a query returning one row: the
-- label of this page, then the parameters of the parent page (column name = parameter
-- name). Its binds are the parameters of this page, always VARCHAR, null if not passed.
create table PAGE_BREADCRUMB
(
  ID bigint primary key,
  PAGE_ID bigint not null unique, -- PAGE(ID), see summit_delete_page_links
  PARENT_PAGE_ID bigint,
  SOURCE text
);

-- Deletes the navigation entries and breadcrumb of a deleted page. It runs at the end of
-- the transaction and only if the page is still gone: metadata files delete and re-insert
-- their pages, which must not lose rows that other files own. A foreign key cannot do that.
create or replace function summit_delete_page_links() returns trigger as $$
begin
  if not exists (select 1 from page where id = old.id) then
    delete from navigation_entry where page_id = old.id;
    delete from page_breadcrumb where page_id = old.id;
    update page_breadcrumb set parent_page_id = null where parent_page_id = old.id;
  end if;
  return null;
end $$ language plpgsql;

create constraint trigger page_delete_links after delete on PAGE
  deferrable initially deferred for each row execute function summit_delete_page_links();

-- The users of an application with a login. PASSWORD_HASH is only ever written from a field with template
-- -32000, which hashes what was entered.
create table APPLICATION_USER
(
  ID bigint primary key,
  APPLICATION_ID bigint not null references APPLICATION(ID) on delete cascade,
  USERNAME character varying(100) not null,
  PASSWORD_HASH character varying(100) not null constraint APPLICATION_USER_HASHED check (PASSWORD_HASH ~ '^\{bcrypt\}\$2[aby]?\$\d\d\$[./0-9A-Za-z]{53}$'),
  ACTIVE character varying(1) not null default 'Y' constraint APPLICATION_USER_ACTIVE check (ACTIVE in ('Y', 'N'))
);

create unique index APPLICATION_USER_NAME on APPLICATION_USER (APPLICATION_ID, lower(USERNAME));

create table APPLICATION_USER_ROLE
(
  USER_ID bigint not null references APPLICATION_USER(ID) on delete cascade,
  ROLE_NAME character varying(100) not null
);

create unique index APPLICATION_USER_ROLE_NAME on APPLICATION_USER_ROLE (USER_ID, lower(ROLE_NAME));

create sequence application_user_seq start 1;

create sequence application_seq start 1;
create sequence page_seq start 1;
create sequence region_seq start 1;
create sequence field_seq start 1;
create sequence spare_seq start 1;

-- Sequences for the link/child tables, so metadata rows can be created from
-- SQL running inside the app (added 2026-07-02 for the Summit IDE; existing
-- databases get these via ddl-link-table-sequences-20260702.sql).
create sequence application_page_seq start 1;
create sequence source_seq start 1;
create sequence page_region_seq start 1;
create sequence region_field_seq start 1;
create sequence region_source_seq start 1;
create sequence field_source_seq start 1;
create sequence label_seq start 1;
create sequence field_label_seq start 1;

-- Validation sequences (added 2026-07-11).
create sequence validation_seq start 1;
create sequence validation_conditional_seq start 1;

-- Navigation sequences (added 2026-12-24).
create sequence navigation_entry_seq start 1;
create sequence page_breadcrumb_seq start 1;

--GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO summit;
