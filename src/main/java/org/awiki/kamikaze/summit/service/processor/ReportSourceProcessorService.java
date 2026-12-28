package org.awiki.kamikaze.summit.service.processor;

import java.util.List;
import java.util.stream.Collectors;

import org.awiki.kamikaze.summit.mapper.RegionMapper;
import org.awiki.kamikaze.summit.repository.RegionRepository;
import org.awiki.kamikaze.summit.service.BindVarService;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.service.report.ReportColumn;
import org.awiki.kamikaze.summit.util.SQLUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.cache.annotation.CacheEvict;
import org.springframework.cache.annotation.CachePut;
import org.springframework.cache.annotation.Cacheable;
import org.springframework.context.annotation.Lazy;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.ResultSetExtractor;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.transaction.annotation.Transactional;

public abstract class ReportSourceProcessorService implements TabularQuerySourceProcessorService {
  
  static final Logger logger = LoggerFactory.getLogger(ReportSourceProcessorService.class);
  
  private static final int STREAMING_FETCH_SIZE = 500;

  NamedParameterJdbcTemplate jdbc;
  BindVarService bindVarService;
  RegionMapper regionMapper;
  RegionRepository regionRepo;
  
  @Autowired
  public void setJdbc(NamedParameterJdbcTemplate jdbc) {
    this.jdbc = jdbc;
  }

  @Autowired
  public void setBindVarService(BindVarService bindVarService) {
    this.bindVarService = bindVarService;
  }

  @Autowired
  public void setRegionMapper(@Lazy RegionMapper regionMapper) {
    this.regionMapper = regionMapper;
  }

  @Autowired
  public void setRegionRepo(RegionRepository regionRepo) {
    this.regionRepo = regionRepo;
  }

  /**
   * Cachable list of columns associated with a particular region.
   * @param regionId
   * @param columnsQuery the report's source as a query without rows
   */
  @Cacheable(value="reportColumnList")
  public List<ReportColumn> getColumnList(long regionId, final String columnsQuery, final List<BindVar> bindVars) {
    return getColumns(executeQuery(columnsQuery, bindVars));
  }
  
  static List<ReportColumn> getColumns(final SourceProcessorResultTable table) {
    return table.getColumns().stream()
            .map(c -> new ReportColumn(c.getName(), c.getSqlType(), c.getTypeName())).collect(Collectors.toList());
  }
  
  /**
   * Evicts the cache of column names associated with a particular region.
   * @param regionId
   */
  @CacheEvict(value="reportColumnList", allEntries=true)
  public void clearColumnList(long regionId) {
    logger.info(getClass().getCanonicalName() + ": " + "clearing cache for reportColumnList");
  }
  
  @CachePut(value="reportColumnList", key="regionId")
  List<ReportColumn> updateColumnList(long regionId, List<ReportColumn> columns) 
  {
    logger.info(getClass().getCanonicalName() + ": forcing population of cache \"reportColumnList\" for regionId=" + regionId);
    return columns;
  }
  
  public abstract SourceProcessorResultTable querySource(Long regionId, final String source, List<BindVar> bindVars);

  /**
   * Passes the rows on while they come in, for results that are too large to collect. In a
   * transaction, because the Postgres driver fetches all rows at once without one.
   */
  @Transactional
  public void streamSource(final String source, final List<BindVar> bindVars, final ResultSetExtractor<Void> extractor) {
    final JdbcTemplate streaming = new JdbcTemplate(jdbc.getJdbcTemplate().getDataSource());
    streaming.setFetchSize(STREAMING_FETCH_SIZE);
    new NamedParameterJdbcTemplate(streaming).query(SQLUtils.stripStatementEnd(source),
            new MapSqlParameterSource(bindVarService.convertBindVarsToSqlParameterMap(bindVars)), extractor);
  }
  
  /**
   * Cachable total record count associated with a particular query.
   * @param fullQuery
   * @param bindVars - the bind variables if applicable to the query.
   * @return Long
   */
  @Cacheable(value="totalRecordCount")
  public Long getTotalRecordCount(final String fullQuery, final List<BindVar> bindVars) {
    final SourceProcessorResultTable count = executeQuery(fullQuery,  bindVars);
    return count.getBody().size() > 0 ? Long.parseLong(count.getBody().get(0).getCell(0).getValue()) : 0L;
  }
}
