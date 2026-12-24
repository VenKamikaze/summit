package org.awiki.kamikaze.summit.service.report;

import static org.awiki.kamikaze.summit.domain.Region.REGION_TYPE_REPORT;

import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Set;

import org.apache.commons.collections4.MapUtils;
import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.domain.ApplicationPage;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageRegionDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.mapper.PageMapper;
import org.awiki.kamikaze.summit.mapper.RegionMapper;
import org.awiki.kamikaze.summit.repository.ApplicationPageRepository;
import org.awiki.kamikaze.summit.repository.RegionRepository;
import org.awiki.kamikaze.summit.service.BindVarService;
import org.awiki.kamikaze.summit.service.field.FieldService;
import org.awiki.kamikaze.summit.service.processor.ProxySourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.ReportSourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.util.component.CycleAvoidingMappingContext;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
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
  public void setTransactionManager(PlatformTransactionManager transactionManager) {
    this.metadataTransaction = new TransactionTemplate(transactionManager);
    this.metadataTransaction.setReadOnly(true);
  }

  private static final Logger logger = LoggerFactory.getLogger(PageFilteringServiceImpl.class);

  @Override
  public SourceProcessorResultTable filterPage(long applicationId, long pageId, final String filterType,
      final String searchText, long page, long rowsPerPage, boolean getTotalCount,
      final MultiValueMap<String, String> parameterMap) {
    return filterQueryOnRegion(getReportRegionOfPage(applicationId, pageId), filterType, null,
          searchText, page, rowsPerPage, getTotalCount, parameterMap);
  }

  @Override
  public SourceProcessorResultTable filterPageByColumn(long applicationId, long pageId, final String filterType,
      final String columnName, final String searchText, long page, long rowsPerPage, boolean getTotalCount,
      final MultiValueMap<String, String> parameterMap) {
    return filterQueryOnRegion(getReportRegionOfPage(applicationId, pageId), filterType, columnName,
          searchText, page, rowsPerPage, getTotalCount, parameterMap);
  }

  @Override
  public SourceProcessorResultTable filterRegion(long regionId, final String filterType, final String searchText,
      long page, long rowsPerPage, boolean getTotalCount, final MultiValueMap<String, String> parameterMap) {
    RegionDto region = getReportRegion(regionId);
    return filterQueryOnRegion(region, filterType, null, searchText, page,
        rowsPerPage, getTotalCount, parameterMap);
  }

  @Override
  public SourceProcessorResultTable filterRegionByColumn(long regionId, final String filterType,
      final String columnName, final String searchText, long page, long rowsPerPage, boolean getTotalCount,
      final MultiValueMap<String, String> parameterMap) {
    RegionDto region = getReportRegion(regionId);
    return filterQueryOnRegion(region, filterType, columnName, searchText,
        page, rowsPerPage, getTotalCount, parameterMap);
  }

  private RegionDto getReportRegion(final long regionId) {
    final RegionDto region = metadataTransaction.execute(status -> regionStore.findById(regionId).map(r -> mapper.map(r, new CycleAvoidingMappingContext())))
        .orElseThrow(() -> new ResourceNotFoundException("Region " + regionId + " does not exist."));
    if (! REGION_TYPE_REPORT.equals(region.getCodeRegionType())) {
      throw new ResourceNotFoundException("Region " + regionId + " is not a report region.");
    }
    return region;
  }

  private RegionDto getReportRegionOfPage(final long applicationId, final long pageId) {
    final PageDto pageDto = metadataTransaction.execute(status -> {
      final ApplicationPage appPage = appPageStore.findByApplicationIdAndPageId(applicationId, pageId);
      if (appPage == null) {
        throw new ResourceNotFoundException("Application " + applicationId + ", page " + pageId + " does not exist.");
      }
      return pageMapper.map(appPage.getPage(), new CycleAvoidingMappingContext());
    });
    return pageDto.getPageRegions().stream().map(PageRegionDto::getRegionDto)
        .filter(r -> REGION_TYPE_REPORT.equals(r.getCodeRegionType())).findFirst()
        .orElseThrow(() -> new ResourceNotFoundException("No report region found on " + applicationId + "/" + pageId + "."));
  }

  /**
   * Query all columns in a report with the specified searchText.
   * 
   * @param regionDto
   * @param searchText    - the value to search all columns (using an OR for each
   *                      column)
   * @param page          - which page we are on
   * @param rowsPerPage   - number of rows to show per page
   * @param getTotalCount - only retrieve the total number of records if asked, as
   *                      this can add another expensive query.
   * @return {@link SourceProcessorResultTable}
   */
  private SourceProcessorResultTable filterQueryOnRegion(final RegionDto regionDto, final String filterType,
      final String columnName, final String searchText, long page, long rowsPerPage, boolean getTotalCount,
      final MultiValueMap<String, String> parameterMap) {
    String source = null;
    try {
      source = regionDto.getReportSource();
      FilterTypeEnum.parse(filterType); // reject an unknown one even if there is nothing to search for

      final Collection<String> invalidNumbers = fieldService.findInvalidNumbers(regionDto, parameterMap).values();
      if (! invalidNumbers.isEmpty()) {
        throw new BadRequestException(StringUtils.join(invalidNumbers, " "));
      }

      // TODO passing empty map here -- decide if we want to process associated fields
      // first, or expect that we pass them in as form data?
      final Set<PageItem<String>> fields = fieldService.processFieldsForRender(regionDto.getRegionFields(),
          MapUtils.EMPTY_SORTED_MAP, parameterMap);
      List<BindVar> fieldBindings = bindVarService.createBindVarsFromFields(source,
          fieldService.fieldsToMap(fields));

      regionDto.setSubPageItems(fields);

      ReportSourceProcessorService reportService = sourceProcessors
          .getReportSourceProcessorService(regionDto.getCodeSourceType());
      final Collection<String> columnList = reportService.getColumnList(regionDto.getId(), source, fieldBindings);
      final String filteredQuery = reportSQLQueryBuilder.buildWrapperQuery(source,
          filterType, columnName, columnList, searchText, page, rowsPerPage);
      fieldBindings.addAll(buildParametersForWrapperQuery(columnList.size(), searchText));

      SourceProcessorResultTable resultTable = reportService.querySource(null, filteredQuery, fieldBindings);

      if (getTotalCount) {
        final String countQuery = reportSQLQueryBuilder.buildWrapperCountQuery(source,
            filterType, columnName, columnList, searchText);
        resultTable.setTotalCount(reportService.getTotalRecordCount(countQuery, fieldBindings));
      }

      resultTable.setTemplateDto(regionDto.getTemplateDto());
      return resultTable;
    }
    catch (BadRequestException e) {
      throw e;
    }
    catch (RuntimeException e) {
      throw new PageItemException("region", regionDto.getId(), regionDto.getName(), source, e);
    }
  }

  @SuppressWarnings("serial")
  private List<BindVar> buildParametersForWrapperQuery(final int numColumns, final String searchText) {
    if (StringUtils.isNotEmpty(searchText)) {
      return new ArrayList<BindVar>(numColumns) {
        {
          for (int i = 0; i < numColumns; i++) {
            add(new BindVar(searchText, java.sql.Types.VARCHAR, "searchText"));
          }
        }
      };
    }
    return new ArrayList<BindVar>(0);
  }

}
