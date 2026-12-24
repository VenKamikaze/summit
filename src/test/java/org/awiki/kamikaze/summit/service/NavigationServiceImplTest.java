package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

import org.awiki.kamikaze.summit.service.NavigationServiceImpl.Entry;
import org.junit.jupiter.api.Test;

class NavigationServiceImplTest {

    private static final Entry HOME = new Entry(1L, "Home", "/run/9/1");
    private static final Entry DETAIL = new Entry(2L, "A <b> ##__DATA__##", "/run/9/2?id=1&x=\"");

    private static final String TOGGLE = "<button type=\"button\" class=\"summit-nav-toggle\" aria-expanded=\"false\">Menu</button>";

    @Test
    void onlyBindsNeedParameters() {
        assertTrue(needsParameters("select 1 from t where id = :id"));
        assertTrue(needsParameters("select 'it''s' from t where id=:id -- comment"));
        assertFalse(needsParameters("select id::text, '12:30', to_char(d, 'HH24:MI') as \"a:b\" from t -- see :id\n/* or\n :id */"));
        assertFalse(needsParameters("select 1 from t where owner = :APP_USER"));
        assertTrue(needsParameters("select 1 from t where owner = :APP_USER_ID"));
        assertFalse(NavigationServiceImpl.needsParameters("dml_report", null));
        assertFalse(NavigationServiceImpl.needsParameters("static", "<p style=\"color:red\">Note:this</p>"));
        assertFalse(NavigationServiceImpl.needsParameters(null, ":id"));
    }

    private static boolean needsParameters(String sql) {
        return NavigationServiceImpl.needsParameters("dml_report", sql);
    }

    @Test
    void onlyRelativeHttpAndMailUrlsAreLinks() {
        assertEquals("/app/run/1/2?t=12:30", NavigationServiceImpl.resolveUrl("/run/1/2?t=12:30", "/app"));
        assertEquals("/app/x", NavigationServiceImpl.resolveUrl("##__CONTEXTPATH__##/x", "/app"));
        assertEquals("?a=b:c", NavigationServiceImpl.resolveUrl(" ?a=b:c", ""));
        assertEquals("HTTPS://example.org", NavigationServiceImpl.resolveUrl("HTTPS://example.org", ""));
        assertEquals("mailto:a@example.org", NavigationServiceImpl.resolveUrl("mailto:a@example.org", ""));
        for(String bad : new String[] {null, " ", "javascript:alert(1)", " JavaScript:alert(1)", "java\tscript:alert(1)", "\u0001javascript:x", "data:text/html,x"}) {
            assertNull(NavigationServiceImpl.resolveUrl(bad, ""), bad);
        }
    }

    @Test
    void anApplicationStartsWithAPage() {
        assertTrue(NavigationServiceImpl.isPage("/app/run/-1/2?x=1", "/app"));
        for(String other : new String[] {"/run/1/2", "/app/run/1", "https://example.org/run/1/2", "//example.org/run/1/2", "?a=b"}) {
            assertFalse(NavigationServiceImpl.isPage(other, "/app"), other);
        }
    }

    @Test
    void aLongDefaultListIsGrouped() {
        List<Entry> entries = new ArrayList<>(Collections.nCopies(NavigationServiceImpl.MAX_DEFAULT_ENTRIES, HOME));
        assertEquals(entries, NavigationServiceImpl.groupLongList(entries));
        entries.add(DETAIL);
        List<Entry> grouped = NavigationServiceImpl.groupLongList(entries);
        assertEquals(NavigationServiceImpl.MAX_DEFAULT_ENTRIES, grouped.size());
        assertEquals(List.of(HOME, DETAIL), grouped.get(grouped.size() - 1).children);
    }

    @Test
    void entriesWithoutALinkArePlainText() {
        Entry text = new Entry(3L, "Elsewhere", null);
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\">" + TOGGLE + "<ul><li><span class=\"summit-nav-text\">Elsewhere</span></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(text), 1L, List.of()));
        assertEquals("<nav class=\"summit-breadcrumb\" aria-label=\"Breadcrumb\"><ol><li><span>Elsewhere</span></li>"
                + "<li><span aria-current=\"page\">Home</span></li></ol></nav>",
                NavigationServiceImpl.formatBreadcrumb(List.of(text, HOME)));
    }

    @Test
    void anEntryWithALinkAndChildrenHasBoth() {
        Entry parent = new Entry(1L, "Home", "/run/9/1");
        parent.children.add(new Entry(2L, "Child", "/run/9/2"));
        assertTrue(NavigationServiceImpl.formatNavigation(List.of(parent), 5L, List.of()).contains(
                "<li><a href=\"/run/9/1\">Home</a><button type=\"button\" class=\"summit-nav-group\" aria-expanded=\"false\" aria-label=\"More in Home\"></button>"
                + "<ul><li><a href=\"/run/9/2\">Child</a></li></ul></li>"));
    }

    @Test
    void breadcrumbLinksEveryPageButTheLastAndEscapes() {
        assertEquals("", NavigationServiceImpl.formatBreadcrumb(List.of()));
        assertEquals("<nav class=\"summit-breadcrumb\" aria-label=\"Breadcrumb\"><ol>"
                + "<li><a href=\"/run/9/2?id=1&amp;x=&quot;\">A &lt;b&gt; &#35;&#35;__DATA__##</a></li>"
                + "<li><span aria-current=\"page\">Home</span></li></ol></nav>",
                NavigationServiceImpl.formatBreadcrumb(List.of(DETAIL, HOME)));
    }

    @Test
    void navigationMarksTheCurrentPageAndItsParents() {
        Entry group = new Entry(null, "Group", null);
        group.children.add(HOME);

        assertEquals("", NavigationServiceImpl.formatNavigation(List.of(), 1L, List.of()));
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\">" + TOGGLE + "<ul><li class=\"active\">"
                + "<button type=\"button\" class=\"summit-nav-group\" aria-expanded=\"false\">Group</button>"
                + "<ul><li class=\"active\"><a href=\"/run/9/1\" aria-current=\"page\">Home</a></li></ul></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(group), 1L, List.of()));
    }

    @Test
    void navigationMarksTheClosestPageAboveOneWithoutAnEntry() {
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\">" + TOGGLE + "<ul><li class=\"active\"><a href=\"/run/9/1\">Home</a></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(HOME), 2L, List.of(HOME, DETAIL)));
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\">" + TOGGLE + "<ul><li><a href=\"/run/9/1\">Home</a></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(HOME), 2L, List.of()));
    }
}
