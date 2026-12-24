package org.awiki.kamikaze.summit.service.report;

import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.stream.Collectors;
import java.util.stream.IntStream;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.util.DatabaseTypeEnum;
import org.awiki.kamikaze.summit.util.DatabaseUtils;
import org.awiki.kamikaze.summit.util.SQLUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

@Service("reportSQLQueryBuilder")
public class SQLReportQueryBuilderServiceImpl implements SQLReportQueryBuilderService
{
  /** TODO REFACTOR A LOT OF THIS OUT INTO {@link SQLUtils} */

  private static final String LIKE_ESCAPE = "!";
  private static final String LIKE_ESCAPE_CLAUSE = " ESCAPE '" + LIKE_ESCAPE + "'";
  private static final String ROW_POSITION = "report_row";

  private DatabaseUtils databaseUtils;
  
  @Autowired
  public void setDatabaseUtils(DatabaseUtils dbUtils)
  {
    this.databaseUtils = dbUtils;
  }
  
  private static final Logger logger = LoggerFactory.getLogger(SQLReportQueryBuilderServiceImpl.class);

  @Override
  public String buildWrapperCountQuery(final String innerQuery, final List<ReportColumn> columns, final ReportQuery query) {
    final StringBuilder countQuery = new StringBuilder("SELECT COUNT(1) as TOTALCOUNT").append(buildFrom(innerQuery, getNames(columns)));
    addPredicate(countQuery, columns, query);
    return countQuery.toString();
  }

  @Override
  public String buildWrapperQuery(final String innerQuery, final List<ReportColumn> columns, final ReportQuery query) {
    if(! query.isSearch() && ! query.isSorted() && query.page() <= 0) {
      return innerQuery;
    }
    final List<String> names = getNames(columns);
    // Always a subquery: the report may have its own LIMIT.
    final StringBuilder fullQuery = new StringBuilder("SELECT ").append(buildSelectList(names))
            .append(query.isSorted() ? buildNumberedFrom(innerQuery, names) : buildFrom(innerQuery, names));
    addPredicate(fullQuery, columns, query);
    if(query.isSorted()) {
      addOrder(fullQuery, columns, query);
    }
    if(query.page() > 0) {
      return addPaginationToQuery(fullQuery, StringUtils.join(quoteIdentifiers(names), ", "), query.isSearch(), query.page(), query.rowsPerPage()).toString();
    }
    return fullQuery.toString();
  }

  @Override
  public String buildColumnsQuery(final String innerQuery) {
    return "SELECT * FROM ( " + SQLUtils.stripStatementEnd(innerQuery) + "\n ) SUBQUERY WHERE 1 = 0";
  }

  @Override
  public String getSearchValue(final ReportQuery query) {
    return FilterTypeEnum.parse(query.filterType()) == FilterTypeEnum.EXACT ? query.searchText()
            : query.searchText().replaceAll("[" + LIKE_ESCAPE + "%_]", LIKE_ESCAPE + "$0");
  }

  private static List<String> getNames(final List<ReportColumn> columns) {
    return columns.stream().map(ReportColumn::name).collect(Collectors.toList());
  }

  /**
   * Two columns of a report can have the same name, so the columns of the subquery are
   * renamed c1, c2, ... to refer to them. Oracle has no syntax for that.
   */
  private boolean isColumnRenamingSupported() {
    return databaseUtils.getDetectedDBType() != DatabaseTypeEnum.ORACLE;
  }

  /** How to refer to each column of the subquery. */
  private List<String> buildColumnReferences(final Collection<String> columnList) {
    return isColumnRenamingSupported()
            ? IntStream.rangeClosed(1, columnList.size()).mapToObj(i -> "c" + i).collect(Collectors.toList())
            : quoteIdentifiers(columnList);
  }

  /** Selects every column of the subquery under its original name. */
  private String buildSelectList(final Collection<String> columnList) {
    final List<String> names = quoteIdentifiers(columnList);
    if(! isColumnRenamingSupported()) {
      return StringUtils.join(names, ", ");
    }
    final List<String> references = buildColumnReferences(columnList);
    return IntStream.range(0, names.size()).mapToObj(i -> references.get(i) + " AS " + names.get(i)).collect(Collectors.joining(", "));
  }

  private String buildFrom(final String innerQuery, final Collection<String> columnList) {
    return " FROM ( " + SQLUtils.stripStatementEnd(innerQuery) + "\n ) SUBQUERY "
            + (isColumnRenamingSupported() ? "(" + StringUtils.join(buildColumnReferences(columnList), ", ") + ") " : "");
  }

  /**
   * As buildFrom, plus the position of each row in the report's own order. That order decides between
   * rows with the same value in the sort column, so that pages neither repeat nor skip rows.
   * Not for Oracle, where such rows are in no particular order.
   */
  private String buildNumberedFrom(final String innerQuery, final Collection<String> columnList) {
    return isColumnRenamingSupported()
            ? " FROM ( SELECT SUBQUERY.*, ROW_NUMBER() OVER () AS " + ROW_POSITION + buildFrom(innerQuery, columnList) + ") NUMBERED "
            : buildFrom(innerQuery, columnList);
  }

  private void addOrder(final StringBuilder query, final List<ReportColumn> columns, final ReportQuery reportQuery) {
    final int index = getNames(columns).indexOf(reportQuery.sortColumn()); // the first of columns with the same name
    if(index < 0) {
      throw new BadRequestException("This report has no column '" + reportQuery.sortColumn() + "' to sort by.");
    }
    final ReportColumn column = columns.get(index);
    if(! column.sortable()) {
      throw new BadRequestException("This report cannot be sorted by '" + column.name() + "': values of type " + column.typeName() + " have no order.");
    }
    final String reference = buildColumnReferences(getNames(columns)).get(index);
    // Some collations put all capitals before all other letters.
    final String expression = column.isPlainText() ? "LOWER(" + reference + ")" : reference;
    final String direction = reportQuery.sortDescending() ? " DESC" : " ASC";
    query.append("ORDER BY ").append(databaseUtils.getDetectedDBType() == DatabaseTypeEnum.MYSQL
            ? reference + " IS NULL, " + expression + direction
            : expression + direction + " NULLS LAST");
    if(isColumnRenamingSupported()) {
      query.append(", ").append(ROW_POSITION);
    }
  }

  private void addPredicate(final StringBuilder query, final List<ReportColumn> columns, final ReportQuery reportQuery) {
    if(! reportQuery.isSearch()) {
      return;
    }
    final String columnToFilter = reportQuery.searchColumn();
    final List<String> references = buildColumnReferences(getNames(columns));
    final List<String> values = new ArrayList<>();
    for(int i = 0; i < columns.size(); i++) {
      /* If a column is specified, query against the column(s) of that name only */
      if(StringUtils.isBlank(columnToFilter) ? ! columns.get(i).hidden() : columns.get(i).name().equals(columnToFilter)) {
        values.add(buildSearchableValue(columns.get(i), references.get(i), reportQuery.ignoreCase()));
      }
    }
    if(values.isEmpty()) {
      if(StringUtils.isBlank(columnToFilter)) {
        query.append("WHERE 1 = 0 "); // nothing that is shown can match
      }
      return;
    }
    final String predicate = handleFilterType(FilterTypeEnum.parse(reportQuery.filterType()), reportQuery.ignoreCase() ? "LOWER(:searchText)" : ":searchText");
    query.append("WHERE ").append(values.stream().map(value -> value + " " + predicate).collect(Collectors.joining(" OR "))).append(' ');
  }

  private String buildSearchableValue(final ReportColumn column, final String reference, final boolean ignoreCase) {
    if(! ignoreCase) {
      return "CAST (" + reference + " as " + databaseUtils.getVarcharCastType() + ")";
    }
    return column.isBoolean() ? "CASE WHEN " + reference + " THEN 'yes' WHEN NOT " + reference + " THEN 'no' END"
            : "LOWER(CAST (" + reference + " as " + databaseUtils.getVarcharCastType() + "))";
  }
  
  private String handleFilterType(final FilterTypeEnum filterType, final String parameter) {
    switch(filterType) {
      case CONTAINS:
        return filterType.getSql() + " '%' || " + parameter + " || '%'" + LIKE_ESCAPE_CLAUSE;
        
      case ENDSWITH:
        return filterType.getSql() + " '%' || " + parameter + LIKE_ESCAPE_CLAUSE;
        
      case STARTSWITH:
        return filterType.getSql() + " " + parameter + " || '%'" + LIKE_ESCAPE_CLAUSE;
        
      case EXACT:
        return filterType.getSql() + parameter;
      
      default:
      {
        String error = "Unknown detected filtertype type enum value: " + filterType.getType();
        logger.error(error);
        throw new RuntimeException(error);
      }
    }
  }
  
  /**
   * Column names come from the result set of the report, so they can be any alias:
   * with spaces, capitals or quotes.
   */
  private List<String> quoteIdentifiers(final Collection<String> names) {
    final String quote = databaseUtils.getDetectedDBType() == DatabaseTypeEnum.MYSQL ? "`" : "\"";
    return names.stream().map(name -> quote + name.replace(quote, quote + quote) + quote).collect(Collectors.toList());
  }

  private StringBuilder addPaginationToQuery(StringBuilder currentQuery, final String columnList, boolean hasWhereClause, long page, long rowsPerPage) {
       
    switch(databaseUtils.getDetectedDBType()) {
      case ORACLE:
        final String rownumAlias = "RNUM";
        
        StringBuilder paginationQuery = new StringBuilder(currentQuery.length() + (columnList.length()*2) + 100); // currentQuery length, plus two lots of the columnList for subquerying, plus additional wrapping syntax
        paginationQuery.insert(0, "SELECT ").append(columnList).append(" FROM ( "); // outermost query
        paginationQuery.append(" SELECT rownum ").append(rownumAlias).append(", ").append(columnList).append(" FROM ("); // first inner query with rownum in select 
        paginationQuery.append(currentQuery).append(" ) "); // inner most query (or queries)
        paginationQuery.append( " WHERE ").append(" rownum <= ").append(page * rowsPerPage); // first inner query -- predicate limiting results less than max via rownum
        paginationQuery.append( " ) ");
        paginationQuery.append(" WHERE ").append(rownumAlias).append( " > ").append(page <= 1 ? 0 : ( (page-1) * rowsPerPage));
        return paginationQuery;
        
      case POSTGRES:
      case MYSQL:
        currentQuery.append(" LIMIT ").append(rowsPerPage);
        if(page > 1) {
          currentQuery.append(" OFFSET ").append((page-1) * rowsPerPage);
        }
        break;
        
      case SQLSERVER:
      {
        String error = "Not yet supported. FIXME, TODO SQLServer: " + databaseUtils.getDetectedDBType();
        logger.error(error);
        throw new RuntimeException(error);
      }
      
      default:
      {
        String error = "Unknown detected DB type enum value: " + databaseUtils.getDetectedDBType();
        logger.error(error);
        throw new RuntimeException(error);
      }
    }
    return currentQuery;
  }

}
