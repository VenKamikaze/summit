package org.awiki.kamikaze.summit.security;

import java.io.IOException;

import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.security.web.access.AccessDeniedHandler;
import org.springframework.security.web.access.AccessDeniedHandlerImpl;
import org.springframework.security.web.csrf.CsrfException;
import org.springframework.security.web.savedrequest.RequestCache;
import org.springframework.stereotype.Component;

import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * Answers requests for the IDE from those who may not use it.
 */
@Component
public class IdeAccessDenied implements AuthenticationEntryPoint, AccessDeniedHandler
{
  private final IdeAccess access;
  private final IdeRequestMatcher ideRequests;
  private final RequestCache requestCache;
  private final LoginRequiredResponse loginRequired;
  private final AccessDeniedHandler defaultHandler = new AccessDeniedHandlerImpl();

  public IdeAccessDenied(final IdeAccess access, final IdeRequestMatcher ideRequests, final RequestCache requestCache,
          final LoginRequiredResponse loginRequired) {
    this.access = access;
    this.ideRequests = ideRequests;
    this.requestCache = requestCache;
    this.loginRequired = loginRequired;
  }

  /** Spring Security comes here if the user is logged in, but not with the current credentials, or if the CSRF token is wrong. */
  @Override
  public void handle(final HttpServletRequest request, final HttpServletResponse response, final AccessDeniedException e)
          throws IOException, ServletException {
    final boolean csrfFailure = e instanceof CsrfException;
    if(csrfFailure && access.getMode() != IdeAccess.Mode.DISABLED || !ideRequests.matches(request)) {
      defaultHandler.handle(request, response, e);
      return;
    }
    requestCache.saveRequest(request, response);
    commence(request, response, null);
  }

  @Override
  public void commence(final HttpServletRequest request, final HttpServletResponse response, final AuthenticationException e)
          throws IOException, ServletException {
    if(access.getMode() == IdeAccess.Mode.DISABLED) {
      response.sendError(HttpServletResponse.SC_NOT_FOUND);
    }
    else {
      loginRequired.send(request, response, "/login", "Summit IDE");
    }
  }
}
