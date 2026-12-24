package org.awiki.kamikaze.summit.security;

import java.util.List;
import java.util.Optional;
import java.util.function.LongPredicate;

import org.springframework.security.web.servlet.util.matcher.MvcRequestMatcher;
import org.springframework.security.web.util.matcher.RequestMatcher;
import org.springframework.stereotype.Component;
import org.springframework.web.servlet.handler.HandlerMappingIntrospector;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Matches requests that are answered with a page or data of the IDE, or with metadata.
 *
 * The URLs are parsed by Spring MVC, exactly as for the controllers, and IDs are looked up in the
 * metadata: an IDE page is still one if it is requested through, or shared with, another application.
 *
 * Every controller mapping must have been decided on: IdeLoginTest fails for a new one.
 */
@Component
public class IdeRequestMatcher implements RequestMatcher
{
  private final IdeAccess access;
  private final List<MvcRequestMatcher> regions;
  private final List<MvcRequestMatcher> pages; // in the order of precedence in Spring MVC
  private final List<MvcRequestMatcher> metadata;

  public IdeRequestMatcher(final IdeAccess access, final HandlerMappingIntrospector introspector) {
    this.access = access;
    this.regions = List.of(
        new MvcRequestMatcher(introspector, "/api/filter/json/{regionId}"),
        new MvcRequestMatcher(introspector, "/api/filter/csv/{regionId}"));
    this.pages = List.of(
        new MvcRequestMatcher(introspector, "/run/{applicationId}/{pageId}"),
        new MvcRequestMatcher(introspector, "/run/{applicationId}"), // has no page, only the application counts
        new MvcRequestMatcher(introspector, "/api/filter/json/{applicationId}/{pageId}"),
        new MvcRequestMatcher(introspector, "/api/filter/{applicationId}/{pageId}/{columnName}"));
    // These return the definition of a page or field of any application, SQL included.
    this.metadata = List.of(new MvcRequestMatcher(introspector, "/edit/**"), new MvcRequestMatcher(introspector, "/api/field/**"));
  }

  @Override
  public boolean matches(final HttpServletRequest request) {
    if(metadata.stream().anyMatch(m -> m.matches(request))) {
      return true;
    }
    final Optional<MatchResult> regionMatch = regions.stream().map(m -> m.matcher(request)).filter(MatchResult::isMatch).findFirst();
    if(regionMatch.isPresent()) {
      return testId(regionMatch.get(), "regionId", access::isIdeRegion);
    }
    return pages.stream().map(m -> m.matcher(request)).filter(MatchResult::isMatch).findFirst()
        .map(m -> testId(m, "applicationId", IdeAccess::isIdeApplication) || testId(m, "pageId", access::isIdePage))
        .orElse(false);
  }

  /** Parses as the controllers do. What is not a number there is an error there as well. */
  private static boolean testId(final MatchResult match, final String variable, final LongPredicate test) {
    final long id;
    try {
      id = Long.parseLong(match.getVariables().get(variable));
    }
    catch(NumberFormatException e) {
      return false;
    }
    return test.test(id);
  }
}
