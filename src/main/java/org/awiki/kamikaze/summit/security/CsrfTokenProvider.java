package org.awiki.kamikaze.summit.security;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.web.csrf.CsrfToken;
import org.springframework.security.web.csrf.CsrfTokenRepository;
import org.springframework.stereotype.Component;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import jakarta.servlet.http.HttpServletRequest;

@Component
public class CsrfTokenProvider {
  
  private CsrfTokenRepository csrfTokenRepository;

  @Autowired
  public void setCsrfTokenRepository(CsrfTokenRepository repo) {
    this.csrfTokenRepository = repo;
  }
  
  /**
   * The token CsrfFilter resolved for this request: the one already held by the
   * browser if there is one, otherwise a new one that is saved on first access.
   * Never generate a token per call: each one replaces the browser's cookie,
   * which breaks every other form already rendered with the previous value
   * (a second form on the same page, or the same app open in another tab).
   */
  private CsrfToken getCsrfToken() {
    ServletRequestAttributes attr = (ServletRequestAttributes) RequestContextHolder.currentRequestAttributes();
    HttpServletRequest request = attr.getRequest();

    CsrfToken token = (CsrfToken) request.getAttribute(CsrfToken.class.getName());
    if(token == null) {
      // The security filter chain did not run for this request.
      token = csrfTokenRepository.loadDeferredToken(request, attr.getResponse()).get();
    }
    return token;
  }

  public String getCsrfTokenValue() {
    return getCsrfToken().getToken();
  }
  
  public String getCsrfTokenHtmlInput() {
      // Return the HTML input field
      final CsrfToken token = getCsrfToken();
      return String.format("<input type=\"hidden\" name=\"%s\" value=\"%s\"/>", token.getParameterName(), token.getToken());
  }
}
