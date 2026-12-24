#!/bin/bash
# Application -37000 "ZZ Shop <&> "Ünïcode"" for the t_14x scripts, with every kind of
# metadata row. Source after verify-lib.bash. Ids -37000..-37099, applications 37000..37099.
#   page -37001 (number 1)  items: report with row link, Create button, dropdown
#   page -37002 (number 2)  item form: render, Save, Update, Delete, validation, branches, custom template
#   page -37003 (number 3)  about: shares its region with application -37050
#   page -37004 (number 4)  is also page 9 of application -37050

LC_TABLE="zz_verify_lifecycle"

# Runs a multi-statement script in one transaction.
sql_script() {
  psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1 -tA
}

# Runs a multi-statement script and undoes it: for what a check only has to look at.
sql_undone() {
  { echo "begin;"; cat; echo "rollback;"; } \
    | psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -v ON_ERROR_STOP=1 -tA 2>&1
}

lifecycle_fixture_remove() {
  # Applications that the tests made from it. The names tell them apart from a developer's own.
  sql "select summit_ide_delete_application(id, application_num::text) from application
        where application_num between 37000 and 37099 and name like 'ZZ %' and id > 0" > /dev/null
  {
    local t
    echo "set client_min_messages = warning;"
    for t in field_conditional page_processing_conditional validation_conditional validation region_conditional label_conditional \
             conditional page_processing_source_select page_processing_source page_processing field_label label field_source \
             region_field field region_source source_metadata_cols source_metadata source page_region region application_page navigation_entry page_breadcrumb \
             application_schemas application page; do
      echo "delete from ${t} where id between -37099 and -37000;"
    done
    echo "delete from template where id = -37001; delete from template where id between -37099 and -37000;"
    echo "delete from template t where t.description like 'ZZ Lifecycle%' and t.parent_id is not null;"
    echo "delete from template t where t.description like 'ZZ Lifecycle%';"
    echo "drop table if exists ${LC_TABLE};"
  } | sql_script
}

lifecycle_fixture_load() {
  lifecycle_fixture_remove
  sql_script <<'SQL'
create table zz_verify_lifecycle (id bigserial primary key, name varchar(200), kind varchar(20));
insert into zz_verify_lifecycle (name, kind) values ('first item', 'a'), ('second item', 'b');

insert into template (id, parent_id, description, class_name, source) values
  (-37000, null,   'ZZ Lifecycle text > "input"', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field zz-custom">##__LABEL-LEFT__##<input type="text" name="##__NAME__##" id="##__ID__##" value="##__DATA__##" data-note="{{summit:app}}" /></div>'),
  (-37001, -37000, 'ZZ Lifecycle child',          'org.awiki.kamikaze.summit.dto.render.FieldDto', 'child of the custom template');

insert into application (id, application_num, name) values
  (-37000, 37000, 'ZZ Shop <&> "Ünïcode"'),
  (-37050, 37050, 'ZZ Neighbour');
insert into application_schemas (id, application_id, schema_name) values (-37000, -37000, 'public');
insert into page (id, template_id, name) values
  (-37001, -100, 'Items'), (-37002, -100, 'Item'), (-37003, -105, 'About'), (-37004, -100, 'Shared page'), (-37051, -100, 'Neighbour page');
insert into application_page (id, application_id, page_id, page_num) values
  (-37001, -37000, -37001, 1), (-37002, -37000, -37002, 2), (-37003, -37000, -37003, 3), (-37004, -37000, -37004, 4),
  (-37050, -37050, -37051, 1), (-37051, -37050, -37004, 9);

insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-37001, -200, 'Items',         'body1', 'Report', 'dml_report'),
  (-37002, -103, 'Item',          'body1', 'Form',   'static'),
  (-37003, -103, 'Shared region', 'body1', 'Form',   'static'),
  (-37004, -103, 'On the shared page', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values
  (-37001, -37001, -37001, 1), (-37002, -37002, -37002, 1), (-37003, -37003, -37003, 1),
  (-37004, -37004, -37004, 1), (-37051, -37051, -37003, 1);

insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code, notes) values
  (-37001, -50,    'items-sprt-link', 'static',     'TEXT',     'static', null),
  (-37002, -81,    'Create',          'static',     'SUBMIT',   'static', null),
  (-37003, -81,    'Mixed links',     'static',     'SUBMIT',   'static', null),
  (-37010, -60,    'id',              'static',     'NUMBER',   null,     null),
  (-37011, -37000, 'name',            'static',     'TEXT',     null,     E'Note with ''quotes'', "double", back\\slash,\ttab,\nnew line and {{summit:app}}'),
  (-37012, -63,    'kind',            'dml_select', 'DROPDOWN', null,     null),
  (-37013, -80,    'Save',            'static',     'SUBMIT',   null,     null),
  (-37014, -80,    'Update',          'static',     'SUBMIT',   null,     null),
  (-37015, -81,    'Self',            'static',     'SUBMIT',   'static', null),
  (-37020, -61,    'motto',           'static',     'TEXT',     'static', null),
  (-37021, -61,    'on_shared_page',  'static',     'TEXT',     'static', null);
insert into region_field (id, region_id, field_id, field_num) values
  (-37001, -37001, -37001, 1), (-37002, -37001, -37002, 2), (-37003, -37001, -37003, 3),
  (-37010, -37002, -37010, 1), (-37011, -37002, -37011, 2), (-37012, -37002, -37012, 3), (-37013, -37002, -37013, 4),
  (-37014, -37002, -37014, 5), (-37015, -37002, -37015, 6),
  (-37020, -37003, -37020, 1), (-37021, -37004, -37021, 1);

insert into source (id, source) values
  (-37001, 'select id, name as "Item Name", kind as "Kind" from zz_verify_lifecycle order by id'),
  (-37002, '##__CONTEXTPATH__##/run/-37000/-37002?pageParams=id:'),
  (-37003, 'location.href=''##__CONTEXTPATH__##/run/-37000/-37002?pageParams=id:0'';'),
  -- To another application, to a page that is not in this one, to longer numbers; and data that looks like ids.
  (-37004, 'var links = [''/run/-37050/-37051'', ''/run/-37000/-37999'', ''/run/-37000/-370020'', ''/run/-370001/-37001'', ''-37001'', ''{{summit:page:1}}'', ''/run/-37000/-37003?note=-37001&region=-37001''];'),
  (-37010, 'select id, name, kind from zz_verify_lifecycle where CAST(id as VARCHAR) = :id'),
  (-37011, 'select ''a'', ''Kind A'' union all select ''b'', ''Kind B'''),
  (-37012, 'with n as (insert into zz_verify_lifecycle (name, kind) values (:name, :kind) returning id) select id from n'),
  (-37013, 'update zz_verify_lifecycle set name = :name, kind = :kind where CAST(id as VARCHAR) = :id'),
  (-37014, 'select ''true'' where :REQUEST = ''Save'''),
  (-37015, 'select ''true'' where :REQUEST = ''Update'''),
  (-37016, '/run/-37000/-37002?id=:id'),
  (-37017, 'select concat(''/run/-37000/-37001?from='', :name)'),
  (-37018, 'select 1 from zz_verify_lifecycle where id = :id'),
  (-37019, 'location.href=''##__CONTEXTPATH__##/run/##__APPLICATION-ID__##/-37002?id='' + document.getElementById(''-37010'').value; $("#-37011").focus(); fetch(''/api/filter/json/-37001'');'),
  (-37020, E'Größe: 50% \\ "quoted" </textarea> ##__NAME__## ☃'),
  (-37021, 'on the shared page'),
  (-37022, 'select ''true'' where length(:name) < 20');
insert into source_metadata (id, source_id, updated_by) values (-37001, -37001, 'zz');
insert into source_metadata_cols (id, source_metadata_id, column_order, column_name, column_type) values (-37001, -37001, 1, 'id', 2);
insert into region_source (id, region_id, source_id) values (-37001, -37001, -37001);
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-37001, -37001, -37002, 'Y'), (-37002, -37002, -37003, 'Y'), (-37003, -37003, -37004, 'Y'), (-37012, -37012, -37011, 'N'),
  (-37015, -37015, -37019, 'Y'), (-37020, -37020, -37020, 'Y'), (-37021, -37021, -37021, 'Y');

-- One label for two fields, and one with the id of its field
insert into label (id, template_id, label_type_code, text, notes) values
  (-37001, -1000, 'LEFT_MAND', 'Name', 'Shared by two fields'), (-37012, -1000, 'LEFT_OPT', 'Kind', null);
insert into field_label (id, field_id, label_id) values (-37001, -37011, -37001), (-37002, -37012, -37012), (-37003, -37020, -37001);

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-37001, -37002, 'RENDER_PG1', 1, null), (-37002, -37002, 'POST1', 1, 'Item created.'), (-37003, -37002, 'POST1', 2, 'Item updated.'),
  (-37004, -37002, 'BRANCH1', 3, null), (-37005, -37002, 'BRANCH1', 4, null);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-37001, -37001, -37010, 'dml_selrow'), (-37002, -37002, -37012, 'dml_selcel'), (-37003, -37003, -37013, 'dml_modify'),
  (-37004, -37004, -37016, 'static'), (-37005, -37005, -37017, 'dml_selcel');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-37001, -37001, 0, 'id'), (-37002, -37001, 1, 'name'), (-37003, -37001, 2, 'kind'), (-37004, -37002, 0, 'id');

-- Conditionals that share a source, and one that three rows share
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-37001, -37014, 'dml_selcel', 'TEXT_TRUE'), (-37002, -37015, 'dml_selcel', 'TEXT_TRUE'),
  (-37003, -37018, 'dml_selcel', 'NOTEXISTS'), (-37004, -37018, 'dml_selcel', 'EXISTS');
insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-37002, -37002, -37001), (-37003, -37003, -37002), (-37004, -37004, -37001), (-37005, -37005, -37002);
insert into field_conditional (id, field_id, conditional_id) values (-37013, -37013, -37003), (-37014, -37014, -37004);
insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message, source_id, source_type_code) values
  (-37001, -37002, 'name not null', 1, 'NOT_NULL', 'name', 'Enter a <name>.', null, null),
  (-37002, -37002, 'name length', 2, 'TEXT_TRUE', 'name', 'The name is too long.', -37022, 'dml_selcel');
insert into validation_conditional (id, validation_id, conditional_id) values (-37001, -37001, -37001);

insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id, url) values
  (-37001, -37000, null,   10, 'Items', -37001, null),
  (-37002, -37000, null,   20, 'More',  null,   null),
  (-37003, -37000, -37002, 10, 'About us', -37003, null),
  (-37004, -37000, -37002, 10, 'First item', null, '/run/-37000/-37002?id=1'),
  (-37051, -37050, null,   10, 'Neighbour page', -37051, null);
insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  (-37002, -37002, -37001, 'select coalesce((select name from zz_verify_lifecycle where CAST(id as VARCHAR) = :id), ''New item'')'),
  (-37003, -37003, null,   'select ''About''');
SQL
}

# Fingerprint of every row in every metadata table: equal only if nothing at all differs.
metadata_fingerprint() {
  sql "select md5(string_agg(md5(query_to_xml(format('select * from %I order by id', table_name), true, false, '')::text), '' order by table_name))
         from summit_ide_metadata_tables()"
}

# The export without what a copy has of its own.
export_without_title() {
  sql "select summit_ide_export_application($1)::jsonb #- '{application,application_num}' #- '{application,name}'"
}

# id_of <application id> <table> <name>: a page, region or field of the application by name
id_of() {
  local app="$1" name="$3"
  case "$2" in
    page)   sql "select p.id from page p join application_page ap on ap.page_id = p.id where ap.application_id = ${app} and p.name = '${name}'" ;;
    region) sql "select r.id from region r join page_region pr on pr.region_id = r.id join application_page ap on ap.page_id = pr.page_id
                  where ap.application_id = ${app} and r.name = '${name}'" ;;
    field)  sql "select f.id from field f join region_field rf on rf.field_id = f.id join page_region pr on pr.region_id = rf.region_id
                   join application_page ap on ap.page_id = pr.page_id where ap.application_id = ${app} and f.name = '${name}'" ;;
  esac
}

# The default source of a field by name
source_of() {
  sql "select s.source from field_source fs join source s on s.id = fs.source_id where fs.field_id = $(id_of "$1" field "$2")"
}

# submit <page url> <region id> <name=value>...: POSTs a form after loading its page
submit() {
  local url="$1" region="$2"; shift 2
  http_get "${url}"
  http_post_form "${url%%\?*}" "__SUMMIT_FORM_ID__=form-${region}" "$@"
}

# As submit, for a submit that should be refused; leaves the page in RESPONSE_BODY
submit_refused() {
  local url="$1" region="$2"; shift 2
  http_get "${url}"
  http_post_form_body "${url}" "__SUMMIT_FORM_ID__=form-${region}" "$@"
}
