package org.awiki.kamikaze.summit.service.report;

import static org.hamcrest.Matchers.contains;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.stream.Collectors;

import org.awiki.kamikaze.summit.service.processor.ReportSourceProcessorService;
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

/** The report has 1000 rows and takes a value of a sequence for each, which counts the rows that the database computes. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
class ReportRunsOnlyWhatIsShownTest
{
    private static final String ROWS = "select nextval('zz_computed_rows') as id, n as name from generate_series(1, 1000) n";

    @Autowired
    private MockMvc mvc;
    @Autowired
    private JdbcTemplate jdbc;
    @Autowired
    private ReportSourceProcessorService processor;
    @Autowired
    private SQLReportQueryBuilderService queries;

    @BeforeEach
    void loadReport() {
        jdbc.execute("""
            create sequence zz_computed_rows;
            create table zz_report (id int, name text);
            insert into application (id, application_num, name) values (-30070, -30070, 'ZZ Report');
            insert into page (id, template_id, name) values (-30070, -100, 'ZZ Report');
            insert into application_page (id, application_id, page_id, page_num) values (-30070, -30070, -30070, 1);
            insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
              (-30070, -200, 'ZZ Report', 'body1', 'Report', 'dml_report');
            insert into page_region (id, page_id, region_id, region_num) values (-30070, -30070, -30070, 1);
            """);
        jdbc.update("insert into source (id, source) values (-30070, ?)", ROWS);
        jdbc.execute("insert into region_source (id, region_id, source_id) values (-30070, -30070, -30070)");
    }

    private long getComputedRows() {
        return jdbc.queryForObject("select case when is_called then last_value else 0 end from zz_computed_rows", Long.class);
    }

    @Test
    void renderingThePageComputesNoRows() throws Exception {
        mvc.perform(get("/run/-30070/-30070")).andExpect(status().isOk());

        assertEquals(0, getComputedRows());
    }

    @Test
    void aPageOfTheReportComputesItsRowsAndTheTotalOnly() throws Exception {
        mvc.perform(get("/api/filter/json/-30070?page=1&rows=10")).andExpect(status().isOk())
                .andExpect(jsonPath("$.totalCount").value(1000)).andExpect(jsonPath("$.body.length()").value(10));

        assertEquals(1000 + 10, getComputedRows());
    }

    @ParameterizedTest
    @ValueSource(strings = {
            ROWS,
            ROWS + " order by n desc; -- the last ones first",
            "/* own limit */ " + ROWS + " limit 500",
            "with r as (" + ROWS + ") select r.id, r.name from r",
            "with r as materialized (" + ROWS + ") select * from r",
            ROWS + " union " + ROWS,
            "select distinct id, name from (" + ROWS + ") r",
            "select max(id) as id, name from (" + ROWS + ") r group by name" })
    void findingTheColumnsComputesNoRows(final String source) {
        assertEquals(List.of("id", "name"), getColumnNames(source));
        assertEquals(0, getComputedRows());
    }

    @Test
    void columnsCanHaveTheSameName() {
        assertEquals(List.of("id", "name", "name", "Full name"), getColumnNames("select 1 as id, 'a' as name, 'b' as name, 'c' as \"Full name\""));
    }

    @Test
    void aColumnAddedToTheTableIsThereAtOnce() throws Exception {
        jdbc.execute("update source set source = 'select * from zz_report' where id = -30070");
        mvc.perform(get("/api/filter/json/-30070?page=1&rows=10")).andExpect(status().isOk()).andExpect(jsonPath("$.columnInfo[*].name", contains("id", "name")));

        jdbc.execute("alter table zz_report add column added date");
        mvc.perform(get("/api/filter/json/-30070?page=1&rows=10")).andExpect(status().isOk()).andExpect(jsonPath("$.columnInfo[*].name", contains("id", "name", "added")));
    }

    private List<String> getColumnNames(final String source) {
        return processor.getColumnList(queries.buildColumnsQuery(source), List.of()).stream().map(ReportColumn::name).collect(Collectors.toList());
    }
}
