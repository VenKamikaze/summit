package org.awiki.kamikaze.summit.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;

import org.awiki.kamikaze.summit.service.NavigationServiceImpl.Entry;
import org.junit.jupiter.api.Test;

class NavigationServiceImplTest {

    private static final Entry HOME = new Entry(1L, "Home", "/run/9/1");
    private static final Entry DETAIL = new Entry(2L, "A <b> ##__DATA__##", "/run/9/2?id=1&x=\"");

    @Test
    void onlyBindsNeedParameters() {
        assertTrue(NavigationServiceImpl.needsParameters("select 1 from t where id = :id"));
        assertTrue(NavigationServiceImpl.needsParameters(":id"));
        assertFalse(NavigationServiceImpl.needsParameters("select id::text, '12:30' from t"));
        assertFalse(NavigationServiceImpl.needsParameters(null));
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
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\"><ul><li class=\"active\">"
                + "<button type=\"button\" class=\"summit-nav-group\">Group</button>"
                + "<ul><li class=\"active\"><a href=\"/run/9/1\" aria-current=\"page\">Home</a></li></ul></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(group), 1L, List.of()));
    }

    @Test
    void navigationMarksTheClosestPageAboveOneWithoutAnEntry() {
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\"><ul><li class=\"active\"><a href=\"/run/9/1\">Home</a></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(HOME), 2L, List.of(HOME, DETAIL)));
        assertEquals("<nav class=\"summit-nav\" aria-label=\"Main\"><ul><li><a href=\"/run/9/1\">Home</a></li></ul></nav>",
                NavigationServiceImpl.formatNavigation(List.of(HOME), 2L, List.of()));
    }
}
