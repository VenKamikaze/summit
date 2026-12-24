package org.awiki.kamikaze.summit.security;

import org.springframework.jdbc.core.JdbcTemplate;

/** A public application, and one that leads to the IDE's applications list. For transactional tests, which roll it back. */
final class IdeAccessFixture
{
    static final long APP = -30050;
    static final long PUBLIC_PAGE = -30050;
    static final long PUBLIC_REGION = -30050;
    /** Broken SQL */
    static final long BROKEN_REGION = -30051;
    /** A page of APP with the IDE's applications list as a region */
    static final long PAGE_WITH_IDE_REGION = -30051;
    static final long IDE_PAGE = -21000;
    static final long IDE_REGION = -21000;

    private IdeAccessFixture() { }

    static void load(final JdbcTemplate jdbc) {
        jdbc.execute("""
            insert into application (id, application_num, name) values (-30050, -30050, 'ZZ Public');
            insert into page (id, template_id, name) values (-30050, -100, 'ZZ Public page'), (-30051, -100, 'ZZ Shares a region'), (-30052, -100, 'ZZ Broken page');
            insert into application_page (id, application_id, page_id, page_num) values
              (-30050, -30050, -30050, 1), (-30051, -30050, -30051, 2), (-30052, -30050, -21000, 3), (-30053, -30050, -30052, 4);
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
              (-30050, -200, 'ZZ Report', 'body1', 'Report', 'dml_report'), (-30051, -200, 'ZZ Broken', 'body1', 'Report', 'dml_report');
            insert into source (id, source) values (-30050, 'select 1 as id, ''public row'' as name'), (-30051, 'select 1 from zz_secret_table');
            insert into region_source (id, region_id, source_id) values (-30050, -30050, -30050), (-30051, -30051, -30051);
            insert into page_region (id, page_id, region_id, region_num) values (-30050, -30050, -30050, 1), (-30051, -30051, -21000, 1), (-30052, -30052, -30051, 1);
            """);
    }
}
