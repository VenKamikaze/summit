package org.awiki.kamikaze.summit.service.field.processor;

import org.awiki.kamikaze.summit.dto.render.TemplateDto;

public interface TemplateService
{
  /** @return the standard template for this class, not one that a developer added */
  public TemplateDto getTemplateDtoForType(final String className);
}
