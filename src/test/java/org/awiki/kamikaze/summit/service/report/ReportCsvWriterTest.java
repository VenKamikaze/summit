package org.awiki.kamikaze.summit.service.report;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.io.IOException;
import java.io.StringWriter;
import java.sql.Types;
import java.util.Arrays;
import java.util.List;

import org.junit.jupiter.api.Test;

class ReportCsvWriterTest {

    private static final ReportColumn TEXT = new ReportColumn("Name", Types.VARCHAR, "text");
    private static final ReportColumn NUMBER = new ReportColumn("Amount", Types.NUMERIC, "numeric");

    private static String rowOf(ReportColumn column, String value) throws IOException {
        StringWriter out = new StringWriter();
        new ReportCsvWriter(out, List.of(NUMBER, column)).writeRow(Arrays.asList(null, value));
        return out.toString().replaceAll("^,|\r\n$", "");
    }

    @Test
    void writesHeaderRowsAndNoticeWithoutHiddenColumns() throws IOException {
        StringWriter out = new StringWriter();
        ReportCsvWriter csv = new ReportCsvWriter(out, List.of(new ReportColumn("_id", Types.BIGINT, "int8"), TEXT,
                new ReportColumn("a, \"b\"", Types.VARCHAR, "text"), new ReportColumn("Active", Types.BIT, "bool")));
        csv.writeHeader();
        csv.writeRow(List.of("7", "Größe 日本", "say \"hi\",\nbye", "t"));
        csv.writeRow(Arrays.asList("8", "", null, null));
        csv.writeTruncated(2);

        assertEquals("\uFEFFName,\"a, \"\"b\"\"\",Active\r\n"
                + "Größe 日本,\"say \"\"hi\"\",\nbye\",Yes\r\n"
                + "\"\",,\r\n"
                + "Only the first 2 rows are included.,,\r\n", out.toString());
    }

    @Test
    void textThatLooksLikeAFormulaIsProtected() throws IOException {
        for(String formula : List.of("=1+1", "+cmd|x", "-1+2", "@SUM(A1)", " =1+1", "+49 30 123", "\uFF1D1+1", "\uFF0B1", "\uFF0D1", "\uFF20x", "-1e", "-1e5+1")) {
            assertEquals("'" + formula, rowOf(TEXT, formula));
        }
        assertEquals("\"'\t=1+1\"", rowOf(TEXT, "\t=1+1"));
        assertEquals("'=1+1", rowOf(new ReportColumn("j", Types.OTHER, "json"), "=1+1"));
    }

    @Test
    void numbersStayNumbers() throws IOException {
        assertEquals("-12.50", rowOf(NUMBER, "-12.50"));
        assertEquals("-1e-5", rowOf(NUMBER, "-1e-5"));
        assertEquals("-12.50", rowOf(TEXT, "-12.50"));
        assertEquals("-1.5e-10", rowOf(TEXT, "-1.5e-10"));
        assertEquals("+1E20", rowOf(TEXT, "+1E20"));
        assertEquals("a=b", rowOf(TEXT, "a=b"));
    }
}
