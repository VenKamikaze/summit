package org.awiki.kamikaze.summit.dto.render;

import java.util.ArrayList;
import java.util.Collection;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeMap;

import jakarta.persistence.OrderBy;
import jakarta.persistence.Transient;

import org.apache.commons.collections4.CollectionUtils;
import org.awiki.kamikaze.summit.service.field.FieldService;
import org.awiki.kamikaze.summit.service.formatter.FormatEnums;
import org.awiki.kamikaze.summit.util.StringUtils;
import jakarta.validation.constraints.NotBlank;


public class RegionDto implements PageItem<String> {

  private Long                  id;
  private String                codeRegionPosition; // e.g. header,bodyX,footer
  private String                codeRegionType;     // e.g. HTML,SQL,JSP
  private String                codeSourceType;     // e.g. dml_report
  
  @NotBlank(message = "Must not be empty.")
  private String                name;
  
  private Set<String>           source = new LinkedHashSet<>(0);
  
  private Set<PageRegionDto>    pageRegions  = new HashSet<>(0);
  private Set<RegionFieldDto>   regionFields = new LinkedHashSet<>(0);
  private TemplateDto           template;
  
  ////// post-processed page items, not mapped.
  private Collection<PageItem<String>> subPageItems = new LinkedHashSet<>(0);
  
  private ConditionalDto conditional = null;
  private RuntimeException renderError = null; // not mapped: set if processing this region failed
  private boolean        titleRepeatsPage = false;
  private String         content;
  private String         chartType;
  private String         width;          // not mapped: from the PageRegionDto, null for the full width
  private boolean        shown = true;   // not mapped: false if its display condition is not met, or failed
  
  public Long getId() {
    return id;
  }
  public void setId(Long id) {
    this.id = id;
  }
  public String getCodeRegionPosition() {
    return codeRegionPosition;
  }
  public void setCodeRegionPosition(String codeRegionPosition) {
    this.codeRegionPosition = codeRegionPosition;
  }
  public String getCodeRegionType() {
    return codeRegionType;
  }
  public void setCodeRegionType(String codeRegionType) {
    this.codeRegionType = codeRegionType;
  }
  @Override
  public String getName() {
    return name;
  }
  public void setName(String name) {
    this.name = name;
  }
  public Set<String> getSource() {
    return source;
  }
  public void setSource(Set<String> source) {
    this.source = source;
  }

  /** The query of a region that need not have one; null if it has none. */
  @Transient
  public String getFirstSource() {
    return source == null || source.isEmpty() ? null : source.iterator().next();
  }

  /**
   * The query of a report region. TODO: a region has a set of sources but only the first is used.
   */
  @Transient
  public String getReportSource() {
    if(source == null || source.isEmpty()) {
      throw new IllegalStateException("This report region has no source. It needs a SQL query.");
    }
    return source.iterator().next();
  }

  public Set<PageRegionDto> getPageRegions() {
    return pageRegions;
  }
  public void setPageRegions(Set<PageRegionDto> pageRegions) {
    this.pageRegions = pageRegions;
  }
  public Set<RegionFieldDto> getRegionFields() {
    return regionFields;
  }
  public void setRegionFields(Set<RegionFieldDto> regionFields) {
    this.regionFields = regionFields;
  }
  public String getCodeSourceType()
  {
    return codeSourceType;
  }
  public void setCodeSourceType(String codeSourceType)
  {
    this.codeSourceType = codeSourceType;
  }
  
  /** Set if the region's name is also the title of its page: showing it again as a heading adds nothing. */
  public void setTitleRepeatsPage(boolean titleRepeatsPage) {
    this.titleRepeatsPage = titleRepeatsPage;
  }

  public String getContent() {
    return content;
  }
  public void setContent(String content) {
    this.content = content;
  }
  public String getChartType() {
    return chartType;
  }
  public void setChartType(String chartType) {
    this.chartType = chartType;
  }

  @Transient
  public String getWidth() {
    return width;
  }
  public void setWidth(String width) {
    this.width = width;
  }

  @Transient
  public boolean isShown() {
    return shown;
  }
  public void setShown(boolean shown) {
    this.shown = shown;
  }

  public void setSubPageItems(Collection<PageItem<String>> subPageItems) {
    this.subPageItems = subPageItems;
  }
  
  @Override
  public boolean hasChildPageItems()
  {
    return subPageItems.size() > 0;
  }
  
  @Override
  public Collection<PageItem<String>> getChildPageItems()
  {
    return subPageItems;
    /*
    Collection<PageItem<String>> fields = new ArrayList<>(regionFields.size());
    for(RegionFieldDto regionField : regionFields) {
      fields.add(regionField.getField());
    }
    return fields;
    */
  }
  
  @Override
  public String getProcessedSource()
  {
    // TODO Auto-generated method stub
    return null;
  }
  public TemplateDto getTemplate()
  {
    return template;
  }
  public void setTemplate(TemplateDto template)
  {
    this.template = template;
  }

  @Override
  public TemplateDto getTemplateDto()
  {
    return getTemplate();
  }
  
  @Override
  public Map<String, String> getCustomReplacementVariables()
  {
    Map<String, String> result = new TreeMap<String, String>();
    result.put(FormatEnums.REPLACEMENT_REGION_ID_VARIABLE.toString(), getId().toString());
    result.put(FormatEnums.REPLACEMENT_REGION_NAME_VARIABLE.toString(), StringUtils.escapeDataForTemplate(titleRepeatsPage ? "" : Objects.toString(getName(), "")));
    return result;
  }
  
  /** Decides whether the region is shown, see {@link #isShown()}: RegionConditionService evaluates it, before anything in the region runs. */
  @Override
  public ConditionalDto getConditional()
  {
    return conditional;
  }
  
  public void setConditional(ConditionalDto c)
  {
    this.conditional = c;
  }

  /**
   * The failure to show in place of this region, or null if it can be rendered.
   */
  @Transient
  public RuntimeException getRenderError()
  {
    return renderError;
  }

  public void setRenderError(RuntimeException renderError)
  {
    this.renderError = renderError;
  }

  @Transient
  @OrderBy("fieldNum")
  public List<RegionFieldDto> getButtons() {
    return new ArrayList<>(CollectionUtils.select(this.regionFields, FieldService.BUTTONS_PREDICATE));
  }
}
