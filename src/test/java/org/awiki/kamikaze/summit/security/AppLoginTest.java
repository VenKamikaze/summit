package org.awiki.kamikaze.summit.security;

import static org.hamcrest.Matchers.allOf;
import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.head;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.cookie;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.net.URI;
import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

import jakarta.servlet.http.Cookie;

/**
 * Applications with a login: who gets what on every route, and :APP_USER. The IDE needs its own login here,
 * so that this also shows that neither login stands in for the other.
 */
@SpringBootTest(properties = { "summit.ide.access=login", "summit.ide.username=dev", "summit.ide.password=correct-horse" })
@AutoConfigureMockMvc
@ExtendWith(OutputCaptureExtension.class)
@Transactional
class AppLoginTest
{
    private static final Cookie CSRF = new Cookie("XSRF-TOKEN", "11111111-2222-3333-4444-555555555555");
    private static final Cookie NOBODY = new Cookie("unrelated", "x");

    @Autowired
    private MockMvc mvc;
    @Autowired
    private JdbcTemplate jdbc;
    @Autowired
    private PasswordEncoder passwordEncoder;

    private static String hash;

    @BeforeEach
    void loadFixture() {
        if(hash == null) {
            hash = passwordEncoder.encode(AppAccessFixture.PASSWORD);
        }
        AppAccessFixture.load(jdbc, hash);
    }

    private static MockHttpServletRequestBuilder submit(final String url) {
        return post(URI.create(url)).cookie(CSRF).param("_csrf", CSRF.getValue());
    }

    private Cookie logIn(final long application, final String username) throws Exception {
        return logIn(application, username, NOBODY);
    }

    private Cookie logIn(final long application, final String username, final Cookie session) throws Exception {
        final Cookie cookie = mvc.perform(submit("/app-login/" + application).cookie(session, CSRF).param("username", username).param("password", AppAccessFixture.PASSWORD))
                .andExpect(status().isFound()).andReturn().getResponse().getCookie("SESSION");
        return cookie == null ? session : cookie;
    }

    /** @param who nobody, Ann (role admin) or bob (role clerk) of the shop, ann of the other application, or dev of the IDE */
    private Cookie session(final String who) throws Exception {
        return switch(who) {
            case "nobody" -> NOBODY;
            case "Ann", "bob" -> logIn(-32500, who);
            case "other" -> logIn(-32501, "ann");
            case "dev" -> mvc.perform(submit("/login").param("username", "dev").param("password", "correct-horse")).andReturn().getResponse().getCookie("SESSION");
            default -> throw new IllegalArgumentException(who);
        };
    }

    // ------------------------------------------------------------- routes

    /** ok, login or forbidden, on every way to a page and its report. */
    @ParameterizedTest
    @CsvSource({
            // application, page, nobody, Ann, bob, other application's ann, IDE developer
            "-32500, -32500, login, ok, ok, login, login", // as the application
            "-32500, -32501, login, ok, forbidden, login, login", // role
            "-32500, -32502, ok, ok, ok, ok, ok", // public page
            "-32500, -32503, login, ok, forbidden, login, login", // public, but shares a region with the role's page
            "-32500, -32504, login, ok, ok, login, login", // shares a region with a public page of the other application
            "-32501, -32505, forbidden, forbidden, forbidden, forbidden, forbidden", // that public page
            "-32501, -32506, login, login, login, ok, login", // protected page of a public application
            "-32501, -32507, forbidden, forbidden, forbidden, forbidden, forbidden", // page that the first application protects
            "-32500, -32507, login, ok, ok, login, login",
    })
    void routes(final long application, final long page, final String nobody, final String ann, final String bob, final String other, final String dev) throws Exception {
        final List<String> expected = List.of(nobody, ann, bob, other, dev);
        final List<String> users = List.of("nobody", "Ann", "bob", "other", "dev");
        final String path = application + "/" + page;
        for(int i = 0; i < users.size(); i++) {
            final Cookie session = session(users.get(i));
            final int apiStatus = switch(expected.get(i)) { case "ok" -> 200; case "login" -> 401; default -> 403; };
            final int pageStatus = apiStatus == 401 ? 302 : apiStatus;
            mvc.perform(get("/run/" + path).cookie(session)).andExpect(status().is(pageStatus));
            mvc.perform(head("/run/" + path).cookie(session)).andExpect(status().is(pageStatus));
            mvc.perform(submit("/run/" + path).cookie(session, CSRF)).andExpect(status().is(apiStatus == 200 ? 302 : apiStatus));
            mvc.perform(get("/api/filter/json/" + path).cookie(session)).andExpect(status().is(apiStatus));
            mvc.perform(submit("/api/filter/json/" + path).cookie(session, CSRF)).andExpect(status().is(apiStatus));
            mvc.perform(get("/api/filter/" + path + "/name?search=x&filterType=contains").cookie(session)).andExpect(status().is(apiStatus));
        }
    }

    /** /run/{applicationId} shows nothing, and what it leads to asks for the login or can be opened. */
    @ParameterizedTest
    @CsvSource({
            "-32500, nobody, /app-login/-32500", "-32500, Ann, /run/-32500/-32500", "-32500, bob, /run/-32500/-32500",
            "-32500, other, /app-login/-32500", "-32500, dev, /app-login/-32500", "-32501, other, /run/-32501/-32506",
            "-32501, nobody, /app-login/-32501", // its only pages are protected
    })
    void theStartLeadsToAPageOrTheLogin(final long application, final String who, final String target) throws Exception {
        final Cookie session = session(who);
        for(final String url : List.of("/run/" + application, "/run/%2D0" + -application)) {
            mvc.perform(get(URI.create(url)).cookie(session)).andExpect(status().isFound()).andExpect(redirectedUrl(target)).andExpect(content().string(""));
        }
        mvc.perform(get(target).cookie(session)).andExpect(status().isOk());
        mvc.perform(submit("/run/" + application).cookie(session, CSRF)).andExpect(status().isMethodNotAllowed());
    }

    @Test
    void theStartIsAlwaysAPage() throws Exception {
        final Cookie bob = session("bob");
        jdbc.execute("""
            insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id, url) values
              (-32500, -32500, null, 1, 'Elsewhere', null, 'https://example.org/'), (-32501, -32500, null, 2, 'Again', null, '/run/-32500'),
              (-32502, -32500, null, 3, 'Admin', -32501, null), (-32503, -32500, null, 4, 'Front', -32502, null)""");
        mvc.perform(get("/run/-32500").cookie(bob)).andExpect(redirectedUrl("/run/-32500/-32502"));
        mvc.perform(get("/run/-32500").cookie(session("Ann"))).andExpect(redirectedUrl("/run/-32500/-32501"));
        mvc.perform(get("/run/-32500")).andExpect(redirectedUrl("/app-login/-32500"));
        jdbc.update("delete from navigation_entry where id in (-32502, -32503)");
        mvc.perform(get("/run/-32500").cookie(bob)).andExpect(status().isNotFound());
        mvc.perform(get("/run/-99999999")).andExpect(status().isNotFound());
        mvc.perform(get("/run/x")).andExpect(status().isNotFound());
    }

    @ParameterizedTest
    @CsvSource({
            "-32500, login, nobody, 401", "-32500, ok, Ann, 200", "-32500, other, other, 401", "-32500, dev, dev, 401",
            "-32501, login, nobody, 401", "-32501, ok, Ann, 200", "-32501, role, bob, 403",
            "-32502, ok, nobody, 200",
            "-32551, on a public and an admin page, nobody, 401", "-32551, , bob, 403", "-32551, , Ann, 200",
            "-32552, public in one application and protected in the other, nobody, 401", "-32552, , other, 401", "-32552, , bob, 200",
            "-32507, page in both, nobody, 401", "-32507, , Ann, 200",
            "-32553, on no page, nobody, 404", "-32553, , Ann, 404" })
    void reportDataByRegion(final long region, final String what, final String who, final int expected) throws Exception {
        final Cookie session = session(who);
        mvc.perform(get("/api/filter/json/" + region).cookie(session)).andExpect(status().is(expected));
        mvc.perform(get(URI.create("/api/filter/json/%2D0" + -region)).cookie(session)).andExpect(status().is(expected));
        mvc.perform(submit("/api/filter/json/" + region).cookie(session, CSRF)).andExpect(status().is(expected));
        final var file = mvc.perform(get("/api/filter/csv/" + region).cookie(session)).andExpect(status().is(expected)).andReturn().getResponse();
        assertEquals(expected == 200, file.getContentAsString().contains("1," + (who.equals("other") ? "ann" : who)), file.getContentAsString());
        mvc.perform(get(URI.create("/api/filter/csv/%2D0" + -region + "?_sortColumn=name&_sortDirection=desc")).cookie(session)).andExpect(status().is(expected));
    }

    @Test
    void whatTwoApplicationsProtectIsClosed() throws Exception {
        jdbc.update("update application set access_code = 'LOGIN' where id = -32501");
        final Cookie both = logIn(-32501, "ann", session("Ann"));
        mvc.perform(get("/api/filter/json/-32500").cookie(both)).andExpect(status().isOk());
        mvc.perform(get("/api/filter/json/-32506").cookie(both)).andExpect(status().isOk());
        mvc.perform(get("/api/filter/json/-32507").cookie(both)).andExpect(status().isForbidden());
        mvc.perform(get("/run/-32500/-32507").cookie(both)).andExpect(status().isForbidden())
                .andExpect(content().string(containsString("also used by another application")));
    }

    @ParameterizedTest
    @ValueSource(strings = { "/run/%2D32500/-32500", "/run/-032500/-032500", "/run/-32500/%2D32500", "/run/-32500/99" })
    void otherSpellingsAndUnknownPagesNeedTheLoginAsWell(final String url) throws Exception {
        mvc.perform(get(URI.create(url))).andExpect(redirectedUrl("/app-login/-32500"));
        mvc.perform(get(URI.create(url)).cookie(session("Ann"))).andExpect(status().is(url.endsWith("/99") ? 404 : 200));
    }

    @Test
    void refusalsAnswerInTheRightForm() throws Exception {
        mvc.perform(get("/api/filter/json/-32500")).andExpect(jsonPath("$.message").value(containsString("Reload this page to log in.")));
        mvc.perform(get("/api/filter/json/-32501").cookie(session("bob"))).andExpect(jsonPath("$.message").value(containsString("another role")));
        mvc.perform(get("/run/-32500/-32501").cookie(session("bob"))).andExpect(status().isForbidden())
                .andExpect(content().string(allOf(containsString("another role"), containsString("logged in as bob"), containsString("Log out"), not(containsString("ZZ Admin")))));
        mvc.perform(submit("/run/-32500/-32500").param("note", "\"><b>x")).andExpect(status().isUnauthorized())
                .andExpect(content().string(allOf(containsString("value=\"&quot;&gt;&lt;b&gt;x\""), containsString("href=\"/app-login/-32500\""), containsString("ZZ Shop"))));
        mvc.perform(post("/run/-32500/-32500")).andExpect(status().isForbidden()); // no CSRF token
    }

    // ------------------------------------------------------------- login

    @Test
    void anApplicationLoginGrantsNothingInTheIde() throws Exception {
        final Cookie ann = session("Ann");
        for(final String url : List.of("/run/-20000/-21000", "/run/-32500/-21000", "/edit/-32500/-32500")) {
            mvc.perform(get(url).cookie(ann)).andExpect(redirectedUrl("/login"));
        }
        mvc.perform(get("/api/filter/json/-21000").cookie(ann)).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/field/1").cookie(ann)).andExpect(status().isUnauthorized());
        mvc.perform(get("/login").cookie(ann)).andExpect(status().isOk());
        mvc.perform(get("/app-login/-20000")).andExpect(status().isNotFound());
        mvc.perform(submit("/app-login/-20000").param("username", "Ann").param("password", AppAccessFixture.PASSWORD)).andExpect(status().isNotFound());
    }

    @Test
    void loginContinuesInANewSession() throws Exception {
        final Cookie before = mvc.perform(get(URI.create("/run/-32500/-32500?a=1&b=%2F"))).andReturn().getResponse().getCookie("SESSION");
        final var response = mvc.perform(submit("/app-login/-32500").cookie(before, CSRF).param("username", " ANN ").param("password", AppAccessFixture.PASSWORD)
                .param("continue", "https://example.com/")).andReturn().getResponse();

        assertEquals("/run/-32500/-32500?a=1&b=%2F", response.getRedirectedUrl());
        final Cookie after = response.getCookie("SESSION");
        assertNotEquals(before.getValue(), after.getValue());
        assertNull(response.getCookie("XSRF-TOKEN"), "open forms must stay valid");
        mvc.perform(get("/run/-32500/-32500").cookie(before)).andExpect(redirectedUrl("/app-login/-32500"));
        mvc.perform(get("/run/-32500/-32500").cookie(after)).andExpect(status().isOk());
    }

    @Test
    void loginWithoutARequestedPageLeadsToTheFirstPageOfTheMenu() throws Exception {
        mvc.perform(submit("/app-login/-32500").param("username", "bob").param("password", AppAccessFixture.PASSWORD)).andExpect(redirectedUrl("/run/-32500/-32500"));
    }

    @Test
    void failedLoginsAreAllTheSame() throws Exception {
        jdbc.update("update application_user set active = 'N' where id = -32501");
        for(final String[] login : new String[][] { { "Ann", "wrong" }, { "nobody", AppAccessFixture.PASSWORD }, { "", "" }, { "bob", AppAccessFixture.PASSWORD },
                { "Ann\u0000", AppAccessFixture.PASSWORD }, { "Ann", hash }, { "dev", "correct-horse" } }) {
            mvc.perform(submit("/app-login/-32500").param("username", login[0]).param("password", login[1])).andExpect(redirectedUrl("/app-login/-32500?error"));
        }
        mvc.perform(submit("/app-login/-32500")).andExpect(redirectedUrl("/app-login/-32500?error"));
        mvc.perform(submit("/app-login/99").param("username", "Ann")).andExpect(status().isNotFound());
        mvc.perform(post("/app-login/-32500").param("username", "Ann").param("password", AppAccessFixture.PASSWORD)).andExpect(status().isForbidden());
    }

    @Test
    void guessingIsSlowedDown() throws Exception {
        AppAccessFixture.insertUser(jdbc, -32510, -32500, "guessed", hash, "clerk");
        for(int i = 0; i < LoginThrottle.FREE_ATTEMPTS; i++) {
            mvc.perform(submit("/app-login/-32500").param("username", i % 2 == 0 ? "guessed" : "GUESSED").param("password", "x")).andExpect(redirectedUrl("/app-login/-32500?error"));
        }
        mvc.perform(submit("/app-login/-32500").param("username", "guessed").param("password", AppAccessFixture.PASSWORD)).andExpect(redirectedUrl("/app-login/-32500?wait"));
        logIn(-32500, "Ann");
    }

    private String attempt(final String username, final String password, final Cookie knownBrowser) throws Exception {
        return mvc.perform(submit("/app-login/-32500").cookie(knownBrowser).param("username", username).param("password", password)).andReturn().getResponse().getRedirectedUrl();
    }

    @Test
    void guessingDoesNotKeepOutABrowserThatTheUserKnows() throws Exception {
        AppAccessFixture.insertUser(jdbc, -32511, -32500, "known", hash, "clerk");
        final Cookie browser = mvc.perform(submit("/app-login/-32500").param("username", "known").param("password", AppAccessFixture.PASSWORD))
                .andExpect(cookie().httpOnly("SUMMIT_KNOWN_BROWSER", true)).andExpect(cookie().path("SUMMIT_KNOWN_BROWSER", "/app-login/-32500"))
                .andReturn().getResponse().getCookie("SUMMIT_KNOWN_BROWSER");
        final Cookie forged = new Cookie(browser.getName(), browser.getValue().replaceAll(".$", "x"));
        for(int i = 0; i < LoginThrottle.FREE_ATTEMPTS; i++) {
            assertEquals("/app-login/-32500?error", attempt("known", "guess " + i, forged));
        }
        assertEquals("/app-login/-32500?wait", attempt("known", AppAccessFixture.PASSWORD, forged));

        // It logs nobody in, has a limit of its own, and is worth nothing for another user or after another password.
        mvc.perform(get("/run/-32500/-32500").cookie(browser)).andExpect(redirectedUrl("/app-login/-32500"));
        for(int i = 1; i < LoginThrottle.FREE_ATTEMPTS; i++) {
            assertEquals("/app-login/-32500?error", attempt("known", "guess " + i, browser));
        }
        assertEquals("/run/-32500/-32500", attempt("known", AppAccessFixture.PASSWORD, browser));
        for(int i = 0; i < LoginThrottle.FREE_ATTEMPTS; i++) {
            assertEquals("/app-login/-32500?error", attempt("known", "guess " + i, browser));
        }
        assertEquals("/app-login/-32500?wait", attempt("known", AppAccessFixture.PASSWORD, browser));
        AppAccessFixture.insertUser(jdbc, -32512, -32500, "neighbour", hash, "clerk");
        for(int i = 0; i < LoginThrottle.FREE_ATTEMPTS; i++) {
            attempt("neighbour", "guess " + i, forged);
        }
        assertEquals("/app-login/-32500?wait", attempt("neighbour", AppAccessFixture.PASSWORD, browser));
    }

    @Test
    void theKnownBrowserEndsWithThePassword() {
        final MockHttpServletRequest request = new MockHttpServletRequest();
        final var issued = KnownBrowser.create(request, 1, 7, hash);
        request.setCookies(new Cookie(issued.getName(), issued.getValue()));
        assertNotNull(KnownBrowser.find(request, 7, hash));
        assertNull(KnownBrowser.find(request, 8, hash));
        assertNull(KnownBrowser.find(request, 7, passwordEncoder.encode(AppAccessFixture.PASSWORD)));
        assertFalse(issued.isSecure());
        request.setSecure(true);
        assertTrue(KnownBrowser.create(request, 1, 7, hash).isSecure());
    }

    @Test
    void theLogHasNoPasswordHashes(final CapturedOutput output) {
        LoggerFactory.getLogger(getClass()).error("Failed", new IllegalStateException("Failing row contains (7, " + hash + ", Y)."));
        assertTrue(output.getAll().contains("Failing row contains (7, {bcrypt}***, Y)."), output.getAll());
        assertFalse(output.getAll().contains(hash.substring("{bcrypt}".length())));
        assertTrue(output.getAll().contains("at " + getClass().getName()), "still with the stack trace");
    }

    @Test
    void changesToAUserTakeEffectAtOnce() throws Exception {
        final Cookie ann = session("Ann");
        mvc.perform(get("/run/-32500/-32501").cookie(ann)).andExpect(status().isOk());
        jdbc.update("delete from application_user_role where user_id = -32500");
        mvc.perform(get("/run/-32500/-32501").cookie(ann)).andExpect(status().isForbidden());
        jdbc.update("update application_user set active = 'N' where id = -32500");
        mvc.perform(get("/run/-32500/-32500").cookie(ann)).andExpect(redirectedUrl("/app-login/-32500"));
        jdbc.update("update application_user set active = 'Y' where id = -32500");
        mvc.perform(get("/run/-32500/-32500").cookie(ann)).andExpect(status().isOk());
        jdbc.update("update application_user set password_hash = ? where id = -32500", passwordEncoder.encode("another one"));
        mvc.perform(get("/run/-32500/-32500").cookie(ann)).andExpect(redirectedUrl("/app-login/-32500"));
    }

    @Test
    void logoutEndsOnlyThisLogin() throws Exception {
        final Cookie both = logIn(-32501, "ann", session("Ann"));
        mvc.perform(submit("/app-logout/-32500").cookie(both, CSRF)).andExpect(redirectedUrl("/app-login/-32500?logout"));
        mvc.perform(get("/run/-32500/-32500").cookie(both)).andExpect(redirectedUrl("/app-login/-32500"));
        mvc.perform(get("/run/-32501/-32506").cookie(both)).andExpect(status().isOk());
        mvc.perform(post("/app-logout/-32501").cookie(both)).andExpect(status().isForbidden());
    }

    @Test
    void passwordsAreOnlyStoredAsAHash() {
        for(final String stored : List.of("secret", "{noop}secret", "{bcrypt}secret")) {
            assertThrows(DataIntegrityViolationException.class,
                    () -> jdbc.execute("savepoint s; update application_user set password_hash = '" + stored + "'"));
            jdbc.execute("rollback to savepoint s");
        }
    }

    // ------------------------------------------------------------- APP_USER

    @ParameterizedTest
    @ValueSource(strings = { "", "?APP_USER=mallory", "?pageParams=APP_USER:mallory", "?app_user=mallory&App_User=mallory" })
    void nothingOverridesTheUser(final String query) throws Exception {
        jdbc.update("insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values (-32500, -61, 'APP_USER', 'static', 'TEXT', null)");
        jdbc.update("insert into region_field (id, region_id, field_id, field_num) select id, id, -32500, 1 from generate_series(-32506, -32500) id");
        final Cookie ann = session("Ann");
        for(final String bind : List.of(":APP_USER", ":app_user")) {
            jdbc.update("update source set source = 'select 1 as id, coalesce(" + bind + ", ''nobody'') as name' where id = -32500");
            mvc.perform(get("/api/filter/json/-32500" + query).cookie(ann)).andExpect(content().string(containsString("\"Ann\"")))
                    .andExpect(content().string(not(containsString("mallory"))));
            mvc.perform(get("/api/filter/json/-32500/-32500" + query).cookie(ann)).andExpect(content().string(containsString("\"Ann\"")));
            mvc.perform(get("/api/filter/csv/-32500" + query).cookie(ann)).andExpect(content().string(allOf(containsString("1,Ann"), not(containsString("mallory")))));
            mvc.perform(submit("/api/filter/json/-32500").param("APP_USER", "mallory").cookie(ann, CSRF)).andExpect(content().string(containsString("\"Ann\"")));
            mvc.perform(get("/api/filter/json/-32502" + query)).andExpect(content().string(containsString("\"nobody\"")));
            mvc.perform(get("/api/filter/json/-32506" + query).cookie(session("other"))).andExpect(content().string(containsString("\"ann\"")));
        }
    }

    /** Validation, condition, processing, write-back and branch of a submit. */
    @ParameterizedTest
    @ValueSource(strings = { ":APP_USER", ":App_User" })
    void nothingOverridesTheUserOfASubmit(final String bind) throws Exception {
        jdbc.execute("""
            insert into field (id, template_id, name, source_type_code, field_type_code) values (-32501, -80, 'Save', 'static', 'SUBMIT'), (-32502, -60, 'APP_USER', 'static', 'TEXT');
            insert into region_field (id, region_id, field_id, field_num) values (-32511, -32500, -32501, 1), (-32512, -32500, -32502, 2);
            insert into source (id, source) values (-32511, 'select ''true'' where BIND = ''Ann'''), (-32512, 'update application set name = BIND where id = -32501'),
              (-32513, 'select ''mallory'''), (-32514, '/x?user=BIND');
            insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-32511, -32511, 'dml_selcel', 'TEXT_TRUE');
            insert into validation (id, page_id, name, validation_num, validation_type_code, source_id, source_type_code, error_message)
              values (-32511, -32500, 'is Ann', 1, 'TEXT_TRUE', -32511, 'dml_selcel', 'You are not Ann.');
            insert into page_processing (id, page_id, processing_type_code, processing_num) values (-32511, -32500, 'POST1', 1), (-32512, -32500, 'POST1', 2), (-32513, -32500, 'BRANCH1', 3);
            insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
              (-32511, -32511, -32513, 'dml_selcel'), (-32512, -32512, -32512, 'dml_modify'), (-32513, -32513, -32514, 'static');
            insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values (-32511, -32511, 0, 'APP_USER');
            insert into page_processing_conditional (id, page_processing_id, conditional_id) values (-32511, -32512, -32511);
            """.replace("BIND", bind));

        mvc.perform(submit("/run/-32500/-32500").cookie(session("Ann"), CSRF).param("__SUMMIT_FORM_ID__", "form--32500").param("Save", "Save")
                .param("APP_USER", "mallory").param("App_User", "mallory")).andExpect(redirectedUrl("/x?user=Ann"));
        assertEquals("Ann", jdbc.queryForObject("select name from application where id = -32501", String.class));

        mvc.perform(submit("/run/-32500/-32500").cookie(session("bob"), CSRF).param("__SUMMIT_FORM_ID__", "form--32500").param("Save", "Save")
                .param("APP_USER", "Ann").param("App_User", "Ann")).andExpect(status().isOk()).andExpect(content().string(containsString("You are not Ann.")));
    }

    /** Render processing, field sources, field conditions and breadcrumb. */
    @Test
    void nothingOverridesTheUserWhileRendering() throws Exception {
        jdbc.execute("""
            insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
              (-32503, -61, 'rendered', 'static', 'TEXT', null), (-32504, -61, 'sourced', 'dml_selcel', 'TEXT', null), (-32505, -61, 'only_for_nobody', 'static', 'TEXT', null);
            insert into region_field (id, region_id, field_id, field_num) values (-32513, -32502, -32503, 1), (-32514, -32502, -32504, 2), (-32515, -32502, -32505, 3);
            insert into source (id, source) values (-32521, 'select ''rendered for '' || coalesce(:APP_USER, ''nobody'')'), (-32522, 'select ''sourced for '' || coalesce(:APP_USER, ''nobody'')'),
              (-32523, 'select 1 where :APP_USER is null');
            insert into field_source (id, field_id, source_id, flag_default_value) values (-32504, -32504, -32522, 'N');
            insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-32523, -32523, 'dml_selcel', 'EXISTS');
            insert into field_conditional (id, field_id, conditional_id) values (-32523, -32505, -32523);
            insert into page_processing (id, page_id, processing_type_code, processing_num) values (-32521, -32502, 'RENDER_PG1', 1);
            insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values (-32521, -32521, -32521, 'dml_selrow');
            insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values (-32521, -32521, 0, 'rendered');
            insert into page_breadcrumb (id, page_id, source) values (-32521, -32502, 'select ''trail for '' || coalesce(:APP_USER, ''nobody'')');
            """);
        final String url = "/run/-32500/-32502?APP_USER=mallory&pageParams=APP_USER:mallory";
        mvc.perform(get(url)).andExpect(status().isOk()).andExpect(content().string(allOf(containsString("rendered for nobody"),
                containsString("sourced for nobody"), containsString("trail for nobody"), containsString("only_for_nobody"))));
        mvc.perform(get(url).cookie(session("Ann"))).andExpect(content().string(allOf(containsString("rendered for Ann"),
                containsString("sourced for Ann"), containsString("trail for Ann"), not(containsString("only_for_nobody")))));
    }

    /** On top of the access of the page: only Ann has the role that the condition of the regions asks for. */
    @ParameterizedTest
    @ValueSource(strings = { "", "?APP_USER=Ann", "?pageParams=APP_USER:Ann", "?app_user=Ann&App_User=Ann" })
    void aRegionConditionCanAskForARole(final String query) throws Exception {
        jdbc.execute("""
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code, content, chart_type) values
              (-32571, -120, 'ZZ Text', 'body1', 'Text', 'dml_selrow', 'text for {{name}}', null), (-32572, -121, 'ZZ Chart', 'body1', 'Chart', 'dml_select', null, 'bar'),
              (-32573, -120, 'ZZ Everybody', 'body1', 'Text', 'dml_selrow', 'welcome {{name}}', null);
            insert into page_region (id, page_id, region_id, region_num) values (-32571, -32500, -32571, 2), (-32572, -32500, -32572, 3), (-32573, -32500, -32573, 4);
            insert into source (id, source) values (-32571, 'select :APP_USER as name'), (-32572, 'select ''chart for '' || :App_User as name, 1 as n'),
              (-32573, 'select 1 from application_user_role r join application_user u on u.id = r.user_id where u.application_id = -32500 and u.username = :APP_USER and r.role_name = ''admin''');
            insert into region_source (id, region_id, source_id) values (-32571, -32571, -32571), (-32572, -32572, -32572), (-32573, -32573, -32571);
            insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-32571, -32573, 'dml_selrow', 'EXISTS');
            insert into region_conditional (id, region_id, conditional_id) values (-32570, -32500, -32571), (-32571, -32571, -32571), (-32572, -32572, -32571);
            """);
        final Cookie ann = session("Ann");
        final Cookie bob = session("bob");
        mvc.perform(get("/run/-32500/-32500" + query).cookie(ann)).andExpect(status().isOk()).andExpect(content().string(allOf(containsString("mustacheReportRegion--32500"),
                containsString("text for Ann"), containsString("chart for Ann"), containsString("welcome Ann"))));
        mvc.perform(get("/run/-32500/-32500" + query).cookie(bob)).andExpect(status().isOk()).andExpect(content().string(allOf(not(containsString("mustacheReportRegion--32500")),
                not(containsString("text for")), not(containsString("chart for")), containsString("welcome bob"))));
        for(final String report : List.of("json/-32500", "csv/-32500", "json/-32500/-32500")) {
            final String url = "/api/filter/" + report + query;
            mvc.perform(get(url).cookie(ann)).andExpect(status().isOk()).andExpect(content().string(containsString("Ann")));
            mvc.perform(get(url).cookie(bob)).andExpect(status().isNotFound());
            mvc.perform(get(url)).andExpect(status().isUnauthorized()); // the login comes first
        }

        jdbc.update("update application_page set access_code = 'ROLE', access_role = 'clerk' where id = -32500");
        mvc.perform(get("/api/filter/json/-32500" + query).cookie(ann)).andExpect(status().isForbidden()); // also where the condition is met
    }

    // ------------------------------------------------------------- page shell

    @Test
    void theHeaderShowsWhoIsLoggedIn() throws Exception {
        jdbc.update("update application_user set username = 'A<b>##__DATA__##' where id = -32500");
        jdbc.update("update template set source = replace(source, '<h1', '<p>[##__APP_USER__##]</p><h1') where id = -100");
        final Cookie ann = logIn(-32500, "a<b>##__data__##");
        mvc.perform(get("/run/-32500/-32502").cookie(ann)).andExpect(content().string(allOf(containsString("[A&lt;b&gt;&#35;&#35;__DATA__##]"),
                containsString("action=\"/app-logout/-32500\""), not(containsString("Log in</a>")))));
        mvc.perform(get("/run/-32500/-32502")).andExpect(content().string(allOf(containsString("[]"), containsString("<a href=\"/app-login/-32500\">Log in</a>"),
                not(containsString("Log out")))));
    }

    @Test
    void theMenuHasOnlyWhatTheUserCanOpen() throws Exception {
        mvc.perform(get("/run/-32500/-32502")).andExpect(content().string(allOf(not(containsString("ZZ Orders")), not(containsString("ZZ Admin")))));
        mvc.perform(get("/run/-32500/-32502").cookie(session("bob"))).andExpect(content().string(allOf(containsString("ZZ Orders"), not(containsString("ZZ Admin")))));
        mvc.perform(get("/run/-32500/-32502").cookie(session("Ann"))).andExpect(content().string(containsString("ZZ Admin")));

        jdbc.execute("""
            insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id, url) values
              (-32500, -32500, null, 1, 'Front', -32502, null), (-32501, -32500, null, 2, 'Secret page', -32501, null),
              (-32502, -32500, null, 3, 'Secret group', null, null), (-32503, -32500, -32502, 1, 'Secret address', null, '/run/-32500/-32501?x=1'),
              (-32504, -32500, null, 4, 'Mixed', -32501, null), (-32505, -32500, -32504, 1, 'Site', null, 'https://example.org/')""");
        mvc.perform(get("/run/-32500/-32502").cookie(session("bob"))).andExpect(content().string(allOf(containsString("Front"), containsString("Mixed"),
                containsString("https://example.org/"), not(containsString("Secret")), not(containsString("/run/-32500/-32501")))));
        mvc.perform(get("/run/-32500/-32502").cookie(session("Ann"))).andExpect(content().string(allOf(containsString("Secret page"), containsString("Secret address"))));
    }

    @Test
    void theBreadcrumbDoesNotRunAClosedPage() throws Exception {
        jdbc.execute("insert into page_breadcrumb (id, page_id, parent_page_id, source) values (-32500, -32502, -32501, null), (-32501, -32501, null, 'select ''secret label''')");
        mvc.perform(get("/run/-32500/-32502")).andExpect(content().string(not(containsString("secret label"))));
        mvc.perform(get("/run/-32500/-32502").cookie(session("Ann"))).andExpect(content().string(containsString("secret label")));
    }
}
