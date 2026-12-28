#!/bin/bash
# Test application -34900 for t_220, t_221 and b_100: region types, widths and display conditions.
# Source after verify-lib.bash.
#   page -34901  text with a query, report shown for show=yes, two charts, single numbers
#   page -34902  conditions: a failing one, one that counts its evaluations, a form shown for open=yes
#   page -34903  regions that cannot be displayed, and charts without data
#   page -34904  a hidden, a failing and a shown report, and charts with very large, small and close numbers

regions_fixture_remove() {
  local t
  # With the regions that a test has added
  sql "select summit_ide_delete_application(id, application_num::text) from application where id = -34900" > /dev/null
  for t in page_processing_source page_processing region_conditional conditional field_source application_page application \
           page_region region_source region_field region field source page; do
    echo "delete from ${t} where id between -34999 and -34900;"
  done | psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1
  sql "set client_min_messages = warning; drop table if exists zz_region_data; drop sequence if exists zz_region_ran, zz_region_condition_ran" > /dev/null
}

regions_fixture_load() {
  regions_fixture_remove
  psql -h "${SUMMIT_DB_HOST}" -p "${SUMMIT_DB_PORT}" -U "${SUMMIT_DB_USER}" -d "${SUMMIT_DB_NAME}" -q -1 -v ON_ERROR_STOP=1 <<'SQL'
create table zz_region_data (name varchar(200), city varchar(50));
insert into zz_region_data values ('Ann <b> & ##__REGION-NAME__## $1', 'Bern');
create sequence zz_region_ran;
create sequence zz_region_condition_ran;

insert into application (id, application_num, name) values (-34900, -34900, 'ZZ Regions');
insert into page (id, template_id, name) values (-34901, -100, 'ZZ Types'), (-34902, -100, 'ZZ Conditions'), (-34903, -100, 'ZZ Broken'), (-34904, -100, 'ZZ Extremes');
insert into application_page (id, application_id, page_id, page_num) values
  (-34901, -34900, -34901, 1), (-34902, -34900, -34902, 2), (-34903, -34900, -34903, 3), (-34904, -34900, -34904, 4);

insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code, content, chart_type) values
  (-34910, -120, 'ZZ Text', 'body1', 'Text', 'dml_selrow', '<p>Hello {{name}} from {{ city }}, <a href="##__CONTEXTPATH__##/run/-34900/-34902">next</a> :city</p>', null),
  (-34911, -200, 'ZZ Hidden report', 'body1', 'Report', 'dml_report', null, null),
  (-34912, -121, 'ZZ Bars', 'body1', 'Chart', 'dml_select', null, 'bar'),
  (-34913, -121, 'ZZ Lines', 'body1', 'Chart', 'dml_select', null, 'line'),
  (-34914, -121, 'ZZ Numbers', 'body1', 'Chart', 'dml_select', null, 'number'),
  (-34920, -120, 'ZZ Failing condition', 'body1', 'Text', 'static', '<p>must not appear</p>', null),
  (-34921, -120, 'ZZ Counted', 'body1', 'Text', 'static', 'Plain & simple

second paragraph', null),
  (-34922, -103, 'ZZ Form', 'body1', 'Form', 'static', null, null),
  (-34923, -200, 'ZZ Failing report', 'body1', 'Report', 'dml_report', null, null),
  (-34930, -120, 'ZZ Wrong column', 'body1', 'Text', 'dml_selrow', 'Hello {{nme}}', null),
  (-34931, -121, 'ZZ No number', 'body1', 'Chart', 'dml_select', null, 'bar'),
  (-34932, -121, 'ZZ No rows', 'body1', 'Chart', 'dml_select', null, 'line'),
  (-34933, -121, 'ZZ Many rows', 'body1', 'Chart', 'dml_select', null, 'bar'),
  (-34934, -121, 'ZZ No query', 'body1', 'Chart', 'dml_select', null, null),
  (-34935, -121, 'ZZ Money', 'body1', 'Chart', 'dml_select', null, 'bar'),
  (-34941, -200, 'ZZ Second report', 'body1', 'Report', 'dml_report', null, null),
  (-34942, -121, 'ZZ Wide', 'body1', 'Chart', 'dml_select', null, 'bar'),
  (-34943, -121, 'ZZ Huge', 'body1', 'Chart', 'dml_select', null, 'bar'),
  (-34944, -121, 'ZZ Close', 'body1', 'Chart', 'dml_select', null, 'line'),
  (-34945, -121, 'ZZ Tiny', 'body1', 'Chart', 'dml_select', null, 'line');
insert into page_region (id, page_id, region_id, region_num, width) values
  (-34910, -34901, -34910, 1, 'twothirds'), (-34914, -34901, -34914, 2, 'third'), (-34911, -34901, -34911, 3, null),
  (-34912, -34901, -34912, 4, 'half'), (-34913, -34901, -34913, 5, 'half'),
  (-34920, -34902, -34920, 1, null), (-34921, -34902, -34921, 2, null), (-34922, -34902, -34922, 3, null), (-34923, -34902, -34923, 4, null),
  (-34930, -34903, -34930, 1, null), (-34931, -34903, -34931, 2, null), (-34932, -34903, -34932, 3, null), (-34933, -34903, -34933, 4, null),
  (-34934, -34903, -34934, 5, null), (-34935, -34903, -34935, 6, null),
  (-34940, -34904, -34911, 1, null), (-34941, -34904, -34923, 2, null), (-34942, -34904, -34941, 3, null),
  (-34943, -34904, -34942, 4, 'third'), (-34944, -34904, -34943, 5, 'third'), (-34945, -34904, -34944, 6, 'third'), (-34946, -34904, -34945, 7, 'third');

insert into source (id, source) values
  (-34910, 'select name, city from zz_region_data where city = coalesce(:city, ''Bern'')'),
  (-34911, 'select nextval(''zz_region_ran'') as "Secret"'),
  (-34912, 'select name as "Name", n as "Up", -n as "Down" from (values (''Ann <i>'', 12.5), (''A name that is much too long to be shown next to a bar on a phone'', 3), (null, null)) t(name, n)'),
  (-34913, 'select m as "Month", n as "Orders" from (values (timestamptz ''2026-01-01'', 10), (timestamptz ''2026-02-01'', 14), (timestamptz ''2026-03-01'', null), (timestamptz ''2026-04-01'', 13)) t(m, n) order by 1'),
  (-34914, 'select 1234567.50 as "Revenue <eur>", 2.0/3 as "Average", null as "Nothing", true as "Flag"'),
  (-34920, 'select ''true'' from zz_no_such_table'),
  (-34921, 'select ''true'' where nextval(''zz_region_condition_ran'') > 0 and coalesce(:hide, '''') = '''''),
  (-34922, 'select 1 where :open = ''yes'''),
  (-34923, 'select 1 as "Secret"'),
  (-34924, 'insert into zz_region_data (name) values (''submitted'')'),
  (-34930, 'select name from zz_region_data'),
  (-34931, 'select name, city from zz_region_data'),
  (-34932, 'select name, 1 as n from zz_region_data where false'),
  (-34933, 'select ''row '' || n as name, n from generate_series(1, 101) n order by 2'),
  (-34940, 'select 1 where :show = ''yes'''),
  (-34935, 'select ''a'', cast(5 as money) as price'),
  (-34941, 'select 2 as "Shown"'),
  (-34942, 'select ''A name that is much too long '' || n, a as "Up", b as "Down" from (values (1, 98765432109.12, -123456789012.55), (2, 5, -0.00001)) t(n, a, b)'),
  (-34943, 'select ''Huge '' || n as "Name", n * 1e300 as "Size" from generate_series(1, 2) n'),
  (-34944, 'select n, v as "Value" from (values (1, 120110), (2, 120190), (3, 120150)) t(n, v) order by 1'),
  (-34945, 'select n, n * 1e-12 as "Value" from generate_series(1, 3) n');
insert into region_source (id, region_id, source_id) select id, id, id from region where id between -34999 and -34900 and id not in (-34920, -34921, -34922, -34934);

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-34911, -34940, 'dml_selrow', 'EXISTS'), (-34920, -34920, 'dml_selcel', 'TEXT_TRUE'), (-34921, -34921, 'dml_selcel', 'TEXT_TRUE'),
  (-34922, -34922, 'dml_selrow', 'EXISTS');
insert into region_conditional (id, region_id, conditional_id) values
  (-34911, -34911, -34911), (-34920, -34920, -34920), (-34921, -34921, -34921), (-34922, -34922, -34922), (-34923, -34923, -34920);

insert into field (id, template_id, name, source_type_code, field_type_code) values
  (-34910, -60, 'city', 'static', 'TEXT'), (-34922, -60, 'open', 'static', 'TEXT'), (-34923, -80, 'Save', 'static', 'SUBMIT');
insert into region_field (id, region_id, field_id, field_num) values (-34910, -34910, -34910, 1), (-34922, -34922, -34922, 1), (-34923, -34922, -34923, 2);
insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values (-34900, -34902, 'POST1', 1, 'Saved.');
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values (-34900, -34900, -34924, 'dml_modify');
SQL
}
