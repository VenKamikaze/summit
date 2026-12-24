#!/bin/bash
# wizard-lib.bash - shared by the t_11x scripts: removing generated pages, and
# driving the "pages from a table" wizard (app -20000, page -26000).

WIZARD="/run/-20000/-26000"

# Delete every application whose name starts with <prefix>, and everything its
# pages consist of. The IDE only deletes bottom-up, row by row.
delete_applications() {
  sql "
    do \$\$
    declare
      v_pages bigint[]; v_regions bigint[]; v_fields bigint[]; v_sources bigint[]; v_conditionals bigint[]; v_labels bigint[];
    begin
      select array_agg(ap.page_id) into v_pages from application_page ap join application a on a.id = ap.application_id where a.name like '$1%';
      select array_agg(region_id) into v_regions from page_region where page_id = any (v_pages);
      select array_agg(field_id) into v_fields from region_field where region_id = any (v_regions);
      select array_agg(label_id) into v_labels from field_label where field_id = any (v_fields);
      select array_agg(conditional_id) into v_conditionals from (
        select conditional_id from field_conditional where field_id = any (v_fields)
        union select c.conditional_id from page_processing_conditional c join page_processing p on p.id = c.page_processing_id where p.page_id = any (v_pages)
        union select c.conditional_id from validation_conditional c join validation v on v.id = c.validation_id where v.page_id = any (v_pages)) x;
      select array_agg(source_id) into v_sources from (
        select source_id from region_source where region_id = any (v_regions)
        union select source_id from field_source where field_id = any (v_fields)
        union select source_id from conditional where id = any (v_conditionals)
        union select source_id from validation where page_id = any (v_pages) and source_id is not null
        union select s.source_id from page_processing_source s join page_processing p on p.id = s.page_processing_id where p.page_id = any (v_pages)) x;
      delete from field_conditional where field_id = any (v_fields);
      delete from page_processing_conditional where page_processing_id in (select id from page_processing where page_id = any (v_pages));
      delete from validation_conditional where validation_id in (select id from validation where page_id = any (v_pages));
      delete from validation where page_id = any (v_pages);
      delete from conditional where id = any (v_conditionals);
      delete from page_processing_source_select where page_processing_source_id in (select s.id from page_processing_source s join page_processing p on p.id = s.page_processing_id where p.page_id = any (v_pages));
      delete from page_processing_source where page_processing_id in (select id from page_processing where page_id = any (v_pages));
      delete from page_processing where page_id = any (v_pages);
      delete from field_label where field_id = any (v_fields);
      delete from label where id = any (v_labels);
      delete from field_source where field_id = any (v_fields);
      delete from region_field where region_id = any (v_regions);
      delete from field where id = any (v_fields);
      delete from region_source where region_id = any (v_regions);
      delete from page_region where page_id = any (v_pages);
      delete from region where id = any (v_regions);
      delete from source where id = any (v_sources);
      delete from application_page where page_id = any (v_pages);
      delete from page where id = any (v_pages);
      delete from navigation_entry where application_id in (select id from application where name like '$1%');
      delete from application where name like '$1%';
    end
    \$\$" > /dev/null
}

# Follow the redirect of the last POST, which also consumes its flash message.
follow_redirect() {
  http_get "${REDIRECT_URL#${SUMMIT_URL}}"
}

# Run the wizard. Usage: generate_pages <applicationId> <table_name> <both|report|form> [page name]
# Sets REPORT_ID and FORM_ID to the new page ids (0 = not generated).
generate_pages() {
  http_get "${WIZARD}?applicationId=$1"
  http_post_form "${WIZARD}" "__SUMMIT_FORM_ID__=form--26000" "result=" \
    "applicationId=$1" "table_name=$2" "create_what=$3" "page_name=${4:-}" "Generate=Generate"
  assert_eq "wizard accepts $2 ($3)" "302" "${RESPONSE_CODE}"
  REPORT_ID="$(sed -n 's/.*report_page=\([0-9]*\).*/\1/p' <<< "${REDIRECT_URL}")"
  FORM_ID="$(sed -n 's/.*form_page=\([0-9]*\).*/\1/p' <<< "${REDIRECT_URL}")"
  follow_redirect
}

# The region of a page. Usage: region_of <pageId>
region_of() { sql "select region_id from page_region where page_id = $1"; }

# Number of metadata rows, to check that nothing is left behind.
metadata_rows() {
  sql "select $(sql "select string_agg(format('(select count(*) from %I)', t), ' + ') from unnest(array['application','application_page','page','page_region','region','region_source','region_field','field','field_source','field_label','field_conditional','label','source','conditional','page_processing','page_processing_source','page_processing_source_select','page_processing_conditional','validation','validation_conditional','navigation_entry','page_breadcrumb']) t")"
}
