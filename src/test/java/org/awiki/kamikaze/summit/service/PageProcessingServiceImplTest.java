package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.awiki.kamikaze.summit.dto.render.PageProcessingDto;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceDto;
import org.awiki.kamikaze.summit.service.processor.SingularSourceProcessorService;
import org.junit.jupiter.api.Test;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

class PageProcessingServiceImplTest {

    private String branch(String template, MultiValueMap<String, String> params) {
        PageProcessingSourceDto source = new PageProcessingSourceDto();
        source.setPageProcessing(new PageProcessingDto());
        source.setCodeSourceType(SingularSourceProcessorService.BUILT_IN_STATIC_TEXT_TYPE);
        source.setSource(template);
        return new PageProcessingServiceImpl().processBranchSource(source, params);
    }

    @Test
    void staticBranchSubstitutesVariablesButNotLiteralNumbers() {
        MultiValueMap<String, String> params = new LinkedMultiValueMap<>();
        params.add("name", "a&b $1");

        assertEquals("/run/1/2?pageParams=id:0&name=a%26b+%241&x=", branch("/run/1/2?pageParams=id:0&name=:name&x=:missing", params));
    }
}
