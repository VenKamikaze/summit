package org.awiki.kamikaze.summit.service;

import static org.awiki.kamikaze.summit.domain.Region.REGION_TYPE_CHART;
import static org.awiki.kamikaze.summit.util.StringUtils.escapeDataForTemplate;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.text.DecimalFormat;
import java.text.DecimalFormatSymbols;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.dto.render.RegionContentDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTableExtractor;
import org.awiki.kamikaze.summit.service.report.ReportColumn;
import org.awiki.kamikaze.summit.util.SQLUtils;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Service;

/**
 * Text and chart regions. A chart is sent as a table of its data, from which summit-chart.js draws
 * it: so its data has no address of its own, and can be read without seeing the drawing.
 */
@Service
public class RegionContentService
{
  static final String CHART_BAR = "bar", CHART_LINE = "line", CHART_NUMBER = "number";

  static final int MAX_SERIES = 8; // as many as there are colours that can be told apart
  private static final Map<String, Integer> MAX_ROWS = Map.of(CHART_BAR, 100, CHART_LINE, 1000, CHART_NUMBER, 1);

  private static final Pattern PLACEHOLDER = Pattern.compile("\\{\\{\\s*([^{}]+?)\\s*\\}\\}");

  /** What date_trunc returns for a month: only the date in it is of interest. */
  private static final Pattern MIDNIGHT = Pattern.compile("(\\d{4,}-\\d{2}-\\d{2}) 00:00:00(?:\\.0+)?(?:[+-]\\d{2}(?::?\\d{2})?)?");

  private static final Pattern FIRST_OF_MONTH = Pattern.compile("(\\d{4,}-\\d{2})-01");

  private final JdbcTemplate jdbc;
  private final BindVarService bindVarService;

  public RegionContentService(final JdbcTemplate jdbc, final BindVarService bindVarService) {
    this.jdbc = jdbc;
    this.bindVarService = bindVarService;
  }

  /** @param bindVars the values of the region's fields */
  public RegionContentDto getContent(final RegionDto region, final List<BindVar> bindVars) {
    final String query = StringUtils.trimToNull(region.getFirstSource());
    if(! REGION_TYPE_CHART.equals(region.getCodeRegionType())) {
      final SourceProcessorResultTable result = query == null ? null : query(query, bindVars, 1);
      return new RegionContentDto(region, formatText(region.getContent(), result));
    }
    if(query == null) {
      throw new IllegalStateException("This chart has no query. Enter one as region source.");
    }
    final String type = StringUtils.defaultIfBlank(region.getChartType(), CHART_BAR);
    if(! MAX_ROWS.containsKey(type)) {
      throw new IllegalStateException("Unknown chart type " + type + ".");
    }
    final int maxRows = MAX_ROWS.get(type);
    final SourceProcessorResultTable result = query(query, bindVars, CHART_NUMBER.equals(type) ? 1 : maxRows + 1); // one more, to know whether there are more
    return new RegionContentDto(region, CHART_NUMBER.equals(type) ? formatFigures(result) : formatChart(region, type, result, maxRows));
  }

  private SourceProcessorResultTable query(final String query, final List<BindVar> bindVars, final int maxRows) {
    final JdbcTemplate limited = new JdbcTemplate(jdbc.getDataSource());
    limited.setMaxRows(maxRows);
    return new NamedParameterJdbcTemplate(limited).query(SQLUtils.stripStatementEnd(query),
        new MapSqlParameterSource(bindVarService.convertBindVarsToSqlParameterMap(bindVars)), new SourceProcessorResultTableExtractor(null));
  }

  /** @param result the row for the placeholders; null if the region has no query */
  static String formatText(final String content, final SourceProcessorResultTable result) {
    final String html = StringUtils.defaultString(content);
    final Map<String, String> values = new HashMap<>();
    if(result != null) {
      final List<ReportColumn> columns = columns(result);
      final List<SourceProcessorResultTable.Row> rows = result.getBody();
      for(int i = 0; i < columns.size(); i++) {
        values.put(columns.get(i).name(), rows.isEmpty() ? null : display(columns.get(i), rows.get(0).getCell(i).getValue()));
      }
    }
    final StringBuilder filled = new StringBuilder("<div class=\"region-text\">");
    final Matcher placeholder = PLACEHOLDER.matcher(html.indexOf('<') >= 0 ? html : toParagraphs(html));
    while(placeholder.find()) {
      final String name = placeholder.group(1);
      if(! values.containsKey(name)) {
        throw new IllegalStateException("The text uses {{" + name + "}}, but " + (result == null ? "the region has no query."
            : "the query has no such column. It has: " + String.join(", ", columns(result).stream().map(ReportColumn::name).toList()) + "."));
      }
      placeholder.appendReplacement(filled, Matcher.quoteReplacement(StringUtils.defaultString(escapeDataForTemplate(values.get(name)))));
    }
    return placeholder.appendTail(filled).append("</div>").toString();
  }

  /** Text without any tag: a blank line starts a paragraph. */
  private static String toParagraphs(final String text) {
    return StringUtils.isBlank(text) ? "" : Arrays.stream(text.strip().replaceAll("\\R", "\n").split("\n\\s*\n"))
        .map(paragraph -> "<p>" + paragraph.strip().replace("\n", "<br>") + "</p>").collect(Collectors.joining());
  }

  static String formatFigures(final SourceProcessorResultTable result) {
    if(result.getBody().isEmpty()) {
      return emptyChart();
    }
    final List<ReportColumn> columns = columns(result);
    final StringBuilder html = new StringBuilder("<dl class=\"chart-figures\">");
    for(int i = 0; i < columns.size(); i++) {
      final String value = result.getBody().get(0).getCell(i).getValue();
      html.append("<div><dt>").append(escapeDataForTemplate(columns.get(i).name())).append("</dt><dd>")
          .append(value == null ? "&ndash;" : escapeDataForTemplate(columns.get(i).isNumber() ? formatNumber(value) : display(columns.get(i), value)))
          .append("</dd></div>");
    }
    return html.append("</dl>").toString();
  }

  static String formatChart(final RegionDto region, final String type, final SourceProcessorResultTable result, final int maxRows) {
    final List<ReportColumn> columns = columns(result);
    if(columns.size() < 2) {
      throw new IllegalStateException("The query of this chart has only one column. It needs a name in the first column, and a number in the second.");
    }
    if(columns.size() - 1 > MAX_SERIES) {
      throw new IllegalStateException("The query of this chart has " + (columns.size() - 1) + " columns with numbers. At most " + MAX_SERIES + " can be told apart.");
    }
    for(final ReportColumn column : columns.subList(1, columns.size())) {
      if("money".equalsIgnoreCase(column.typeName())) { // comes with a currency sign and separators
        throw new IllegalStateException("The column " + column.name() + " of this chart has the type money. Cast it to numeric.");
      }
      if(! column.isNumber()) {
        throw new IllegalStateException("The column " + column.name() + " of this chart is not a number. Only the first column can be a text or date; the others are drawn.");
      }
    }
    if(result.getBody().isEmpty()) {
      return emptyChart();
    }
    final boolean truncated = result.getBody().size() > maxRows;
    final List<SourceProcessorResultTable.Row> rows = truncated ? result.getBody().subList(0, maxRows) : result.getBody();
    final List<String> labels = shortenDates(rows.stream().map(row -> display(columns.get(0), row.getCell(0).getValue())).toList());

    final StringBuilder html = new StringBuilder("<div class=\"chart\" id=\"chart-").append(region.getId()).append("\" data-type=\"").append(type).append("\">");
    if(truncated) {
      html.append("<p class=\"chart-note\">Only the first ").append(maxRows).append(" rows are shown.</p>");
    }
    html.append("<details class=\"chart-data\"><summary>Show as a table</summary><div class=\"chart-table\"><table><thead><tr>");
    for(final ReportColumn column : columns) {
      html.append("<th scope=\"col\">").append(escapeDataForTemplate(column.name())).append("</th>");
    }
    html.append("</tr></thead><tbody>");
    for(int r = 0; r < rows.size(); r++) {
      final SourceProcessorResultTable.Row row = rows.get(r);
      html.append("<tr><th scope=\"row\">").append(StringUtils.isBlank(labels.get(r)) ? "(blank)" : escapeDataForTemplate(labels.get(r))).append("</th>");
      for(int i = 1; i < columns.size(); i++) {
        html.append("<td>").append(StringUtils.defaultString(escapeDataForTemplate(row.getCell(i).getValue()))).append("</td>");
      }
      html.append("</tr>");
    }
    return html.append("</tbody></table></div></details></div>").toString();
  }

  /** Leaves out what is the same for all: midnight, and then the first day of the month. */
  static List<String> shortenDates(final List<String> labels) {
    List<String> result = labels;
    for(final Pattern pattern : List.of(MIDNIGHT, FIRST_OF_MONTH)) {
      if(result.stream().filter(Objects::nonNull).allMatch(label -> pattern.matcher(label).matches())
          && (pattern == MIDNIGHT || result.size() > 1)) {
        result = result.stream().map(label -> label == null ? null : pattern.matcher(label).replaceFirst("$1")).collect(Collectors.toList());
      }
    }
    return result;
  }

  private static String emptyChart() {
    return "<p class=\"chart-empty\">There is no data to show.</p>";
  }

  private static List<ReportColumn> columns(final SourceProcessorResultTable result) {
    return result.getColumns().stream().map(c -> new ReportColumn(c.getName(), c.getSqlType(), c.getTypeName())).toList();
  }

  private static String display(final ReportColumn column, final String value) {
    return value != null && column.isBoolean() ? ("t".equals(value) || "true".equals(value) ? "Yes" : "No") : value;
  }

  /** 1234.50 as 1,234.50. Of many decimals, such as those of an average, two are enough. */
  static String formatNumber(final String value) {
    final BigDecimal number;
    try {
      number = new BigDecimal(value);
    }
    catch(NumberFormatException e) {
      return value; // NaN or infinity
    }
    final int magnitude = number.signum() == 0 ? 0 : number.precision() - number.scale() - 1; // 0 for 1 to 9.99
    final DecimalFormatSymbols symbols = DecimalFormatSymbols.getInstance(Locale.ENGLISH);
    if(magnitude < -6 || magnitude >= 21) {
      return new DecimalFormat("0.##E0", symbols).format(number);
    }
    final DecimalFormat format = new DecimalFormat("#,##0", symbols);
    if(number.scale() <= 4) {
      format.setMinimumFractionDigits(Math.max(0, number.scale()));
      format.setMaximumFractionDigits(Math.max(0, number.scale()));
      return format.format(number);
    }
    // Two significant digits below 1. More if it would look like a whole number: 99.99999 is not 100.
    int decimals = magnitude < 0 ? 1 - magnitude : 2;
    final int most = decimals + 4;
    while(decimals < most && isWhole(number.setScale(decimals, RoundingMode.HALF_EVEN)) && ! isWhole(number)) {
      decimals++;
    }
    format.setMaximumFractionDigits(decimals);
    return format.format(number);
  }

  private static boolean isWhole(final BigDecimal number) {
    return number.stripTrailingZeros().scale() <= 0;
  }
}
