package org.awiki.kamikaze.summit.controller;

import java.io.IOException;
import java.util.HashMap;
import java.util.Map;

import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.repository.ApplicationRepository;
import org.awiki.kamikaze.summit.security.AppAccessInterceptor;
import org.awiki.kamikaze.summit.security.AppLogins;
import org.awiki.kamikaze.summit.security.AppUser;
import org.awiki.kamikaze.summit.security.CsrfTokenProvider;
import org.awiki.kamikaze.summit.security.IdeAccess;
import org.awiki.kamikaze.summit.service.NavigationService;
import org.awiki.kamikaze.summit.util.StringUtils;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.servlet.ModelAndView;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * The login page of an application. LoginController has the one of the IDE.
 */
@Controller
public class AppLoginController {

  private final AppLogins logins;
  private final ApplicationRepository applications;
  private final NavigationService navigationService;
  private final CsrfTokenProvider csrfTokenProvider;

  public AppLoginController(final AppLogins logins, final ApplicationRepository applications, final NavigationService navigationService,
          final CsrfTokenProvider csrfTokenProvider) {
    this.logins = logins;
    this.applications = applications;
    this.navigationService = navigationService;
    this.csrfTokenProvider = csrfTokenProvider;
  }

  @GetMapping("/app-login/{applicationId}")
  public ModelAndView login(@PathVariable final String applicationId, final HttpServletRequest request) {
    final Application application = findApplication(applicationId);
    final AppUser user = logins.findUser(request, application.getId());
    final Map<String, Object> model = new HashMap<>();
    model.put("contextPath", request.getContextPath());
    model.put("csrfToken", csrfTokenProvider.getCsrfTokenValue());
    model.put("name", StringUtils.nameOrId(application.getName(), "Application", application.getId()));
    if(user != null) {
      model.put("heading", "You are logged in");
      model.put("message", "You are logged in as " + user.name() + ".");
      model.put("home", navigationService.getHomeUrl(application.getId(), user));
      model.put("user", user.name());
      model.put("logoutPath", AppAccessInterceptor.getLogoutPath(application.getId()));
      return new ModelAndView("app-login-status", model);
    }
    model.put("loginPath", AppAccessInterceptor.getLoginPath(application.getId()));
    model.put("failed", request.getParameterMap().containsKey("error"));
    model.put("throttled", request.getParameterMap().containsKey("wait"));
    model.put("loggedOut", request.getParameterMap().containsKey("logout"));
    return new ModelAndView("login", model);
  }

  @PostMapping("/app-login/{applicationId}")
  public void logIn(@PathVariable final String applicationId, final HttpServletRequest request, final HttpServletResponse response) throws IOException {
    final long id = findApplication(applicationId).getId();
    final String loginUrl = request.getContextPath() + AppAccessInterceptor.getLoginPath(id);
    switch(logins.logIn(request, response, id, request.getParameter("username"), request.getParameter("password"))) {
      case LOGGED_IN -> {
        final String path = logins.takeContinuePath(request, id);
        final String home = path == null ? navigationService.getHomeUrl(id, logins.findUser(request, id)) : null;
        response.sendRedirect(path != null ? request.getContextPath() + path : home != null ? home : loginUrl);
      }
      case THROTTLED -> response.sendRedirect(loginUrl + "?wait");
      default -> response.sendRedirect(loginUrl + "?error");
    }
  }

  @PostMapping("/app-logout/{applicationId}")
  public void logOut(@PathVariable final String applicationId, final HttpServletRequest request, final HttpServletResponse response) throws IOException {
    final long id = findApplication(applicationId).getId();
    logins.logOut(request, id);
    response.sendRedirect(request.getContextPath() + AppAccessInterceptor.getLoginPath(id) + "?logout");
  }

  private Application findApplication(final String applicationId) {
    try {
      final long id = Long.parseLong(applicationId);
      if(!IdeAccess.isIdeApplication(id)) {
        return applications.findById(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
      }
    }
    catch(NumberFormatException e) {
      // no such application
    }
    throw new ResponseStatusException(HttpStatus.NOT_FOUND);
  }
}
