package org.awiki.kamikaze.summit.security;

import static org.awiki.kamikaze.summit.security.IdeAccessFixture.*;
import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.endsWith;
import static org.hamcrest.Matchers.not;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.head;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.net.URI;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;

import jakarta.servlet.http.Cookie;

/** summit.ide.access=login: which routes need a login, and the login itself, with sessions in the database. */
@SpringBootTest(properties = { "summit.ide.access=login", "summit.ide.username=dev", "summit.ide.password=correct-horse" })
@AutoConfigureMockMvc
@Transactional
class IdeLoginTest
{
    private static final Cookie CSRF = new Cookie("XSRF-TOKEN", "11111111-2222-3333-4444-555555555555");

    @Autowired
    private MockMvc mvc;
    @Autowired
    private JdbcTemplate jdbc;
    @Autowired
    @Qualifier("requestMappingHandlerMapping")
    private RequestMappingHandlerMapping mappings;

    @BeforeEach
    void loadFixture() {
        IdeAccessFixture.load(jdbc);
    }

    private static MockHttpServletRequestBuilder submit(final String url) {
        return post(url).cookie(CSRF).param("_csrf", CSRF.getValue());
    }

    /** The session cookie after logging in, continuing the given session if there is one. */
    private Cookie logIn(final Cookie session) throws Exception {
        final MockHttpServletRequestBuilder request = submit("/login").param("username", "dev").param("password", "correct-horse");
        final MockHttpServletResponse response = mvc.perform(session == null ? request : request.cookie(session, CSRF))
                .andExpect(status().isFound()).andReturn().getResponse();
        assertNotNull(response.getCookie("SESSION"));
        return response.getCookie("SESSION");
    }

    // ------------------------------------------------------------- routes

    /** For a new mapping, decide whether it shows IDE pages or metadata, extend IdeRequestMatcher if so, and add it here. */
    @Test
    void everyMappingIsDecidedOn() {
        final Set<String> patterns = new TreeSet<>();
        mappings.getHandlerMethods().keySet().forEach(mapping -> patterns.addAll(mapping.getPatternValues()));

        assertEquals(new TreeSet<>(Set.of(
                // depends on the page or region
                "/run/{applicationId}", "/run/{applicationId}/{pageId}", "/api/filter/json/{regionId}", "/api/filter/json/{applicationId}/{pageId}",
                "/api/filter/{applicationId}/{pageId}/{columnName}", "/api/filter/csv/{regionId}",
                // always metadata
                "/edit/{applicationId}/{pageId}", "/api/field/{fieldId}",
                // public
                "/", "/login", "/app-login/{applicationId}", "/app-logout/{applicationId}", "/error", "/error/uncaughtException", "/error/resourceNotFound")), patterns);
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "/run/-20000", "/run/%2D20000", "/run/-020000", "/run/-1", // the start of the IDE
            "/run/-20000/-21000", "/run/-20000/-21100?pageParams=id:0", "/run/-20000/99", // IDE, whether or not the page exists
            "/run/-30050/-21000", "/run/1/-21000", // an IDE page through another application
            "/run/-30050/-30051", // a page with one of the IDE's regions
            "/run/-1/-10", "/run/-10000/-10000", // the older internal applications
            "/run/%2D20000/-21000", "/run/-020000/-021000", "/run/-30050/%2D21000", "/run/-%EF%BC%920000/-21000",
            "/edit/-20000/-21000", "/edit/-30050/-30050" })
    void pagesOfTheIdeLeadToTheLogin(final String url) throws Exception {
        mvc.perform(get(URI.create(url))).andExpect(status().isFound()).andExpect(redirectedUrl("/login"));
        mvc.perform(head(URI.create(url))).andExpect(status().isFound()).andExpect(redirectedUrl("/login"));
    }

    @Test
    void theStartOfTheIdeIsForDevelopers() throws Exception {
        mvc.perform(submit("/run/-20000")).andExpect(status().isUnauthorized());
        mvc.perform(get("/run/-20000").cookie(logIn(null))).andExpect(status().isFound()).andExpect(redirectedUrl("/run/-20000/-21000"));
        mvc.perform(get("/run/-30050")).andExpect(status().isFound()).andExpect(redirectedUrl("/run/-30050/-30050")).andExpect(content().string(""));
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "/api/filter/json/-21000", "/api/filter/json/%2D21000?page=1&rows=5", "/api/filter/json/-021000",
            "/api/filter/json/-20000/-21000", "/api/filter/json/-30050/-21000", "/api/filter/json/-30050/-30051",
            "/api/filter/csv/-21000", "/api/filter/csv/%2D21000?_sortColumn=_id", "/api/filter/csv/-021000",
            "/api/filter/-20000/-21000/id", "/api/filter/-30050/-21000/id",
            "/api/field/-21101", "/api/field/1" })
    void dataOfTheIdeIsRefusedAsJson(final String url) throws Exception {
        mvc.perform(get(URI.create(url))).andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.message").value(containsString("Reload this page to log in.")));
        mvc.perform(post(URI.create(url)).cookie(CSRF).param("_csrf", CSRF.getValue())).andExpect(status().isUnauthorized());
    }

    /** Whatever pages the IDE has by now, the wizard's included. */
    @Test
    void everyPageAndRegionOfTheIdeIsProtected() throws Exception {
        final List<Long> pages = jdbc.queryForList("select page_id from application_page where application_id = -20000", Long.class);
        assertTrue(pages.size() >= 9, pages.toString());
        for(final Long page : pages) {
            for(final String application : List.of("-20000", "-30050")) {
                mvc.perform(get("/run/" + application + "/" + page)).andExpect(redirectedUrl("/login"));
                mvc.perform(submit("/run/" + application + "/" + page)).andExpect(status().isUnauthorized());
                mvc.perform(get("/api/filter/json/" + application + "/" + page)).andExpect(status().isUnauthorized());
                mvc.perform(get("/api/filter/" + application + "/" + page + "/id")).andExpect(status().isUnauthorized());
            }
        }
        for(final Long region : jdbc.queryForList("select region_id from page_region join application_page using (page_id)"
                + " where application_id = -20000", Long.class)) {
            mvc.perform(get("/api/filter/json/" + region)).andExpect(status().isUnauthorized());
            mvc.perform(get("/api/filter/csv/" + region)).andExpect(status().isUnauthorized());
        }
    }

    @ParameterizedTest
    @ValueSource(strings = { "/run/-20000;x=1/-21000", "/run/-20000/-21000;x", "/run//-20000/-21000", "/run/x/../-20000/-21000", "/run/-20000%2F-21000",
            "/api/filter/json;x/-21000", "/run/-20000/-21000%3B" })
    void ambiguousUrlsAreRejected(final String url) throws Exception {
        mvc.perform(get(URI.create(url))).andExpect(status().isBadRequest());
    }

    @ParameterizedTest
    @ValueSource(strings = { "/run/-20000/-21000/", "/run/-20000/-21000.html", "/RUN/-20000/-21000", "/api/filter/json/-21000/", "/run/-20000/-21000/x" })
    void otherSpellingsLeadNowhere(final String url) throws Exception {
        final int status = mvc.perform(get(URI.create(url))).andReturn().getResponse().getStatus();
        if(status != 302) {
            assertEquals(404, status);
        }
    }

    @Test
    void everythingElseIsPublic() throws Exception {
        mvc.perform(get("/run/-30050/-30050")).andExpect(status().isOk()).andExpect(content().string(containsString("ZZ Public page")))
                .andExpect(content().string(not(containsString("summit-logout"))));
        mvc.perform(get("/api/filter/json/-30050?page=1&rows=5")).andExpect(status().isOk());
        mvc.perform(get("/api/filter/json/-30050/-30050")).andExpect(status().isOk());
        mvc.perform(get("/api/filter/csv/-30050")).andExpect(status().isOk()).andExpect(content().string(containsString("1,public row")));
        mvc.perform(submit("/run/-30050/-30050")).andExpect(status().isFound()).andExpect(redirectedUrl("/run/-30050/-30050"));
        mvc.perform(get("/styles/main.css")).andExpect(status().isOk());
        mvc.perform(get("/webjars/jquery/jquery.min.js")).andExpect(status().isOk());
        mvc.perform(get("/")).andExpect(status().isFound()).andExpect(redirectedUrl("/run/-20000/-21000"));
        mvc.perform(get("/run/-30050/7")).andExpect(status().isNotFound());
        mvc.perform(get("/run/x/y")).andExpect(status().isNotFound());
    }

    @Test
    void submitsNeedACsrfToken() throws Exception {
        mvc.perform(post("/run/-20000/-21100")).andExpect(status().isForbidden());
        mvc.perform(post("/run/-30050/-30050")).andExpect(status().isForbidden());
        mvc.perform(post("/login").param("username", "dev").param("password", "correct-horse")).andExpect(status().isForbidden());
        mvc.perform(post("/logout")).andExpect(status().isForbidden());
    }

    // ------------------------------------------------------------- login

    @Test
    void loginContinuesToTheRequestedPageInANewSession() throws Exception {
        final Cookie before = mvc.perform(get("/run/-20000/-21100?pageParams=id:0")).andReturn().getResponse().getCookie("SESSION");
        mvc.perform(get("/api/filter/json/-21000").cookie(before)).andExpect(status().isUnauthorized()); // not where to continue to

        final MockHttpServletResponse response = mvc.perform(submit("/login").cookie(before, CSRF)
                .param("username", "dev").param("password", "correct-horse").param("continue", "https://example.com/")
                .param("redirect", "https://example.com/")).andReturn().getResponse();

        assertEquals("http://localhost/run/-20000/-21100?pageParams=id:0", response.getRedirectedUrl());
        final Cookie after = response.getCookie("SESSION");
        assertNotEquals(before.getValue(), after.getValue());
        assertNull(response.getCookie("XSRF-TOKEN"), "open forms must stay valid");
        mvc.perform(get("/run/-20000/-21000").cookie(before)).andExpect(redirectedUrl("/login"));
        mvc.perform(get("/run/-20000/-21000").cookie(after)).andExpect(status().isOk())
                .andExpect(content().string(containsString("Log out")));
        mvc.perform(get("/api/filter/json/-21000").cookie(after)).andExpect(status().isOk());
        mvc.perform(get("/api/filter/csv/-21000").cookie(after)).andExpect(status().isOk()).andExpect(content().string(containsString("Summit - IDE")));
        mvc.perform(get("/run/-30050/-30050").cookie(after)).andExpect(content().string(not(containsString("Log out"))));
        mvc.perform(get("/login").cookie(after)).andExpect(redirectedUrl("/run/-20000/-21000"));
    }

    @Test
    void loginWithoutARequestedPageLeadsToTheIde() throws Exception {
        mvc.perform(submit("/login").param("username", "dev").param("password", "correct-horse")).andExpect(redirectedUrl("/run/-20000/-21000"));
    }

    @Test
    void failedLoginDoesNotTellWhatWasWrong() throws Exception {
        mvc.perform(submit("/login").param("username", "dev").param("password", "no")).andExpect(redirectedUrl("/login?error"));
        mvc.perform(submit("/login").param("username", "nobody").param("password", "correct-horse")).andExpect(redirectedUrl("/login?error"));
        mvc.perform(submit("/login").param("username", "admin").param("password", "password")).andExpect(redirectedUrl("/login?error"));
        mvc.perform(get("/login?error")).andExpect(status().isOk()).andExpect(content().string(containsString("The username or password is wrong.")));
        mvc.perform(get("/login")).andExpect(content().string(not(containsString("wrong"))));
    }

    @Test
    void logoutEndsTheSession() throws Exception {
        final Cookie session = logIn(null);
        mvc.perform(submit("/logout").cookie(session, CSRF)).andExpect(redirectedUrl("/login?logout"));
        mvc.perform(get("/run/-20000/-21000").cookie(session)).andExpect(redirectedUrl("/login"));
    }

    @Test
    void sessionsOfEarlierCredentialsAreNotAccepted() throws Exception {
        mvc.perform(get("/run/-20000/-21000").with(user("dev").authorities(() -> "SUMMIT_DEVELOPER_0")))
                .andExpect(status().isFound()).andExpect(redirectedUrl("/login"));
        mvc.perform(get("/api/filter/json/-21000").with(user("dev").authorities(() -> "SUMMIT_DEVELOPER_0"))).andExpect(status().isUnauthorized());
        mvc.perform(get("/login").with(user("dev").authorities(() -> "SUMMIT_DEVELOPER_0"))).andExpect(status().isOk());
    }

    @Test
    void submitWithoutALoginKeepsWhatWasEntered() throws Exception {
        mvc.perform(submit("/run/-20000/-21100?id=0").param("id", "7").param("name", "\"><b>x").param("Save", "Save"))
                .andExpect(status().isUnauthorized()).andExpect(header().doesNotExist("Location"))
                .andExpect(content().string(containsString("action=\"/run/-20000/-21100?id")))
                .andExpect(content().string(containsString("name=\"id\" value=\"7\"")))
                .andExpect(content().string(not(containsString("name=\"id\" value=\"0\""))))
                .andExpect(content().string(containsString("name=\"name\" value=\"&quot;&gt;&lt;b&gt;x\"")))
                .andExpect(content().string(containsString("name=\"_csrf\" value=\"" + CSRF.getValue() + "\"")));
    }

    // ------------------------------------------------------------- error details

    @Test
    void theUsersOfApplicationsDoNotSeeErrorDetails() throws Exception {
        mvc.perform(get("/api/filter/json/-30051")).andExpect(status().isInternalServerError())
                .andExpect(content().string(not(containsString("zz_secret_table"))));
    }

    @Test
    void onlyDevelopersGetTheToolbar() throws Exception {
        mvc.perform(get("/run/-30050/-30050")).andExpect(status().isOk()).andExpect(content().string(not(containsString("summit-dev-toolbar"))));
        mvc.perform(get("/run/-30050/-99999")).andExpect(status().isNotFound()).andExpect(content().string(not(containsString("summit-dev-toolbar"))));

        mvc.perform(get("/run/-30050/-30050").cookie(logIn(null))).andExpect(status().isOk())
                .andExpect(content().string(containsString("<aside id=\"summit-dev-toolbar\"")));
    }

    @Test
    void norInACsvDownload() throws Exception {
        mvc.perform(get("/api/filter/csv/-30051")).andExpect(status().isInternalServerError())
                .andExpect(content().string(not(containsString("zz_secret_table"))));
    }

    @Test
    void developersSeeErrorDetails() throws Exception {
        mvc.perform(get("/api/filter/json/-30051").cookie(logIn(null))).andExpect(status().isInternalServerError())
                .andExpect(content().string(containsString("zz_secret_table")));
    }
}
