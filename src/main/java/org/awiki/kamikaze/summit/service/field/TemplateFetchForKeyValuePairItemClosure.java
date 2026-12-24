package org.awiki.kamikaze.summit.service.field;

import org.apache.commons.collections4.Closure;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.TemplateDto;
import org.awiki.kamikaze.summit.dto.render.field.KeyValuePairItem;
import org.awiki.kamikaze.summit.service.field.processor.TemplateService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

/**
 * Gives the options of a dropdown their template: the child of the field's own template
 * that is for the option class, or else the standard one. Never by class name alone, as
 * other applications can have templates for the same class.
 */
@Component
public class TemplateFetchForKeyValuePairItemClosure
{
  static final long STANDARD_OPTION_TEMPLATE_ID = -1063;

  private TemplateService templateService;

  // Local Template cache for speed
  private volatile TemplateDto standardTemplate;

  @Autowired
  public void setTemplateService(TemplateService templateService) {
    this.templateService = templateService;
  }

  public Closure<PageItem<String>> forField(final FieldDto field)
  {
    return item -> ((KeyValuePairItem) item).setTemplate(findTemplate(field.getTemplateDto(), item.getClass().getCanonicalName()));
  }

  private TemplateDto findTemplate(final TemplateDto fieldTemplate, final String className)
  {
    if(fieldTemplate != null && fieldTemplate.getChildren() != null) {
      for(TemplateDto child : fieldTemplate.getChildren()) {
        if(className.equals(child.getClassName())) {
          return child;
        }
      }
    }
    if(standardTemplate == null) {
      standardTemplate = templateService.getTemplateDto(STANDARD_OPTION_TEMPLATE_ID);
    }
    return standardTemplate;
  }
}
