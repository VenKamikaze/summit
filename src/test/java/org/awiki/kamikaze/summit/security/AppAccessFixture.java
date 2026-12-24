package org.awiki.kamikaze.summit.security;

import org.springframework.jdbc.core.JdbcTemplate;

/**
 * Two applications for transactional tests. Every page has a report of its own that shows :APP_USER; region -32551
 * is on the pages Admin and Shares, -32552 on pages of both applications.
 */
final class AppAccessFixture
{
    static final String PASSWORD = "correct horse";

    private AppAccessFixture() { }

    static void load(final JdbcTemplate jdbc, final String passwordHash) {
        jdbc.execute("""
            insert into application (id, application_num, name, access_code) values (-32500, -32500, 'ZZ Shop', 'LOGIN'), (-32501, -32501, 'ZZ Open', 'PUBLIC');
            insert into page (id, template_id, name) values (-32500, -100, 'ZZ Orders'), (-32501, -100, 'ZZ Admin'), (-32502, -100, 'ZZ Front'),
              (-32503, -100, 'ZZ Shares'), (-32504, -100, 'ZZ Both'), (-32505, -100, 'ZZ Plain'), (-32506, -100, 'ZZ Members'), (-32507, -100, 'ZZ In both');
            insert into application_page (id, application_id, page_id, page_num, access_code, access_role) values
              (-32500, -32500, -32500, 1, null, null), (-32501, -32500, -32501, 2, 'ROLE', 'Admin'), (-32502, -32500, -32502, 3, 'PUBLIC', null),
              (-32503, -32500, -32503, 4, 'PUBLIC', null), (-32504, -32500, -32504, 5, null, null), (-32507, -32500, -32507, 6, null, null),
              (-32505, -32501, -32505, 1, null, null), (-32506, -32501, -32506, 2, 'LOGIN', null), (-32508, -32501, -32507, 3, null, null);
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code)
              select id, -200, 'ZZ Report', 'body1', 'Report', 'dml_report' from generate_series(-32560, -32500) id;
            insert into source (id, source) values (-32500, 'select 1 as id, coalesce(:APP_USER, ''nobody'') as name');
            insert into region_source (id, region_id, source_id) select id, id, -32500 from generate_series(-32560, -32500) id;
            insert into page_region (id, page_id, region_id, region_num) select id, id, id, 1 from generate_series(-32507, -32500) id;
            insert into page_region (id, page_id, region_id, region_num) values
              (-32551, -32501, -32551, 2), (-32552, -32503, -32551, 2), (-32553, -32504, -32552, 2), (-32554, -32505, -32552, 2);
            """);
        insertUser(jdbc, -32500, -32500, "Ann", passwordHash, "admin");
        insertUser(jdbc, -32501, -32500, "bob", passwordHash, "clerk");
        insertUser(jdbc, -32502, -32501, "ann", passwordHash, "Admin");
    }

    static void insertUser(final JdbcTemplate jdbc, final long id, final long applicationId, final String name, final String hash, final String role) {
        jdbc.update("insert into application_user (id, application_id, username, password_hash) values (?, ?, ?, ?)", id, applicationId, name, hash);
        jdbc.update("insert into application_user_role (user_id, role_name) values (?, ?)", id, role);
    }
}
