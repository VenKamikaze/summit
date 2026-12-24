package org.awiki.kamikaze.summit.dto.render;

import static org.awiki.kamikaze.summit.util.StringUtils.escapeDataForTemplate;

import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

import jakarta.validation.constraints.Size;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.service.formatter.FormatEnums;
import org.springframework.beans.BeanUtils;
import jakarta.validation.constraints.NotBlank;

import com.fasterxml.jackson.annotation.JsonIgnore;


public class FieldDto implements PageItem<String> {
  
  private Long               id;
  private String             name;
  
  @NotBlank(message = "Must not be empty.")
  @Size(max = 10)
  private String                codeFieldType;  // e.g. 'text','number','drop-down',etc
  
  @NotBlank(message = "Must not be empty.")
  @Size(max = 10)
  private String                codeFieldSourceType;

  private List<SourceDto>       source;
  private String                codeFieldDefaultValueSourceType;
  private List<SourceDto>       defaultValueSource;
  private String                notes;
  private String                helpText;
  private String                placeholder;
  private Integer               maxLength;     // enforced by the browser only
  private String                checkedValue;
  private String                uncheckedValue;
  private List<String>          errors = Collections.emptyList(); // of failed validations, unescaped

  @JsonIgnore
  private String                elementId; // if it is not the ID of the field

  @JsonIgnore
  private Set<RegionFieldDto>   regionFields = new HashSet<>(0);
  
  @JsonIgnore
  private TemplateDto           template;
  
  private PostProcessedFieldContentDto postProcessedSource;
  private PostProcessedFieldContentDto postProcessedDefaultValue;
  
  private LabelDto              label = null;
  private ConditionalDto        conditional = new ConditionalDto();
  
  public static final String CHECKED = "checked=\"checked\"";
  public static final String DEFAULT_CHECKED_VALUE = "Y";
  public static final String DEFAULT_UNCHECKED_VALUE = "N";

  public Long getId() {
    return id;
  }

  /** @return the ID of the element in the page, which its label, help and error refer to. */
  public String getElementId() {
    return elementId == null ? String.valueOf(id) : elementId;
  }

  /**
   * A copy for showing a field again in another region of the same page: with its own value and
   * errors, and with element IDs that are unique in the page.
   */
  public FieldDto copyForRegion(final Long regionId) {
    final FieldDto copy = BeanUtils.instantiateClass(getClass());
    BeanUtils.copyProperties(this, copy);
    copy.elementId = regionId + "_" + id;
    if(label != null) {
      copy.label = new LabelDto();
      BeanUtils.copyProperties(label, copy.label);
      copy.label.setField(copy);
    }
    return copy;
  }

  public void setId(Long id) {
    this.id = id;
  }
  @Override
  public String getName() {
    return name;
  }
  public void setName(String name) {
    this.name = name;
  }
  public String getCodeFieldType() {
    return codeFieldType;
  }
  public void setCodeFieldType(String codeFieldType) {
    this.codeFieldType = codeFieldType;
  }
  public String getCodeFieldSourceType() {
    return codeFieldSourceType;
  }
  public void setCodeFieldSourceType(String codeFieldSourceType) {
    this.codeFieldSourceType = codeFieldSourceType;
  }
  public List<SourceDto> getSource() {
    return source;
  }
  public void setSource(List<SourceDto> source) {
    this.source = source;
  }

  public String getCodeFieldDefaultValueSourceType() {
    return codeFieldDefaultValueSourceType;
  }
  public void setCodeFieldDefaultValueSourceType(
      String codeFieldDefaultValueSourceType) {
    this.codeFieldDefaultValueSourceType = codeFieldDefaultValueSourceType;
  }
  public List<SourceDto> getDefaultValueSource() {
    return defaultValueSource;
  }
  public void setDefaultValueSource(List<SourceDto> source) {
    this.defaultValueSource = source;
  }
  public String getNotes() {
    return notes;
  }
  public void setNotes(String notes) {
    this.notes = notes;
  }
  public String getHelpText() {
    return helpText;
  }
  public void setHelpText(String helpText) {
    this.helpText = helpText;
  }
  public String getPlaceholder() {
    return placeholder;
  }
  public void setPlaceholder(String placeholder) {
    this.placeholder = placeholder;
  }
  public Integer getMaxLength() {
    return maxLength;
  }
  public void setMaxLength(Integer maxLength) {
    this.maxLength = maxLength;
  }
  public String getCheckedValue() {
    return StringUtils.defaultIfEmpty(checkedValue, DEFAULT_CHECKED_VALUE);
  }
  public void setCheckedValue(String checkedValue) {
    this.checkedValue = checkedValue;
  }
  public String getUncheckedValue() {
    return StringUtils.defaultIfEmpty(uncheckedValue, DEFAULT_UNCHECKED_VALUE);
  }
  public void setUncheckedValue(String uncheckedValue) {
    this.uncheckedValue = uncheckedValue;
  }
  public List<String> getErrors() {
    return errors;
  }
  public void setErrors(List<String> errors) {
    this.errors = errors;
  }
  public Set<RegionFieldDto> getRegionFields() {
    return regionFields;
  }
  public void setRegionFields(Set<RegionFieldDto> regionFields) {
    this.regionFields = regionFields;
  }


  public PostProcessedFieldContentDto getPostProcessedSource() {
    return postProcessedSource;
  }
  public void setPostProcessedSource(
      PostProcessedFieldContentDto postProcessedSource) {
    this.postProcessedSource = postProcessedSource;
  }
  public PostProcessedFieldContentDto getPostProcessedDefaultValue() {
    return postProcessedDefaultValue;
  }
  public void setPostProcessedDefaultValue(
      PostProcessedFieldContentDto postProcessedDefaultValue) {
    this.postProcessedDefaultValue = postProcessedDefaultValue;
  }
  
  public class PostProcessedFieldContentDto 
  {
    private String postProcessedContent;
    private boolean data = false; // a request parameter or queried value, as opposed to authored source

    public boolean isData() {
      return data;
    }

    public void setData(boolean data) {
      this.data = data;
    }

    public String getPostProcessedContent() {
      return postProcessedContent;
    }

    public void setPostProcessedContent(String postProcessedContent) {
      this.postProcessedContent = postProcessedContent;
    }
    
    public void addPostProcessedContent(String additionalPostProcessedContent) {
      if(this.postProcessedContent == null) {
        this.postProcessedContent = additionalPostProcessedContent;
      }
      else {
        this.postProcessedContent += additionalPostProcessedContent;
      }
    }
    
    @Override
    public String toString() {
      return postProcessedContent;
    }
    
    @Override
    public boolean equals(Object obj) {
      if (obj instanceof PostProcessedFieldContentDto)
      {
        PostProcessedFieldContentDto target = (PostProcessedFieldContentDto) obj;
        if(null != target.toString() && null != this.toString())
        {
          return this.toString().equals(target.toString());
        }
        else
        {
          return (null == target.toString() && null == this.toString());
        }
      }
      return false;
    }
  }

  @Override
  public String getProcessedSource()
  {
    if(postProcessedSource != null) {
      return postProcessedSource.getPostProcessedContent();
    }
    return postProcessedDefaultValue != null ? postProcessedDefaultValue.getPostProcessedContent() : null;
                                         
  }
  
  /**
   * @return true if getProcessedSource() is a data value (from a request parameter
   *   page processing, or a query), which must be escaped when it is put in a template.
   *   False for authored metadata, which may hold markup and replacement variables.
   */
  public boolean isProcessedSourceData()
  {
    final PostProcessedFieldContentDto content = postProcessedSource != null ? postProcessedSource : postProcessedDefaultValue;
    return content != null && content.isData();
  }

  @Override
  public boolean hasChildPageItems()
  {
    return false;
  }
  @SuppressWarnings("unchecked")
  @Override
  public List<PageItem<String>> getChildPageItems()
  {
    return Collections.EMPTY_LIST;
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

  /**
   * Every variable is always present, because these end up in a cache shared with the fields
   * that follow. All values are safe to insert in a template.
   */
  @Override
  public Map<String, String> getCustomReplacementVariables()
  {
    final Map<String, String> vars = new TreeMap<>();
    vars.put(FormatEnums.REPLACEMENT_ATTRIBUTES_VARIABLE.toString(), getInputAttributes());
    vars.put(FormatEnums.REPLACEMENT_HELP_VARIABLE.toString(), hasHelp()
            ? "<div class=\"field-help\" id=\"" + getHelpElementId() + "\">" + escapeDataForTemplate(helpText) + "</div>" : StringUtils.EMPTY);
    vars.put(FormatEnums.REPLACEMENT_FIELD_ERROR_VARIABLE.toString(), errors.isEmpty() ? StringUtils.EMPTY
            : "<div class=\"fielderror\" id=\"" + getErrorElementId() + "\">" + escapeDataForTemplate(String.join(" ", errors)) + "</div>");
    vars.put(FormatEnums.REPLACEMENT_FIELD_NAME_VARIABLE.toString(), escapeDataForTemplate(StringUtils.defaultString(name)));
    vars.put(FormatEnums.REPLACEMENT_LABEL_ID_VARIABLE.toString(), hasLabel() ? label.getElementId() : StringUtils.EMPTY);
    vars.put(FormatEnums.REPLACEMENT_CHECKED_VARIABLE.toString(), isChecked() ? CHECKED : StringUtils.EMPTY);
    vars.put(FormatEnums.REPLACEMENT_CHECKED_VALUE_VARIABLE.toString(), escapeDataForTemplate(getCheckedValue()));
    vars.put(FormatEnums.REPLACEMENT_UNCHECKED_VALUE_VARIABLE.toString(), escapeDataForTemplate(getValueIfUnchecked()));
    return vars;
  }

  private boolean hasHelp()
  {
    return StringUtils.isNotBlank(helpText);
  }

  private String getHelpElementId()
  {
    return getElementId() + "-help";
  }

  private String getErrorElementId()
  {
    return getElementId() + "-error";
  }

  private String getInputAttributes()
  {
    final StringBuilder attributes = new StringBuilder();
    if(StringUtils.isNotEmpty(placeholder)) {
      attributes.append(" placeholder=\"").append(escapeDataForTemplate(placeholder)).append('"');
    }
    // Browsers count characters outside the BMP twice, and would refuse any other change of such a value
    if(maxLength != null && maxLength > 0 && StringUtils.length(getProcessedSource()) <= maxLength) {
      attributes.append(" maxlength=\"").append(maxLength).append('"');
    }
    if(! errors.isEmpty()) {
      attributes.append(" aria-invalid=\"true\"");
    }
    if(hasHelp() || ! errors.isEmpty()) {
      attributes.append(" aria-describedby=\"")
          .append(StringUtils.joinWith(" ", errors.isEmpty() ? null : getErrorElementId(), hasHelp() ? getHelpElementId() : null).trim())
          .append('"');
    }
    return attributes.toString();
  }

  private boolean isChecked()
  {
    return ValueComparison.isSame(getProcessedSource(), getCheckedValue()) && ! getUncheckedValue().equals(getProcessedSource());
  }

  /**
   * What a checkbox submits if it is not checked: a value that means neither checked nor
   * unchecked is passed on, so that saving a form does not change it unnoticed.
   */
  private String getValueIfUnchecked()
  {
    final String value = getProcessedSource();
    return StringUtils.isBlank(value) || isChecked() || ValueComparison.isSame(value, getUncheckedValue()) ? getUncheckedValue() : value;
  }

  @Override
  public ConditionalDto getConditional()
  {
    return conditional;
  }
  
  public void setConditional(ConditionalDto c)
  {
    this.conditional = c;
  }
  
  public boolean hasLabel() {
    return label != null;
  }
  
  public LabelDto getLabel()
  {
    return label;
  }
  
  public void setLabel(LabelDto l)
  {
    this.label = l;
  }
  
}
