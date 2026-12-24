package org.awiki.kamikaze.summit.service;

import static org.awiki.kamikaze.summit.util.StringUtils.escapeDataForTemplate;
import static org.awiki.kamikaze.summit.util.StringUtils.nameOrId;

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
import java.util.function.Predicate;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.security.AppAccess;
import org.awiki.kamikaze.summit.security.AppAccessInterceptor;
import org.awiki.kamikaze.summit.security.AppUser;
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

  /** A default navigation with more entries than this puts the rest in a group. */
  static final int MAX_DEFAULT_ENTRIES = 8;

  // The parts of SQL that a :bind cannot be in
  private static final Pattern SQL_LITERAL_OR_COMMENT = Pattern.compile("'(?:[^']|'')*'|\"[^\"]*\"|--[^\\n]*|/\\*.*?\\*/", Pattern.DOTALL);

  // A :bind, but not a ::cast, and not the reserved :APP_USER, which is not a parameter
  private static final Pattern BIND_VARIABLE = Pattern.compile("(?<!:):(?!(?i:" + AppUser.BIND_NAME + ")\\b)[A-Za-z_]");

  private static final Pattern PAGE_URL = Pattern.compile("/run/(-?\\d{1,18})/(-?\\d{1,18})(?:[?#].*)?");

  private static final Pattern URL_SCHEME = Pattern.compile("^[^/?#]*?:");
  private static final Pattern LINKABLE_URL = Pattern.compile("^(https?|mailto):.*", Pattern.CASE_INSENSITIVE);

  private static final String ENTRIES_SQL = "select e.id, e.parent_id, e.label, e.page_id, e.url,"
      + " (select count(*) from application_page ap where ap.application_id = e.application_id and ap.page_id = e.page_id) as in_application"
      + " from navigation_entry e where e.application_id = :applicationId order by e.navigation_num, e.id";

  // Pages with render processing expect a parameter (e.g. the id of the row to edit). A region with a
  // display condition does not count: it is not shown without its parameters.
  private static final String DEFAULT_ENTRIES_SQL = "select ap.page_id, p.name, r.source_type_code, s.source from application_page ap"
      + " join page p on p.id = ap.page_id"
      + " left join page_region pr on pr.page_id = p.id"
      + " left join region r on r.id = pr.region_id"
      + " left join region_source rs on rs.region_id = r.id and not exists (select 1 from region_conditional rc where rc.region_id = r.id)"
      + " left join source s on s.id = rs.source_id"
      + " where ap.application_id = :applicationId"
      + " and not exists (select 1 from page_processing pp where pp.page_id = p.id and pp.processing_type_code = 'RENDER_PG1')"
      + " order by ap.page_num, ap.id";

  private static final String BREADCRUMB_SQL = "select p.name, b.parent_page_id, b.source,"
      + " (select count(*) from application_page ap where ap.application_id = :applicationId and ap.page_id = p.id) as in_application from page p"
      + " left join page_breadcrumb b on b.page_id = p.id where p.id = :pageId";

  private NamedParameterJdbcTemplate jdbc;
  private VariableManager summitGlobalsVariableManager;
  private IdeAccess ideAccess;
  private AppAccess appAccess;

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

  @Autowired
  public void setAppAccess(AppAccess appAccess) {
    this.appAccess = appAccess;
  }

  /** An item in the navigation or breadcrumb. The url is null for an item that is not a link. */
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
    final AppUser user = AppUser.current();
    final List<Entry> trail = getBreadcrumb(application.getId(), page.getId(), parameterMap);
    final Set<Long> closedPages = appAccess.findClosedPages(application.getId(), user);
    final List<Entry> entries = getNavigation(application.getId(), closedPages);

    final Map<String, String> result = new HashMap<>();
    result.put(FormatEnums.REPLACEMENT_APPLICATION_ID_VARIABLE.toString(), Long.toString(application.getId()));
    result.put(FormatEnums.REPLACEMENT_APPLICATION_NAME_VARIABLE.toString(),
            escapeDataForTemplate(nameOrId(application.getName(), "Application", application.getApplicationNum())));
    result.put(FormatEnums.REPLACEMENT_APPLICATION_HOME_VARIABLE.toString(), escapeDataForTemplate(findFirstUrl(entries, url -> true)));
    result.put(FormatEnums.REPLACEMENT_NAVIGATION_VARIABLE.toString(), formatNavigation(entries, page.getId(), trail)
            + (application.getId() == IdeAccess.IDE_APPLICATION_ID && ideAccess.isLoggedIn() ? formatLogout() : StringUtils.EMPTY)
            + formatAppLogin(application.getId(), user, !closedPages.isEmpty()));
    result.put(FormatEnums.REPLACEMENT_APP_USER_VARIABLE.toString(), user == null ? StringUtils.EMPTY : escapeDataForTemplate(user.name()));
    result.put(FormatEnums.REPLACEMENT_BREADCRUMB_VARIABLE.toString(), formatBreadcrumb(trail));
    return result;
  }

  @Override
  public String getHomeUrl(final long applicationId, final AppUser user)
  {
    final String contextPath = contextPath();
    return StringUtils.trimToNull(findFirstUrl(getNavigation(applicationId, appAccess.findClosedPages(applicationId, user)), url -> isPage(url, contextPath)));
  }

  // ---------------------------------------------------------------- navigation

  /** The entries without the pages that the user cannot open. */
  private List<Entry> getNavigation(final long applicationId, final Set<Long> closedPages)
  {
    final List<Entry> entries = getAllNavigation(applicationId, closedPages);
    return closedPages.isEmpty() ? entries : withoutPages(entries, applicationId, closedPages, contextPath());
  }

  /** A closed entry that still has open ones below it remains as their heading. */
  static List<Entry> withoutPages(final List<Entry> entries, final long applicationId, final Set<Long> closedPages, final String contextPath)
  {
    final List<Entry> result = new ArrayList<>();
    for(final Entry entry : entries) {
      final List<Entry> children = withoutPages(entry.children, applicationId, closedPages, contextPath);
      final boolean closed = closedPages.contains(entry.pageId) || leadsTo(entry.url, applicationId, closedPages, contextPath);
      if(children.isEmpty() && (closed || entry.url == null && !entry.children.isEmpty())) {
        continue;
      }
      final Entry open = closed ? new Entry(null, entry.label, null) : new Entry(entry.pageId, entry.label, entry.url);
      open.children.addAll(children);
      result.add(open);
    }
    return result;
  }

  /** Not another site, nor an address that would redirect again. */
  static boolean isPage(final String url, final String contextPath)
  {
    return url.startsWith(contextPath) && PAGE_URL.matcher(url.substring(contextPath.length())).matches();
  }

  private static boolean leadsTo(final String url, final long applicationId, final Set<Long> pages, final String contextPath)
  {
    final Matcher page = PAGE_URL.matcher(StringUtils.removeStart(StringUtils.defaultString(url), contextPath));
    return page.matches() && Long.parseLong(page.group(1)) == applicationId && pages.contains(Long.parseLong(page.group(2)));
  }

  private List<Entry> getAllNavigation(final long applicationId, final Set<Long> closedPages)
  {
    final Map<Long, Entry> entries = new LinkedHashMap<>();
    final Map<Long, Long> parents = new HashMap<>();
    final RowCallbackHandler collect = rs -> {
      final long id = rs.getLong("id");
      final Long pageId = rs.getObject("page_id", Long.class);
      final String url;
      if(pageId == null) {
        url = resolveUrl(rs.getString("url"), contextPath());
      }
      else {
        url = rs.getInt("in_application") > 0 ? pageUrl(applicationId, pageId, null) : null;
      }
      entries.put(id, new Entry(pageId, rs.getString("label"), url));
      parents.put(id, rs.getObject("parent_id", Long.class));
    };
    jdbc.query(ENTRIES_SQL, Map.of("applicationId", applicationId), collect);
    if(entries.isEmpty()) {
      return getDefaultNavigation(applicationId, closedPages);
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
  private List<Entry> getDefaultNavigation(final long applicationId, final Set<Long> closedPages)
  {
    final Map<Long, Entry> pages = new LinkedHashMap<>();
    final Set<Long> withParameters = new HashSet<>();
    final RowCallbackHandler collect = rs -> {
      final long pageId = rs.getLong("page_id");
      pages.putIfAbsent(pageId, new Entry(pageId, nameOrId(rs.getString("name"), "Page", pageId), pageUrl(applicationId, pageId, null)));
      if(needsParameters(rs.getString("source_type_code"), rs.getString("source"))) {
        withParameters.add(pageId);
      }
    };
    jdbc.query(DEFAULT_ENTRIES_SQL, Map.of("applicationId", applicationId), collect);
    pages.keySet().removeAll(withParameters);
    pages.keySet().removeAll(closedPages);
    return groupLongList(new ArrayList<>(pages.values()));
  }

  static List<Entry> groupLongList(final List<Entry> entries)
  {
    if(entries.size() <= MAX_DEFAULT_ENTRIES) {
      return entries;
    }
    final Entry more = new Entry(null, "More", null);
    more.children.addAll(entries.subList(MAX_DEFAULT_ENTRIES - 1, entries.size()));
    final List<Entry> result = new ArrayList<>(entries.subList(0, MAX_DEFAULT_ENTRIES - 1));
    result.add(more);
    return result;
  }

  static boolean needsParameters(final String sourceType, final String source)
  {
    return source != null && StringUtils.startsWith(sourceType, "dml_")
        && BIND_VARIABLE.matcher(SQL_LITERAL_OR_COMMENT.matcher(source).replaceAll(" ")).find();
  }

  private static String findFirstUrl(final List<Entry> entries, final Predicate<String> accepted)
  {
    for(final Entry entry : entries) {
      final String url = entry.url != null && accepted.test(entry.url) ? entry.url : findFirstUrl(entry.children, accepted);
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

  /** Who is logged in to the application and a way out, or a way in if it has pages that need a login. */
  private String formatAppLogin(final long applicationId, final AppUser user, final boolean hasClosedPages)
  {
    if(user == null) {
      return !hasClosedPages ? StringUtils.EMPTY
          : "<div class=\"summit-logout\"><a href=\"" + escapeDataForTemplate(contextPath() + AppAccessInterceptor.getLoginPath(applicationId)) + "\">Log in</a></div>";
    }
    return "<form class=\"summit-logout\" action=\"" + escapeDataForTemplate(contextPath() + AppAccessInterceptor.getLogoutPath(applicationId)) + "\" method=\"post\">"
        + "<input type=\"hidden\" name=\"_csrf\" value=\"##__CSRF__##\" /><span class=\"summit-user\">" + escapeDataForTemplate(user.name())
        + "</span><button type=\"submit\">Log out</button></form>";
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
    final StringBuilder html = new StringBuilder("<nav class=\"summit-nav\" aria-label=\"Main\">")
        .append("<button type=\"button\" class=\"summit-nav-toggle\" aria-expanded=\"false\">Menu</button>");
    appendEntries(html, entries, currentPageId, activePageId);
    return html.append("</nav>").toString();
  }

  private static void appendEntries(final StringBuilder html, final List<Entry> entries, final Long currentPageId, final Long activePageId)
  {
    html.append("<ul>");
    for(final Entry entry : entries) {
      final boolean active = activePageId != null && (activePageId.equals(entry.pageId) || containsPage(entry.children, activePageId));
      html.append(active ? "<li class=\"active\">" : "<li>");
      final String label = escapeDataForTemplate(entry.label);
      if(entry.url == null) {
        html.append(entry.children.isEmpty() ? "<span class=\"summit-nav-text\">" + label + "</span>"
            : "<button type=\"button\" class=\"summit-nav-group\" aria-expanded=\"false\">" + label + "</button>");
      }
      else {
        html.append("<a href=\"").append(escapeDataForTemplate(entry.url)).append('"');
        if(currentPageId.equals(entry.pageId)) {
          html.append(" aria-current=\"page\"");
        }
        html.append('>').append(label).append("</a>");
        if(!entry.children.isEmpty()) {
          html.append("<button type=\"button\" class=\"summit-nav-group\" aria-expanded=\"false\" aria-label=\"More in ").append(label).append("\"></button>");
        }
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
   * own label and the parameters of its parent, whose source runs with those in turn. A
   * page above that lacks a parameter cannot be opened, so the trail leaves it out. It starts
   * below a page that the user may not open: its label can be data.
   * @return the trail from the top page down to the current one; empty if the page has no breadcrumb.
   */
  private List<Entry> getBreadcrumb(final long applicationId, final long currentPageId, final MultiValueMap<String, String> parameterMap)
  {
    final LinkedList<Entry> trail = new LinkedList<>();
    final Set<Long> visited = new HashSet<>();
    MultiValueMap<String, String> parameters = parameterMap;
    boolean parametersKnown = true;
    Long pageId = currentPageId;
    try {
      while(pageId != null && visited.add(pageId)
              && (pageId == currentPageId || appAccess.decidePage(applicationId, pageId, AppUser.current()) == AppAccess.Decision.ALLOWED)) {
        final List<Map<String, Object>> breadcrumbs = jdbc.queryForList(BREADCRUMB_SQL, Map.of("applicationId", applicationId, "pageId", pageId));
        if(breadcrumbs.isEmpty()) {
          break; // the page above no longer exists
        }
        final Map<String, Object> breadcrumb = breadcrumbs.get(0);
        final Number parentPageId = (Number) breadcrumb.get("parent_page_id");
        final String source = (String) breadcrumb.get("source");
        if(trail.isEmpty() && parentPageId == null && source == null) {
          return trail;
        }

        String label = nameOrId((String) breadcrumb.get("name"), "Page", pageId);
        final MultiValueMap<String, String> parentParameters = new LinkedMultiValueMap<>();
        boolean parentParametersKnown = true;
        if(source != null) {
          final List<Map<String, Object>> rows = jdbc.queryForList(source, asVarcharBinds(parameters));
          parentParametersKnown = !rows.isEmpty() && !rows.get(0).containsValue(null);
          if(!rows.isEmpty()) {
            final Iterator<Map.Entry<String, Object>> columns = rows.get(0).entrySet().iterator();
            label = StringUtils.defaultIfBlank(Objects.toString(columns.next().getValue(), null), label);
            columns.forEachRemaining(column -> {
              if(column.getValue() != null) {
                parentParameters.add(column.getKey(), column.getValue().toString());
              }
            });
          }
        }
        if(parametersKnown) {
          final boolean inApplication = ((Number) breadcrumb.get("in_application")).intValue() > 0;
          trail.addFirst(new Entry(pageId, label, inApplication ? pageUrl(applicationId, pageId, parameters) : null));
        }
        pageId = parentPageId != null ? parentPageId.longValue() : null;
        parameters = parentParameters;
        parametersKnown = parentParametersKnown;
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
      if(crumbs.hasNext() && crumb.url == null) {
        html.append("<li><span>").append(escapeDataForTemplate(crumb.label)).append("</span></li>");
      }
      else if(crumbs.hasNext()) {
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
        return AppUser.isBindName(name) ? AppUser.currentName() : parameters.getFirst(name);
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

  /**
   * As for branches, a URL that starts with a slash is relative to the context path.
   * @return null if there is no URL, or it is not relative, http(s) or mailto (e.g. javascript:)
   */
  static String resolveUrl(final String url, final String contextPath)
  {
    if(StringUtils.isBlank(url)) {
      return null;
    }
    // Browsers ignore control characters and surrounding space, which could hide a scheme
    final String clean = url.replaceAll("\\p{Cntrl}", "").strip();
    final String resolved = clean.startsWith("/") ? contextPath + clean : clean.replace(CONTEXT_PATH_VARIABLE, contextPath);
    return !URL_SCHEME.matcher(resolved).find() || LINKABLE_URL.matcher(resolved).matches() ? resolved : null;
  }

  private static String encode(final String value)
  {
    return URLEncoder.encode(Objects.toString(value, StringUtils.EMPTY), StandardCharsets.UTF_8);
  }
}
