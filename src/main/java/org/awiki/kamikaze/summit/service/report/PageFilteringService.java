package org.awiki.kamikaze.summit.service.report;

import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.springframework.util.MultiValueMap;

public interface PageFilteringService {

  /** @param getTotalCount also count all matching rows, which takes another, possibly expensive, query */
  public SourceProcessorResultTable filterRegion(long regionId, final ReportQuery query, boolean getTotalCount, final MultiValueMap<String, String> parameterMap);

  /** The first report of a page. */
  public SourceProcessorResultTable filterPage(long applicationId, long pageId, final ReportQuery query, boolean getTotalCount, final MultiValueMap<String, String> parameterMap);

  /**
   * Gets the rows of a report as CSV, see {@link ReportCsvWriter}: all pages, up to summit.report.csv-max-rows rows.
   * The database is not needed any more once this returns. The caller closes the result.
   * @throws org.awiki.kamikaze.summit.exception.ServiceBusyException if summit.report.csv-max-concurrent others are being made
   */
  public CsvExport exportRegion(long regionId, final ReportQuery query, final MultiValueMap<String, String> parameterMap);
}
