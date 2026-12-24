package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.List;

import org.awiki.kamikaze.summit.dto.render.ConditionalDto;
import org.awiki.kamikaze.summit.dto.render.SourceDto;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.util.LinkedMultiValueMap;

@SpringBootTest
class ConditionalEvaluatorServiceImplTest {

    @Autowired
    private ConditionalEvaluatorService service;

    private void assertCondition(boolean expected, String type, String sql) {
        SourceDto source = new SourceDto();
        source.setSource(sql);
        ConditionalDto condition = new ConditionalDto(1, source);
        condition.setSourceTypeCode("dml_selcel");
        condition.setCodeConditionalType(type);
        assertEquals(expected, service.evaluate(condition, new LinkedMultiValueMap<>()), type + " with parameters: " + sql);
        assertEquals(expected, service.evaluate(condition, List.of()), type + " with fields: " + sql);
    }

    @Test
    void rowsExistHoweverManyThereAre() {
        assertCondition(false, "EXISTS", "select 1 where false");
        assertCondition(true, "EXISTS", "select 1");
        assertCondition(true, "EXISTS", "select n, 'x' from generate_series(1, 3) n");
        assertCondition(true, "EXISTS", "select null");
        assertCondition(true, "EXISTS", "select 1 / (3 - n) from (values (1), (2), (3)) v(n)"); // fails if all rows are read
        assertCondition(true, "NOTEXISTS", "select 1 where false");
        assertCondition(false, "NOTEXISTS", "select n, 'x' from generate_series(1, 3) n");
        assertCondition(true, "TEXT_TRUE", "select 'true'");
    }
}
