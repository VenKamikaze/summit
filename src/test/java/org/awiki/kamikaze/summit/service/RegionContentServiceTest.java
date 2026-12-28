package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.Types;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.junit.jupiter.api.Test;

class RegionContentServiceTest {

  /** The first column is a text, the others are numbers. */
  private static SourceProcessorResultTable result(final List<String> names, final String[]... rows) {
    final SourceProcessorResultTable table = new SourceProcessorResultTable("1");
    final SourceProcessorResultTable.HeaderRow header = table.new HeaderRow();
    final List<SourceProcessorResultTable.Column> columns = new ArrayList<>();
    final List<SourceProcessorResultTable.Cell> headings = new ArrayList<>();
    for(int i = 0; i < names.size(); i++) {
      columns.add(table.new Column(names.get(i), i, i == 0 ? Types.VARCHAR : Types.NUMERIC, i == 0 ? "varchar" : "numeric"));
      headings.add(table.new Cell(header, columns.get(i), names.get(i)));
    }
    header.setCells(headings);
    table.setColumns(columns);
    table.getRows().add(header);
    for(final String[] values : rows) {
      final SourceProcessorResultTable.Row row = table.new Row();
      final List<SourceProcessorResultTable.Cell> cells = new ArrayList<>();
      for(int i = 0; i < values.length; i++) {
        cells.add(table.new Cell(row, columns.get(i), values[i]));
      }
      row.setCells(cells);
      table.getRows().add(row);
    }
    return table;
  }

  private static String chart(final SourceProcessorResultTable result, final int maxRows) {
    final RegionDto region = new RegionDto();
    region.setId(7L);
    return RegionContentService.formatChart(region, RegionContentService.CHART_BAR, result, maxRows);
  }

  private static String text(final String content, final SourceProcessorResultTable result) {
    return RegionContentService.formatText(content, result).replaceAll("^<div class=\"region-text\">|</div>$", "");
  }

  @Test
  void valuesInATextAreEscapedAndNotReplacedAgain() {
    assertEquals("<p>Hi &lt;b&gt; {{city}} $1 &#35;&#35;__NAME__##, </p>",
        text("<p>Hi {{ name }}, {{city}}</p>", result(List.of("name", "city"), new String[] { "<b> {{city}} $1 ##__NAME__##", null })));
  }

  @Test
  void placeholdersAreBlankWithoutARow() {
    assertEquals("<p>Hi .</p>", text("Hi {{name}}.", result(List.of("name"))));
  }

  @Test
  void unknownPlaceholdersAreReported() {
    assertTrue(assertThrows(IllegalStateException.class, () -> text("{{nme}}", result(List.of("name", "city")))).getMessage()
        .endsWith("It has: name, city."));
    assertTrue(assertThrows(IllegalStateException.class, () -> text("{{name}}", null)).getMessage().endsWith("the region has no query."));
  }

  @Test
  void plainTextBecomesParagraphsAndHtmlStaysAsItIs() {
    assertEquals("<p>one<br>two</p><p>three</p>", text("one\r\ntwo\r\n \r\nthree\n", null));
    assertEquals("<b>one</b>\n\ntwo", text("<b>one</b>\n\ntwo", null));
    assertEquals("", text(null, null));
  }

  @Test
  void aChartNeedsNumbers() {
    assertThrows(IllegalStateException.class, () -> chart(result(List.of("name"), new String[] { "a" }), 10));
    assertThrows(IllegalStateException.class, () -> chart(result(List.of("name", "1", "2", "3", "4", "5", "6", "7", "8", "9")), 10));
    assertEquals("<p class=\"chart-empty\">There is no data to show.</p>", chart(result(List.of("name", "n")), 10));
  }

  @Test
  void aChartWithTooManyRowsSaysSo() {
    final String[][] rows = { { "a", "1" }, { "b", "2" }, { "c", "3" } };
    assertTrue(chart(result(List.of("name", "n"), rows), 2).contains("Only the first 2 rows are shown."));
    assertTrue(! chart(result(List.of("name", "n"), rows), 2).contains(">c<"));
    assertTrue(! chart(result(List.of("name", "n"), rows), 3).contains("Only the first"));
  }

  @Test
  void datesAreAsShortAsTheirValuesAllow() {
    assertEquals(Arrays.asList("2026-01", null, "2026-02"),
        RegionContentService.shortenDates(Arrays.asList("2026-01-01 00:00:00+01", null, "2026-02-01 00:00:00+01")));
    assertEquals(List.of("2026-01-01", "2026-01-02"), RegionContentService.shortenDates(List.of("2026-01-01 00:00:00.0", "2026-01-02 00:00:00.0")));
    assertEquals(List.of("2026-01-01"), RegionContentService.shortenDates(List.of("2026-01-01")));
    final List<String> times = List.of("2026-01-01 00:00:00", "2026-01-01 12:00:00");
    assertEquals(times, RegionContentService.shortenDates(times));
  }

  @Test
  void numbers() {
    assertEquals("1,234.50", RegionContentService.formatNumber("1234.50"));
    assertEquals("-1,000,000", RegionContentService.formatNumber("-1000000"));
    assertEquals("0.1234", RegionContentService.formatNumber("0.1234"));
    assertEquals("0.67", RegionContentService.formatNumber("0.66666666666666666667"));
    assertEquals("100", RegionContentService.formatNumber("1E+2"));
    assertEquals("-0.00012", RegionContentService.formatNumber("-0.00012345"));
    assertEquals("0.00001", RegionContentService.formatNumber("0.00001"));
    assertEquals("99.99999", RegionContentService.formatNumber("99.99999"));
    assertEquals("0.99999", RegionContentService.formatNumber("0.99999"));
    assertEquals("3", RegionContentService.formatNumber("3.00000000"));
    assertEquals("0", RegionContentService.formatNumber("-0"));
    assertEquals("1E-12", RegionContentService.formatNumber("1e-12"));
    assertEquals("-1.5E300", RegionContentService.formatNumber("-1.5e+300"));
    assertEquals("123,456,789,012,345,678", RegionContentService.formatNumber("123456789012345678"));
    assertEquals("NaN", RegionContentService.formatNumber("NaN"));
  }
}
