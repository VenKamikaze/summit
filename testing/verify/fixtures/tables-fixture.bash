#!/bin/bash
# tables-fixture.bash - removes what testing/browser/b_070_tables.js creates.
# Source verify-lib.bash first.

source ./wizard-lib.bash

tables_fixture_remove() {
  delete_applications "ZZ Browser"
  sql "delete from summit_ide_draft where table_name ilike 'zz browser%';
       drop table if exists zz_browser_sheet, zz_browser_item" > /dev/null
}
