package org.awiki.kamikaze.summit.controller;

import java.util.Map;

import org.awiki.kamikaze.summit.security.CsrfTokenProvider;
import org.awiki.kamikaze.summit.security.IdeAccess;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.servlet.ModelAndView;

import jakarta.servlet.http.HttpServletRequest;

/**
 * The login page of the IDE. Spring Security handles its submit, POST /login, and POST /logout.
 */
@Controller
public class LoginController {

  private final IdeAccess access;
  private final CsrfTokenProvider csrfTokenProvider;

  public LoginController(final IdeAccess access, final CsrfTokenProvider csrfTokenProvider) {
    this.access = access;
    this.csrfTokenProvider = csrfTokenProvider;
  }

  @GetMapping("/login")
  public ModelAndView login(final HttpServletRequest request) {
    if(access.getMode() != IdeAccess.Mode.LOGIN) {
      throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }
    if(access.isLoggedIn()) {
      return new ModelAndView("redirect:" + IdeAccess.IDE_HOME);
    }
    return new ModelAndView("login", Map.of(
        "contextPath", request.getContextPath(),
        "name", "Summit IDE",
        "loginPath", "/login",
        "csrfToken", csrfTokenProvider.getCsrfTokenValue(),
        "failed", request.getParameterMap().containsKey("error"),
        "throttled", false,
        "loggedOut", request.getParameterMap().containsKey("logout")));
  }
}
