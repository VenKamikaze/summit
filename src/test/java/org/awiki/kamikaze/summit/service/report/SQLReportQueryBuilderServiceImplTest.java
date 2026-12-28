package org.awiki.kamikaze.summit.service.report;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.sql.Types;
import java.util.Arrays;
import java.util.List;
import java.util.stream.Collectors;

import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.util.DatabaseTypeEnum;
import org.awiki.kamikaze.summit.util.DatabaseUtils;
import org.junit.jupiter.api.Test;

class SQLReportQueryBuilderServiceImplTest {

    private static final List<ReportColumn> COLUMNS = columns("id", "a \"b\" C", "id");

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

    private static ReportColumn text(String name) {
        return new ReportColumn(name, Types.VARCHAR, "varchar");
    }

    private static List<ReportColumn> columns(String... names) {
        return Arrays.stream(names).map(SQLReportQueryBuilderServiceImplTest::text).collect(Collectors.toList());
    }

    private static ReportQuery search(String filterType, String column, String text, long page, long rows) {
        return new ReportQuery(filterType, column, text, false, null, false, page, rows);
    }

    private static ReportQuery sort(String column, boolean descending, long page) {
        return new ReportQuery(null, null, null, false, column, descending, page, 5);
    }

    @Test
    void columnsAreFoundByPositionAndKeepTheirNames() {
        String sql = builder(DatabaseTypeEnum.POSTGRES).buildWrapperQuery("select 1; -- x", COLUMNS, search("EXACT", null, "x", 1, 5));

        assertEquals("SELECT c1 AS \"id\", c2 AS \"a \"\"b\"\" C\", c3 AS \"id\" FROM ( select 1 ) SUBQUERY (c1, c2, c3) "
                + "WHERE CAST (c1 as varchar) =:searchText OR CAST (c2 as varchar) =:searchText OR CAST (c3 as varchar) =:searchText LIMIT 5", normalise(sql));
    }

    @Test
    void pagingWithoutSearchKeepsTheReportsOwnLimitApart() {
        assertEquals("SELECT c1 AS \"n\" FROM ( select n limit 3 ) SUBQUERY (c1) LIMIT 5 OFFSET 5",
                normalise(builder(DatabaseTypeEnum.POSTGRES).buildWrapperQuery("select n limit 3", columns("n"), search(null, null, null, 2, 5))));
    }

    @Test
    void withoutSearchSortAndPagesTheReportRunsAsItIs() {
        assertEquals("select n -- x", builder(DatabaseTypeEnum.POSTGRES).buildWrapperQuery("select n -- x", columns("n"), search(null, null, "", 0, 0)));
    }

    @Test
    void searchInOneColumnUsesEveryColumnOfThatName() {
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.POSTGRES);

        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1, c2, c3) WHERE CAST (c1 as varchar) =:searchText OR CAST (c3 as varchar) =:searchText",
                normalise(builder.buildWrapperCountQuery("select 1", COLUMNS, search(null, "id", "x", 0, 0))));
        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1, c2, c3)",
                normalise(builder.buildWrapperCountQuery("select 1", COLUMNS, search(null, "other", "x", 0, 0))));
    }

    @Test
    void oracleUsesQuotedNames() {
        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY WHERE CAST (\"My Col\" as varchar) =:searchText",
                normalise(builder(DatabaseTypeEnum.ORACLE).buildWrapperCountQuery("select 1", columns("My Col"), search(null, null, "x", 0, 0))));
        assertEquals("SELECT \"My Col\" FROM ( select 1 ) SUBQUERY ORDER BY LOWER(\"My Col\") ASC NULLS LAST",
                normalise(builder(DatabaseTypeEnum.ORACLE).buildWrapperQuery("select 1", columns("My Col"), sort("My Col", false, 0))));
    }

    @Test
    void filterTypeIsExactByDefaultAndMustBeKnown() {
        assertEquals(FilterTypeEnum.EXACT, FilterTypeEnum.parse(null));
        assertEquals(FilterTypeEnum.STARTSWITH, FilterTypeEnum.parse("startswith"));
        assertThrows(BadRequestException.class, () -> FilterTypeEnum.parse("fuzzy"));
    }

    @Test
    void searchTextIsLiteral() {
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.POSTGRES);

        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1) WHERE CAST (c1 as varchar) LIKE '%' || :searchText || '%' ESCAPE '!'",
                normalise(builder.buildWrapperCountQuery("select 1", columns("n"), search("contains", null, "x", 0, 0))));
        assertEquals("50!%!_!!\\", builder.getSearchValue(search("contains", null, "50%_!\\", 0, 0)));
        assertEquals("50%_!", builder.getSearchValue(search("exact", null, "50%_!", 0, 0)));
    }

    @Test
    void ignoringCaseSearchesWhatIsShown() {
        List<ReportColumn> columns = List.of(text("_id"), text("n"), new ReportColumn("b", Types.BIT, "bool"));
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.POSTGRES);

        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1, c2, c3) WHERE LOWER(CAST (c2 as varchar)) LIKE LOWER(:searchText) || '%' ESCAPE '!'"
                + " OR CASE WHEN c3 THEN 'yes' WHEN NOT c3 THEN 'no' END LIKE LOWER(:searchText) || '%' ESCAPE '!'",
                normalise(builder.buildWrapperCountQuery("select 1", columns, new ReportQuery("startsWith", null, "x", true, null, false, 0, 0))));
        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1) WHERE 1 = 0",
                normalise(builder.buildWrapperCountQuery("select 1", columns("_id"), search(null, null, "x", 0, 0))));
        assertEquals("SELECT COUNT(1) as TOTALCOUNT FROM ( select 1 ) SUBQUERY (c1) WHERE CAST (c1 as varchar) =:searchText",
                normalise(builder.buildWrapperCountQuery("select 1", columns("_id"), search(null, "_id", "x", 0, 0))));
    }

    @Test
    void sortingIsByValueWithTheReportsOwnOrderForEqualOnes() {
        List<ReportColumn> columns = List.of(text("n"), new ReportColumn("x\"; drop", Types.NUMERIC, "numeric"), new ReportColumn("mood", Types.VARCHAR, "mood"));
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.POSTGRES);
        String select = "SELECT c1 AS \"n\", c2 AS \"x\"\"; drop\", c3 AS \"mood\" FROM ( SELECT SUBQUERY.*, ROW_NUMBER() OVER () AS report_row"
                + " FROM ( select 1 order by 1 ) SUBQUERY (c1, c2, c3) ) NUMBERED ";

        assertEquals(select + "ORDER BY c2 DESC NULLS LAST, report_row LIMIT 5 OFFSET 5",
                normalise(builder.buildWrapperQuery("select 1 order by 1", columns, sort("x\"; drop", true, 2))));
        assertEquals(select + "ORDER BY LOWER(c1) ASC NULLS LAST, report_row",
                normalise(builder.buildWrapperQuery("select 1 order by 1", columns, sort("n", false, 0))));
        assertEquals(select + "ORDER BY c3 ASC NULLS LAST, report_row",
                normalise(builder.buildWrapperQuery("select 1 order by 1", columns, sort("mood", false, 0))));
    }

    @Test
    void sortingNeedsAColumnOfTheReportWithAnOrder() {
        List<ReportColumn> columns = List.of(new ReportColumn("j", Types.OTHER, "json"), new ReportColumn("u", Types.OTHER, "uuid"), new ReportColumn("a", Types.ARRAY, "_int4"));
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.POSTGRES);

        assertEquals("This report has no column 'c1' to sort by.",
                assertThrows(BadRequestException.class, () -> builder.buildWrapperQuery("select 1", columns, sort("c1", false, 1))).getMessage());
        assertEquals("This report cannot be sorted by 'j': values of type json have no order.",
                assertThrows(BadRequestException.class, () -> builder.buildWrapperQuery("select 1", columns, sort("j", false, 1))).getMessage());
        assertThrows(BadRequestException.class, () -> builder.buildWrapperQuery("select 1", columns, sort("a", false, 1)));
        assertDoesNotThrow(() -> builder.buildWrapperQuery("select 1", columns, sort("u", false, 1)));
        assertTrue(ReportQuery.parseDescending("DESC"));
        assertFalse(ReportQuery.parseDescending(null));
        assertThrows(BadRequestException.class, () -> ReportQuery.parseDescending("down"));
    }
}
