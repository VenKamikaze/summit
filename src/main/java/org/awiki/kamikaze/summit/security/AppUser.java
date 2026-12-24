package org.awiki.kamikaze.summit.security;

import java.util.Set;

import org.springframework.web.context.request.RequestAttributes;
import org.springframework.web.context.request.RequestContextHolder;

/**
 * A logged-in user of an application, in sources the reserved bind variable :APP_USER. Unrelated to the
 * developers who use the IDE: this is never a Spring Security authentication, so it grants nothing there.
 */
public record AppUser(long id, long applicationId, String name, Set<String> roles)
{
  /** Reserved whatever its case, so that a request parameter cannot stand in for a misspelled :app_user. */
  public static final String BIND_NAME = "APP_USER";

  private static final String REQUEST_ATTRIBUTE = AppUser.class.getName();

  public static boolean isBindName(final String name) {
    return BIND_NAME.equalsIgnoreCase(name);
  }

  /** The user of the application whose page or report the current request is for. Null if nobody is logged in to it. */
  public static AppUser current() {
    final RequestAttributes request = RequestContextHolder.getRequestAttributes();
    return request == null ? null : (AppUser) request.getAttribute(REQUEST_ATTRIBUTE, RequestAttributes.SCOPE_REQUEST);
  }

  /** The value of :APP_USER, null if nobody is logged in. */
  public static String currentName() {
    final AppUser user = current();
    return user == null ? null : user.name();
  }

  /** Decided by AppAccessInterceptor only. */
  static void setCurrent(final AppUser user) {
    final RequestAttributes request = RequestContextHolder.currentRequestAttributes();
    if(user == null) {
      request.removeAttribute(REQUEST_ATTRIBUTE, RequestAttributes.SCOPE_REQUEST);
    }
    else {
      request.setAttribute(REQUEST_ATTRIBUTE, user, RequestAttributes.SCOPE_REQUEST);
    }
  }

  boolean hasRole(final String role) {
    return role != null && roles.stream().anyMatch(role::equalsIgnoreCase);
  }
}
