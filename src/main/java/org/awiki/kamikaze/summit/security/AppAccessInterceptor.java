package org.awiki.kamikaze.summit.security;

import java.io.IOException;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.repository.ApplicationRepository;
import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.security.AppAccess.Decision;
import org.awiki.kamikaze.summit.service.NavigationService;
import org.awiki.kamikaze.summit.util.StringUtils;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.HandlerMapping;

import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * Lets a request for a page or report of an application through only if its user may open it (AppAccess), and
 * decides who the current user is (AppUser.current()).
 *
 * It goes by the variables in the path of the controller mapping, as parsed by Spring MVC: any mapping with a
 * {regionId}, or an {applicationId} and {pageId}, is covered. A mapping below /run or /api/filter without them is refused,
 * except for the start of an application, which only redirects to a page or the login.
 */
@Component
public class AppAccessInterceptor implements HandlerInterceptor
{
  private static final String START_PATTERN = "/run/{applicationId}";

  private final AppAccess access;
  private final AppLogins logins;
  private final LoginRequiredResponse loginRequired;
  private final CsrfTokenProvider csrfTokenProvider;
  private final ApplicationRepository applications;
  private final NavigationService navigationService;

  public AppAccessInterceptor(final AppAccess access, final AppLogins logins, final LoginRequiredResponse loginRequired,
          final CsrfTokenProvider csrfTokenProvider, final ApplicationRepository applications, final NavigationService navigationService) {
    this.access = access;
    this.logins = logins;
    this.loginRequired = loginRequired;
    this.csrfTokenProvider = csrfTokenProvider;
    this.applications = applications;
    this.navigationService = navigationService;
  }

  public static String getLoginPath(final long applicationId) {
    return "/app-login/" + applicationId;
  }

  public static String getLogoutPath(final long applicationId) {
    return "/app-logout/" + applicationId;
  }

  @Override
  public boolean preHandle(final HttpServletRequest request, final HttpServletResponse response, final Object handler)
          throws IOException, ServletException {
    AppUser.setCurrent(null);
    final Map<?, ?> variables = (Map<?, ?>) request.getAttribute(HandlerMapping.URI_TEMPLATE_VARIABLES_ATTRIBUTE);
    if(variables != null && variables.containsKey("regionId")) {
      return checkRegion(variables, request, response);
    }
    if(variables != null && variables.containsKey("applicationId") && variables.containsKey("pageId")) {
      return checkPage(variables, request, response);
    }
    final String pattern = String.valueOf(request.getAttribute(HandlerMapping.BEST_MATCHING_PATTERN_ATTRIBUTE));
    if(pattern.equals(START_PATTERN)) {
      final Long applicationId = parse(variables, "applicationId");
      AppUser.setCurrent(applicationId == null ? null : logins.findUser(request, applicationId));
      return true;
    }
    if(pattern.startsWith("/run") || pattern.startsWith("/api/filter")) {
      throw new ResourceNotFoundException("Unknown address.");
    }
    return true;
  }

  private boolean checkPage(final Map<?, ?> variables, final HttpServletRequest request, final HttpServletResponse response)
          throws IOException, ServletException {
    final Long applicationId = parse(variables, "applicationId");
    final Long pageId = parse(variables, "pageId");
    if(applicationId == null || pageId == null) {
      return true; // an error in the controller as well, which parses them in the same way
    }
    final AppUser user = logins.findUser(request, applicationId);
    final Decision decision = access.decidePage(applicationId, pageId, user);
    if(decision == Decision.LOGIN_REQUIRED && LoginRequiredResponse.isRead(request) && !loginRequired.isApiRequest(request)) {
      final String query = request.getQueryString();
      logins.continueAfterLogin(request, applicationId, "/run/" + applicationId + "/" + pageId + (query == null ? "" : "?" + query));
    }
    return answer(decision, applicationId, user, request, response);
  }

  private boolean checkRegion(final Map<?, ?> variables, final HttpServletRequest request, final HttpServletResponse response)
          throws IOException, ServletException {
    final Long regionId = parse(variables, "regionId");
    if(regionId == null) {
      return true;
    }
    final List<AppAccess.Rule> rules = access.findRulesOfRegion(regionId);
    if(rules.isEmpty() && access.regionExists(regionId)) {
      // It may be left over from a protected page.
      throw new ResourceNotFoundException("Region " + regionId + " is not on a page of an application.");
    }
    final Long applicationId = AppAccess.findApplication(rules);
    final AppUser user = applicationId == null ? null : logins.findUser(request, applicationId);
    return answer(AppAccess.decide(applicationId, rules, user), applicationId, user, request, response);
  }

  private boolean answer(final Decision decision, final Long applicationId, final AppUser user, final HttpServletRequest request,
          final HttpServletResponse response) throws IOException, ServletException {
    if(decision == Decision.ALLOWED) {
      AppUser.setCurrent(user);
      return true;
    }
    if(decision == Decision.LOGIN_REQUIRED) {
      loginRequired.send(request, response, getLoginPath(applicationId), getName(applicationId));
      return false;
    }
    final String message = decision == Decision.ROLE_REQUIRED
        ? "This is for users with another role. You are logged in as " + user.name() + "."
        : "This page or one of its regions is also used by another application, which protects it. The developer of the application has to give each its own.";
    if(loginRequired.isApiRequest(request)) {
      loginRequired.sendJson(response, HttpStatus.FORBIDDEN, message);
      return false;
    }
    final Map<String, Object> model = new HashMap<>();
    model.put("contextPath", request.getContextPath());
    model.put("name", getName(applicationId));
    model.put("heading", "You cannot open this page");
    model.put("message", message);
    model.put("home", navigationService.getHomeUrl(applicationId, user));
    model.put("user", user == null ? null : user.name());
    model.put("logoutPath", getLogoutPath(applicationId));
    model.put("csrfToken", csrfTokenProvider.getCsrfTokenValue());
    loginRequired.render("app-login-status", HttpStatus.FORBIDDEN, model, request, response);
    return false;
  }

  private String getName(final long applicationId) {
    return StringUtils.nameOrId(applications.findById(applicationId).map(Application::getName).orElse(null), "Application", applicationId);
  }

  private static Long parse(final Map<?, ?> variables, final String name) {
    try {
      return Long.valueOf(String.valueOf(variables.get(name)));
    }
    catch(NumberFormatException e) {
      return null;
    }
  }
}
