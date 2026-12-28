package org.awiki.kamikaze.summit.security;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.awiki.kamikaze.summit.util.StringUtils;
import org.springframework.context.annotation.Lazy;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.web.util.matcher.AntPathRequestMatcher;
import org.springframework.security.web.util.matcher.RequestMatcher;
import org.springframework.stereotype.Component;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.servlet.ViewResolver;
import org.springframework.web.util.UrlPathHelper;

import com.fasterxml.jackson.databind.ObjectMapper;

import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/** What a request gets if it needs a login, to the IDE or to an application. */
@Component
class LoginRequiredResponse
{
  private static final String CSRF_PARAMETER = "_csrf";
  private static final Pattern PAGE_PATH = Pattern.compile("/run/[^/]+/(-?\\d{1,18})");

  private static final String PASSWORD_FIELDS_SQL = "select distinct f.name from field f join template t on t.id = f.template_id"
      + " where t.source like '%type=\"password\"%'";
  private static final String ON_PAGE_SQL = " and exists (select 1 from region_field rf join page_region pr on pr.region_id = rf.region_id"
      + " where rf.field_id = f.id and pr.page_id = ?)";

  private final CsrfTokenProvider csrfTokenProvider;
  private final ViewResolver viewResolver;
  private final ObjectMapper json;
  private final JdbcTemplate jdbc;
  private final RequestMatcher apiRequests = new AntPathRequestMatcher("/api/**");

  LoginRequiredResponse(final CsrfTokenProvider csrfTokenProvider, @Lazy final ViewResolver viewResolver, final ObjectMapper json, final JdbcTemplate jdbc) {
    this.csrfTokenProvider = csrfTokenProvider;
    this.viewResolver = viewResolver;
    this.json = json;
    this.jdbc = jdbc;
  }

  /**
   * @param loginPath the login page, relative to the context path
   * @param name whose login it is
   */
  void send(final HttpServletRequest request, final HttpServletResponse response, final String loginPath, final String name)
          throws IOException, ServletException {
    if(isApiRequest(request)) {
      sendJson(response, HttpStatus.UNAUTHORIZED, "You are not logged in, or your login has expired. Reload this page to log in.");
    }
    else if(isRead(request)) {
      response.sendRedirect(request.getContextPath() + loginPath);
    }
    else {
      offerToSubmitAgain(request, response, loginPath, name);
    }
  }

  boolean isApiRequest(final HttpServletRequest request) {
    return apiRequests.matches(request);
  }

  static boolean isRead(final HttpServletRequest request) {
    return HttpMethod.GET.matches(request.getMethod()) || HttpMethod.HEAD.matches(request.getMethod());
  }

  /** summit-report.js shows the message in the region. */
  void sendJson(final HttpServletResponse response, final HttpStatus status, final String message) throws IOException {
    response.setStatus(status.value());
    response.setContentType(MediaType.APPLICATION_JSON_VALUE);
    json.writeValue(response.getOutputStream(), Map.of("status", status.value(), "error", status.getReasonPhrase(), "message", message));
  }

  void render(final String view, final HttpStatus status, final Map<String, ?> model, final HttpServletRequest request, final HttpServletResponse response)
          throws ServletException {
    response.setStatus(status.value());
    try {
      viewResolver.resolveViewName(view, request.getLocale()).render(model, request, response);
    }
    catch(Exception ex) {
      throw new ServletException(ex);
    }
  }

  public record Parameter(String name, String value) { }

  /**
   * The login expired while a form was being filled in. Keeps what was typed, except passwords: the page
   * holds the submitted values and submits them again after a login in another tab. The CSRF filter has
   * already accepted the submit, so these are the user's own values.
   */
  private void offerToSubmitAgain(final HttpServletRequest request, final HttpServletResponse response, final String loginPath, final String name)
          throws ServletException {
    final MultiValueMap<String, String> submitted = new LinkedMultiValueMap<>();
    request.getParameterMap().forEach((parameter, values) -> submitted.put(parameter, List.of(values)));
    final Set<String> passwords = findPasswordFields(request);
    final List<Parameter> parameters = new ArrayList<>();
    StringUtils.withoutQueryParameters(submitted, request.getQueryString()).forEach((parameter, values) -> {
      if(!CSRF_PARAMETER.equals(parameter)) {
        values.forEach(value -> parameters.add(new Parameter(parameter, passwords.contains(parameter) ? "" : value)));
      }
    });
    final String query = request.getQueryString();
    render("login-expired", HttpStatus.UNAUTHORIZED, Map.of("contextPath", request.getContextPath(), "action", request.getRequestURI() + (query == null ? "" : "?" + query),
        "csrfToken", csrfTokenProvider.getCsrfTokenValue(), "parameters", parameters, "loginPath", loginPath, "name", name,
        "passwordsRemoved", parameters.stream().anyMatch(p -> passwords.contains(p.name()))), request, response);
  }

  /** Those of the submitted page. If the URL does not tell which page that is, those of all pages. */
  private Set<String> findPasswordFields(final HttpServletRequest request) {
    final Matcher page = PAGE_PATH.matcher(UrlPathHelper.defaultInstance.getPathWithinApplication(request));
    return new HashSet<>(page.matches() ? jdbc.queryForList(PASSWORD_FIELDS_SQL + ON_PAGE_SQL, String.class, Long.parseLong(page.group(1)))
        : jdbc.queryForList(PASSWORD_FIELDS_SQL, String.class));
  }
}
