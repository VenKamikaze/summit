package org.awiki.kamikaze.summit.security;

import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.jdbc.core.RowCallbackHandler;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Component;

/**
 * Who may open the pages and reports of applications: APPLICATION.ACCESS_CODE and, for a single page,
 * APPLICATION_PAGE.ACCESS_CODE.
 *
 * What counts is what is served, not the URL it is requested by. A page is subject to the setting of every
 * application it is in, and to that of every page that has one of its regions. A region is subject to
 * those of all pages it is on. All of them must be met, and by a user of one application: what two
 * applications protect cannot be opened at all.
 */
@Component
public class AppAccess
{
  public static final String PUBLIC = "PUBLIC";
  public static final String LOGIN = "LOGIN";
  public static final String ROLE = "ROLE";

  public enum Decision { ALLOWED, LOGIN_REQUIRED, ROLE_REQUIRED, SHARED_WITH_OTHER_APPLICATION }

  /** One page in one application, and what it asks for. */
  record Rule(long applicationId, String accessCode, String role) {
    boolean isPublic() {
      return PUBLIC.equals(accessCode);
    }

    /** An access code that is not known is met by nobody. */
    boolean isMetBy(final AppUser user) {
      return isPublic() || user != null && user.applicationId() == applicationId
          && (LOGIN.equals(accessCode) || ROLE.equals(accessCode) && user.hasRole(role));
    }
  }

  private static final String RULE_COLUMNS = " ap.application_id, coalesce(ap.access_code, a.access_code) as access_code, ap.access_role";

  // page_id: the page asked about; via_id: itself, or a page that has one of its regions
  private static final String PAGE_RULES_SQL = "select v.page_id," + RULE_COLUMNS + " from ("
      + "select ap.page_id, ap.page_id as via_id from application_page ap where %1$s"
      + " union select pr.page_id, shared.page_id from application_page ap join page_region pr on pr.page_id = ap.page_id"
      + " join page_region shared on shared.region_id = pr.region_id where %1$s) v"
      + " join application_page ap on ap.page_id = v.via_id join application a on a.id = ap.application_id";
  private static final String RULES_OF_PAGE_SQL = String.format(PAGE_RULES_SQL, "ap.page_id = :id");
  private static final String RULES_OF_APPLICATION_SQL = String.format(PAGE_RULES_SQL, "ap.application_id = :id");

  private static final String RULES_OF_REGION_SQL = "select pr.page_id," + RULE_COLUMNS + " from page_region pr"
      + " join application_page ap on ap.page_id = pr.page_id join application a on a.id = ap.application_id where pr.region_id = :id";

  private final NamedParameterJdbcTemplate jdbc;

  public AppAccess(final NamedParameterJdbcTemplate jdbc) {
    this.jdbc = jdbc;
  }

  /** @param user the one logged in to this application, null if there is none */
  public Decision decidePage(final long applicationId, final long pageId, final AppUser user) {
    final List<Rule> rules = query(RULES_OF_PAGE_SQL, pageId).getOrDefault(pageId, List.of());
    if(rules.stream().noneMatch(rule -> rule.applicationId() == applicationId)) {
      // Not a page of this application. Do not tell strangers which ones are.
      final List<Rule> all = new ArrayList<>(rules);
      jdbc.queryForList("select access_code from application where id = :id", Map.of("id", applicationId), String.class)
          .forEach(code -> all.add(new Rule(applicationId, code, null)));
      return decide(applicationId, all, user);
    }
    return decide(applicationId, rules, user);
  }

  /** Whether the application as a whole needs a login. Single pages can differ. */
  public boolean isProtected(final long applicationId) {
    return jdbc.queryForList("select access_code from application where id = :id", Map.of("id", applicationId), String.class)
        .stream().anyMatch(code -> !PUBLIC.equals(code));
  }

  /** The pages of an application that this user cannot open. */
  public Set<Long> findClosedPages(final long applicationId, final AppUser user) {
    final Set<Long> closed = new HashSet<>();
    query(RULES_OF_APPLICATION_SQL, applicationId).forEach((pageId, rules) -> {
      if(decide(applicationId, rules, user) != Decision.ALLOWED) {
        closed.add(pageId);
      }
    });
    return closed;
  }

  /** The rules of all pages with this region; empty if it is on no page of any application. */
  List<Rule> findRulesOfRegion(final long regionId) {
    return query(RULES_OF_REGION_SQL, regionId).values().stream().flatMap(Collection::stream).toList();
  }

  public boolean regionExists(final long regionId) {
    return !jdbc.queryForList("select id from region where id = :id", Map.of("id", regionId), Long.class).isEmpty();
  }

  /** The application whose users the rules are about: the only one that protects something, else the only one there is. Null if there are several. */
  static Long findApplication(final Collection<Rule> rules) {
    final List<Long> protecting = rules.stream().filter(rule -> !rule.isPublic()).map(Rule::applicationId).distinct().toList();
    final List<Long> candidates = protecting.isEmpty() ? rules.stream().map(Rule::applicationId).distinct().toList() : protecting;
    return candidates.size() == 1 ? candidates.get(0) : null;
  }

  static Decision decide(final Long applicationId, final Collection<Rule> rules, final AppUser user) {
    final List<Rule> unmet = rules.stream().filter(rule -> !rule.isMetBy(user)).toList();
    if(unmet.isEmpty()) {
      return Decision.ALLOWED;
    }
    if(applicationId == null || unmet.stream().anyMatch(rule -> rule.applicationId() != applicationId)) {
      return Decision.SHARED_WITH_OTHER_APPLICATION;
    }
    return user == null ? Decision.LOGIN_REQUIRED : Decision.ROLE_REQUIRED;
  }

  private Map<Long, List<Rule>> query(final String sql, final long id) {
    final Map<Long, List<Rule>> rules = new HashMap<>();
    final RowCallbackHandler collect = rs -> rules.computeIfAbsent(rs.getLong("page_id"), page -> new ArrayList<>())
        .add(new Rule(rs.getLong("application_id"), rs.getString("access_code"), rs.getString("access_role")));
    jdbc.query(sql, Map.of("id", id), collect);
    return rules;
  }
}
