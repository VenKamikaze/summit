package org.awiki.kamikaze.summit.controller;

import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.redirectedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.awiki.kamikaze.summit.service.PageRenderingService;
import org.awiki.kamikaze.summit.service.report.PageFilteringService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.test.web.servlet.MockMvc;

/** With summit.show-error-details off, nothing about the cause may leave the server. */
@SpringBootTest(properties = { "summit.show-error-details=false", "summit.home-path=/run/1/2" })
@AutoConfigureMockMvc
class ErrorDetailsHiddenTest {

    @Autowired
    private MockMvc mvc;
    @MockBean
    private PageRenderingService renderService;
    @MockBean
    private PageFilteringService filterService;

    @Test
    void errorPageHasNoDetails() throws Exception {
        when(renderService.renderPageToString(anyLong(), anyLong(), any())).thenThrow(new IllegalStateException("secret"));

        mvc.perform(get("/run/-20000/-21000")).andExpect(status().isInternalServerError())
                .andExpect(content().string(containsString("An unexpected error occurred.")))
                .andExpect(content().string(not(containsString("secret"))))
                .andExpect(content().string(not(containsString("Application"))));
    }

    @Test
    void apiErrorHasNoDetails() throws Exception {
        when(filterService.filterRegion(anyLong(), any(), any(), anyLong(), anyLong(), anyBoolean(), any()))
                .thenThrow(new IllegalStateException("secret"));

        mvc.perform(get("/api/filter/json/1")).andExpect(status().isInternalServerError())
                .andExpect(jsonPath("$.message").value("The report could not be loaded."))
                .andExpect(jsonPath("$.location").doesNotExist()).andExpect(jsonPath("$.source").doesNotExist());
    }

    @Test
    void homePathIsConfigurable() throws Exception {
        mvc.perform(get("/")).andExpect(redirectedUrl("/run/1/2"));
    }
}
