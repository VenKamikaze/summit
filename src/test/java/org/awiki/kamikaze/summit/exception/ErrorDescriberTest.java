package org.awiki.kamikaze.summit.exception;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.SQLException;

import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.junit.jupiter.api.Test;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.BadSqlGrammarException;
import org.springframework.jdbc.UncategorizedSQLException;

class ErrorDescriberTest {

    private static ErrorDescriber describer(boolean showDetails) {
        SummitGlobalsConfig config = new SummitGlobalsConfig();
        config.setShowErrorDetails(showDetails);
        return new ErrorDescriber(config, null);
    }

    private static RuntimeException badSqlInField() {
        RuntimeException e = new BadSqlGrammarException("query", "select nope", new SQLException("ERROR: column \"nope\" does not exist\n  Position: 8", "42703"));
        return new PageItemException("region", 1, "Widgets", null, new PageItemException("field", 2, "colour", null, e));
    }

    @Test
    void detailsNameTheCauseTheMetadataAndTheSql() {
        ErrorDescription description = describer(true).describe(badSqlInField(), "summary");

        assertEquals("column \"nope\" does not exist. Position: 8", description.message());
        assertEquals("region 'Widgets' (id 1), field 'colour' (id 2)", description.location());
        assertEquals("select nope", description.source());
    }

    @Test
    void theInnermostKnownSourceIsShown() {
        RuntimeException e = new PageItemException("region", 1, "r", "select outer", new PageItemException("field", 2, "f", "select inner", new IllegalStateException()));

        ErrorDescription description = describer(true).describe(e, "summary");

        assertEquals("select inner", description.source());
        assertEquals("IllegalStateException", description.message());
    }

    @Test
    void withoutDetailsOnlyTheSummaryIsShown() {
        ErrorDescription description = describer(false).describe(badSqlInField(), "summary");

        assertEquals("summary", description.message());
        assertNull(description.location());
        assertNull(description.source());
    }

    @Test
    void constraintViolationsAreExplained() {
        RuntimeException e = new PageItemException("page processing", 3, "POST1 1", null,
                new DuplicateKeyException("sql", new SQLException("ERROR: duplicate key value\n  Detail: Key (n)=(1) already exists.", "23505")));

        assertEquals("Nothing was changed: a record with the same value already exists.", describer(false).describeFailedSubmit(e));
        assertEquals("Nothing was changed: a record with the same value already exists. duplicate key value. Detail: Key (n)=(1) already exists."
                + " [page processing 'POST1 1' (id 3)]", describer(true).describeFailedSubmit(e));
    }

    @Test
    void passwordHashesAreMasked() {
        String hash = "$2a$10$" + "N9qo8uLOickgx2ZMRZoMye./".repeat(3).substring(0, 53);
        RuntimeException e = new DuplicateKeyException("sql", new SQLException("ERROR: null value\n  Detail: Failing row contains (1, {bcrypt}" + hash + ", Y).", "23502"));

        assertEquals("null value. Detail: Failing row contains (1, {bcrypt}***, Y).", describer(true).describe(e, "summary").message());
        assertFalse(describer(true).describeFailedSubmit(e).contains(hash));
        assertEquals("Not {bcrypt}***.", describer(false).describeFailedSubmit(new UncategorizedSQLException("call", "select f()", new SQLException("ERROR: Not {bcrypt}" + hash + ".", "P0001"))));
    }

    @Test
    void messagesRaisedByTheAuthorsOwnSqlAreAlwaysShownAsTheyAre() {
        RuntimeException e = new PageItemException("page processing", 3, "POST1 1", null, new UncategorizedSQLException("call", "select f()",
                new SQLException("ERROR: Pick a table first.\n  Where: PL/pgSQL function f() line 3 at RAISE", "P0001")));

        assertEquals("Pick a table first.", describer(false).describeFailedSubmit(e));
        assertEquals("Pick a table first.", describer(true).describeFailedSubmit(e));
        assertTrue(describer(true).isRaisedByAuthor(e));
        assertFalse(describer(true).isRaisedByAuthor(new IllegalStateException("broken")));
    }

    @Test
    void raisedMessageKeepsItsLines() {
        final Exception e = new UncategorizedSQLException("PreparedStatementCallback", "select f()",
                new SQLException("ERROR: Line 1: no type.\nLine 3: no name.\n  Where: PL/pgSQL function f() line 3 at RAISE", "P0001"));

        assertEquals("Line 1: no type.\nLine 3: no name.", describer(false).describeFailedSubmit(e));
    }
}
