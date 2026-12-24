package org.awiki.kamikaze.summit.service;

import static org.awiki.kamikaze.summit.util.StringUtils.escapeDataForTemplate;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.sql.Types;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.LinkedList;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Pattern;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.security.IdeAccess;
import org.awiki.kamikaze.summit.service.formatter.FormatEnums;
import org.awiki.kamikaze.summit.util.component.VariableManager;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.RowCallbackHandler;
import org.springframework.jdbc.core.namedparam.AbstractSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.jdbc.core.namedparam.SqlParameterSource;
import org.springframework.stereotype.Service;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

@Service
public class NavigationServiceImpl implements NavigationService
{
  private static final Logger log = LoggerFactory.getLogger(NavigationServiceImpl.class);

  private static final String CONTEXT_PATH_VARIABLE = "##__CONTEXTPATH__##";

  // A :bind, but not a ::cast
  private static final Pattern BIND_VARIABLE = Pattern.compile("(?<!:):[A-Za-z_]");

  private static final String ENTRIES_SQL = "select id, parent_id, label, page_id, url from navigation_entry"
      + " where application_id = :applicationId order by navigation_num, id";

  // Pages with render processing expect a parameter (e.g. the id of the row to edit)
  private static final String DEFAULT_ENTRIES_SQL = "select ap.page_id, p.name, s.source from application_page ap"
      + " join page p on p.id = ap.page_id"
      + " left join page_region pr on pr.page_id = p.id"
      + " left join region_source rs on rs.region_id = pr.region_id"
      + " left join source s on s.id = rs.source_id"
      + " where ap.application_id = :applicationId"
      + " and not exists (select 1 from page_processing pp where pp.page_id = p.id and pp.processing_type_code = 'RENDER_PG1')"
      + " order by ap.page_num, ap.id";

  private static final String BREADCRUMB_SQL = "select p.name, b.parent_page_id, b.source from page p"
      + " left join page_breadcrumb b on b.page_id = p.id where p.id = :pageId";

  private NamedParameterJdbcTemplate jdbc;
  private VariableManager summitGlobalsVariableManager;
  private IdeAccess ideAccess;

  @Autowired
  public void setNamedParameterJdbcTemplate(NamedParameterJdbcTemplate jdbc) {
    this.jdbc = jdbc;
  }

  @Autowired
  @Qualifier("summit-base")
  public void setVariableManager(VariableManager variableManager) {
    this.summitGlobalsVariableManager = variableManager;
  }

  @Autowired
  public void setIdeAccess(IdeAccess ideAccess) {
    this.ideAccess = ideAccess;
  }

  /** An item in the navigation or breadcrumb. The url is null for an item that is only a heading. */
  static class Entry {
    final Long pageId;
    final String label;
    final String url;
    final List<Entry> children = new ArrayList<>();

    Entry(final Long pageId, final String label, final String url) {
      this.pageId = pageId;
      this.label = label;
      this.url = url;
    }
  }

  @Override
  public Map<String, String> getShellVariables(final Application application, final PageDto page,
          final MultiValueMap<String, String> parameterMap)
  {
    final List<Entry> trail = getBreadcrumb(application.getId(), page.getId(), parameterMap);
    final List<Entry> entries = getNavigation(application.getId());

    final Map<String, String> result = new HashMap<>();
    result.put(FormatEnums.REPLACEMENT_APPLICATION_ID_VARIABLE.toString(), Long.toString(application.getId()));
    result.put(FormatEnums.REPLACEMENT_APPLICATION_NAME_VARIABLE.toString(),
            escapeDataForTemplate(Objects.toString(application.getName(), StringUtils.EMPTY)));
    result.put(FormatEnums.REPLACEMENT_APPLICATION_HOME_VARIABLE.toString(), escapeDataForTemplate(findFirstUrl(entries)));
    result.put(FormatEnums.REPLACEMENT_NAVIGATION_VARIABLE.toString(), formatNavigation(entries, page.getId(), trail)
            + (application.getId() == IdeAccess.IDE_APPLICATION_ID && ideAccess.isLoggedIn() ? formatLogout() : StringUtils.EMPTY));
    result.put(FormatEnums.REPLACEMENT_BREADCRUMB_VARIABLE.toString(), formatBreadcrumb(trail));
    return result;
  }

  // ---------------------------------------------------------------- navigation

  private List<Entry> getNavigation(final long applicationId)
  {
    final Map<Long, Entry> entries = new LinkedHashMap<>();
    final Map<Long, Long> parents = new HashMap<>();
    final RowCallbackHandler collect = rs -> {
      final long id = rs.getLong("id");
      final Long pageId = rs.getObject("page_id", Long.class);
      entries.put(id, new Entry(pageId, rs.getString("label"),
              pageId == null ? resolveUrl(rs.getString("url")) : pageUrl(applicationId, pageId, null)));
      parents.put(id, rs.getObject("parent_id", Long.class));
    };
    jdbc.query(ENTRIES_SQL, Map.of("applicationId", applicationId), collect);
    if(entries.isEmpty()) {
      return getDefaultNavigation(applicationId);
    }

    final List<Entry> topLevel = new ArrayList<>();
    for(final Map.Entry<Long, Entry> entry : entries.entrySet()) {
      final Long parentId = parents.get(entry.getKey());
      if(parentId == null) {
        topLevel.add(entry.getValue());
      }
      else if(entries.containsKey(parentId)) {
        entries.get(parentId).children.add(entry.getValue());
      }
    }
    return topLevel;
  }

  /**
   * An application without navigation entries lists its pages that can be opened
   * without parameters, in page_num order.
   */
  private List<Entry> getDefaultNavigation(final long applicationId)
  {
    final Map<Long, Entry> pages = new LinkedHashMap<>();
    final Set<Long> withParameters = new HashSet<>();
    final RowCallbackHandler collect = rs -> {
      final long pageId = rs.getLong("page_id");
      pages.putIfAbsent(pageId, new Entry(pageId, rs.getString("name"), pageUrl(applicationId, pageId, null)));
      if(needsParameters(rs.getString("source"))) {
        withParameters.add(pageId);
      }
    };
    jdbc.query(DEFAULT_ENTRIES_SQL, Map.of("applicationId", applicationId), collect);
    pages.keySet().removeAll(withParameters);
    return new ArrayList<>(pages.values());
  }

  static boolean needsParameters(final String source)
  {
    return source != null && BIND_VARIABLE.matcher(source).find();
  }

  private static String findFirstUrl(final List<Entry> entries)
  {
    for(final Entry entry : entries) {
      final String url = entry.url != null ? entry.url : findFirstUrl(entry.children);
      if(!url.isEmpty()) {
        return url;
      }
    }
    return StringUtils.EMPTY;
  }

  /** The formatter fills in the CSRF token, as it does in form templates. */
  private String formatLogout()
  {
    return "<form class=\"summit-logout\" action=\"" + escapeDataForTemplate(contextPath()) + "/logout\" method=\"post\">"
        + "<input type=\"hidden\" name=\"_csrf\" value=\"##__CSRF__##\" /><button type=\"submit\">Log out</button></form>";
  }

  static String formatNavigation(final List<Entry> entries, final Long currentPageId, final List<Entry> trail)
  {
    if(entries.isEmpty()) {
      return StringUtils.EMPTY;
    }
    // On a page that has no entry of its own, mark the closest page above it that has one.
    Long activePageId = containsPage(entries, currentPageId) ? currentPageId : null;
    for(int i = trail.size() - 1; i >= 0 && activePageId == null; i--) {
      if(containsPage(entries, trail.get(i).pageId)) {
        activePageId = trail.get(i).pageId;
      }
    }
    final StringBuilder html = new StringBuilder("<nav class=\"summit-nav\" aria-label=\"Main\">");
    appendEntries(html, entries, currentPageId, activePageId);
    return html.append("</nav>").toString();
  }

  private static void appendEntries(final StringBuilder html, final List<Entry> entries, final Long currentPageId, final Long activePageId)
  {
    html.append("<ul>");
    for(final Entry entry : entries) {
      final boolean active = activePageId != null && (activePageId.equals(entry.pageId) || containsPage(entry.children, activePageId));
      html.append(active ? "<li class=\"active\">" : "<li>");
      if(entry.url == null) {
        html.append("<button type=\"button\" class=\"summit-nav-group\">").append(escapeDataForTemplate(entry.label)).append("</button>");
      }
      else {
        html.append("<a href=\"").append(escapeDataForTemplate(entry.url)).append('"');
        if(currentPageId.equals(entry.pageId)) {
          html.append(" aria-current=\"page\"");
        }
        html.append('>').append(escapeDataForTemplate(entry.label)).append("</a>");
      }
      if(!entry.children.isEmpty()) {
        appendEntries(html, entry.children, currentPageId, activePageId);
      }
      html.append("</li>");
    }
    html.append("</ul>");
  }

  private static boolean containsPage(final List<Entry> entries, final Long pageId)
  {
    for(final Entry entry : entries) {
      if(pageId.equals(entry.pageId) || containsPage(entry.children, pageId)) {
        return true;
      }
    }
    return false;
  }

  // ---------------------------------------------------------------- breadcrumb

  /**
   * Walks up from the page through its breadcrumb parents. Each page's source returns its
   * own label and the parameters of its parent, whose source runs with those in turn.
   * @return the trail from the top page down to the current one; empty if the page has no breadcrumb.
   */
  private List<Entry> getBreadcrumb(final long applicationId, final long currentPageId, final MultiValueMap<String, String> parameterMap)
  {
    final LinkedList<Entry> trail = new LinkedList<>();
    final Set<Long> visited = new HashSet<>();
    MultiValueMap<String, String> parameters = parameterMap;
    Long pageId = currentPageId;
    try {
      while(pageId != null && visited.add(pageId)) {
        final Map<String, Object> breadcrumb = jdbc.queryForMap(BREADCRUMB_SQL, Map.of("pageId", pageId));
        final Number parentPageId = (Number) breadcrumb.get("parent_page_id");
        final String source = (String) breadcrumb.get("source");
        if(trail.isEmpty() && parentPageId == null && source == null) {
          return trail;
        }

        String label = (String) breadcrumb.get("name");
        final MultiValueMap<String, String> parentParameters = new LinkedMultiValueMap<>();
        boolean found = true;
        if(source != null) {
          final List<Map<String, Object>> rows = jdbc.queryForList(source, asVarcharBinds(parameters));
          found = !rows.isEmpty();
          if(found) {
            final Iterator<Map.Entry<String, Object>> columns = rows.get(0).entrySet().iterator();
            label = StringUtils.defaultIfBlank(Objects.toString(columns.next().getValue(), null), label);
            columns.forEachRemaining(column -> {
              if(column.getValue() != null) {
                parentParameters.add(column.getKey(), column.getValue().toString());
              }
            });
          }
        }
        trail.addFirst(new Entry(pageId, label, pageUrl(applicationId, pageId, parameters)));
        // Without a row the parent's parameters are unknown, so there is nothing to link to.
        pageId = found && parentPageId != null ? parentPageId.longValue() : null;
        parameters = parentParameters;
      }
    }
    catch(DataAccessException e) {
      // A mistake in a breadcrumb source must not take the page down.
      log.error("Failed to build the breadcrumb of page " + currentPageId + " at page " + pageId, e);
    }
    return trail;
  }

  static String formatBreadcrumb(final List<Entry> trail)
  {
    if(trail.isEmpty()) {
      return StringUtils.EMPTY;
    }
    final StringBuilder html = new StringBuilder("<nav class=\"summit-breadcrumb\" aria-label=\"Breadcrumb\"><ol>");
    final Iterator<Entry> crumbs = trail.iterator();
    while(crumbs.hasNext()) {
      final Entry crumb = crumbs.next();
      if(crumbs.hasNext()) {
        html.append("<li><a href=\"").append(escapeDataForTemplate(crumb.url)).append("\">")
            .append(escapeDataForTemplate(crumb.label)).append("</a></li>");
      }
      else {
        html.append("<li><span aria-current=\"page\">").append(escapeDataForTemplate(crumb.label)).append("</span></li>");
      }
    }
    return html.append("</ol></nav>").toString();
  }

  /** Page parameters are always bound as VARCHAR. One that was not passed is null. */
  private static SqlParameterSource asVarcharBinds(final MultiValueMap<String, String> parameters)
  {
    return new AbstractSqlParameterSource() {
      @Override
      public boolean hasValue(final String name) {
        return true;
      }

      @Override
      public Object getValue(final String name) {
        return parameters.getFirst(name);
      }

      @Override
      public int getSqlType(final String name) {
        return Types.VARCHAR;
      }
    };
  }

  // ---------------------------------------------------------------- urls

  private String contextPath()
  {
    return Objects.toString(summitGlobalsVariableManager.getReplacementVars().get(CONTEXT_PATH_VARIABLE), StringUtils.EMPTY);
  }

  private String pageUrl(final long applicationId, final long pageId, final MultiValueMap<String, String> parameters)
  {
    final StringBuilder url = new StringBuilder(contextPath()).append("/run/").append(applicationId).append('/').append(pageId);
    if(parameters != null) {
      char separator = '?';
      for(final Map.Entry<String, List<String>> parameter : parameters.entrySet()) {
        for(final String value : parameter.getValue()) {
          url.append(separator).append(encode(parameter.getKey())).append('=').append(encode(value));
          separator = '&';
        }
      }
    }
    return url.toString();
  }

  /** As for branches, a URL that starts with a slash is relative to the context path. */
  private String resolveUrl(final String url)
  {
    if(StringUtils.isBlank(url)) {
      return null;
    }
    return url.startsWith("/") ? contextPath() + url : url.replace(CONTEXT_PATH_VARIABLE, contextPath());
  }

  private static String encode(final String value)
  {
    return URLEncoder.encode(Objects.toString(value, StringUtils.EMPTY), StandardCharsets.UTF_8);
  }
}
