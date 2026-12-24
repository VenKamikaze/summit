package org.awiki.kamikaze.summit.service;

import org.awiki.kamikaze.summit.dto.render.ConditionalDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.springframework.stereotype.Service;
import org.springframework.util.MultiValueMap;

/**
 * The display condition of a region. Whatever returns data of a region, or changes data for it,
 * must ask here first, before it runs any source of the region.
 *
 * The binds are the page parameters, as text, and null for one that is missing. Not the values of
 * the region's fields, whose sources must not run yet, nor what the page's render processing
 * selected: the report API does not run that, and would come to another decision than the page.
 *
 * Parameters can be anything that a user writes in the address. Only :APP_USER is known to be true.
 */
@Service
public class RegionConditionService
{
  private final ConditionalEvaluatorService evaluator;

  public RegionConditionService(final ConditionalEvaluatorService evaluator) {
    this.evaluator = evaluator;
  }

  /** @throws PageItemException if the condition fails: the region must not be shown then */
  public boolean isShown(final RegionDto region, final MultiValueMap<String, String> parameterMap) {
    final ConditionalDto conditional = region.getConditional();
    if(conditional == null) {
      return true;
    }
    try {
      return evaluator.evaluate(conditional, PageRenderingServiceImpl.withNullForMissing(parameterMap));
    }
    catch(RuntimeException e) {
      throw new PageItemException("display condition of region", region.getId(), region.getName(),
          conditional.getSource() == null ? null : conditional.getSource().getSource(), e);
    }
  }
}
