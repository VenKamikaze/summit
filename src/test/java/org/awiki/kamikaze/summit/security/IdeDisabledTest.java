package org.awiki.kamikaze.summit.security;

import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.net.URI;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import jakarta.servlet.http.Cookie;

/** summit.ide.access=disabled: the IDE looks as if it did not exist. */
@SpringBootTest(properties = "summit.ide.access=disabled")
@AutoConfigureMockMvc
@Transactional
class IdeDisabledTest
{
    @Autowired
    private MockMvc mvc;
    @Autowired
    private JdbcTemplate jdbc;

    @BeforeEach
    void loadFixture() {
        IdeAccessFixture.load(jdbc);
    }

    @ParameterizedTest
    @ValueSource(strings = { "/run/-20000", "/run/%2D20000", "/run/-020000", "/run/-1", "/run/-20000/-21000", "/run/-30050/-21000", "/run/-30050/-30051", "/run/-1/-10", "/edit/-30050/-30050",
            "/api/filter/json/-21000", "/api/filter/csv/-21000", "/api/filter/json/-20000/-21000", "/api/filter/-20000/-21000/id", "/api/field/-21101", "/login" })
    void theIdeIsNotFound(final String url) throws Exception {
        final var response = mvc.perform(get(URI.create(url))).andExpect(status().isNotFound()).andReturn().getResponse();
        assertNull(response.getCookie("SESSION"), "no session for a request that leads nowhere");
        if(!url.equals("/login")) {
            final Cookie csrf = new Cookie("XSRF-TOKEN", "x");
            mvc.perform(post(URI.create(url)).cookie(csrf).param("_csrf", "x")).andExpect(status().isNotFound());
            mvc.perform(post(URI.create(url))).andExpect(status().isNotFound());
        }
    }

    @Test
    void applicationsWorkWithoutErrorDetails() throws Exception {
        mvc.perform(get("/run/-30050/-30050")).andExpect(status().isOk()).andExpect(content().string(containsString("ZZ Public page")))
                .andExpect(content().string(not(containsString("summit-dev-toolbar"))));
        mvc.perform(get("/api/filter/json/-30050")).andExpect(status().isOk());
        mvc.perform(post("/run/-30050/-30050")).andExpect(status().isForbidden());
        mvc.perform(get("/api/filter/json/-30051")).andExpect(status().isInternalServerError())
                .andExpect(content().string(not(containsString("zz_secret_table"))));
    }
}
