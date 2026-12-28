package org.awiki.kamikaze.summit.service;

import static org.awiki.kamikaze.summit.util.StringUtils.nameOrId;

import java.util.List;
import java.util.Map;
import java.util.Objects;

import org.apache.commons.lang3.StringEscapeUtils;
import org.apache.commons.lang3.StringUtils;
import org.apache.commons.lang3.exception.ExceptionUtils;
import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.awiki.kamikaze.summit.exception.PageItemException;
import org.awiki.kamikaze.summit.security.IdeAccess;
import org.awiki.kamikaze.summit.util.component.VariableManager;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Component;

/**
 * Links from a running application to where it is edited: a bar at the bottom of its pages, and a link next to
 * an error. Only for those who may use the IDE, and never on the pages of the IDE itself.
 */
@Component
public class DevToolbar
{
  private static final Logger log = LoggerFactory.getLogger(DevToolbar.class);

  private static final String IDE = "/run/" + IdeAccess.IDE_APPLICATION_ID;

  private static final String APPLICATION_SQL = "select name, application_num from application where id = :applicationId";
  private static final String PAGE_SQL = "select p.name, ap.page_num from application_page ap join page p on p.id = ap.page_id"
      + " where ap.application_id = :applicationId and ap.page_id = :pageId order by ap.id limit 1";
  private static final String REGIONS_SQL = "select r.id, r.name from page_region pr join region r on r.id = pr.region_id"
      + " where pr.page_id = :pageId order by pr.region_num, pr.id";

  private final SummitGlobalsConfig config;
  private final IdeAccess ideAccess;
  private final NamedParameterJdbcTemplate jdbc;
  private final VariableManager globals;

  public DevToolbar(final SummitGlobalsConfig config, final IdeAccess ideAccess, final NamedParameterJdbcTemplate jdbc,
          @Qualifier("summit-base") final VariableManager globals) {
    this.config = config;
    this.ideAccess = ideAccess;
    this.jdbc = jdbc;
    this.globals = globals;
  }

  /** Where to edit something. The label is plain text. */
  public record EditLink(String url, String label) { }

  private boolean isWanted() {
    return config.isDevToolbar() && ideAccess.isDeveloper();
  }

  /** Adds the bar to the end of a rendered page. A page that is not a whole HTML document is left alone. */
  public String addTo(final String html, final long applicationId, final long pageId) {
    final int end = StringUtils.lastIndexOfIgnoreCase(html, "</body>");
    return end < 0 ? html : html.substring(0, end) + format(applicationId, pageId) + html.substring(end);
  }

  /** The bar as HTML. Empty if it is not wanted here, or the application does not exist. Must not fail: error pages use it. */
  public String format(final long applicationId, final long pageId) {
    if(! isWanted() || IdeAccess.isIdeApplication(applicationId)) {
      return StringUtils.EMPTY;
    }
    try {
      if(ideAccess.isIdePage(pageId)) {
        return StringUtils.EMPTY;
      }
      final Map<String, Long> ids = Map.of("applicationId", applicationId, "pageId", pageId);
      final List<Map<String, Object>> application = jdbc.queryForList(APPLICATION_SQL, ids);
      if(application.isEmpty()) {
        return StringUtils.EMPTY;
      }
      final List<Map<String, Object>> page = jdbc.queryForList(PAGE_SQL, ids);
      final List<Map<String, Object>> regions = page.isEmpty() ? List.of() : jdbc.queryForList(REGIONS_SQL, ids);
      return format(ids, application.get(0), page.isEmpty() ? null : page.get(0), regions);
    }
    catch(RuntimeException e) {
      log.error("Failed to build the developer toolbar", e);
      return StringUtils.EMPTY;
    }
  }

  private String format(final Map<String, Long> ids, final Map<String, Object> application, final Map<String, Object> page,
          final List<Map<String, Object>> regions) {
    final long applicationId = ids.get("applicationId");
    final long pageId = ids.get("pageId");
    final StringBuilder html = new StringBuilder("<link rel=\"stylesheet\" href=\"").append(escape(contextPath())).append("/styles/dev-toolbar.css\" />")
        .append("<aside id=\"summit-dev-toolbar\" aria-label=\"Developer toolbar\"><div class=\"content\"><p>")
        .append(describe(application.get("name"), "Application", application.get("application_num")));
    if(page != null) {
      html.append(" <span class=\"page\">").append(describe(page.get("name"), "Page", page.get("page_num"))).append("</span>");
    }
    html.append("</p><ul>");
    if(page != null) {
      appendItem(html, "-28000?pageParams=id:" + pageId + ",applicationId:" + applicationId, "Edit page", "");
    }
    if(! regions.isEmpty()) {
      html.append("<li><details><summary>Edit region</summary><ul>");
      for(final Map<String, Object> region : regions) {
        final long id = ((Number) region.get("id")).longValue();
        appendItem(html, regionForm(id) + ",pageId:" + pageId + ",applicationId:" + applicationId, nameOrId((String) region.get("name"), "Region", id), " data-region=\"" + id + "\"");
      }
      html.append("</ul></details></li>");
    }
    appendItem(html, "-20002?pageParams=applicationId:" + applicationId, "Application", " title=\"The pages of this application\"");
    appendItem(html, "-20102?pageParams=id:0,applicationId:" + applicationId, "New page", "");
    appendItem(html, "-26000?applicationId=" + applicationId, "Page from table",
        " title=\"A report and a form for a table. Also creates the table, from a description or a spreadsheet\"");
    return html.append("</ul></div><button type=\"button\" class=\"toggle\" aria-expanded=\"true\" hidden>Edit</button></aside>")
        .append("<script src=\"").append(escape(contextPath())).append("/js/summit-dev-toolbar.js\"></script>").toString();
  }

  private void appendItem(final StringBuilder html, final String idePage, final String label, final String attributes) {
    html.append("<li><a href=\"").append(escape(url(idePage))).append('"').append(attributes).append('>').append(escape(label)).append("</a></li>");
  }

  private static String describe(final Object name, final String type, final Object number) {
    return StringUtils.isBlank((String) name) ? type + " " + number : escape((String) name) + " (" + number + ")";
  }

  /**
   * @return where to correct what caused the error: the innermost page item involved. Null if that is unknown,
   *         or the link is not wanted here.
   */
  public EditLink findEditLink(final Throwable error) {
    if(! isWanted()) {
      return null;
    }
    try {
      final List<PageItemException> items = ExceptionUtils.getThrowableList(error).stream()
          .filter(PageItemException.class::isInstance).map(PageItemException.class::cast).toList();
      final Long regionId = items.stream().filter(item -> "region".equals(ownerType(item))).map(DevToolbar::idOf)
          .filter(Objects::nonNull).findFirst().orElse(null);
      if(regionId != null && ideAccess.isIdeRegion(regionId)) {
        return null;
      }
      EditLink result = null;
      for(final PageItemException item : items) {
        final EditLink link = findEditLink(item, regionId);
        result = link == null ? result : link;
      }
      return result;
    }
    catch(RuntimeException e) {
      log.error("Failed to find where to edit the cause of an error", e);
      return null;
    }
  }

  private EditLink findEditLink(final PageItemException item, final Long regionId) {
    final Long id = idOf(item);
    if(id == null) {
      return null;
    }
    return switch(ownerType(item)) {
      case "region" -> new EditLink(url(regionForm(id)), "Edit this region");
      case "field" -> new EditLink(url("-24100?pageParams=id:" + id + (regionId == null ? "" : ",regionId:" + regionId)), "Edit this field");
      case "page processing" -> new EditLink(url("-28100?pageParams=id:" + id), "Edit this processing");
      case "validation" -> new EditLink(url("-28200?pageParams=id:" + id), "Edit this validation");
      default -> null;
    };
  }

  /** A conditional is edited on the form of what it is a condition of. */
  private static String ownerType(final PageItemException item) {
    return StringUtils.removeStart(StringUtils.removeStart(item.getItemType(), "conditional of "), "display condition of ");
  }

  private static Long idOf(final PageItemException item) {
    return item.getItemId() instanceof Number id ? id.longValue() : null;
  }

  private static String regionForm(final long regionId) {
    return "-23100?pageParams=id:" + regionId;
  }

  private String url(final String idePage) {
    return contextPath() + IDE + "/" + idePage;
  }

  private String contextPath() {
    return Objects.toString(globals.getReplacementVars().get("##__CONTEXTPATH__##"), StringUtils.EMPTY);
  }

  private static String escape(final String text) {
    return StringEscapeUtils.escapeHtml4(text);
  }
}
