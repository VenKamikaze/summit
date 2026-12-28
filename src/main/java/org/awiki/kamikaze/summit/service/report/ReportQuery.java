package org.awiki.kamikaze.summit.service.report;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.exception.BadRequestException;

/**
 * Which rows of a report to get, and in which order.
 *
 * @param filterType     how to compare, see {@link FilterTypeEnum}
 * @param searchColumn   the only column to search in; blank for all
 * @param searchText     blank to get every row. Always literal: % and _ have no special meaning.
 * @param ignoreCase     search what a person sees: ignoring case, and Yes or No for a boolean
 * @param sortColumn     blank for the report's own order
 * @param sortDescending direction for sortColumn
 * @param page           from 1; 0 for all rows
 */
public record ReportQuery(String filterType, String searchColumn, String searchText, boolean ignoreCase,
        String sortColumn, boolean sortDescending, long page, long rowsPerPage) {

  /** @param direction asc (also if blank) or desc */
  public static boolean parseDescending(final String direction) {
    if(StringUtils.isBlank(direction) || "asc".equalsIgnoreCase(direction)) {
      return false;
    }
    if("desc".equalsIgnoreCase(direction)) {
      return true;
    }
    throw new BadRequestException("Unknown _sortDirection '" + direction + "'. Use asc or desc.");
  }

  public boolean isSearch() {
    return StringUtils.isNotEmpty(searchText);
  }

  public boolean isSorted() {
    return StringUtils.isNotEmpty(sortColumn);
  }

  /** The same rows from the first one on, up to a number of rows. */
  public ReportQuery firstRows(final long rows) {
    return new ReportQuery(filterType, searchColumn, searchText, ignoreCase, sortColumn, sortDescending, 1, rows);
  }
}
