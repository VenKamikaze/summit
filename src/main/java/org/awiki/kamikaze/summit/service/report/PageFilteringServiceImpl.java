package org.awiki.kamikaze.summit.service.report;

import static org.awiki.kamikaze.summit.domain.Region.REGION_TYPE_REPORT;

import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.UncheckedIOException;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Set;
import java.util.concurrent.Semaphore;
import java.util.function.Function;

import org.apache.commons.collections4.MapUtils;
import org.apache.commons.io.IOUtils;
import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.domain.ApplicationPage;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageRegionDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.exception.ServiceBusyException;
import org.awiki.kamikaze.summit.mapper.PageMapper;
import org.awiki.kamikaze.summit.mapper.RegionMapper;
import org.awiki.kamikaze.summit.repository.ApplicationPageRepository;
import org.awiki.kamikaze.summit.repository.RegionRepository;
import org.awiki.kamikaze.summit.service.BindVarService;
import org.awiki.kamikaze.summit.service.RegionConditionService;
import org.awiki.kamikaze.summit.service.field.FieldService;
import org.awiki.kamikaze.summit.service.processor.ProxySourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.ReportSourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.util.component.CycleAvoidingMappingContext;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Lazy;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.util.MultiValueMap;

@Service
public class PageFilteringServiceImpl implements PageFilteringService {
  private ApplicationPageRepository appPageStore;
  private RegionRepository regionStore;
  private TransactionTemplate metadataTransaction; // gives its connection back before the queries run
  private RegionMapper mapper;
  private PageMapper pageMapper;
  private FieldService fieldService;
  private ProxySourceProcessorService sourceProcessors;
  // private final ProxyFormatterService sourceFormatters;
  private SQLReportQueryBuilderService reportSQLQueryBuilder;
  private BindVarService bindVarService;
  private RegionConditionService regionConditionService;

  @Value("${summit.report.csv-max-rows:10000}")
  private long csvMaxRows;

  /** Each export needs a database connection while it is made; the other ones are for pages. */
  private Semaphore exportSlots;

  @Autowired
  public void setMaxConcurrentExports(@Value("${summit.report.csv-max-concurrent:3}") final int maxConcurrentExports) {
    this.exportSlots = new Semaphore(maxConcurrentExports);
  }

  @Autowired
  public void setAppPageStore(ApplicationPageRepository appPageStore) {
    this.appPageStore = appPageStore;
  }

  @Autowired
  public void setRegionStore(RegionRepository regionStore) {
    this.regionStore = regionStore;
  }

  @Autowired
  public void setMapper(@Lazy RegionMapper mapper) {
    this.mapper = mapper;
  }

  @Autowired
  public void setPageMapper(@Lazy PageMapper pageMapper) {
    this.pageMapper = pageMapper;
  }

  @Autowired
  public void setFieldService(FieldService fieldService) {
    this.fieldService = fieldService;
  }

  @Autowired
  public void setSourceProcessors(ProxySourceProcessorService sourceProcessors) {
    this.sourceProcessors = sourceProcessors;
  }

  @Autowired
  public void setReportSQLQueryBuilder(@Qualifier(value = "reportSQLQueryBuilder") SQLReportQueryBuilderService reportSQLQueryBuilder) {
    this.reportSQLQueryBuilder = reportSQLQueryBuilder;
  }

  @Autowired
  public void setBindVarService(BindVarService bindVarService) {
    this.bindVarService = bindVarService;
  }

  @Autowired
  public void setRegionConditionService(RegionConditionService regionConditionService) {
    this.regionConditionService = regionConditionService;
  }

  @Autowired
  public void setTransactionManager(PlatformTransactionManager transactionManager) {
    this.metadataTransaction = new TransactionTemplate(transactionManager);
    this.metadataTransaction.setReadOnly(true);
  }

  @Override
  public SourceProcessorResultTable filterPage(long applicationId, long pageId, final ReportQuery query,
      boolean getTotalCount, final MultiValueMap<String, String> parameterMap) {
    return filterQueryOnRegion(getReportRegionOfPage(applicationId, pageId, parameterMap), query, getTotalCount, parameterMap);
  }

  @Override
  public SourceProcessorResultTable filterRegion(long regionId, final ReportQuery query,
      boolean getTotalCount, final MultiValueMap<String, String> parameterMap) {
    return filterQueryOnRegion(getReportRegion(regionId, parameterMap), query, getTotalCount, parameterMap);
  }

  /** @throws ResourceNotFoundException also if the region is not shown: then none of its queries may run */
  private RegionDto getReportRegion(final long regionId, final MultiValueMap<String, String> parameterMap) {
    final RegionDto region = metadataTransaction.execute(status -> regionStore.findById(regionId).map(r -> mapper.map(r, new CycleAvoidingMappingContext())))
        .orElseThrow(() -> new ResourceNotFoundException("Region " + regionId + " does not exist."));
    if (! REGION_TYPE_REPORT.equals(region.getCodeRegionType())) {
      throw new ResourceNotFoundException("Region " + regionId + " is not a report region.");
    }
    assertShown(region, parameterMap);
    return region;
  }

  private void assertShown(final RegionDto region, final MultiValueMap<String, String> parameterMap) {
    if (! regionConditionService.isShown(region, parameterMap)) {
      throw new ResourceNotFoundException("Region " + region.getId() + " is not available: its display condition is not met.");
    }
  }

  /** The first report that the page shows. */
  private RegionDto getReportRegionOfPage(final long applicationId, final long pageId, final MultiValueMap<String, String> parameterMap) {
    final PageDto pageDto = metadataTransaction.execute(status -> {
      final ApplicationPage appPage = appPageStore.findByApplicationIdAndPageId(applicationId, pageId);
      if (appPage == null) {
        throw new ResourceNotFoundException("Application " + applicationId + ", page " + pageId + " does not exist.");
      }
      return pageMapper.map(appPage.getPage(), new CycleAvoidingMappingContext());
    });
    RuntimeException reason = null;
    for (final PageRegionDto pageRegion : pageDto.getPageRegions()) {
      final RegionDto region = pageRegion.getRegionDto();
      if (REGION_TYPE_REPORT.equals(region.getCodeRegionType())) {
        try {
          assertShown(region, parameterMap);
          return region;
        }
        catch (ResourceNotFoundException | PageItemException e) { // as on the page, one that fails is not shown
          reason = reason == null ? e : reason;
        }
      }
    }
    throw reason != null ? reason : new ResourceNotFoundException("No report region found on " + applicationId + "/" + pageId + ".");
  }

  private SourceProcessorResultTable filterQueryOnRegion(final RegionDto regionDto, final ReportQuery query,
      final boolean getTotalCount, final MultiValueMap<String, String> parameterMap) {
    return withReport(regionDto, query, parameterMap, report -> {
      final SourceProcessorResultTable resultTable = report.processor.querySource(null,
          reportSQLQueryBuilder.buildWrapperQuery(report.source, report.columns, query), report.bindVars);
      if (getTotalCount) {
        resultTable.setTotalCount(report.processor.getTotalRecordCount(
            reportSQLQueryBuilder.buildWrapperCountQuery(report.source, report.columns, query), report.bindVars));
      }
      resultTable.setColumnInfo(report.columns);
      resultTable.setCsvMaxRows(csvMaxRows);
      resultTable.setTemplateDto(regionDto.getTemplateDto());
      return resultTable;
    });
  }

  @Override
  public CsvExport exportRegion(final long regionId, final ReportQuery query, final MultiValueMap<String, String> parameterMap) {
    if (! exportSlots.tryAcquire()) {
      throw new ServiceBusyException("Other downloads are being prepared. Please try again in a moment.");
    }
    try {
      final RegionDto regionDto = getReportRegion(regionId, parameterMap);
      return withReport(regionDto, query, parameterMap, report -> {
        CsvExport export = null;
        boolean complete = false;
        try {
          export = new CsvExport(regionDto.getName());
          writeCsv(export, report, query);
          complete = true;
          return export;
        }
        catch (IOException e) {
          throw new UncheckedIOException(e);
        }
        finally {
          if (! complete) {
            IOUtils.closeQuietly(export);
          }
        }
      });
    }
    finally {
      exportSlots.release();
    }
  }

  private void writeCsv(final CsvExport export, final Report report, final ReportQuery query) throws IOException {
    final Writer out = new OutputStreamWriter(export.getOutputStream(), StandardCharsets.UTF_8);
    final ReportCsvWriter csv = new ReportCsvWriter(out, report.columns);
    csv.writeHeader();
    // One row more than allowed, to know whether there are more
    final String sql = reportSQLQueryBuilder.buildWrapperQuery(report.source, report.columns, query.firstRows(csvMaxRows + 1));
    report.processor.streamSource(sql, report.bindVars, rs -> {
      try {
        final List<String> values = new ArrayList<>(report.columns.size());
        for (long row = 1; rs.next(); row++) {
          if (row > csvMaxRows) {
            csv.writeTruncated(csvMaxRows);
            break;
          }
          values.clear();
          for (int i = 1; i <= report.columns.size(); i++) {
            values.add(rs.getString(i));
          }
          csv.writeRow(values);
        }
      }
      catch (IOException e) {
        throw new UncheckedIOException(e);
      }
      return null;
    });
    out.flush();
  }

  /** Everything needed to query the report of a region. */
  private static class Report {
    private String source;
    private List<BindVar> bindVars;
    private List<ReportColumn> columns;
    private ReportSourceProcessorService processor;
  }

  /** Prepares the report of a region, runs the action on it, and tells which region failed if it does. */
  private <T> T withReport(final RegionDto regionDto, final ReportQuery query, final MultiValueMap<String, String> parameterMap,
      final Function<Report, T> action) {
    String source = null;
    try {
      source = regionDto.getReportSource();
      FilterTypeEnum.parse(query.filterType()); // reject an unknown one even if there is nothing to search for

      final Collection<String> invalidNumbers = fieldService.findInvalidNumbers(regionDto, parameterMap).values();
      if (! invalidNumbers.isEmpty()) {
        throw new BadRequestException(StringUtils.join(invalidNumbers, " "));
      }

      // TODO passing empty map here -- decide if we want to process associated fields
      // first, or expect that we pass them in as form data?
      final Set<PageItem<String>> fields = fieldService.processFieldsForRender(regionDto.getRegionFields(),
          MapUtils.EMPTY_SORTED_MAP, parameterMap);
      regionDto.setSubPageItems(fields);

      final Report report = new Report();
      report.source = source;
      report.processor = sourceProcessors.getReportSourceProcessorService(regionDto.getCodeSourceType());
      report.bindVars = bindVarService.createBindVarsFromFields(source, fieldService.fieldsToMap(fields));
      report.columns = report.processor.getColumnList(reportSQLQueryBuilder.buildColumnsQuery(source), report.bindVars);
      if (query.isSearch()) {
        report.bindVars.add(new BindVar(reportSQLQueryBuilder.getSearchValue(query), java.sql.Types.VARCHAR, "searchText"));
      }
      return action.apply(report);
    }
    catch (BadRequestException e) {
      throw e;
    }
    catch (RuntimeException e) {
      throw new PageItemException("region", regionDto.getId(), regionDto.getName(), source, e);
    }
  }

}
