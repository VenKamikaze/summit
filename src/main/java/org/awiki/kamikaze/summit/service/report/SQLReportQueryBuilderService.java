package org.awiki.kamikaze.summit.service.report;

import java.util.List;

public interface SQLReportQueryBuilderService
{
  /** Counts the rows that match the search. The search text is the bind :searchText, see {@link #getSearchValue}. */
  public String buildWrapperCountQuery(final String innerQuery, final List<ReportColumn> columns, final ReportQuery query);
  
  /** Gets the rows that match the search, sorted and paged, with the columns in the original order. */
  public String buildWrapperQuery(final String innerQuery, final List<ReportColumn> columns, final ReportQuery query);

  /** Has the columns of the report but no rows. */
  public String buildColumnsQuery(final String innerQuery);

  /** The value for the bind :searchText. */
  public String getSearchValue(final ReportQuery query);
}
