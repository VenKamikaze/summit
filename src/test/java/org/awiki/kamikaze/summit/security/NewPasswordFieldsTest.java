package org.awiki.kamikaze.summit.security;

import static org.hamcrest.Matchers.allOf;
import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.transaction.annotation.Transactional;

import jakarta.servlet.http.Cookie;

/** A form with a new password: SQL only gets the hash, and no answer contains the password or its hash. */
@SpringBootTest(properties = { "summit.ide.access=login", "summit.ide.username=dev", "summit.ide.password=correct-horse" }) // shares its context
@AutoConfigureMockMvc
@Transactional
class NewPasswordFieldsTest
{
    private static final Cookie CSRF = new Cookie("XSRF-TOKEN", "11111111-2222-3333-4444-555555555555");

    @Autowired
    private MockMvc mvc;
    @Autowired
    private JdbcTemplate jdbc;
    @Autowired
    private PasswordEncoder passwordEncoder;

    @BeforeEach
    void loadForm() {
        jdbc.execute("""
            insert into application (id, application_num, name) values (-32500, -32500, 'none');
            insert into page (id, template_id, name) values (-32500, -100, 'ZZ Form');
            insert into application_page (id, application_id, page_id, page_num) values (-32500, -32500, -32500, 1);
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values (-32500, -103, 'ZZ Form', 'body1', 'Form', 'static');
            insert into page_region (id, page_id, region_id, region_num) values (-32500, -32500, -32500, 1);
            insert into field (id, template_id, name, source_type_code, field_type_code) values
              (-32500, -32000, 'secret', 'static', 'TEXT'), (-32501, -61, 'other', 'static', 'TEXT'), (-32502, -80, 'Save', 'static', 'SUBMIT');
            insert into region_field (id, region_id, field_id, field_num) values (-32500, -32500, -32500, 1), (-32501, -32500, -32501, 2), (-32502, -32500, -32502, 3);
            insert into source (id, source) values (-32500, 'update application set name = :secret where id = -32500');
            insert into page_processing (id, page_id, processing_type_code, processing_num) values (-32500, -32500, 'POST1', 1);
            insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values (-32500, -32500, -32500, 'dml_modify');
            insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message) values
              (-32500, -32500, 'other', 1, 'NOT_NULL', 'other', 'Other is required.');
            """);
    }

    private ResultActions save(final String secret, final String other) throws Exception {
        return mvc.perform(post("/run/-32500/-32500").cookie(CSRF).param("_csrf", CSRF.getValue()).param("__SUMMIT_FORM_ID__", "form--32500")
                .param("Save", "Save").param("secret", secret).param("other", other));
    }

    private String stored() {
        return jdbc.queryForObject("select name from application where id = -32500", String.class);
    }

    @Test
    void sqlGetsTheHashAndTheUrlNothing() throws Exception {
        save("top secret", "x").andExpect(status().isFound()).andExpect(header().string("Location", "/run/-32500/-32500?other=x"));
        assertTrue(stored().startsWith("{bcrypt}"), stored());
        assertTrue(passwordEncoder.matches("top secret", stored()));
    }

    /** Of the kind that is hashed and of the kind that is not; a URL or a query as the target; typed or selected by the processing. */
    @ParameterizedTest
    @CsvSource({ "static, /x?a=:secret&b=:plain&c=:other", "dml_selcel, 'select concat(''/x?a='', :secret, ''&b='', :plain, ''&c='', :other)'" })
    void branchesDoNotGetAPassword(final String type, final String target) throws Exception {
        jdbc.execute("""
            insert into field (id, template_id, name, source_type_code, field_type_code) values (-32593, -71, 'plain', 'static', 'TEXT');
            insert into region_field (id, region_id, field_id, field_num) values (-32593, -32500, -32593, 4);
            insert into source (id, source) values (-32592, 'select name from application where id = -32500');
            insert into page_processing (id, page_id, processing_type_code, processing_num) values (-32592, -32500, 'POST1', 2), (-32591, -32500, 'BRANCH1', 3);
            insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values (-32592, -32592, -32592, 'dml_selcel');
            insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values (-32592, -32592, 0, 'secret');
            """);
        jdbc.update("insert into source (id, source) values (-32591, ?)", target);
        jdbc.update("insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values (-32591, -32591, -32591, ?)", type);

        mvc.perform(post("/run/-32500/-32500").cookie(CSRF).param("_csrf", CSRF.getValue()).param("__SUMMIT_FORM_ID__", "form--32500")
                .param("Save", "Save").param("secret", "top secret").param("plain", "in plain text").param("other", "x"))
                .andExpect(status().isFound()).andExpect(header().string("Location", "/x?a=&b=&c=x"));
        assertTrue(passwordEncoder.matches("top secret", stored()));
    }

    @Test
    void aHashIsHashedAsWell() throws Exception {
        final String hash = passwordEncoder.encode("known").substring(0, 60);
        save(hash, "x");
        assertTrue(passwordEncoder.matches(hash, stored()));
    }

    @Test
    void blankStaysBlank() throws Exception {
        save("", "x").andExpect(status().isFound());
        assertEquals("", stored());
    }

    @Test
    void refusedSubmitsDoNotShowIt() throws Exception {
        save("top secret", "").andExpect(status().isOk()).andExpect(content().string(allOf(containsString("Other is required."),
                not(containsString("top secret")), not(containsString("bcrypt")))));
        save("short 7", "typed").andExpect(status().isOk()).andExpect(content().string(allOf(containsString("secret must have at least 8 characters."),
                not(containsString("short 7")), containsString("value=\"typed\""))));
        save("          ", "x").andExpect(content().string(containsString("at least 8 characters.")));
        save("\u20ac".repeat(25), "x").andExpect(content().string(containsString("too long")));
        mvc.perform(get("/run/-32500/-32500?secret=top%20secret")).andExpect(content().string(not(containsString("top secret"))));
        assertEquals("none", stored());
    }

    @Test
    void aFormThatIsKeptUntilTheLoginDoesNotHaveIt() throws Exception {
        jdbc.update("update application set access_code = 'LOGIN' where id = -32500");
        save("top secret", "typed").andExpect(status().isUnauthorized()).andExpect(content().string(allOf(not(containsString("top secret")),
                containsString("name=\"secret\" value=\"\""), containsString("name=\"other\" value=\"typed\""), containsString("Only passwords are not kept"))));
    }
}
