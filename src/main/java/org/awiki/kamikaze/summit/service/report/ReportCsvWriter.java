package org.awiki.kamikaze.summit.service.report;

import java.io.IOException;
import java.io.Writer;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Writes a report as CSV (RFC 4180) for spreadsheet programs:
 * <ul>
 * <li>It starts with a byte order mark; without one Excel does not read it as UTF-8.</li>
 * <li>Text that a spreadsheet would run as a formula gets a ' in front (CSV injection). Numbers
 *     stay as they are, also negative ones and those in text columns.</li>
 * <li>NULL is an empty field, an empty text is "".</li>
 * <li>Hidden columns are left out. Booleans are Yes and No, as on the page.</li>
 * </ul>
 */
public class ReportCsvWriter {

  private static final String LINE_END = "\r\n";
  /** Also as full-width characters, which some spreadsheets treat the same */
  private static final String FORMULA_START = "=+-@\uFF1D\uFF0B\uFF0D\uFF20";
  private static final Pattern NUMBER = Pattern.compile("[+-]?[0-9]+([.,][0-9]+)*([eE][+-]?[0-9]+)?");

  private final Writer out;
  private final List<ReportColumn> columns;

  public ReportCsvWriter(final Writer out, final List<ReportColumn> columns) {
    this.out = out;
    this.columns = columns;
  }

  public void writeHeader() throws IOException {
    out.write('\uFEFF');
    boolean first = true;
    for(final ReportColumn column : columns) {
      if(! column.hidden()) {
        writeField(protect(column.name()), first);
        first = false;
      }
    }
    out.write(LINE_END);
  }

  /** @param values one for every column, hidden or not */
  public void writeRow(final List<String> values) throws IOException {
    boolean first = true;
    for(int i = 0; i < columns.size(); i++) {
      final ReportColumn column = columns.get(i);
      if(! column.hidden()) {
        writeField(format(column, values.get(i)), first);
        first = false;
      }
    }
    out.write(LINE_END);
  }

  /** Tells the reader that rows are missing, in a row of its own with the usual number of fields. */
  public void writeTruncated(final long rows) throws IOException {
    writeField("Only the first " + rows + " rows are included.", true);
    for(long i = columns.stream().filter(column -> ! column.hidden()).count(); i > 1; i--) {
      out.write(',');
    }
    out.write(LINE_END);
  }

  private static String format(final ReportColumn column, final String value) {
    if(value == null || column.isNumber()) {
      return value;
    }
    if(column.isBoolean()) {
      return isTrue(value) ? "Yes" : "No";
    }
    return protect(value);
  }

  private static boolean isTrue(final String value) {
    return "t".equals(value) || "true".equals(value) || "1".equals(value);
  }

  private static String protect(final String value) {
    final String start = value.stripLeading();
    final boolean formula = ! start.isEmpty() && FORMULA_START.indexOf(start.charAt(0)) >= 0 && ! NUMBER.matcher(value).matches();
    final boolean control = ! value.isEmpty() && "\t\r".indexOf(value.charAt(0)) >= 0;
    return formula || control ? "'" + value : value;
  }

  private void writeField(final String value, final boolean first) throws IOException {
    if(! first) {
      out.write(',');
    }
    if(value == null) {
      return;
    }
    if(value.isEmpty() || value.chars().anyMatch(c -> c == ',' || c == '"' || c == '\r' || c == '\n' || c == ';' || c == '\t')) {
      out.write('"' + value.replace("\"", "\"\"") + '"');
    }
    else {
      out.write(value);
    }
  }
}
