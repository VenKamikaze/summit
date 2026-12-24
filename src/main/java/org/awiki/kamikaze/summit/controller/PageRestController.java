package org.awiki.kamikaze.summit.controller;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Set;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.service.report.CsvExport;
import org.awiki.kamikaze.summit.service.report.PageFilteringService;
import org.awiki.kamikaze.summit.service.report.ReportQuery;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestMethod;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import jakarta.servlet.http.HttpServletResponse;

/**
 * Handles requests for the application home page.
 */
@RestController
public class PageRestController {
	
  private static final Logger logger = LoggerFactory.getLogger(PageRestController.class);

  /** Parameters of this API itself; any other request parameter is a page parameter, as in PageRenderController. */
  private static final Set<String> RESERVED_PARAMETERS = Set.of("filterType", "search", "_ignoreCase", "_sortColumn", "_sortDirection",
          "page", "rows", "pageParams");

  private PageFilteringService filterService;
    
  @Autowired
  public void setFilterService(PageFilteringService filterService) {
    this.filterService = filterService;
  }

  /*
   * Parameters of every method:
   *   filterType, search  exact (default), contains, startsWith or endsWith, and the text to search for in any column
   *   _ignoreCase         true: search what the page shows, so ignoring case, and Yes or No for a boolean
   *   _sortColumn         name of a column in the result; default is the report's own order
   *   _sortDirection      asc (default) or desc
   *   page, rows          page number from 1, and rows per page; without them, or for 0 rows, all rows (not for CSV).
   *                       The total number of rows is only counted if rows is given.
   *   pageParams          page parameters as key:value,key2:value2. Any other request parameter is one too.
   */

  /** One report. */
  @RequestMapping(value = "/api/filter/json/{regionId}", method = { RequestMethod.GET, RequestMethod.POST },
      produces = MediaType.APPLICATION_JSON_VALUE)
  public SourceProcessorResultTable filterRegion(@PathVariable String regionId, @RequestParam final MultiValueMap<String, String> requestParams) {
    logger.info("Hit page /api/filter/json/" + regionId);
    return filterService.filterRegion(Long.parseLong(regionId), toQuery(requestParams, null), requestParams.getFirst("rows") != null, toPageParameters(requestParams));
  }
	
  /** The first report of a page. */
  @RequestMapping(value = "/api/filter/json/{applicationId}/{pageId}", method = { RequestMethod.GET, RequestMethod.POST },
      produces = MediaType.APPLICATION_JSON_VALUE)
  public SourceProcessorResultTable filter(@PathVariable String applicationId, @PathVariable String pageId,
          @RequestParam final MultiValueMap<String, String> requestParams) {
    logger.info("Hit page /api/filter/json/" + applicationId + "/" + pageId);
    return filterService.filterPage(Long.parseLong(applicationId), Long.parseLong(pageId), toQuery(requestParams, null), requestParams.getFirst("rows") != null, toPageParameters(requestParams));
  }
	
  /** The first report of a page, searching only in the column(s) of the given name. */
  @RequestMapping(value = "/api/filter/{applicationId}/{pageId}/{columnName}", method = { RequestMethod.GET, RequestMethod.POST },
      produces = MediaType.APPLICATION_JSON_VALUE)
  public SourceProcessorResultTable filterColumn(@PathVariable String applicationId, @PathVariable String pageId, @PathVariable String columnName,
          @RequestParam final MultiValueMap<String, String> requestParams) {
    logger.info("Hit page /api/filter/" + applicationId + "/" + pageId + "/" + columnName);
    return filterService.filterPage(Long.parseLong(applicationId), Long.parseLong(pageId), toQuery(requestParams, columnName), requestParams.getFirst("rows") != null, toPageParameters(requestParams));
  }

  /** One report as a CSV file. */
  @GetMapping("/api/filter/csv/{regionId}")
  public void exportRegion(@PathVariable String regionId, @RequestParam final MultiValueMap<String, String> requestParams,
          final HttpServletResponse response) throws IOException {
    logger.info("Hit page /api/filter/csv/" + regionId);
    try(CsvExport export = filterService.exportRegion(Long.parseLong(regionId), toQuery(requestParams, null), toPageParameters(requestParams))) {
      final String fileName = StringUtils.defaultIfBlank(StringUtils.strip(StringUtils.defaultString(export.getReportName()).replaceAll("[^\\p{L}\\p{N}._-]+", " "), " ."), "report");
      response.setContentType("text/csv;charset=UTF-8");
      response.setHeader(HttpHeaders.CONTENT_DISPOSITION,
              ContentDisposition.attachment().filename(fileName + ".csv", StandardCharsets.UTF_8).build().toString());
      response.setHeader(HttpHeaders.CACHE_CONTROL, "no-store");
      response.setContentLengthLong(export.getSize());
      export.writeTo(response.getOutputStream());
    }
  }

  private static ReportQuery toQuery(final MultiValueMap<String, String> params, final String searchColumn) {
    if(params.values().stream().flatMap(List::stream).anyMatch(value -> value.indexOf('\0') >= 0)) {
      throw new BadRequestException("A parameter contains a character that cannot be used (code 0).");
    }
    final long rowsPerPage = parseCount(params, "rows");
    final long page = rowsPerPage == 0 ? 0 : parseCount(params, "page");
    return new ReportQuery(params.getFirst("filterType"), searchColumn, params.getFirst("search"), Boolean.parseBoolean(params.getFirst("_ignoreCase")),
            params.getFirst("_sortColumn"), ReportQuery.parseDescending(params.getFirst("_sortDirection")), page, rowsPerPage);
  }

  /** As an int, so that the position of the first row fits in a long. */
  private static long parseCount(final MultiValueMap<String, String> params, final String name) {
    final String value = params.getFirst(name);
    if(value == null) {
      return 0;
    }
    final int count = Integer.parseInt(value);
    if(count < 0) {
      throw new BadRequestException("The parameter " + name + " cannot be negative.");
    }
    return count;
  }

  private static MultiValueMap<String, String> toPageParameters(final MultiValueMap<String, String> params) {
    return org.awiki.kamikaze.summit.util.StringUtils.toParameterMap(params.getFirst("pageParams"), params, RESERVED_PARAMETERS);
  }
}
