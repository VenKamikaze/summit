package org.awiki.kamikaze.summit.service.report;

import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.stream.Collectors;
import java.util.stream.IntStream;

import org.apache.commons.lang3.StringUtils;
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

  private DatabaseUtils databaseUtils;
  
  @Autowired
  public void setDatabaseUtils(DatabaseUtils dbUtils)
  {
    this.databaseUtils = dbUtils;
  }
  
  private static final Logger logger = LoggerFactory.getLogger(SQLReportQueryBuilderServiceImpl.class);

  public String buildWrapperCountQuery(final String innerQuery, final String filterType, final String columnToFilter, final Collection<String> columnList, final String searchText) {
    StringBuilder countQuery = new StringBuilder("SELECT COUNT(1) as TOTALCOUNT").append(buildFrom(innerQuery, columnList));
    if(StringUtils.isNotEmpty(searchText)) {
      addPredicate(countQuery, filterType, columnToFilter, columnList);
    }
    return countQuery.toString(); // if no search is specified, just run the standard query.
  }
  
  public String buildWrapperQuery(final String innerQuery, final String filterType, final String columnToFilter, final Collection<String> columnList, final String searchText,
          long page, long rowsPerPage) {
    if(StringUtils.isEmpty(searchText) && page <= 0) {
      return innerQuery; // if no search is specified, and we are not using pagination, just run the standard query.
    }
    // Always a subquery: the report may have its own LIMIT.
    StringBuilder fullQuery = new StringBuilder("SELECT ").append(buildSelectList(columnList)).append(buildFrom(innerQuery, columnList));
    if(StringUtils.isNotEmpty(searchText)) {
      addPredicate(fullQuery, filterType, columnToFilter, columnList);
    }
    if(page > 0) {
      fullQuery = addPaginationToQuery(fullQuery, StringUtils.join(quoteIdentifiers(columnList), ", "), StringUtils.isNotEmpty(searchText), page, rowsPerPage);
    }
    return fullQuery.toString();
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

  private void addPredicate(StringBuilder query, final String filterType, final String columnToFilter, final Collection<String> columnList) {
    final List<String> names = new ArrayList<>(columnList);
    final List<String> references = buildColumnReferences(columnList);
    if(StringUtils.isNotBlank(columnToFilter)) {
      /* A column is specified - query against the column(s) of that name only */
      references.removeAll(IntStream.range(0, names.size()).filter(i -> ! names.get(i).equals(columnToFilter)).mapToObj(references::get).collect(Collectors.toList()));
      if(references.isEmpty()) {
        return;
      }
    }
    final String predicate = handleFilterType(FilterTypeEnum.parse(filterType), ":searchText");
    query.append("WHERE ").append(references.stream()
            .map(column -> "CAST (" + column + " as " + databaseUtils.getVarcharCastType() + ") " + predicate).collect(Collectors.joining(" OR ")));
  }
  
  private String handleFilterType(final FilterTypeEnum filterType, final String parameterName) {
    String predicate;
    switch(filterType) {
      case CONTAINS:      
        predicate = filterType.getSql() + " '%' || " + parameterName + " || '%' ";
        break;
        
      case ENDSWITH:
        predicate = filterType.getSql() + " '%' || " + parameterName;
        break;
        
      case STARTSWITH:
        predicate = filterType.getSql() + " " + parameterName + " || '%' ";
        break;
        
      case EXACT:
        predicate = filterType.getSql() + parameterName;
        break;
      
      default:
      {
        String error = "Unknown detected filtertype type enum value: " + filterType.getType();
        logger.error(error);
        throw new RuntimeException(error);
      }
    }
    return predicate;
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
