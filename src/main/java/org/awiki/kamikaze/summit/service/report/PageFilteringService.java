package org.awiki.kamikaze.summit.service.report;

import java.io.IOException;
import java.io.OutputStream;

import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.springframework.util.MultiValueMap;

public interface PageFilteringService {

  /** @param getTotalCount also count all matching rows, which takes another, possibly expensive, query */
  public SourceProcessorResultTable filterRegion(long regionId, final ReportQuery query, boolean getTotalCount, final MultiValueMap<String, String> parameterMap);

  /** The first report of a page. */
  public SourceProcessorResultTable filterPage(long applicationId, long pageId, final ReportQuery query, boolean getTotalCount, final MultiValueMap<String, String> parameterMap);

  /**
   * Writes the rows of a report as CSV, see {@link ReportCsvWriter}: all pages, up to summit.report.csv-max-rows rows.
   */
  public void exportRegion(long regionId, final ReportQuery query, final MultiValueMap<String, String> parameterMap, final CsvDestination destination);

  public interface CsvDestination {
    /** Called once the query has succeeded, so that a failure before that can still be answered as an error. */
    OutputStream open(final String reportName) throws IOException;
  }
}
