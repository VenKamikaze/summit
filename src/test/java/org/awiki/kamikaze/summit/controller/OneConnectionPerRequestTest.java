package org.awiki.kamikaze.summit.controller;

import static org.hamcrest.Matchers.allOf;
import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrlPattern;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import jakarta.persistence.EntityManagerFactory;
import jakarta.servlet.http.Cookie;

/**
 * The pool has a single connection, so a request that needs a second one while it holds the first fails.
 * With a larger pool, as many of those at once as there are connections would all wait for each other.
 * Not transactional: the test would hold the connection.
 */
@SpringBootTest(properties = { "spring.datasource.hikari.maximum-pool-size=1", "spring.datasource.hikari.connection-timeout=2000",
        "spring.jpa.properties.hibernate.generate_statistics=true",
        "summit.ide.access=login", "summit.ide.username=dev", "summit.ide.password=correct-horse" })
@AutoConfigureMockMvc
class OneConnectionPerRequestTest
{
    private static final Cookie CSRF = new Cookie("XSRF-TOKEN", "11111111-2222-3333-4444-555555555555");

    @Autowired
    private MockMvc mvc;
    @Autowired
    private JdbcTemplate jdbc;
    @Autowired
    private EntityManagerFactory entityManagerFactory;
    private Cookie session;

    @BeforeEach
    void logIn() throws Exception {
        deleteFixture();
        session = mvc.perform(post("/login").cookie(CSRF).param("_csrf", CSRF.getValue()).param("username", "dev").param("password", "correct-horse"))
                .andExpect(status().isFound()).andReturn().getResponse().getCookie("SESSION");
    }

    @AfterEach
    void deleteFixture() {
        jdbc.execute("""
            delete from region_conditional where region_id between -30063 and -30060;
            delete from conditional where id = -30060;
            delete from page_region where page_id = -30060;
            delete from region_source where region_id between -30063 and -30060;
            delete from source where id between -30063 and -30060;
            delete from region where id between -30063 and -30060;
            delete from application_page where page_id = -30060;
            delete from page where id = -30060;
            delete from application where id = -30060 or application_num = -30061;
            """);
    }

    private MockHttpServletRequestBuilder submitOfApplicationForm(final String name) {
        return post("/run/-20000/-21100").cookie(CSRF, session).param("_csrf", CSRF.getValue())
                .param("__SUMMIT_FORM_ID__", "form--21100").param("id", "0").param("application_num", "-30061").param("name", name).param("Save", "Save");
    }

    @ParameterizedTest
    @ValueSource(strings = { "/run/-20000/-21000", "/run/-20000/-21100?id=-20000", "/run/-20000/-24100?id=0", "/edit/-20000/-21100",
            "/api/filter/json/-21000?searchText=a&getTotalCount=true", "/api/filter/json/-20000/-21000", "/api/filter/-20000/-21000/name?searchText=a",
            "/api/filter/csv/-21000", "/api/field/-21100" })
    void aRequestNeedsOneConnection(final String url) throws Exception {
        mvc.perform(get(url).cookie(session)).andExpect(status().isOk());
    }

    @Test
    void aSubmitNeedsOneConnection() throws Exception {
        final String target = mvc.perform(submitOfApplicationForm("ZZ One connection")).andExpect(status().isFound())
                .andExpect(redirectedUrlPattern("/run/-20000/-21100?id=*")).andReturn().getResponse().getRedirectedUrl();
        mvc.perform(get(target).cookie(session)).andExpect(status().isOk()).andExpect(content().string(containsString("ZZ One connection")));

        // The number is taken: rolled back, and the form is shown again
        mvc.perform(submitOfApplicationForm("ZZ Second")).andExpect(status().isOk()).andExpect(content().string(containsString("summit-error")));
        assertEquals(1, jdbc.queryForObject("select count(*) from application where application_num = -30061", Integer.class));
    }

    /** In a transaction around the page, Postgres would refuse everything after the first statement that fails. */
    @Test
    void aFailedStatementDoesNotAffectTheRegionsAfterIt() throws Exception {
        jdbc.execute("""
            insert into application (id, application_num, name) values (-30060, -30060, 'ZZ Public');
            insert into page (id, template_id, name) values (-30060, -100, 'ZZ Broken and working');
            insert into application_page (id, application_id, page_id, page_num) values (-30060, -30060, -30060, 1);
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
              (-30060, -200, 'ZZ Broken', 'body1', 'Report', 'dml_report'), (-30061, -200, 'ZZ Working', 'body1', 'Report', 'dml_report');
            insert into source (id, source) values (-30060, 'select 1 from zz_no_such_table'), (-30061, 'select 1 as id, ''it works'' as name');
            insert into region_source (id, region_id, source_id) values (-30060, -30060, -30060), (-30061, -30061, -30061);
            insert into page_region (id, page_id, region_id, region_num) values (-30060, -30060, -30060, 1), (-30061, -30060, -30061, 2);
            """);

        mvc.perform(get("/run/-30060/-30060")).andExpect(status().isOk())
                .andExpect(content().string(containsString("ZZ Broken")))
                .andExpect(content().string(containsString("mustacheReportRegion--30061")));
        mvc.perform(get("/api/filter/json/-30060")).andExpect(status().isInternalServerError());
        mvc.perform(get("/api/filter/json/-30061")).andExpect(status().isOk()).andExpect(content().string(containsString("it works")));
    }

    /** Conditions, texts and charts run their queries after the metadata is loaded, one after the other. */
    @Test
    void textsChartsAndConditionsNeedOneConnection() throws Exception {
        jdbc.execute("""
            insert into application (id, application_num, name) values (-30060, -30060, 'ZZ Regions');
            insert into page (id, template_id, name) values (-30060, -100, 'ZZ Regions');
            insert into application_page (id, application_id, page_id, page_num) values (-30060, -30060, -30060, 1);
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code, content, chart_type) values
              (-30060, -200, 'ZZ Report', 'body1', 'Report', 'dml_report', null, null), (-30061, -120, 'ZZ Text', 'body1', 'Text', 'dml_selrow', 'it {{verb}}', null),
              (-30062, -121, 'ZZ Chart', 'body1', 'Chart', 'dml_select', null, 'line'), (-30063, -103, 'ZZ Form', 'body1', 'Form', 'static', null, null);
            insert into source (id, source) values (-30060, 'select 1 as id, ''reported'' as name'), (-30061, 'select ''works'' as verb'), (-30062, 'select ''charted'' as name, 1 as n'),
              (-30063, 'select 1 where coalesce(:show, ''yes'') = ''yes''');
            insert into region_source (id, region_id, source_id) values (-30060, -30060, -30060), (-30061, -30061, -30061), (-30062, -30062, -30062);
            insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-30060, -30063, 'dml_selrow', 'EXISTS');
            insert into region_conditional (id, region_id, conditional_id) select id, id, -30060 from generate_series(-30063, -30060) id;
            insert into page_region (id, page_id, region_id, region_num, width) select id, -30060, id, -id, 'half' from generate_series(-30063, -30060) id;
            """);

        mvc.perform(get("/run/-30060/-30060")).andExpect(status().isOk()).andExpect(content().string(allOf(containsString("mustacheReportRegion--30060"),
                containsString("it works"), containsString("charted"), containsString("form--30063"))));
        mvc.perform(get("/run/-30060/-30060?show=no")).andExpect(status().isOk()).andExpect(content().string(not(containsString("summit-region-half"))));
        for(final String report : new String[] { "json/-30060", "json/-30060/-30060", "csv/-30060" }) {
            mvc.perform(get("/api/filter/" + report)).andExpect(status().isOk()).andExpect(content().string(containsString("reported")));
            mvc.perform(get("/api/filter/" + report + "?show=no")).andExpect(status().isNotFound());
        }
        mvc.perform(post("/run/-30060/-30060").cookie(CSRF).param("_csrf", CSRF.getValue()).param("__SUMMIT_FORM_ID__", "form--30063").param("show", "no"))
                .andExpect(status().isOk()).andExpect(content().string(containsString("this form is not available")));
    }

    /** The access settings and the user are looked up for every request, the menu needs those of all pages. */
    @Test
    void anApplicationWithALoginNeedsOneConnection() throws Exception {
        jdbc.execute("""
            insert into application (id, application_num, name, access_code) values (-30060, -30060, 'ZZ Members', 'LOGIN');
            insert into page (id, template_id, name) values (-30060, -100, 'ZZ Members only');
            insert into application_page (id, application_id, page_id, page_num, access_code, access_role) values (-30060, -30060, -30060, 1, 'ROLE', 'member');
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
              (-30060, -200, 'ZZ Report', 'body1', 'Report', 'dml_report'), (-30061, -103, 'ZZ Form', 'body1', 'Form', 'static');
            insert into source (id, source) values (-30060, 'select 1 as id, :APP_USER as name');
            insert into region_source (id, region_id, source_id) values (-30060, -30060, -30060);
            insert into page_region (id, page_id, region_id, region_num) values (-30060, -30060, -30060, 1), (-30061, -30060, -30061, 2);
            """);
        // The IDE form also hashes the password, and shows the list again.
        final String created = mvc.perform(post("/run/-20000/-32100").cookie(CSRF, session).param("_csrf", CSRF.getValue()).param("__SUMMIT_FORM_ID__", "form--32100")
                .param("id", "0").param("applicationId", "-30060").param("username", "ann").param("password", "correct horse").param("roles", "member").param("active", "Y")
                .param("Save", "Save")).andExpect(status().isFound()).andReturn().getResponse().getRedirectedUrl();
        mvc.perform(get(created).cookie(session)).andExpect(status().isOk());

        mvc.perform(get("/run/-30060/-30060")).andExpect(status().isFound());
        mvc.perform(get("/app-login/-30060")).andExpect(status().isOk());
        final Cookie ann = mvc.perform(post("/app-login/-30060").cookie(CSRF).param("_csrf", CSRF.getValue()).param("username", "ann").param("password", "correct horse"))
                .andExpect(redirectedUrl("/run/-30060/-30060")).andReturn().getResponse().getCookie("SESSION");
        mvc.perform(get("/run/-30060/-30060").cookie(ann)).andExpect(status().isOk()).andExpect(content().string(containsString("ZZ Members only")));
        mvc.perform(get("/app-login/-30060").cookie(ann)).andExpect(status().isOk());
        mvc.perform(post("/run/-30060/-30060").cookie(CSRF, ann).param("_csrf", CSRF.getValue())).andExpect(status().isFound());
        for(final String report : new String[] { "json/-30060", "json/-30060/-30060", "csv/-30060" }) {
            mvc.perform(get("/api/filter/" + report).cookie(ann)).andExpect(status().isOk()).andExpect(content().string(containsString("ann")));
        }
        mvc.perform(get("/api/filter/json/-30060")).andExpect(status().isUnauthorized());

        jdbc.update("update application_page set access_role = 'other' where id = -30060");
        mvc.perform(get("/run/-30060/-30060").cookie(ann)).andExpect(status().isForbidden());
        mvc.perform(post("/app-logout/-30060").cookie(CSRF, ann).param("_csrf", CSRF.getValue())).andExpect(status().isFound());
    }

    /** One query per kind of metadata, whatever the number of fields. */
    @Test
    void aFormLoadsItsMetadataInAFewStatements() throws Exception {
        final Statistics statistics = entityManagerFactory.unwrap(SessionFactory.class).getStatistics();
        mvc.perform(get("/run/-20000/-24100?id=0").cookie(session)).andExpect(status().isOk());
        statistics.clear();
        mvc.perform(get("/run/-20000/-24100?id=0").cookie(session)).andExpect(status().isOk());

        assertTrue(statistics.getPrepareStatementCount() <= 25, "Statements: " + statistics.getPrepareStatementCount());
    }
}
