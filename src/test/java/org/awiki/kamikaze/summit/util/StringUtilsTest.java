package org.awiki.kamikaze.summit.util;

import java.util.List;
import java.util.Map;
import java.util.Set;

import org.junit.jupiter.api.Test;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class StringUtilsTest {

    @Test
    void testToParameterMap() {
        String pageParams = "key1:value1,key2:value2";
        MultiValueMap<String, String> result = StringUtils.toParameterMap(pageParams);

        assertEquals(2, result.size());
        assertEquals("value1", result.getFirst("key1"));
        assertEquals("value2", result.getFirst("key2"));
    }

    @Test
    void testToParameterMapEmpty() {
        MultiValueMap<String, String> result = StringUtils.toParameterMap("");
        assertTrue(result.isEmpty());
    }

    @Test
    void testToParameterMapNull() {
        MultiValueMap<String, String> result = StringUtils.toParameterMap(null);
        assertTrue(result.isEmpty());
    }

    @Test
    void testToParameterMapEmptyValueAndColonsInValue() {
        MultiValueMap<String, String> result = StringUtils.toParameterMap("id:,url:http://x:80/y,,novalue,:nokey");

        assertEquals(Set.of("id", "url"), result.keySet());
        assertEquals("", result.getFirst("id"));
        assertEquals("http://x:80/y", result.getFirst("url"));
    }

    @Test
    void testToParameterMapMergesRequestParameters() {
        MultiValueMap<String, String> request = new LinkedMultiValueMap<>();
        request.add("pageParams", "id:1");
        request.add("id", "2");
        request.add("name", "x");

        MultiValueMap<String, String> result = StringUtils.toParameterMap("id:1", request, Set.of("pageParams"));

        assertEquals(Map.of("id", List.of("1"), "name", List.of("x")), result);
    }

    @Test
    void testWithoutQueryParametersKeepsOnlyTheBody() {
        // As the servlet container presents ?a%20b=url&onlyUrl=1&bad%zz=1 plus a body of a b=body&c=3
        MultiValueMap<String, String> request = new LinkedMultiValueMap<>();
        request.add("a b", "url");
        request.add("a b", "body");
        request.add("onlyUrl", "1");
        request.add("c", "3");

        assertEquals(Map.of("a b", List.of("body"), "c", List.of("3")),
                StringUtils.withoutQueryParameters(request, "a%20b=url&onlyUrl=1&bad%zz=1"));
        assertEquals(request, StringUtils.withoutQueryParameters(request, null));
    }

    @Test
    void testNormaliseLineBreaks() {
        MultiValueMap<String, String> form = new LinkedMultiValueMap<>();
        form.add("notes", "\r\na\r\n\r\nb\rc\nd\r\n");
        form.add("notes", null);
        form.add("name", "x");

        MultiValueMap<String, String> result = StringUtils.normaliseLineBreaks(form);

        assertEquals("\na\n\nb\nc\nd\n", result.get("notes").get(0));
        assertNull(result.get("notes").get(1));
        assertEquals("x", result.getFirst("name"));
    }

    @Test
    void testEscapeDataForTemplate() {
        assertEquals("&lt;a b=&quot;c&quot;&gt; &amp;amp; &#35;&#35;__DATA__##",
                StringUtils.escapeDataForTemplate("<a b=\"c\"> &amp; ##__DATA__##"));
        assertNull(StringUtils.escapeDataForTemplate(null));
    }
}
