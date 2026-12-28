package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.util.List;
import java.util.Map;

import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResult;
import org.junit.jupiter.api.Test;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

class BindVarServiceImplTest {

    private static List<String> names(String sql) {
        return List.copyOf(BindVarServiceImpl.findBindVarNames(sql));
    }

    @Test
    void findsBindsWhateverLiteralFollows() {
        assertEquals(List.of("x"), names("select NULLIF(:x, '')"));
        assertEquals(List.of("a", "b"), names("select :a || ' - ' || :b || '%' || :a"));
        assertEquals(List.of("REQUEST"), names("select 'true' where :REQUEST = 'Save'"));
    }

    @Test
    void skipsLiteralsIdentifiersCommentsAndCasts() {
        assertEquals(List.of("id"), names("select 'it''s :no', \"a:no\", x::text -- :no\n, '10:30' /* :no ' */ where id = :id"));
    }

    @Test
    void fieldSourceBindsPreferParametersAndAreNullWhenUnknown() {
        MultiValueMap<String, String> params = new LinkedMultiValueMap<>();
        params.add("id", "1");
        PageProcessingSourceSelectDto populated = new PageProcessingSourceSelectDto();
        populated.setFieldValue(new SourceProcessorResult(0L, 0, "", "populated"));

        List<BindVar> binds = new BindVarServiceImpl().createBindVarsForFieldSource("select :id, :name, :other",
                Map.of("id", populated, "name", populated), params);

        assertEquals("1", binds.get(0).getValue());
        assertEquals("populated", binds.get(1).getValue());
        assertEquals("other", binds.get(2).getBindParameter());
        assertNull(binds.get(2).getValue());
    }
}
