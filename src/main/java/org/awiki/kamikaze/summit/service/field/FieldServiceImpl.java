package org.awiki.kamikaze.summit.service.field;

import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;

import org.apache.commons.collections4.IterableUtils;
import org.apache.commons.collections4.Predicate;
import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.mapper.BindVarMapper;
import org.awiki.kamikaze.summit.constants.FieldConstants;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.dto.render.PageRegionDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.dto.render.RegionFieldDto;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.mapper.FieldMapper;
import org.awiki.kamikaze.summit.repository.FieldRepository;
import org.awiki.kamikaze.summit.service.field.processor.FieldProcessorService;
import org.awiki.kamikaze.summit.service.field.processor.ProxyFieldProcessorService;
import org.awiki.kamikaze.summit.util.component.CycleAvoidingMappingContext;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.annotation.Lazy;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.MultiValueMap;

@Service
public class FieldServiceImpl implements FieldService {

  private FieldRepository repository;
  private FieldMapper mapper;
  //private ProxySourceProcessorService sourceProcessors;
  private ProxyFieldProcessorService fieldProcessors;
  
  public static final List<String> RESPONSIBILITIES = new ArrayList<String>(1);
  static {  RESPONSIBILITIES.add(FieldDto.class.getCanonicalName()); };
  // Since fields all extend (or are) the base impl of FieldDto, this will probably catch every field that doesn't have a specific processor.
  
  @Autowired
  public void setRepository(FieldRepository repository) {
    this.repository = repository;
  }

  @Autowired
  public void setMapper(@Lazy FieldMapper mapper) {
    this.mapper = mapper;
  }

  //@Autowired
  //public void setSourceProcessors(ProxySourceProcessorService sourceProcessors) {
  //  this.sourceProcessors = sourceProcessors;
  //}

  @Autowired
  public void setFieldProcessors(ProxyFieldProcessorService fieldProcessors) {
    this.fieldProcessors = fieldProcessors;
  }

  @Override
  public List<String> getResponsibilities()
  {
    return RESPONSIBILITIES;
  }
  
  public HashSet<FieldDto> processFieldsForRender(final Collection<RegionFieldDto> regionFieldDtos, final Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, final MultiValueMap<String, String> parameterMap) {
    LinkedHashSet<FieldDto> fields = new LinkedHashSet<>();
    
    for(RegionFieldDto regionFieldDto : regionFieldDtos) {
      final FieldDto fieldDto = regionFieldDto.getField();
      try {
        final FieldProcessorService fieldProcessor = fieldProcessors.getFieldProcessorService(fieldDto.getClass().getCanonicalName());
        fields.add(fieldProcessor.processFieldForRender(fieldDto, fieldsToPopulate, parameterMap));
      }
      catch(RuntimeException e) {
        throw new PageItemException("field", fieldDto.getId(), fieldDto.getName(), null, e);
      }
    }
    return fields;
  }

  public FieldDto processFieldForRender(FieldDto fieldDto,
          Map<String, PageProcessingSourceSelectDto> fieldsToPopulate, MultiValueMap<String, String> parameterMap)
  {
    return fieldProcessors.getFieldProcessorService(fieldDto.getClass().getCanonicalName()).processFieldForRender(fieldDto, fieldsToPopulate, parameterMap);
  }
  
  @Override
  public Map<String, PageItem<String>> fieldsToMap(Collection<PageItem<String>> fields)
  {
    final HashMap<String, PageItem<String>> nameFieldMap = new HashMap<>(fields.size());
    for(final PageItem<String> field : fields) {
      nameFieldMap.put(field.getName(), field);
    }
    return nameFieldMap;
  }

  @Override
  public FieldDto findFieldWithName(final RegionDto regionDto, final String name)
  {
    RegionFieldDto rf = IterableUtils.find(regionDto.getRegionFields(), new Predicate<RegionFieldDto>() {
      @Override
      public boolean evaluate(RegionFieldDto rf)
      {
        return rf != null && rf.getField() != null &&
                 name.equals(rf.getField().getName());
      }
    });
    
    if(rf != null) {
      return rf.getField();
    }
    return null;
  }

  @Override
  public Collection<PageItem<String>> getAllFields(PageDto pageDto)
  {
    Collection<PageItem<String>> fields = new LinkedHashSet<>();
    Collection<PageItem<String>> fieldsWithoutValues = new LinkedHashSet<>();
    for(PageRegionDto pr : pageDto.getPageRegions()) {
      final RegionDto region = pr.getRegionDto();
      for(RegionFieldDto rf : region.getRegionFields()) {
        (region.isShown() && region.getRenderError() == null ? fields : fieldsWithoutValues).add(rf.getField());
      }
    }
    // The last field of a name is the one bound in conditionals, and the fields of a
    // region that failed or is not shown must not hide the values of the others.
    fieldsWithoutValues.addAll(fields);
    return fieldsWithoutValues;
  }

  @Override
  public Map<String, String> findInvalidNumbers(final RegionDto region, final MultiValueMap<String, String> parameterMap)
  {
    final Map<String, String> messages = new LinkedHashMap<>();
    for(final RegionFieldDto regionField : region.getRegionFields()) {
      final FieldDto field = regionField.getField();
      final String value = parameterMap.getFirst(field.getName());
      if(FieldConstants.TYPE_NUMBER.equals(field.getCodeFieldType()) && StringUtils.isNotBlank(value) && ! BindVarMapper.isNumber(value)) {
        final boolean labelled = field.getLabel() != null && StringUtils.isNotBlank(field.getLabel().getText());
        messages.put(field.getName(), (labelled ? field.getLabel().getText() : field.getName()) + " must be a number.");
      }
    }
    return messages;
  }

  @Override
  @Transactional(readOnly = true)
  public FieldDto getUnprocessedFieldById(Long fieldId)
  {
    return mapper.map(repository.findById(fieldId).get(), new CycleAvoidingMappingContext());
  }

}
