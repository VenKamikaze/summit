package org.awiki.kamikaze.summit.dto.render;

import java.util.Collection;
import java.util.Collections;
import java.util.Map;

/**
 * What a text or chart region shows, as HTML. Data in it is escaped already; ##__VAR__##s that the
 * author wrote are still to be replaced.
 */
public class RegionContentDto implements PageItem<String>
{
  private static final TemplateDto TEMPLATE = new TemplateDto();
  static {
    TEMPLATE.setSource("##__DATA__##");
  }

  private final RegionDto region;
  private final String html;

  public RegionContentDto(final RegionDto region, final String html) {
    this.region = region;
    this.html = html;
  }

  @Override
  public Object getId() {
    return region.getId();
  }

  @Override
  public String getName() {
    return org.awiki.kamikaze.summit.util.StringUtils.escapeDataForTemplate(region.getName());
  }

  @Override
  public Map<String, String> getCustomReplacementVariables() {
    return Collections.emptyMap();
  }

  @Override
  public boolean hasChildPageItems() {
    return false;
  }

  @Override
  public Collection<PageItem<String>> getChildPageItems() {
    return Collections.emptyList();
  }

  @Override
  public TemplateDto getTemplateDto() {
    return TEMPLATE;
  }

  @Override
  public ConditionalDto getConditional() {
    return null;
  }

  @Override
  public String getProcessedSource() {
    return html;
  }
}
