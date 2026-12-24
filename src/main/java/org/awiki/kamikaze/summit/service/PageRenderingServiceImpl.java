package org.awiki.kamikaze.summit.service;

import static org.awiki.kamikaze.summit.domain.Region.REGION_TYPE_CHART;
import static org.awiki.kamikaze.summit.domain.Region.REGION_TYPE_REPORT;
import static org.awiki.kamikaze.summit.domain.Region.REGION_TYPE_TEXT;

import java.sql.Savepoint;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

import org.apache.commons.lang3.StringEscapeUtils;
import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.domain.ApplicationPage;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageProcessingDto;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceDto;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.dto.render.PageRegionDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.dto.render.RegionFieldDto;
import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.exception.ErrorDescriber;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.mapper.PageMapper;
import org.awiki.kamikaze.summit.repository.ApplicationPageRepository;
import org.awiki.kamikaze.summit.security.NewPasswordFields;
import org.awiki.kamikaze.summit.service.field.FieldService;
import org.awiki.kamikaze.summit.service.formatter.FormatterService;
import org.awiki.kamikaze.summit.service.formatter.InputValue;
import org.awiki.kamikaze.summit.service.formatter.ProxyFormatterService;
import org.awiki.kamikaze.summit.service.processor.ProxySourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.ReportSourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.service.report.SQLReportQueryBuilderService;
import org.awiki.kamikaze.summit.util.component.CycleAvoidingMappingContext;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Lazy;
import org.springframework.stereotype.Service;
import org.springframework.jdbc.core.ConnectionCallback;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

/**
 * This is a top level service that co-ordinates the other sub-services to build up a full page.
 * @author msaun
 *
 */
@Service
public class PageRenderingServiceImpl implements PageRenderingService {
  
  public static final String REQUEST = "REQUEST"; // reserved bind variable for referencing submit actions in a POST.

  public static final String NOTIFICATION_VAR = "##__NOTIFICATION__##"; // page-template placeholder for validation errors / success messages

  private static final Logger log = LoggerFactory.getLogger(PageRenderingServiceImpl.class);

  private ApplicationPageRepository appPageStore;
  private ProxySourceProcessorService sourceProcessors;
  private ProxyFormatterService sourceFormatters;
  private PageMapper pageMapper;
  private BindVarService bindVarService;
  private FieldService fieldService;
  private PageProcessingService pageProcessingService;
  private ValidationService validationService;
  private ErrorDescriber errorDescriber;
  private TransactionTemplate transaction;
  private TransactionTemplate metadataTransaction;
  private NavigationService navigationService;
  private RegionConditionService regionConditionService;
  private RegionContentService regionContentService;
  private NewPasswordFields newPasswordFields;
  private JdbcTemplate jdbc;
  private SQLReportQueryBuilderService reportSQLQueryBuilder;

  
  @Autowired
  public void setAppPageStore(ApplicationPageRepository appPageStore) {
    this.appPageStore = appPageStore;
  }

  @Autowired
  public void setSourceProcessors(@Lazy ProxySourceProcessorService sourceProcessors) {
    this.sourceProcessors = sourceProcessors;
  }

  @Autowired
  public void setSourceFormatters(@Lazy ProxyFormatterService sourceFormatters) {
    this.sourceFormatters = sourceFormatters;
  }

  @Autowired
  public void setPageMapper(@Lazy PageMapper pageMapper) {
    this.pageMapper = pageMapper;
  }

  @Autowired
  public void setBindVarService(BindVarService bindVarService) {
    this.bindVarService = bindVarService;
  }

  @Autowired
  public void setFieldService(FieldService fieldService) {
    this.fieldService = fieldService;
  }

  @Autowired
  public void setPageProcessingService(PageProcessingService pageProcessingService) {
    this.pageProcessingService = pageProcessingService;
  }

  @Autowired
  public void setValidationService(ValidationService validationService) {
    this.validationService = validationService;
  }

  @Autowired
  public void setNavigationService(NavigationService navigationService) {
    this.navigationService = navigationService;
  }

  @Autowired
  public void setReportSQLQueryBuilder(@Qualifier("reportSQLQueryBuilder") SQLReportQueryBuilderService reportSQLQueryBuilder) {
    this.reportSQLQueryBuilder = reportSQLQueryBuilder;
  }

  @Autowired
  public void setNewPasswordFields(NewPasswordFields newPasswordFields) {
    this.newPasswordFields = newPasswordFields;
  }

  @Autowired
  public void setJdbc(JdbcTemplate jdbc) {
    this.jdbc = jdbc;
  }

  @Autowired
  public void setRegionConditionService(RegionConditionService regionConditionService) {
    this.regionConditionService = regionConditionService;
  }

  @Autowired
  public void setRegionContentService(RegionContentService regionContentService) {
    this.regionContentService = regionContentService;
  }

  @Autowired
  public void setErrorDescriber(ErrorDescriber errorDescriber) {
    this.errorDescriber = errorDescriber;
  }

  @Autowired
  public void setTransactionManager(PlatformTransactionManager transactionManager) {
    this.transaction = new TransactionTemplate(transactionManager);
    this.metadataTransaction = new TransactionTemplate(transactionManager);
    this.metadataTransaction.setReadOnly(true);
  }

  /**
   * Overarching method that handles the page rendering
   * This one renders the entire page and all it's contents to a String
   * 1. Maps Page domain and linked objects to a PageDto
   * 2. Calls processPageItems, which gathers the processed page items, and then calls the formatters
   * (in processRegionsForRender) 3. Processes either the region source (ie. report regions) or calls method to process all field content
   * (in processFieldsForRender) 4. Processes each field source into processed content, ordered by sort order
   * (back in processPageItems) 5. Takes the processed content, and calls the appropriate formatter
   * (formatters) 6. Each formatter gets the appropriate template, and builds up a text representation of the page
   *                 appending content at the start of each format call.
   */
  public String renderPageToString(long applicationId, long pageId, final MultiValueMap<String, String> parameterMap) {
    return renderPageToString(applicationId, pageId, parameterMap, Collections.emptyList(), false);
  }

  @Override
  public String renderPageToString(long applicationId, long pageId, final MultiValueMap<String, String> parameterMap,
          final List<String> notificationMessages, final boolean isError) {
    return renderPage(applicationId, pageId, parameterMap, notificationMessages, isError, Collections.emptyMap());
  }

  @Override
  public String renderPageAfterFailedSubmit(long applicationId, long pageId, final MultiValueMap<String, String> submittedFormParams,
          final PageSubmitResult failure) {
    return renderPage(applicationId, pageId, submittedFormParams, failure.getErrors(), true, failure.getFieldErrors());
  }

  private String renderPage(final long applicationId, final long pageId, final MultiValueMap<String, String> parameterMap,
          final List<String> notificationMessages, final boolean isError, final Map<String, List<String>> fieldErrors) {
    final LoadedPage loaded = loadPage(applicationId, pageId);
    final PageDto pageDto = loaded.page();
    separateRepeatedFields(pageDto);
    setFieldErrors(pageDto, parameterMap.getFirst(FieldService.FIELD_SUBMITTED_FORM_NAME), fieldErrors);
    if(! isError) { // otherwise this shows a refused submit again, possibly because of that very value
      final Collection<String> invalidNumbers = findInvalidNumbers(pageDto, parameterMap).values();
      if(! invalidNumbers.isEmpty()) {
        throw new BadRequestException(StringUtils.join(invalidNumbers, " "));
      }
    }
    pageDto.setShellVariables(navigationService.getShellVariables(loaded.application(), pageDto, parameterMap));
    return substituteNotification(renderPageItems(pageDto, parameterMap, isError), notificationMessages, isError);
  }

  private record LoadedPage(Application application, PageDto page) { }

  /**
   * Loads all metadata of the page in a transaction of its own, which then gives its connection back.
   * The sources must run after it: inside it, the first one that fails would make Postgres refuse
   * all others, and next to it, the request would need a second connection while it holds the first.
   */
  private LoadedPage loadPage(final long applicationId, final long pageId) {
    return metadataTransaction.execute(status -> {
      final ApplicationPage appPage = appPageStore.findByApplicationIdAndPageId(applicationId, pageId);
      if(appPage == null) {
        throw pageNotFound(applicationId, pageId);
      }
      return new LoadedPage(appPage.getApplication(), pageMapper.map(appPage.getPage(), new CycleAvoidingMappingContext()));
    });
  }

  /**
   * A field can be in several regions of the page. The first keeps the element ID that scripts
   * know, which is the ID of the field; any further one is a copy with an ID of its own.
   */
  private static void separateRepeatedFields(final PageDto pageDto) {
    final Set<Long> fieldIds = new HashSet<>();
    for(final PageRegionDto pageRegion : pageDto.getPageRegions()) {
      final RegionDto region = pageRegion.getRegionDto();
      for(final RegionFieldDto regionField : region.getRegionFields()) {
        if(! fieldIds.add(regionField.getField().getId())) {
          regionField.setField(regionField.getField().copyForRegion(region.getId()));
        }
      }
    }
  }

  /** Marks the fields of the submitted form only: other forms on the page can have fields of the same name. */
  private void setFieldErrors(final PageDto pageDto, final String submittedFormId, final Map<String, List<String>> fieldErrors) {
    final RegionDto region = fieldErrors.isEmpty() ? null : getRegionWithFormId(pageDto, submittedFormId);
    if(region != null) {
      fieldErrors.forEach((fieldName, errors) -> {
        final FieldDto field = fieldService.findFieldWithName(region, fieldName);
        if(field != null) {
          field.setErrors(errors);
        }
      });
    }
  }

  private ResourceNotFoundException pageNotFound(final long applicationId, final long pageId) {
    return new ResourceNotFoundException("Application " + applicationId + ", page " + pageId + " does not exist.");
  }

  /**
   * Replace the page template's ##__NOTIFICATION__## placeholder with the
   * given messages (HTML-escaped). Pages whose template has no placeholder
   * simply show no notifications.
   */
  private String substituteNotification(final String renderedPage, final List<String> messages, final boolean isError) {
    if(!renderedPage.contains(NOTIFICATION_VAR)) {
      return renderedPage;
    }
    final StringBuilder html = new StringBuilder();
    final String cssClass = isError ? "summit-error" : "summit-success";
    for(final String message : messages) {
      html.append("<div class=\"").append(cssClass).append("\">")
          .append(StringEscapeUtils.escapeHtml4(message)).append("</div>");
    }
    if(isError) {
      html.insert(0, "<div role=\"alert\">").append("</div>");
    }
    return renderedPage.replace(NOTIFICATION_VAR, html.toString());
  }
  

  /**
   * Gathers the collection of PageItems, then applies formatting to all of them.
   * Renders this to a string. 
   * @param pageDto
   * @return
   */
  private String renderPageItems(final PageDto pageDto, final MultiValueMap<String, String> parameterMap, final boolean isError) {
    // Get the collection of pageItems in each region
    //Map<String, List<PageItem<?>>> regionPageItems = processRegionsForRender(pageDto);
    long start = System.nanoTime();
    Map<String, PageProcessingSourceSelectDto> fieldsToPopulate = processPageProcessingSource(pageDto.getPageRenderPreRegionPageProcessings(),
            isError ? parameterMap : withNullForMissing(parameterMap), process -> { });
    long end = System.nanoTime();
    log.info(Thread.currentThread().getStackTrace()[1].getMethodName().toString() + ": processPageRenderSource took: " + (end - start) / 1000000 + "ms");
    
    start = System.nanoTime();
    processRegionsForRender(pageDto, fieldsToPopulate, parameterMap);
    end = System.nanoTime();
    
    log.info(Thread.currentThread().getStackTrace()[1].getMethodName().toString() + ": processRegionsForRender took: " + (end - start) / 1000000 + "ms");
    
    //now start at the page formatter, which will coordinate
    // all sub-page-items through their respective formatters to apply each template
    final StringBuilder builder = new StringBuilder();
    start = System.nanoTime();
    FormatterService service = sourceFormatters.getFormatterService(PageDto.class.getCanonicalName());
    final String result = service.format(builder, pageDto, 0, new HashMap<String,String>(), fieldService.getAllFields(pageDto)).toString();
    end = System.nanoTime();

    log.info(Thread.currentThread().getStackTrace()[1].getMethodName().toString() + ": service.format took: " + (end - start) / 1000000 + "ms");

    return result;

    
    //throw new NotYetImplementedException("Run each pageItem through the formatters here.");
  }
  
  
  /*
  private String processTemplateForRender(final PageDto pageDto) {
    StringBuilder sb = new StringBuilder();
    sb.append(pageDto.getTemplate().getHeaderSource());
    sb.append(processBodyForRender(pageDto));
    sb.append(pageDto.getTemplate().getFooterSource());
    return sb.toString();
  }
  /*
  private String processBodyForRender(final PageDto pageDto) {
    StringBuilder sb = new StringBuilder();
    
    Map<String, List<String>> renderedRegions = processRegionsForRender(pageDto);
    String templateBody = pageDto.getTemplate().getSource();
    for(Map.Entry<String, List<String>> e : renderedRegions.entrySet())
    {
      for(String content : e.getValue())
      {
        sb.append(content);
      }
      templateBody = templateBody.replace(e.getKey(), sb.toString());
    }
    return templateBody;
  }
  */
  /**
   * A page opened without one of its parameters renders as if the parameter were null (e.g. a
   * blank form), as in its region sources. On a submit a missing bind stays an error, also when a
   * refused one is shown again: the form lacks that field, and a blank form would pass for it.
   */
  static MultiValueMap<String, String> withNullForMissing(final MultiValueMap<String, String> parameterMap) {
    return new LinkedMultiValueMap<>(parameterMap) {
      @Override
      public boolean containsKey(final Object key) {
        return true;
      }

      @Override
      public List<String> get(final Object key) {
        final List<String> values = super.get(key);
        return values == null ? Collections.singletonList(null) : values;
      }
    };
  }

  // Map of REGION_POSITION_X to List<String (rendered content)> 
  
  /**
   * Pages can have associated source on page render (a GET request or page render) and on page process (a POST request)
   * This method processes those sources and if any processes populate fields, it will return those field names with their
   * post-processed source.  
   * Each process' conditional is evaluated once, before any of its sources run: the sources may
   * change the data or parameters it depends on.
   * @param pageDto
   * @param onRun is told each process that ran
   * @return Map<String, PageProcessingSourceSelectDto>
   */
  private Map<String, PageProcessingSourceSelectDto> processPageProcessingSource(final Collection<PageProcessingDto> pageProcesses, 
          final MultiValueMap<String, String> parameterMap, final Consumer<PageProcessingDto> onRun) {
    Map<String, PageProcessingSourceSelectDto> allResults = new HashMap<>();
    for(PageProcessingDto process : pageProcesses) {
      String source = null;
      try {
        if(! pageProcessingService.shouldRun(process, parameterMap)) {
          continue;
        }
        for(PageProcessingSourceDto sourceDto : process.getPageProcessingSource()) {
          source = sourceDto.getSource();
          allResults.putAll(pageProcessingService.processSource(sourceDto, parameterMap));
        }
      }
      catch(RuntimeException e) {
        throw processingFailed(process, source, e);
      }
      onRun.accept(process);
    }
    return allResults;
  }
  
  /**
   * @param source the source that was running, null if evaluating the conditional failed
   */
  private PageItemException processingFailed(final PageProcessingDto process, final String source, final RuntimeException cause) {
    return new PageItemException(source == null ? "conditional of page processing" : "page processing", process.getId(),
            process.getCodeProcessingType() + " " + process.getProcessingNum(), source, cause);
  }

  /**
   * Processes the content of each region. A region that fails is marked with the error,
   * which is then rendered in its place; the others are not affected. Nothing of a region
   * runs if its display condition is not met, or fails.
   */
  private void processRegionsForRender(final PageDto pageDto, final Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, final MultiValueMap<String, String> parameterMap)  {
    for(PageRegionDto pageRegionDto : pageDto.getPageRegions() ) {
      RegionDto regionDto = pageRegionDto.getRegionDto();
      regionDto.setTitleRepeatsPage(StringUtils.equalsIgnoreCase(regionDto.getName(), pageDto.getName()));
      regionDto.setWidth(pageRegionDto.getWidth());
      regionDto.setShown(false);
      try {
        if(! regionConditionService.isShown(regionDto, parameterMap)) {
          continue;
        }
        regionDto.setShown(true);
        processRegionForRender(regionDto, fieldsToPopulate, parameterMap);
      }
      catch(RuntimeException e) {
        regionDto.setRenderError(e);
      }
    }
  }

  private void processRegionForRender(final RegionDto regionDto, final Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, final MultiValueMap<String, String> parameterMap) {
    Collection<PageItem<String>> regionItems = new ArrayList<>();
    String source = null;
    try {
      // All regions can contain fields, and we need the fields to determine our bind variables in later queries.
      regionItems.addAll(fieldService.processFieldsForRender(regionDto.getRegionFields(), fieldsToPopulate, parameterMap));
      regionDto.setSubPageItems(regionItems);

      if(REGION_TYPE_REPORT.equals(regionDto.getCodeRegionType()) ) {
        ReportSourceProcessorService reportService = sourceProcessors.getReportSourceProcessorService(regionDto.getCodeSourceType());
        source = regionDto.getReportSource();
        
        // All fields turned into bind variables, with variable name coming from the field name.
        // The browser gets the rows, a page at a time. Here, a query without rows shows mistakes in the source.
        SourceProcessorResultTable resultTable = reportService.querySource(regionDto.getId(), reportSQLQueryBuilder.buildColumnsQuery(source), bindVarService.createBindVarsFromFields(source, fieldService.fieldsToMap(regionItems)));
        
        // m2s: this is creating a double-up of SPRT templates and resulting in two requests per render
        // resultTable.setTemplateDto(regionDto.getTemplateDto());
        
        regionItems.add(resultTable);
      }
      else if(REGION_TYPE_TEXT.equals(regionDto.getCodeRegionType()) || REGION_TYPE_CHART.equals(regionDto.getCodeRegionType())) {
        source = regionDto.getFirstSource();
        final List<PageItem<String>> withContent = new ArrayList<>(regionItems);
        withContent.add(0, regionContentService.getContent(regionDto, bindVarService.createBindVarsFromFields(StringUtils.defaultString(source), fieldService.fieldsToMap(regionItems))));
        regionDto.setSubPageItems(withContent);
      }
      else {
        // Forms consist of their fields only.
        log.debug("Region " + regionDto.getId() + ": no source processing for region type " + regionDto.getCodeRegionType());
      }
    }
    catch(RuntimeException e) {
      throw new PageItemException("region", regionDto.getId(), regionDto.getName(), source, e);
    }
  }

  
  ////////////////////////////////////////////////////////////////////////////////////////////////////
  ///////////////// PAGE PROCESSING ON A POST BELOW //////////////////////////////////////////////////

  // TODO this should be moved to a different service as it's distinct from just rendering a page.
  @Override
  public PageSubmitResult processPageOnSubmit(long applicationId, long pageId, final MultiValueMap<String, String> submittedFormParams)
  {
    final PageDto pageDto = loadPage(applicationId, pageId).page();
    try {
      final List<String> passwordErrors = newPasswordFields.encode(pageDto, submittedFormParams);
      if(! passwordErrors.isEmpty()) {
        final PageSubmitResult result = new PageSubmitResult();
        result.getErrors().addAll(passwordErrors);
        return result;
      }
      return processPageItemsOnSubmit(pageDto, submittedFormParams);
    }
    finally {
      newPasswordFields.remove(pageDto, submittedFormParams);
    }
  }
  
  /**
   * Pages (typically on a POST, but can also be on a GET) can have associated source that advises
   *   if they should branch to another target page.
   * This method processes the branching code, and returns the branchTarget (if any) that the client browser
   *   should be redirected into.
   * Branches evaluate in processing_num order and the first one whose conditional passes and
   *   produces a target wins (matching APEX branch semantics).
   * @return String branchTarget or null
   */
  private String processPageBranch(final Collection<PageProcessingDto> pageProcesses, final MultiValueMap<String, String> parameterMap) {
    for(PageProcessingDto process : pageProcesses) {
      for(PageProcessingSourceDto sourceDto : process.getPageProcessingSource()) {
        final String branchTarget;
        try {
          branchTarget = pageProcessingService.processBranchSource(sourceDto, parameterMap);
        }
        catch(RuntimeException e) {
          throw processingFailed(process, sourceDto.getSource(), e);
        }
        if(branchTarget != null) {
          return branchTarget;
        }
      }
    }
    return null;
  }
  
  /**
   * We validate that the submit action exists as a button in the submitted form.
   * This means forms MUST have a button type matching the name of the submit action
   *   for the action to be valid and processed by summit.
   * @param pageDto
   * @param submittedFormParams
   * @return buttonName or empty if not found.
   */
  private String determineSubmittedButton(final PageDto pageDto, final MultiValueMap<String, String> submittedFormParams) {
    final RegionDto region = getSubmittedForm(pageDto, submittedFormParams);
    if(region != null) {
      for(RegionFieldDto rfButton: region.getButtons()) {
        if(submittedFormParams.containsKey(rfButton.getField().getName())) {
          return rfButton.getField().getName();
        }
      }
    }
    return StringUtils.EMPTY;
  }
  
  /**
   * @return the region of the submitted form. Null unless the submit names exactly one, and that is one of
   * this page with a form: otherwise it could name another region than the one whose condition is not met.
   */
  private RegionDto getSubmittedForm(final PageDto pageDto, final MultiValueMap<String, String> submittedFormParams) {
    final List<String> formIds = submittedFormParams.get(FieldService.FIELD_SUBMITTED_FORM_NAME);
    final RegionDto region = formIds != null && formIds.size() == 1 ? getRegionWithFormId(pageDto, formIds.get(0)) : null;
    return region != null && region.getTemplateDto() != null
        && StringUtils.contains(region.getTemplateDto().getSource(), FieldService.FIELD_SUBMITTED_FORM_NAME) ? region : null;
  }

  private RegionDto getRegionWithFormId(PageDto pageDto, String formId) {
    for(PageRegionDto pr: pageDto.getPageRegions()) {
      if((FieldService.FORM_ID_PREFIX + pr.getRegionDto().getId()).equals(formId)) {
        return pr.getRegionDto();
      }
    }
    return null;
  }
  
  /**
   * Runs the POST lifecycle: determine the submitted button, run validations
   * (a failure aborts here), run POST1 processing (collecting the success
   * messages of the processings that ran), then evaluate branches.
   * Processings and branches share one transaction. If anything fails, nothing is
   * kept: the changes are rolled back, the submitted values are left as they were,
   * and the result has the error to show on the re-rendered page.
   * @param pageDto, Map<String,String> (submittedFormParams)
   * @return PageSubmitResult with either errors or branch target + success messages.
   */
  private PageSubmitResult processPageItemsOnSubmit(final PageDto pageDto, final MultiValueMap<String, String> submittedFormParams) {
    final String submitAction = determineSubmittedButton(pageDto, submittedFormParams);
    submittedFormParams.set(REQUEST, submitAction); // set, not add: a submitted REQUEST parameter must never win. Set it even if it's empty, so we don't get null pointers if :REQUEST is used in a source statement.

    try {
      final PageSubmitResult refused = new PageSubmitResult();
      final RegionDto form = getSubmittedForm(pageDto, submittedFormParams);
      // The processings belong to the page, so they would run. Without conditions, the submit has no button, but is accepted.
      if(form == null && pageDto.getPageRegions().stream().anyMatch(pageRegion -> pageRegion.getRegionDto().getConditional() != null)) {
        log.warn("Submit of page " + pageDto.getId() + " refused: it does not name exactly one form of the page");
        refused.addError("Nothing was changed: this form is not available." + (errorDescriber.isShowDetails()
            ? " A submit must have one " + FieldService.FIELD_SUBMITTED_FORM_NAME + ", which names a form region of this page." : ""), null);
        return refused;
      }
      if(form != null && ! regionConditionService.isShown(form, submittedFormParams)) {
        refused.addError("Nothing was changed: this form is not available." + (errorDescriber.isShowDetails()
            ? " The display condition of the region '" + form.getName() + "' is not met by the submitted values. If it uses a page parameter, the form needs a hidden field for that."
            : ""), null);
        return refused;
      }
      findInvalidNumbers(pageDto, submittedFormParams).forEach((fieldName, message) -> refused.addError(message, fieldName));
      if(! refused.hasErrors()) { // the page's own validations may cast these values to numbers
        validationService.validate(pageDto.getValidations(), submittedFormParams)
            .forEach(failed -> refused.addError(failed.getErrorMessage(), failed.getFieldName()));
      }
      if(refused.hasErrors()) {
        askForPasswordsAgain(pageDto, submittedFormParams, refused);
        return refused; // no processing, no branch: the controller re-renders the page with the errors.
      }

      final MultiValueMap<String, String> pageState = new LinkedMultiValueMap<>(submittedFormParams);
      final PageSubmitResult result = transaction.execute(status -> runPostProcessings(pageDto, pageState));
      submittedFormParams.clear();
      submittedFormParams.putAll(pageState);
      if(result.getBranchTarget() == null) {
        findPasswordNames(pageDto).forEach(submittedFormParams::remove);
      }
      return result;
    }
    catch(RuntimeException e) {
      final String description = errorDescriber.describeFailedSubmit(e);
      if(errorDescriber.isRaisedByAuthor(e)) {
        log.info("Submit of page " + pageDto.getId() + " refused: " + description);
      }
      else {
        log.error("Submit of page " + pageDto.getId() + " failed and was rolled back", e);
      }
      final PageSubmitResult result = new PageSubmitResult();
      result.addError(description, errorDescriber.isRaisedByAuthor(e) ? findFieldAtStartOf(description, pageDto, submittedFormParams) : null);
      askForPasswordsAgain(pageDto, submittedFormParams, result);
      return result;
    }
  }

  /** @return the name of the field of the submitted form whose label the message starts with, null if there is none */
  private String findFieldAtStartOf(final String message, final PageDto pageDto, final MultiValueMap<String, String> submittedFormParams) {
    final RegionDto region = getRegionWithFormId(pageDto, submittedFormParams.getFirst(FieldService.FIELD_SUBMITTED_FORM_NAME));
    if(region == null) {
      return null;
    }
    return region.getRegionFields().stream().map(RegionFieldDto::getField)
        .filter(field -> field.hasLabel() && StringUtils.isNotBlank(field.getLabel().getText()))
        .filter(field -> message.matches("(?is)" + Pattern.quote(field.getLabel().getText().strip()) + "(?!\\w).*"))
        .max(Comparator.comparingInt(field -> field.getLabel().getText().strip().length())) // Name, Name of the page
        .map(FieldDto::getName).orElse(null);
  }

  /**
   * The page never shows a password, also not the one of the refused submit. Without a message,
   * it would get lost: for many forms a blank one means to keep the current password.
   */
  private void askForPasswordsAgain(final PageDto pageDto, final MultiValueMap<String, String> submittedFormParams, final PageSubmitResult refused) {
    final RegionDto region = getRegionWithFormId(pageDto, submittedFormParams.getFirst(FieldService.FIELD_SUBMITTED_FORM_NAME));
    if(region != null) {
      region.getRegionFields().stream().map(RegionFieldDto::getField)
          .filter(field -> InputValue.isPassword(field.getTemplate()) && StringUtils.isNotEmpty(submittedFormParams.getFirst(field.getName())))
          .forEach(field -> refused.addFieldError("Enter the password again.", field.getName()));
    }
  }

  /**
   * What the page loads, by field name. It is empty if loading fails, which the page shows by itself. A savepoint keeps
   * the transaction usable in that case.
   */
  private Map<String, String> loadValues(final PageDto pageDto, final MultiValueMap<String, String> parameterMap) {
    return jdbc.execute((ConnectionCallback<Map<String, String>>) connection -> { // the one of the transaction
      final Map<String, String> values = new HashMap<>();
      final Savepoint savepoint = connection.setSavepoint();
      try {
        processPageProcessingSource(pageDto.getPageRenderPreRegionPageProcessings(), withNullForMissing(parameterMap), process -> { })
            .forEach((name, loaded) -> values.put(name, loaded.getFieldValue() == null ? null : loaded.getFieldValue().getResultValue()));
        connection.releaseSavepoint(savepoint);
      }
      catch(PageItemException e) {
        connection.rollback(savepoint);
        log.info("Page " + pageDto.getId() + " cannot load its values at a submit", e);
      }
      return values;
    });
  }

  /**
   * Without a branch, the page is shown again with the submitted values, and these win over the ones
   * that it loads. A value that a processing just changed in the database must not be hidden by the
   * old one, which the next submit would write back. So this removes the values that the page loads
   * differently than before the processing, except for the parameters it needs to load them. Other
   * input stays, saved or not.
   * A field that the display condition of a region uses gets the new value instead: conditions only know parameters.
   */
  private void removeOutdatedValues(final PageDto pageDto, final MultiValueMap<String, String> pageState,
          final Map<String, String> loadedBefore, final Set<String> selectedNames) {
    final Set<String> needed = new HashSet<>(selectedNames);
    pageDto.getPageRenderPreRegionPageProcessings().forEach(process -> {
      process.getPageProcessingSource().forEach(source -> needed.addAll(BindVarServiceImpl.findBindVarNames(source.getSource())));
      if(process.getConditional() != null && process.getConditional().getSource() != null) {
        needed.addAll(BindVarServiceImpl.findBindVarNames(process.getConditional().getSource().getSource()));
      }
    });
    final Set<String> inConditions = findConditionParameters(pageDto, pageState);
    loadValues(pageDto, pageState).forEach((name, loaded) -> {
      final String value = StringUtils.defaultString(loaded);
      if(! needed.contains(name) && ! value.equals(StringUtils.defaultString(loadedBefore.get(name)))
              && ! value.equals(StringUtils.defaultString(pageState.getFirst(name)))) {
        if(inConditions.contains(name)) {
          pageState.set(name, value);
        }
        else {
          pageState.remove(name);
        }
      }
    });
  }

  /** The fields of the submitted form, so nothing that the user cannot see, that display conditions of regions use. */
  private Set<String> findConditionParameters(final PageDto pageDto, final MultiValueMap<String, String> submittedFormParams) {
    final RegionDto form = getSubmittedForm(pageDto, submittedFormParams);
    final Set<String> names = pageDto.getPageRegions().stream().map(pageRegion -> pageRegion.getRegionDto().getConditional())
        .filter(conditional -> conditional != null && conditional.getSource() != null)
        .flatMap(conditional -> BindVarServiceImpl.findBindVarNames(conditional.getSource().getSource()).stream()).collect(Collectors.toSet());
    names.removeIf(name -> form == null || form.getRegionFields().stream().noneMatch(field -> name.equals(field.getField().getName())));
    return names;
  }

  /** The fields for a password as it was typed, and for the hash of a new one (NewPasswordFields). */
  private static Set<String> findPasswordNames(final PageDto pageDto) {
    return pageDto.getPageRegions().stream().flatMap(pageRegion -> pageRegion.getRegionDto().getRegionFields().stream()).map(RegionFieldDto::getField)
        .filter(field -> InputValue.isPassword(field.getTemplate()) || NewPasswordFields.isNewPassword(field)).map(FieldDto::getName).collect(Collectors.toSet());
  }

  private Map<String, String> findInvalidNumbers(final PageDto pageDto, final MultiValueMap<String, String> parameterMap) {
    final Map<String, String> messages = new LinkedHashMap<>();
    pageDto.getPageRegions().forEach(pageRegion -> messages.putAll(fieldService.findInvalidNumbers(pageRegion.getRegionDto(), parameterMap)));
    return messages;
  }

  private PageSubmitResult runPostProcessings(final PageDto pageDto, final MultiValueMap<String, String> pageState) {
    final PageSubmitResult result = new PageSubmitResult();
    final AtomicBoolean processed = new AtomicBoolean();
    final Map<String, String> loadedBefore = pageDto.getPagePostProcessings().isEmpty() ? Map.of() : loadValues(pageDto, pageState);

    long start = System.nanoTime();
    final Map<String, PageProcessingSourceSelectDto> processedValues = processPageProcessingSource(pageDto.getPagePostProcessings(), pageState, process -> {
      if(StringUtils.isNotBlank(process.getSuccessMessage())) {
        result.getSuccessMessages().add(process.getSuccessMessage());
      }
      processed.set(true);
    });
    long end = System.nanoTime();
    log.info(Thread.currentThread().getStackTrace()[1].getMethodName().toString() + ": processPageProcessingSource took: " + (end - start) / 1000000 + "ms");

    // APEX "returning into item": values a POST1 processing selected into its
    // PAGE_PROCESSING_SOURCE_SELECT rows replace the submitted parameter of the
    // same name, so branches (and the no-branch redirect) see them - e.g. the
    // generated id of a Save INSERT, letting the branch land on the new row.
    final Set<String> selectedNames = new HashSet<>();
    for(final PageProcessingSourceSelectDto selected : processedValues.values()) {
      if(selected.getFieldValue() != null && selected.getFieldValue().getResultValue() != null) {
        pageState.set(selected.getFieldName(), selected.getFieldValue().getResultValue());
        selectedNames.add(selected.getFieldName());
      }
    }

    // What a branch makes is a URL. Not only for what was submitted: a processing may have selected a password.
    findPasswordNames(pageDto).stream().filter(pageState::containsKey).forEach(name -> pageState.set(name, StringUtils.EMPTY));

    start = System.nanoTime();
    result.setBranchTarget(processPageBranch(pageDto.getPagePostProcessingBranches(), pageState));
    end = System.nanoTime();
    log.info(Thread.currentThread().getStackTrace()[1].getMethodName().toString() + ": processPageBranch took: " + (end - start) / 1000000 + "ms");

    if(result.getBranchTarget() == null && processed.get()) {
      removeOutdatedValues(pageDto, pageState, loadedBefore, selectedNames);
    }
    return result;
  }

}
