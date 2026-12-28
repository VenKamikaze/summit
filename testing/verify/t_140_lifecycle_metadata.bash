#!/bin/bash
# Verifies that copy, export and delete know every metadata table and column that refers to
# metadata (summitdev-20261224-ide-p9-lifecycle.sql).
#
# If this fails after you added a table or a column: describe it in
# summit_ide_metadata_tables(). Until then copies and exports silently miss it.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/lifecycle-fixture.bash"
require_app

# Deliberately not exported: codes come with the installation, sessions belong to the running
# server, summit_sql_file is create.bash's record of this database, and drafts of tables are gone
# once the table is created (they are not deleted with their application either: it can be changed).
# The users of an application belong to the installation as well: an export must not have their password hashes.
NOT_EXPORTED="'application_user', 'application_user_role', 'summit_sql_file', 'spring_session', 'spring_session_attributes', 'summit_ide_draft', 'summit_ide_draft_row'"
UNKNOWN="select coalesce(string_agg(source_table || '.' || source_column, ', ' order by source_table, source_column), 'none')
           from summit_ide_metadata_references() where kind = 'unknown' and source_table not in (${NOT_EXPORTED})"

cleanup() { sql_script <<< "drop table if exists zz_verify_by_key, zz_verify_by_name; alter table page drop column if exists zz_region_id;" 2> /dev/null; }
cleanup
SQL_DIR="$(dirname "$0")/../../src/main/resources/sql/postgres"

trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT

echo "Nothing is missing"
assert_sql "every reference to a metadata table is described" "none" "${UNKNOWN}"
assert_sql "every foreign key between metadata tables is described" "none" \
  "select coalesce(string_agg(c.conrelid::regclass || ' -> ' || c.confrelid::regclass, ', '), 'none')
     from pg_constraint c
     join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
    where c.contype = 'f' and c.confrelid::regclass::text in ('application', 'page', 'region', 'field', 'source', 'label', 'conditional', 'template',
                                                             'page_processing', 'page_processing_source', 'validation', 'navigation_entry')
      and not exists (select 1 from summit_ide_metadata_references() r
                       where r.source_table = c.conrelid::regclass::text and r.source_column = a.attname and r.kind <> 'unknown')"
assert_sql "every described table exists" "none" \
  "select coalesce(string_agg(table_name, ', '), 'none') from summit_ide_metadata_tables() where to_regclass(table_name) is null"
assert_sql "every described column exists" "none" \
  "select coalesce(string_agg(m.table_name || '.' || c.col, ', '), 'none')
     from summit_ide_metadata_tables() m, unnest(m.contains || m.links || m.owner_column || m.order_column) c(col)
    where c.col is not null and not exists (select 1 from pg_attribute a where a.attrelid = to_regclass(m.table_name) and a.attname = c.col)"

TABLES="$({ cat "${SQL_DIR}"/ddl*.sql "${SQL_DIR}"/create.bash; grep -hi '^create table' "${SQL_DIR}"/summitdev/*.sql; } | grep -v '^ *--' \
  | grep -oiP 'create table (if not exists )?\K\w+' | tr '[:upper:]' '[:lower:]' | sort -u)"
assert_eq "the installation's tables are found" "2" "$(grep -c -x -e application -e summit_sql_file <<< "${TABLES}")"
assert_sql "every table of the installation is described, a code table, or deliberately not exported" "none" \
  "select coalesce(string_agg(t.name, ', ' order by t.name), 'none')
     from unnest(string_to_array('$(paste -sd, <<< "${TABLES}")', ',')) t(name)
    where t.name not like 'code\_%' and t.name not in (${NOT_EXPORTED})
      and not exists (select 1 from summit_ide_metadata_tables() m where m.table_name = t.name)"

echo "Something new is noticed"
sql_script <<< "create table zz_verify_by_key (id bigint primary key, belongs_to bigint references region(id));
                create table zz_verify_by_name (id bigint primary key, parent_page_id bigint);
                alter table page add zz_region_id bigint;"
assert_sql "a foreign key, a column name and a column of a known table" \
  "page.zz_region_id, zz_verify_by_key.belongs_to, zz_verify_by_name.parent_page_id" "${UNKNOWN}"
cleanup

verify_summary
