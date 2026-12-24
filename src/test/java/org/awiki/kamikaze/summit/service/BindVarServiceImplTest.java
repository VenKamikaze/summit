package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.List;
import java.util.stream.Collectors;

import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.junit.jupiter.api.Test;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

class BindVarServiceImplTest {

    private List<String> binds(String sql) {
        MultiValueMap<String, String> params = new LinkedMultiValueMap<>();
        List.of("a", "b", "MI", "SS", "text").forEach(name -> params.add(name, "x"));
        return new BindVarServiceImpl().createVarcharBindVarsFromParameterMap(sql, params).stream()
                .map(BindVar::getBindParameter).collect(Collectors.toList());
    }

    @Test
    void findsBindsBeforeAnyLiteral() {
        assertEquals(List.of("a", "b"), binds("select NULLIF(:a, ''), CAST(NULLIF(:b, '') as DATE)"));
        assertEquals(List.of("a", "b"), binds("select '' where :a = '-' and :b in ('(none)', 'it''s')"));
    }

    @Test
    void skipsLiteralsAndCasts() {
        assertEquals(List.of("a"), binds("select to_char(now(), 'HH24:MI:SS'), ':b', x::text where y = :a"));
    }
}
