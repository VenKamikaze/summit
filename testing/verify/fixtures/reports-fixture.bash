#!/bin/bash
# Test application -17000 for t_170 (HTTP) and testing/browser/b_060. Source after verify-lib.bash.
#   report -17010  every kind of column, long and awkward values; :max limits the rows; rows link to
#                  the report itself
#   report -17011  10001 rows with a hidden key (_id); the rows link to page -17002
#   report -17013  (page -17003) 20 MB; types that the driver may format itself
#   report -17014  (page -17003) takes 3 seconds
#   report -17012  (page -17002) divides by zero in row :bad

_reports_fixture_sql() {
  psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1
}

reports_fixture_remove() {
  local t
  for t in field_source application_page application page_region region_source region_field page region source field; do
    echo "delete from ${t} where id between -17099 and -17000;"
  done | _reports_fixture_sql
  sql "drop table if exists zz_verify_reports" > /dev/null 2>&1
}

reports_fixture_load() {
  reports_fixture_remove
  _reports_fixture_sql <<'SQL'
create table zz_verify_reports (id int primary key, name text, amount numeric, due date, active boolean, data json, note text);
insert into zz_verify_reports values
  (1, 'b 10%', 10,   '2026-01-10', true,  '{"a": 1}', '=1+1'),
  (2, 'abc',   -2.5, '2026-01-09', false, null, E'two\nlines'),
  (3, 'a_c',   -2.5, '2025-12-31', true,  null, '<b>bold</b> & "q"'),
  (4, 'C 100!', 100, '2026-02-01', false, null, repeat('long text ', 30) || 'END'),
  (5, null,    null, null,         null,  null, null),
  (6, 'zz',    -1000, null,        null,  null, '');

insert into application (id, application_num, name) values (-17000, -17000, 'ZZ Reports');
insert into page (id, template_id, name) values (-17001, -100, 'ZZ Report Page'), (-17002, -100, 'ZZ Target'), (-17003, -100, 'ZZ Heavy');
insert into application_page (id, application_id, page_id, page_num) values (-17001, -17000, -17001, 1), (-17002, -17000, -17002, 2), (-17003, -17000, -17003, 3);
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-17010, -200, 'ZZ Größe: A/B', 'body1', 'Report', 'dml_report'),
  (-17011, -200, 'ZZ Many',       'body1', 'Report', 'dml_report'),
  (-17012, -200, 'ZZ Fails late', 'body1', 'Report', 'dml_report'),
  (-17013, -200, 'ZZ Large',      'body1', 'Report', 'dml_report'),
  (-17014, -200, 'ZZ Slow',       'body1', 'Report', 'dml_report');
insert into page_region (id, page_id, region_id, region_num) values (-17010, -17001, -17010, 1), (-17011, -17001, -17011, 2), (-17012, -17002, -17012, 1),
  (-17013, -17003, -17013, 1), (-17014, -17003, -17014, 2);
insert into source (id, source) values
  (-17010, 'select id, name as "Name", amount as "Amount", due as "Due", active as "Active", data as "Data", note as "Note" from zz_verify_reports where id <= :max order by id'),
  (-17011, 'select n as _id, ''row '' || n as "Name" from generate_series(1, 10001) n order by n'),
  (-17012, 'select n as id, CAST(1 / (n - :bad) as int) as x from generate_series(0, 9999) n'),
  (-17017, 'select n as id, CAST(1e20 as float8) as f, CAST(''\xdead'' as bytea) as b, point(1, 2) as p, CAST(array[1.5, null] as float8[]) as a, interval ''1 day 2 hours'' as i, repeat(''x'', 2000) as x from generate_series(1, 10000) n order by n'),
  (-17018, 'select 1 as id, CAST(pg_sleep(3) as varchar) as slept'),
  (-17013, '##__CONTEXTPATH__##/run/-17000/-17001?max=9&from='),
  (-17014, '##__CONTEXTPATH__##/run/-17000/-17002?bad=-1&key='),
  (-17015, '9'),
  (-17016, '-1');
insert into region_source (id, region_id, source_id) values (-17010, -17010, -17010), (-17011, -17011, -17011), (-17012, -17012, -17012),
  (-17013, -17013, -17017), (-17014, -17014, -17018);
insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-17010, -60, 'max',     'static', 'NUMBER', 'static'),
  (-17011, -50, 'link1',   'static', 'TEXT',   'static'),
  (-17012, -50, 'link2',   'static', 'TEXT',   'static'),
  (-17013, -60, 'bad',     'static', 'NUMBER', 'static');
insert into field_source (id, field_id, source_id, flag_default_value) values
  (-17010, -17010, -17015, 'Y'), (-17011, -17011, -17013, 'Y'), (-17012, -17012, -17014, 'Y'), (-17013, -17013, -17016, 'Y');
insert into region_field (id, region_id, field_id, field_num) values
  (-17010, -17010, -17010, 1), (-17011, -17010, -17011, 2), (-17012, -17011, -17012, 1), (-17013, -17012, -17013, 1);
SQL
}
