package org.awiki.kamikaze.summit.service.formatter;

import static org.awiki.kamikaze.summit.service.formatter.FormatEnums.REPLACEMENT_DATA_AND_SUBREGION_VARIABLE;
import static org.awiki.kamikaze.summit.service.formatter.FormatEnums.REPLACEMENT_ID_VARIABLE;
import static org.awiki.kamikaze.summit.service.formatter.FormatEnums.REPLACEMENT_NAME_VARIABLE;
import static org.awiki.kamikaze.summit.util.StringUtils.escapeDataForTemplate;

import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Objects;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto;
import org.awiki.kamikaze.summit.dto.render.LabelDto;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.RegionContentDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.dto.render.TemplateDto;
import org.awiki.kamikaze.summit.exception.ErrorDescriber;
import org.awiki.kamikaze.summit.exception.ErrorDescription;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.security.CsrfTokenProvider;
import org.awiki.kamikaze.summit.service.ConditionalEvaluatorService;
import org.awiki.kamikaze.summit.service.DevToolbar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.util.component.VariableManager;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Lazy;
import org.springframework.stereotype.Service;

@Service
public class GenericFormatterServiceImpl implements GenericFormatterService
{
  private static final Logger logger = LoggerFactory.getLogger(GenericFormatterService.class);
  
  private VariableManager summitGlobalsVariableManager;
  private ProxyFormatterService formatters;
  private ConditionalEvaluatorService conditionalService;
  private ErrorDescriber errorDescriber;
  private DevToolbar devToolbar;
  
  public static final List<String> RESPONSIBILITIES = new ArrayList<String>(6);
  static {  RESPONSIBILITIES.add(PageDto.class.getCanonicalName());
            RESPONSIBILITIES.add(RegionDto.class.getCanonicalName());
            RESPONSIBILITIES.add(RegionContentDto.class.getCanonicalName());
            RESPONSIBILITIES.add(LabelDto.class.getCanonicalName());
            RESPONSIBILITIES.add(DropDownOptionItemDto.class.getCanonicalName());
            RESPONSIBILITIES.add(SourceProcessorResultTable.class.getCanonicalName());
            RESPONSIBILITIES.add(SourceProcessorResultTable.HeaderRow.class.getCanonicalName()); 
            RESPONSIBILITIES.add(SourceProcessorResultTable.Row.class.getCanonicalName()); 
            RESPONSIBILITIES.add(SourceProcessorResultTable.Cell.class.getCanonicalName()); };
  
  @Value("${summit.csrf-key-name}")
  private String csrfReplacementVariableKey;

  private CsrfTokenProvider csrfTokenProvider;

  @Autowired
  private void setCsrfTokenProvider(CsrfTokenProvider provider) {
    this.csrfTokenProvider = provider;
  }
  
  @Autowired
  @Qualifier("summit-base")
  public void setVariableManager(VariableManager variableManager) {
    this.summitGlobalsVariableManager = variableManager;
  }

  @Autowired
  public void setFormatters(@Lazy ProxyFormatterService formatters) {
    this.formatters = formatters;
  }

  @Autowired
  public void setConditionalService(ConditionalEvaluatorService conditionalService) {
    this.conditionalService = conditionalService;
  }

  @Autowired
  public void setErrorDescriber(ErrorDescriber errorDescriber) {
    this.errorDescriber = errorDescriber;
  }

  @Autowired
  public void setDevToolbar(DevToolbar devToolbar) {
    this.devToolbar = devToolbar;
  }

  @Override
  public List<String> getResponsibilities()
  {
    return RESPONSIBILITIES;
  }

  @Override
  public StringBuilder format(StringBuilder builder, PageItem<String> item, int insertAt, Map<String, String> replacementVariableCache, 
          final Collection<PageItem<String>> pageFields)
  {
    replacementVariableCache.putAll(item.getCustomReplacementVariables());
    
    // If condition says to not render this item, then return immediately. The one of a region was evaluated before its queries ran.
    if(item.getConditional() != null && ! (item instanceof RegionDto)) {
      if(! conditionalService.evaluate(item.getConditional(), pageFields) ) {
        return builder;
      }
    }
    
    final TemplateDto template = item.getTemplateDto(); 
    // A template can be null, for example with Mustache templating you can handle Row/HeaderRow/Cell objects at a higher level template
    if(null != template) {
      logger.debug("Formatting item : " + item.getClass().getCanonicalName());
      String templateSource = replaceInternalVariables(template.getSource(), item, replacementVariableCache);
      templateSource = replaceApplicationVariables(templateSource, summitGlobalsVariableManager.getReplacementVars());
      String processedSource = item.getProcessedSource() == null ? StringUtils.EMPTY : replaceInternalVariables(item.getProcessedSource(), item, replacementVariableCache);
      processedSource = replaceApplicationVariables(processedSource, summitGlobalsVariableManager.getReplacementVars());
      int templateSourceReplaceLocation = templateSource.indexOf(REPLACEMENT_DATA_AND_SUBREGION_VARIABLE.toString()) == -1 ? 0 : templateSource.indexOf(REPLACEMENT_DATA_AND_SUBREGION_VARIABLE.toString());
      int nextInsertAt = templateSourceReplaceLocation + insertAt;
      builder.insert(insertAt, templateSource.replace(REPLACEMENT_DATA_AND_SUBREGION_VARIABLE.toString(), processedSource));
      logger.trace("Builder (" + item.getClass().getCanonicalName() + "): " + builder.toString());
  
      if(item.hasChildPageItems()) {
      	List<PageItem<String>> items = new ArrayList<>(new ArrayList<>(item.getChildPageItems()));
      	Collections.reverse(items);
      	final boolean sideBySide = items.stream().anyMatch(i -> i instanceof RegionDto region && region.getWidth() != null);
      	if(sideBySide) {
      	  builder.insert(nextInsertAt, "</div>");
      	}
        for(PageItem<String> innerItem : items ) {
          if(innerItem instanceof RegionDto) {
            final CharSequence region = formatRegion((RegionDto) innerItem, replacementVariableCache, pageFields);
            builder.insert(nextInsertAt, sideBySide && region.length() > 0
                ? "<div class=\"summit-region summit-region-" + Objects.toString(((RegionDto) innerItem).getWidth(), "full") + "\">" + region + "</div>" : region);
            continue;
          }
          FormatterService<PageItem<?>> formatter = formatters.getFormatterService(innerItem.getClass().getCanonicalName());
          formatter.format(builder, innerItem, nextInsertAt, replacementVariableCache, pageFields);
        }
        if(sideBySide) {
          builder.insert(nextInsertAt, "<div class=\"summit-regions\">");
        }
      }
    }
    else {
      logger.debug("Got null template for item: " + item.getClass().getCanonicalName());
    }

    return builder;
  }
  
  /**
   * Formats a region on its own, so that one that fails can be replaced by an error
   * message without affecting the rest of the page. Empty for a region that is not shown.
   * If its condition failed, only those who may see error details are told.
   */
  private CharSequence formatRegion(final RegionDto region, final Map<String, String> replacementVariableCache, final Collection<PageItem<String>> pageFields) {
    RuntimeException error = region.getRenderError();
    if(! region.isShown() && error == null) {
      return StringUtils.EMPTY;
    }
    if(error == null) {
      try {
        final FormatterService<PageItem<?>> formatter = formatters.getFormatterService(region.getClass().getCanonicalName());
        return formatter.format(new StringBuilder(), region, 0, replacementVariableCache, pageFields);
      }
      catch(RuntimeException e) {
        error = new PageItemException("region", region.getId(), region.getName(), null, e);
      }
    }
    logger.error("Failed to render region " + region.getId(), error);
    if(! region.isShown() && ! errorDescriber.isShowDetails()) {
      return StringUtils.EMPTY;
    }
    final ErrorDescription description = errorDescriber.describe(error, "This part of the page could not be displayed.");
    final StringBuilder html = new StringBuilder("<div class=\"region\" id=\"regionError-").append(region.getId())
        .append("\"><div class=\"summit-error\"><div>").append(escapeDataForTemplate(description.message())).append("</div>");
    if(description.location() != null) {
      html.append("<div>In ").append(escapeDataForTemplate(description.location())).append("</div>");
    }
    if(description.source() != null) {
      html.append("<details><summary>Source</summary><pre>").append(escapeDataForTemplate(description.source())).append("</pre></details>");
    }
    final DevToolbar.EditLink edit = devToolbar.findEditLink(error);
    if(edit != null) {
      html.append("<div><a href=\"").append(escapeDataForTemplate(edit.url())).append("\">").append(edit.label()).append("</a></div>");
    }
    return html.append("</div></div>");
  }

  /**
   * 
   * @param builder
   * @param item
   * @param replacementVariableCache - a running cache that is built up of unique replacement variables per PageItem processed.
   * @return recalculated length of insertAt variable after replacements have run.
   */
  private String replaceInternalVariables(String templateSource, final PageItem<String> item, final Map<String, String> replacementVariableCache) {
    for(Map.Entry<String, String> kvp : replacementVariableCache.entrySet()) {
      templateSource = StringUtils.replace(templateSource, kvp.getKey(), kvp.getValue());
    }
    templateSource = StringUtils.replace(templateSource, REPLACEMENT_NAME_VARIABLE.toString(), item.getName() );
    return StringUtils.replace(templateSource, REPLACEMENT_ID_VARIABLE.toString(), item.getId().toString());
  }
  
  String replaceApplicationVariables(String templateSource, Map<String,String> replacementVariables) {
    String processedString = templateSource;
    for(Map.Entry<String,String> me : replacementVariables.entrySet()) {
      processedString = StringUtils.replace(processedString, me.getKey(), me.getValue());
    }
    if(processedString.contains(csrfReplacementVariableKey)) {
      processedString = StringUtils.replace(processedString, csrfReplacementVariableKey, csrfTokenProvider.getCsrfTokenValue());
    }
    return processedString;
  }

}
