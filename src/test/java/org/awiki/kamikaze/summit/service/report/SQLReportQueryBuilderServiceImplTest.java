package org.awiki.kamikaze.summit.service.report;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.util.List;

import org.awiki.kamikaze.summit.util.DatabaseTypeEnum;
import org.awiki.kamikaze.summit.util.DatabaseUtils;
import org.junit.jupiter.api.Test;

class SQLReportQueryBuilderServiceImplTest {

    private static SQLReportQueryBuilderServiceImpl builder(DatabaseTypeEnum type) {
        DatabaseUtils utils = mock(DatabaseUtils.class);
        when(utils.getDetectedDBType()).thenReturn(type);
        when(utils.getVarcharCastType()).thenReturn("varchar");
        SQLReportQueryBuilderServiceImpl builder = new SQLReportQueryBuilderServiceImpl();
        builder.setDatabaseUtils(utils);
        return builder;
    }

    @Test
    void columnNamesAreQuoted() {
        String sql = builder(DatabaseTypeEnum.POSTGRES).buildWrapperQuery("select 1", "EXACT", null, List.of("id", "a \"b\" C"), "x", 1, 5);

        assertEquals("SELECT \"id\", \"a \"\"b\"\" C\" FROM ( select 1 ) SUBQUERY WHERE CAST (\"id\" as varchar)=:searchText"
                + " OR CAST (\"a \"\"b\"\" C\" as varchar)=:searchText LIMIT 5", sql.replaceAll("\\s+", " "));
    }

    @Test
    void onlyExistingColumnsCanBeFilteredByName() {
        SQLReportQueryBuilderServiceImpl builder = builder(DatabaseTypeEnum.MYSQL);

        assertTrue(builder.buildWrapperCountQuery("select 1", "EXACT", "My Col", List.of("My Col"), "x").contains("CAST (`My Col` as varchar)"));
        assertFalse(builder.buildWrapperCountQuery("select 1", "EXACT", "other", List.of("My Col"), "x").contains("WHERE"));
    }
}
