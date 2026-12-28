package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import org.awiki.kamikaze.summit.dto.render.ConditionalDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.junit.jupiter.api.Test;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

class RegionConditionServiceTest {

  private final ConditionalEvaluatorService evaluator = mock(ConditionalEvaluatorService.class);
  private final RegionConditionService service = new RegionConditionService(evaluator);
  private final MultiValueMap<String, String> parameters = new LinkedMultiValueMap<>();
  private final RegionDto region = new RegionDto();
  private final ConditionalDto condition = new ConditionalDto();

  @Test
  void aRegionWithoutConditionIsShown() {
    assertTrue(service.isShown(region, parameters));
    verifyNoInteractions(evaluator);
  }

  @Test
  void theConditionDecidesAndMissingParametersAreNull() {
    region.setConditional(condition);
    parameters.add("a", "1");
    when(evaluator.evaluate(eq(condition), argThat((MultiValueMap<String, String> map) ->
        map != null && map.containsKey("missing") && map.getFirst("missing") == null && "1".equals(map.getFirst("a"))))).thenReturn(true);
    assertTrue(service.isShown(region, parameters));
    region.setConditional(new ConditionalDto() {{ setId(2L); }});
    assertFalse(service.isShown(region, parameters));
  }

  @Test
  void aFailingConditionNeverShowsTheRegion() {
    region.setConditional(condition);
    when(evaluator.evaluate(any(), any(MultiValueMap.class))).thenThrow(new IllegalStateException("broken"));
    assertThrows(PageItemException.class, () -> service.isShown(region, parameters));
  }
}
