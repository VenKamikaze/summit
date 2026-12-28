package org.awiki.kamikaze.summit.service.field.processor;

import java.util.ArrayList;
import java.util.Collection;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.stream.Collectors;

import org.apache.commons.collections4.ListUtils;
import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.dto.render.DropDownFieldDto;
import org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.dto.render.RegionFieldDto;
import org.awiki.kamikaze.summit.dto.render.SourceDto;
import org.awiki.kamikaze.summit.dto.render.TemplateDto;
import org.awiki.kamikaze.summit.mapper.SourceProcessorResultTableRowMapper;
import org.awiki.kamikaze.summit.repository.FieldRepository;
import org.awiki.kamikaze.summit.service.BindVarService;
import org.awiki.kamikaze.summit.service.field.TemplateFetchForKeyValuePairItemClosure;
import org.awiki.kamikaze.summit.service.processor.ProxySourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.SQLQuerySourceProcessorServiceImpl;
import org.awiki.kamikaze.summit.service.processor.SingularSourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.TabularQuerySourceProcessorService;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResultTable;
import org.awiki.kamikaze.summit.util.component.CycleAvoidingMappingContext;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.util.MultiValueMap;

@Service
public class DropDownFieldProcessorServiceImpl implements FieldProcessorService {

  private ProxySourceProcessorService sourceProcessors;
  private BindVarService bindVarService;
  private SourceProcessorResultTableRowMapper rowToOptionItemMapper;
  private TemplateFetchForKeyValuePairItemClosure templateFetcher;
  
  public static final List<String> RESPONSIBILITIES = new ArrayList<String>(1);
  static {  RESPONSIBILITIES.add(DropDownFieldDto.class.getCanonicalName()); };
  
  @Autowired
  public void setSourceProcessors(ProxySourceProcessorService sourceProcessors) {
    this.sourceProcessors = sourceProcessors;
  }

  @Autowired
  public void setBindVarService(BindVarService bindVarService) {
    this.bindVarService = bindVarService;
  }

  @Autowired
  public void setRowToOptionItemMapper(SourceProcessorResultTableRowMapper rowToOptionItemMapper) {
    this.rowToOptionItemMapper = rowToOptionItemMapper;
  }

  @Autowired
  public void setTemplateFetcher(TemplateFetchForKeyValuePairItemClosure templateFetcher) {
    this.templateFetcher = templateFetcher;
  }



  @Override
  public List<String> getResponsibilities()
  {
    return RESPONSIBILITIES;
  }
  
  @Override
  public HashSet<PageItem<String>> processFieldsForRender(final Collection<RegionFieldDto> regionFieldDtos, final Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, final MultiValueMap<String, String> parameterMap) {
    LinkedHashSet<PageItem<String>> fields = new LinkedHashSet<>();
    
    for(RegionFieldDto regionFieldDto : regionFieldDtos) {
      final FieldDto fieldDto = regionFieldDto.getField();
      fields.add(processFieldForRender(fieldDto, fieldsToPopulate, parameterMap));
    }
    return fields;
  }

  @Override
  public FieldDto processFieldForRender(FieldDto fieldDto,
          Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, MultiValueMap<String, String> parameterMap)
  {
    // process the source content to get the contents of the drop-down
    DropDownFieldDto dropdown = ((DropDownFieldDto)fieldDto);
    dropdown.setOptions(ListUtils.emptyIfNull(fieldDto.getSource()).isEmpty() ? new ArrayList<>()
            : processSource(fieldDto.getSource(), fieldDto.getCodeFieldSourceType(), fieldsToPopulate, parameterMap));
    
    // Default value is optional, if set, then it is the selected option unless there is an actual value below
    if(fieldDto.getDefaultValueSource() != null && fieldDto.getDefaultValueSource().size() > 0)
    {
      dropdown.setKeyAsSelected(dropdown.findKey(processDefault(fieldDto, fieldsToPopulate, parameterMap)));
    }

    // Then check if any pre-region processing if exists - set the option item to selected that corresponds to this
    if (fieldsToPopulate != null && fieldsToPopulate.containsKey(fieldDto.getName()) ) {
      String value = fieldsToPopulate.get(fieldDto.getName()).getFieldValue().getResultValue();
      selectValue(dropdown, value);
    }

    // Parameters in request can override pre-region processing, so next, set the selected option item from the page parameter if it exists
    if(parameterMap.containsKey(dropdown.getName())) {
      String value = parameterMap.get(dropdown.getName()).get(0); // TODO FIXME make this work with multiple values
      selectValue(dropdown, value);
    }

    for(PageItem<String> option : dropdown.getChildPageItems()) {
      setOptionTemplate(dropdown, (DropDownOptionItemDto) option);
    }
    return dropdown;
  }

  /**
   * Selects the current value, which becomes an option of its own if it is not one already:
   * a browser would select the first option instead, and saving the form would store that.
   */
  private void selectValue(final DropDownFieldDto dropdown, final String currentValue) {
    final String value = StringUtils.defaultString(currentValue);
    // A radio group can have no selection
    final boolean needsOption = ! value.isEmpty() || StringUtils.contains(dropdown.getTemplate().getSource(), "<select");
    final String key = dropdown.findKey(value);
    if(key == null && needsOption) {
      dropdown.addOption(new DropDownOptionItemDto(value, value));
    }
    dropdown.setKeyAsSelected(key == null ? value : key);
  }

  /**
   * The options use the child of the field's template that is meant for them, or the one of
   * the standard dropdown.
   */
  private void setOptionTemplate(final DropDownFieldDto dropdown, final DropDownOptionItemDto option) {
    final Optional<TemplateDto> own = dropdown.getTemplate().getChildren().stream()
        .filter(child -> DropDownOptionItemDto.class.getCanonicalName().equals(child.getClassName())).findFirst();
    if(own.isPresent()) {
      option.setTemplate(own.get());
    }
    else {
      templateFetcher.execute(option);
    }
  }
  
  /**
   * @return the key of the default option: the text of a static source, the value of a query for a single
   *   value, or the first column of a query for an option; null if there is none.
   */
  private String processDefault(final FieldDto fieldDto, final Map<String, PageProcessingSourceSelectDto> fieldsToPopulate,
          final MultiValueMap<String, String> parameterMap)
  {
    final String sourceType = fieldDto.getCodeFieldDefaultValueSourceType();
    if(SQLQuerySourceProcessorServiceImpl.RESPONSIBILITIES.contains(sourceType)) {
      final List<DropDownOptionItemDto> options = processSource(fieldDto.getDefaultValueSource(), sourceType, fieldsToPopulate, parameterMap);
      return options.size() == 1 ? options.get(0).getKey() : null;
    }
    final SingularSourceProcessorService processor = sourceProcessors.getSingularSourceProcessorService(sourceType);
    final String source = fieldDto.getDefaultValueSource().get(0).getSource();
    final String value = processor.processSource(source, sourceType,
            bindVarService.createBindVarsForFieldSource(source, fieldsToPopulate, parameterMap)).getResultValue();
    // An authored text can end in a line break, and no key does
    return SingularSourceProcessorService.BUILT_IN_STATIC_TEXT_TYPE.equals(sourceType) ? StringUtils.trim(value) : value;
  }

  private List<DropDownOptionItemDto> processSource(final List<SourceDto> sourceToProcess, final String sourceType,
          final Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, final MultiValueMap<String, String> parameterMap)
  {
    List<DropDownOptionItemDto> items = new ArrayList<>();

    TabularQuerySourceProcessorService processor = sourceProcessors.getTabularSourceProcessorService(sourceType);
    for(SourceDto source : sourceToProcess) {
      SourceProcessorResultTable table = processor.executeQuery(source.getSource(),
              bindVarService.createBindVarsForFieldSource(source.getSource(), fieldsToPopulate, parameterMap));
      
      if(table.getColumns().size() != 2) {
        throw new UnsupportedOperationException("DropDownFields must provide only two columns, a key and a value, in that order.");
      }
      
      items.addAll(table.getBody().stream().map(b -> rowToOptionItemMapper.map(b)).collect(Collectors.toList()));
    }

    return items;
  }
  
}
