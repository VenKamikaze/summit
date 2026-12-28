package org.awiki.kamikaze.summit.security;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import org.awiki.kamikaze.summit.util.StringUtils;
import org.springframework.context.annotation.Lazy;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.security.web.access.AccessDeniedHandler;
import org.springframework.security.web.access.AccessDeniedHandlerImpl;
import org.springframework.security.web.csrf.CsrfException;
import org.springframework.security.web.savedrequest.RequestCache;
import org.springframework.security.web.util.matcher.AntPathRequestMatcher;
import org.springframework.security.web.util.matcher.RequestMatcher;
import org.springframework.stereotype.Component;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.servlet.View;
import org.springframework.web.servlet.ViewResolver;

import com.fasterxml.jackson.databind.ObjectMapper;

import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * Answers requests for the IDE from those who may not use it.
 */
@Component
public class IdeAccessDenied implements AuthenticationEntryPoint, AccessDeniedHandler
{
  private static final String CSRF_PARAMETER = "_csrf";

  private final IdeAccess access;
  private final IdeRequestMatcher ideRequests;
  private final RequestCache requestCache;
  private final CsrfTokenProvider csrfTokenProvider;
  private final ViewResolver viewResolver;
  private final ObjectMapper json;
  private final RequestMatcher apiRequests = new AntPathRequestMatcher("/api/**");
  private final AccessDeniedHandler defaultHandler = new AccessDeniedHandlerImpl();

  public IdeAccessDenied(final IdeAccess access, final IdeRequestMatcher ideRequests, final RequestCache requestCache,
          final CsrfTokenProvider csrfTokenProvider, @Lazy final ViewResolver viewResolver, final ObjectMapper json) {
    this.access = access;
    this.ideRequests = ideRequests;
    this.requestCache = requestCache;
    this.csrfTokenProvider = csrfTokenProvider;
    this.viewResolver = viewResolver;
    this.json = json;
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
    else if(apiRequests.matches(request)) {
      // summit-report.js shows the message in the region
      response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
      response.setContentType(MediaType.APPLICATION_JSON_VALUE);
      json.writeValue(response.getOutputStream(), Map.of("status", HttpServletResponse.SC_UNAUTHORIZED, "error", "Unauthorized",
          "message", "You are not logged in, or your login has expired. Reload this page to log in."));
    }
    else if(HttpMethod.GET.matches(request.getMethod()) || HttpMethod.HEAD.matches(request.getMethod())) {
      response.sendRedirect(request.getContextPath() + "/login");
    }
    else {
      offerToSubmitAgain(request, response);
    }
  }

  public record Parameter(String name, String value) { }

  /**
   * The login expired while a form was being filled in. Keeps what was typed: the page holds the submitted
   * values and submits them again after a login in another tab. The CSRF filter has already accepted the
   * submit, so these are the user's own values.
   */
  private void offerToSubmitAgain(final HttpServletRequest request, final HttpServletResponse response) throws ServletException {
    final MultiValueMap<String, String> submitted = new LinkedMultiValueMap<>();
    request.getParameterMap().forEach((name, values) -> submitted.put(name, List.of(values)));
    final List<Parameter> parameters = new ArrayList<>();
    StringUtils.withoutQueryParameters(submitted, request.getQueryString()).forEach((name, values) -> {
      if(!CSRF_PARAMETER.equals(name)) {
        values.forEach(value -> parameters.add(new Parameter(name, value)));
      }
    });
    final String query = request.getQueryString();
    response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
    try {
      final View view = viewResolver.resolveViewName("login-expired", request.getLocale());
      view.render(Map.of("contextPath", request.getContextPath(), "action", request.getRequestURI() + (query == null ? "" : "?" + query),
          "csrfToken", csrfTokenProvider.getCsrfTokenValue(), "parameters", parameters), request, response);
    }
    catch(Exception ex) {
      throw new ServletException(ex);
    }
  }
}
