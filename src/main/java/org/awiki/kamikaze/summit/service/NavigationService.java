package org.awiki.kamikaze.summit.service;

import java.util.Map;

import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.security.AppUser;
import org.springframework.util.MultiValueMap;

/**
 * Builds the parts of a page that place it within its application: the application's
 * name and home link, its navigation (NAVIGATION_ENTRY) and the page's breadcrumb
 * trail (PAGE_BREADCRUMB).
 */
public interface NavigationService
{
  /**
   * @return replacement variable to value, for use in templates. Every value is safe to insert as is.
   */
  Map<String, String> getShellVariables(Application application, PageDto page, MultiValueMap<String, String> parameterMap);

  /**
   * @param user who is logged in to the application, null if nobody is
   * @return the address of the first page in the navigation that this user can open; null if there is none
   */
  String getHomeUrl(long applicationId, AppUser user);
}
