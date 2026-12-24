package org.awiki.kamikaze.summit.service.report;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.util.List;

import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.util.DatabaseTypeEnum;
import org.awiki.kamikaze.summit.util.DatabaseUtils;
import org.junit.jupiter.api.Test;

class SQLReportQueryBuilderServiceImplTest {

    private static final List<String> COLUMNS = List.of("id", "a \"b\" C", "id");

    private static SQLReportQueryBuilderServiceImpl builder(DatabaseTypeEnum type) {
        DatabaseUtils utils = mock(DatabaseUtils.class);
        when(utils.getDetectedDBType()).thenReturn(type);
        when(utils.getVarcharCastType()).thenReturn("varchar");
        SQLReportQueryBuilderServiceImpl builder = new SQLReportQueryBuilderServiceImpl();
        builder.setDatabaseUtils(utils);
        return builder;
    }

    private static String normalise(String sql) {
        return sql.replaceAll("\\s+", " ").trim();
    }

    @Test
    void columnsAreFoundByPositionAndKeepTheirNames() {
        String sql = builder(DatabaseTypeEnum.POSTGRES).buildWrapperQuery("select 1; -- x", "EXACT", null, COLUMNS, "x", 1, 5);

        assertEquals("SELECT c1 AS \"id\", c2 AS \"a \"\"b\"\" C\", c3 AS \"id\" FROM ( select 1 ) SUBQUERY (c1, c2, c3) "
                + "WHERE CAST (c1 as varchar) =:searchText OR CAST (c2 as varchar) =:searchText OR CAST (c3 as varchar) =:searchText LIMIT 5", normalise(sql));
    }

    @Test
    void pagingWithoutSearchKeepsTheReportsOwnLimitApart() {
        assertEquals("SELECT c1 AS \"n\" FROM ( select n limit 3 ) SUBQUERY (c1) LIMIT 5 OFFSET 5",
                normalise(builder(DatabaseTypeEnum.POSTGRES).buildWrapperQuery("select n limit 3", null, null, List.of("n"), null, 2, 5)));
    }

    @Test
    void searchInOneColumnUsesEveryColumnOfThatName() {
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.POSTGRES);

        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1, c2, c3) WHERE CAST (c1 as varchar) =:searchText OR CAST (c3 as varchar) =:searchText",
                normalise(builder.buildWrapperCountQuery("select 1", null, "id", COLUMNS, "x")));
        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1, c2, c3)",
                normalise(builder.buildWrapperCountQuery("select 1", null, "other", COLUMNS, "x")));
    }

    @Test
    void oracleUsesQuotedNames() {
        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY WHERE CAST (\"My Col\" as varchar) =:searchText",
                normalise(builder(DatabaseTypeEnum.ORACLE).buildWrapperCountQuery("select 1", null, null, List.of("My Col"), "x")));
    }

    @Test
    void filterTypeIsExactByDefaultAndMustBeKnown() {
        assertEquals(FilterTypeEnum.EXACT, FilterTypeEnum.parse(null));
        assertEquals(FilterTypeEnum.STARTSWITH, FilterTypeEnum.parse("startswith"));
        assertThrows(BadRequestException.class, () -> FilterTypeEnum.parse("fuzzy"));
    }
}
