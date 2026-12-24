package org.awiki.kamikaze.summit.util;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class SQLUtilsTest {

    @Test
    void theEndOfAStatementIsStripped() {
        assertEquals("select 1", SQLUtils.stripStatementEnd("select 1"));
        assertEquals("select 1", SQLUtils.stripStatementEnd("select 1 ;\n ; "));
        assertEquals("select 1", SQLUtils.stripStatementEnd("select 1; -- it's done;"));
        assertEquals("select 1", SQLUtils.stripStatementEnd("select 1 /* a */ -- b\n/* c"));
        assertEquals("", SQLUtils.stripStatementEnd(" -- nothing"));
    }

    @Test
    void everythingBeforeTheLastTokenIsKept() {
        for(String sql : new String[] { "select 1 -- one\n, 2", "select '--;'", "select 'it''s; --'", "select \"a--b\"",
                "select $$ -- ; $$", "select $x$ $$ -- $x$", "select /* ; */ 1", "select $1", "select 1; select 2" }) {
            assertEquals(sql, SQLUtils.stripStatementEnd(sql));
            assertEquals(sql, SQLUtils.stripStatementEnd(sql + " ; -- end"));
        }
    }
}
