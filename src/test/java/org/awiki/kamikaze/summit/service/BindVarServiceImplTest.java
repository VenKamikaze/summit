package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.util.List;
import java.util.Map;

import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.mapper.BindVarMapper;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.awiki.kamikaze.summit.service.processor.result.SourceProcessorResult;
import org.junit.jupiter.api.Test;
import org.mapstruct.factory.Mappers;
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
        assertEquals(List.of("a", "b"), names("select '' where :a = '-' and CAST(NULLIF(:b, '') as DATE) in ('(none)', 'it''s')"));
    }

    @Test
    void skipsLiteralsIdentifiersCommentsAndCasts() {
        assertEquals(List.of("id"), names("select 'it''s :no', \"a:no\", x::text -- :no\n, '10:30' /* :no ' */ where id = :id"));
        assertEquals(List.of("a"), names("select to_char(now(), 'HH24:MI:SS'), ':b', x::text where y = :a"));
    }

    @Test
    void apostrophesInCommentsAndAliasesHideNothing() {
        assertEquals(List.of("id"), names("select name -- the customer's name\n from customer where id = :id"));
        assertEquals(List.of("id"), names("select name as \"Customer's name\" /* don't */ from customer where id = :id"));
    }

    @Test
    void blankFiltersOfAReportAreNull() {
        BindVarServiceImpl service = new BindVarServiceImpl();
        service.setMapper(Mappers.getMapper(BindVarMapper.class));
        FieldDto field = new FieldDto();
        field.setName("person");
        FieldDto.PostProcessedFieldContentDto blank = field.new PostProcessedFieldContentDto();
        blank.setPostProcessedContent("");
        field.setPostProcessedSource(blank);
        String query = "select :person";

        assertNull(service.createBindVarsFromFields(query, Map.of("person", field)).get(0).getValue());
        assertEquals("", service.convertFieldsToBindVars(query, List.of(field)).get(0).getValue());
        MultiValueMap<String, String> params = new LinkedMultiValueMap<>(Map.of("person", List.of("")));
        assertEquals("", service.createVarcharBindVarsFromParameterMap(query, params).get(0).getValue());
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
