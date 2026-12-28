#!/bin/bash
# Test application -19000 for t_090 (HTTP) and testing/browser (b_040, b_050). Source after verify-lib.bash.
#   page -19001  reports: linked rows (20), rows without a link (3), no rows, broken SQL
#   page -19002  form whose Save runs two processings; the second fails for a name that exists
#   page -19003  broken RENDER_PG1 processing
#   page -19005  report with awkward column names and a NUMBER bind (:min, a page parameter)
#   page -19004  report whose SQL cannot be a subquery (fails in the page), and one that divides by
#               zero (fails in the API, not in the page)
#   page -19006  form whose render processing needs :key, which the form does not submit

RT_TABLE="zz_verify_runtime"

runtime_fixture_remove() {
  local t
  for t in validation page_processing_conditional conditional page_processing_source page_processing field_source \
           application_page application page_region region_source region_field page region source field; do
    echo "delete from ${t} where id between -19099 and -19000;"
  done | psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1
  sql "drop table if exists ${RT_TABLE}" > /dev/null 2>&1
}

runtime_fixture_load() {
  runtime_fixture_remove
  psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1 <<'SQL'
create table zz_verify_runtime (name varchar(20) primary key);
insert into zz_verify_runtime values ('taken');

insert into application (id, application_num, name) values (-19000, -19000, 'ZZ Runtime <App>');
insert into page (id, template_id, name) values
  (-19001, -100, 'ZZ Reports'), (-19002, -100, 'ZZ Form'), (-19003, -100, 'ZZ Broken <Page>'), (-19004, -100, 'ZZ Broken Filter'), (-19005, -100, 'ZZ Names'),
  (-19006, -100, 'ZZ Lost Key');
insert into application_page (id, application_id, page_id, page_num) values
  (-19001, -19000, -19001, 1), (-19002, -19000, -19002, 2), (-19003, -19000, -19003, 3), (-19004, -19000, -19004, 4), (-19005, -19000, -19005, 5),
  (-19006, -19000, -19006, 6);

insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-19010, -200, 'ZZ Linked',   'body1', 'Report', 'dml_report'),
  (-19011, -200, 'ZZ Unlinked', 'body1', 'Report', 'dml_report'),
  (-19012, -200, 'ZZ Empty',    'body1', 'Report', 'dml_report'),
  (-19013, -200, 'ZZ <Broken>', 'body1', 'Report', 'dml_report'),
  (-19014, -102, 'ZZ Plain',    'body1', 'Report', 'dml_report'),
  (-19020, -103, 'ZZ Form',     'body1', 'Form',   'static'),
  (-19060, -103, 'ZZ Lost Key',  'body1', 'Form',   'static'),
  (-19040, -200, 'ZZ No Subquery', 'body1', 'Report', 'dml_report'),
  (-19041, -200, 'ZZ Fails Later', 'body1', 'Report', 'dml_report'),
  (-19050, -200, 'ZZ Names',     'body1', 'Report', 'dml_report');
insert into page_region (id, page_id, region_id, region_num) values
  (-19010, -19001, -19010, 1), (-19011, -19001, -19011, 2), (-19012, -19001, -19012, 3), (-19013, -19001, -19013, 4),
  (-19014, -19001, -19014, 5), (-19020, -19002, -19020, 1), (-19040, -19004, -19040, 1), (-19041, -19004, -19041, 2), (-19050, -19005, -19050, 1),
  (-19060, -19006, -19060, 1);
insert into source (id, source) values
  (-19010, 'select n as id, ''linked '' || n as name from generate_series(1, 20) n order by n'),
  (-19011, 'select n as id, ''unlinked '' || n as name from generate_series(1, 3) n order by n limit 100'),
  (-19012, 'select n as id, ''none'' as name from generate_series(1, 0) n'),
  (-19013, 'select ''<b>'' as x from zz_no_such_table'),
  (-19014, 'select n as id, ''plain '' || n as name from generate_series(1, 2) n order by n'),
  (-19015, '##__CONTEXTPATH__##/run/-19000/-19002?name='),
  (-19020, 'insert into zz_verify_runtime (name) values (left(:name, 10) || ''first'')'),
  (-19021, 'insert into zz_verify_runtime (name) values (:name)'),
  (-19030, 'select nope from zz_verify_runtime'),
  (-19040, 'with w as (delete from zz_verify_runtime where false returning name) select 1 as id'),
  (-19041, 'select 1 / n as id from generate_series(0, 3) n'),
  (-19050, 'select n as id, ''item '' || n as "Item Name", n * 10 as "the ""best"" Value", n * 100 as "Item Name" from generate_series(1, 20) n where n > :min order by n ; -- all of them'),
  (-19060, 'select name from zz_verify_runtime where name = :key'),
  (-19062, 'select ''true'' where CAST(:qty as NUMERIC) > 0');
insert into region_source (id, region_id, source_id) values
  (-19010, -19010, -19010), (-19011, -19011, -19011), (-19012, -19012, -19012), (-19013, -19013, -19013),
  (-19014, -19014, -19014), (-19040, -19040, -19040), (-19041, -19041, -19041), (-19050, -19050, -19050);

insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-19015, -50, 'rowlink', 'static', 'TEXT', 'static'),
  (-19020, -61, 'name',    'static', 'TEXT', null),
  (-19021, -80, 'Save',    'static', 'SUBMIT', null),
  (-19022, -83, 'Delete',  'static', 'SUBMIT', null),
  (-19050, -60, 'min',     'static', 'NUMBER', null),
  (-19060, -61, 'name',    'static', 'TEXT', null),
  (-19061, -80, 'Save',    'static', 'SUBMIT', null),
  (-19062, -62, 'qty',     'static', 'NUMBER', null);
insert into field_source (id, field_id, source_id, flag_default_value) values (-19015, -19015, -19015, 'Y');
insert into region_field (id, region_id, field_id, field_num) values
  (-19015, -19010, -19015, 1), (-19020, -19020, -19020, 1), (-19021, -19020, -19021, 2), (-19022, -19020, -19022, 3),
  (-19050, -19050, -19050, 1), (-19060, -19060, -19060, 1), (-19061, -19060, -19061, 2), (-19062, -19060, -19062, 3);

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-19020, -19002, 'POST1', 1, 'First saved.'), (-19021, -19002, 'POST1', 2, 'Second saved.'),
  (-19030, -19003, 'RENDER_PG1', 1, null), (-19060, -19006, 'RENDER_PG1', 1, null), (-19061, -19006, 'POST1', 1, 'Saved.');
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-19020, -19020, -19020, 'dml_modify'), (-19021, -19021, -19021, 'dml_modify'), (-19030, -19030, -19030, 'dml_selrow'),
  (-19060, -19060, -19060, 'dml_selrow'), (-19061, -19061, -19021, 'dml_modify');
insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message)
values (-19060, -19006, 'name', 1, 'NOT_NULL', 'name', 'Name is <required>.');
insert into validation (id, page_id, name, validation_num, validation_type_code, source_id, source_type_code, error_message)
values (-19061, -19006, 'qty', 2, 'TEXT_TRUE', -19062, 'dml_selcel', 'qty must be positive.');
SQL
}
