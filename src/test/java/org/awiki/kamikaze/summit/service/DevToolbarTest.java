package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.anyMap;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.security.IdeAccess;
import org.awiki.kamikaze.summit.util.component.VariableManager;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.dao.DataAccessResourceFailureException;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;

class DevToolbarTest
{
    private static final String PAGE = "<html><body>content</body></html>";

    private final SummitGlobalsConfig config = new SummitGlobalsConfig();
    private final IdeAccess ideAccess = mock(IdeAccess.class);
    private final NamedParameterJdbcTemplate jdbc = mock(NamedParameterJdbcTemplate.class);
    private final DevToolbar toolbar = new DevToolbar(config, ideAccess, jdbc, new VariableManager(new HashMap<>(Map.of("##__CONTEXTPATH__##", "/ctx"))));

    @BeforeEach
    void developerOfAnApplication() {
        when(ideAccess.isDeveloper()).thenReturn(true);
        when(jdbc.queryForList(contains("from application where"), anyMap())).thenReturn(List.of(Map.of("name", "Tom & Co", "application_num", 5)));
        when(jdbc.queryForList(contains("page_num"), anyMap())).thenReturn(List.of(Map.of("name", " ", "page_num", 3)));
        when(jdbc.queryForList(contains("page_region"), anyMap())).thenReturn(List.of(Map.of("id", 9L, "name", "\"><script>")));
    }

    @Test
    void goesAtTheEndOfThePage() {
        final String html = toolbar.addTo(PAGE, 1, 2);

        assertTrue(html.startsWith("<html><body>content<link rel=\"stylesheet\" href=\"/ctx/styles/dev-toolbar.css\" /><aside"), html);
        assertTrue(html.endsWith("</script></body></html>"), html);
        assertTrue(html.contains("Tom &amp; Co (5) <span class=\"page\">Page 3</span>"), html);
        assertTrue(html.contains("href=\"/ctx/run/-20000/-23100?pageParams=id:9,pageId:2,applicationId:1\""), html);
        assertFalse(html.contains("\"><script>"), html);
    }

    @Test
    void leavesOtherPagesAlone() {
        assertEquals("<p>a fragment</p>", toolbar.addTo("<p>a fragment</p>", 1, 2));
        assertEquals(PAGE, toolbar.addTo(PAGE, IdeAccess.IDE_APPLICATION_ID, 2));
        when(ideAccess.isIdePage(2)).thenReturn(true);
        assertEquals(PAGE, toolbar.addTo(PAGE, 1, 2));
    }

    @Test
    void isOnlyForThoseWhoMayUseTheIde() {
        when(ideAccess.isDeveloper()).thenReturn(false);

        assertEquals(PAGE, toolbar.addTo(PAGE, 1, 2));
        assertNull(toolbar.findEditLink(failed("region", 9)));
    }

    @Test
    void canBeSwitchedOff() {
        config.setDevToolbar(false);

        assertEquals(PAGE, toolbar.addTo(PAGE, 1, 2));
        assertNull(toolbar.findEditLink(failed("region", 9)));
    }

    @Test
    void doesNotFailWithoutTheDatabase() {
        when(jdbc.queryForList(anyString(), anyMap())).thenThrow(new DataAccessResourceFailureException("down"));
        assertEquals(PAGE, toolbar.addTo(PAGE, 1, 2));
    }

    @Test
    void anErrorLinksToTheInnermostItem() {
        final Exception inField = new PageItemException("region", 9L, "r", null, failed("conditional of field", 7));

        assertEquals("/ctx/run/-20000/-24100?pageParams=id:7,regionId:9", toolbar.findEditLink(inField).url());
        assertEquals("/ctx/run/-20000/-23100?pageParams=id:9", toolbar.findEditLink(failed("region", 9)).url());
        assertEquals("Edit this processing", toolbar.findEditLink(failed("conditional of page processing", 3)).label());
        assertEquals("Edit this validation", toolbar.findEditLink(failed("validation", 3)).label());
        assertNull(toolbar.findEditLink(new IllegalStateException()));
        when(ideAccess.isIdeRegion(9)).thenReturn(true);
        assertNull(toolbar.findEditLink(inField));
    }

    private static PageItemException failed(final String type, final long id) {
        return new PageItemException(type, id, "name", null, new IllegalStateException());
    }
}
