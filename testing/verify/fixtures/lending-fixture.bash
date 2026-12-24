#!/bin/bash
# Test application -17500 for t_231 (HTTP) and testing/browser/b_110. Source after verify-lib.bash.
#   form -17501    loads a loan by :id; Return changes it in the database, and there is no branch.
#                  Return is shown on a condition, and validated by one, with a query of many rows
#   report -17502  the loans, filtered by a drop-down (:status), a text field (:person) and a date (:since)

_lending_fixture_sql() {
  psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1
}

lending_fixture_remove() {
  local t
  for t in navigation_entry validation region_conditional field_conditional page_processing_conditional conditional page_processing_source_select \
           page_processing_source page_processing field_label label field_source application_page application page_region \
           region_source region_field page region source field; do
    echo "delete from ${t} where id between -17599 and -17500;"
  done | _lending_fixture_sql
  sql "drop table if exists zz_lending; drop sequence if exists zz_lending_ran" > /dev/null 2>&1
}

lending_fixture_load() {
  lending_fixture_remove
  _lending_fixture_sql <<'SQL'
create table zz_lending (id int primary key, person text, status text, remark text, lent_on date);
insert into zz_lending values (1, 'Ann', 'lent', 'old', '2026-01-10'), (2, 'Bo', 'lent', null, '2026-02-10'), (3, 'Ann', 'returned', null, '2026-03-10');

insert into application (id, application_num, name) values (-17500, -17500, 'ZZ Lending');
insert into page (id, template_id, name) values (-17501, -100, 'ZZ Loan'), (-17502, -100, 'ZZ Loans');
insert into application_page (id, application_id, page_id, page_num) values (-17501, -17500, -17501, 1), (-17502, -17500, -17502, 2);
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-17501, -103, 'ZZ Loan',  'body1', 'Form',   'static'),
  (-17502, -200, 'ZZ Loans', 'body1', 'Report', 'dml_report');
insert into page_region (id, page_id, region_id, region_num) values (-17501, -17501, -17501, 1), (-17502, -17502, -17502, 1);
insert into source (id, source) values
  (-17501, 'select id, person, status, remark from zz_lending where CAST(id as VARCHAR) = :id'),
  (-17502, 'update zz_lending set status = ''returned'' where CAST(id as VARCHAR) = :id'),
  (-17503, 'select id, person from zz_lending'),
  (-17504, 'select 1 from zz_lending where status = ''lost'' or CAST(id as VARCHAR) <> :id and :id = ''99'''),
  (-17505, 'select id, person as "Person", status as "Status" from zz_lending where (:status is null or status = :status) and (:person is null or person = :person) and (:since is null or lent_on >= CAST(:since as DATE)) order by id'),
  (-17506, 'select '''', ''- All -'' union all select distinct status, status from zz_lending order by 1');
insert into region_source (id, region_id, source_id) values (-17502, -17502, -17505);
insert into field (id, template_id, name, source_type_code, field_type_code) values
  (-17501, -60, 'id',      'static',     'NUMBER'),
  (-17502, -61, 'person',  'static',     'TEXT'),
  (-17503, -61, 'status',  'static',     'TEXT'),
  (-17504, -61, 'remark',  'static',     'TEXT'),
  (-17505, -80, 'Return',  'static',     'SUBMIT'),
  (-17506, -63, 'status',  'dml_select', 'DROPDOWN'),
  (-17507, -61, 'person',  'static',     'TEXT'),
  (-17508, -65, 'since',   'static',     'TEXT');
insert into field_source (id, field_id, source_id, flag_default_value) values (-17506, -17506, -17506, 'N');
insert into region_field (id, region_id, field_id, field_num) values
  (-17501, -17501, -17501, 1), (-17502, -17501, -17502, 2), (-17503, -17501, -17503, 3), (-17504, -17501, -17504, 4), (-17505, -17501, -17505, 5),
  (-17506, -17502, -17506, 1), (-17507, -17502, -17507, 2), (-17508, -17502, -17508, 3);
insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-17501, -17503, 'dml_selcel', 'EXISTS');
insert into field_conditional (id, field_id, conditional_id) values (-17501, -17505, -17501);
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-17501, -17501, 'RENDER_PG1', 1, null), (-17502, -17501, 'POST1', 2, 'Item returned.');
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-17501, -17501, -17501, 'dml_selrow'), (-17502, -17502, -17502, 'dml_modify');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-17501, -17501, 0, 'id'), (-17502, -17501, 1, 'person'), (-17503, -17501, 2, 'status'), (-17504, -17501, 3, 'remark');
insert into validation (id, page_id, name, validation_num, validation_type_code, source_id, source_type_code, error_message) values
  (-17501, -17501, 'zz many', 1, 'NOTEXISTS', -17504, 'dml_selcel', 'There are others.');
insert into navigation_entry (id, application_id, navigation_num, label) values (-17501, -17500, 1, 'Heading');
insert into navigation_entry (id, application_id, navigation_num, label, page_id) values (-17502, -17500, 2, 'Loans', -17502);
SQL
}
