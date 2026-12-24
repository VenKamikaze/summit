package org.awiki.kamikaze.summit.config;

import java.util.regex.Pattern;

import org.awiki.kamikaze.summit.security.IdeAccess;
import org.awiki.kamikaze.summit.security.IdeAccessDenied;
import org.awiki.kamikaze.summit.security.IdeRequestMatcher;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.context.properties.source.InvalidConfigurationPropertyValueException;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.crypto.factory.PasswordEncoderFactories;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.session.NullAuthenticatedSessionStrategy;
import org.springframework.security.web.csrf.CookieCsrfTokenRepository;
import org.springframework.security.web.csrf.CsrfTokenRepository;
import org.springframework.security.web.csrf.CsrfTokenRequestAttributeHandler;
import org.springframework.security.web.savedrequest.HttpSessionRequestCache;
import org.springframework.security.web.savedrequest.NullRequestCache;
import org.springframework.security.web.savedrequest.RequestCache;
import org.springframework.security.web.util.matcher.AntPathRequestMatcher;

/**
 * Applications are public. Access to the IDE depends on summit.ide.access, see IdeAccess.
 */
@Configuration
@EnableWebSecurity
@EnableConfigurationProperties(IdeAccessProperties.class)
public class WebSecurityConfig {

  private static final Pattern ENCODED = Pattern.compile("\\{[^{}]+\\}.*", Pattern.DOTALL);
  private static final Pattern BCRYPT = Pattern.compile("\\$2[aby]?\\$\\d\\d\\$[./0-9A-Za-z]{53}");

  /** The developer, if there is a login. Defined in any case, or Spring Boot adds a user of its own. */
  @Bean
  public InMemoryUserDetailsManager userDetailsService(final PasswordEncoder passwordEncoder, final IdeAccess access, final IdeAccessProperties properties) {
    if(access.getMode() != IdeAccess.Mode.LOGIN) {
      return new InMemoryUserDetailsManager();
    }
    return new InMemoryUserDetailsManager(User.withUsername(properties.username())
        .password(encoded(properties.password(), passwordEncoder)).authorities(access.getDeveloperAuthority()).build());
  }

  /** Accepts {id}..., a bare bcrypt hash, or a plain password. */
  static String encoded(final String password, final PasswordEncoder passwordEncoder) {
    if(BCRYPT.matcher(password).matches()) {
      return "{bcrypt}" + password;
    }
    if(!ENCODED.matcher(password).matches()) {
      return passwordEncoder.encode(password);
    }
    boolean usable = !password.startsWith("{bcrypt}") || BCRYPT.matcher(password.substring("{bcrypt}".length())).matches();
    try {
      passwordEncoder.matches("", password);
    }
    catch(RuntimeException e) {
      usable = false;
    }
    if(!usable) {
      throw new InvalidConfigurationPropertyValueException("summit.ide.password", "(hidden)",
          "It starts with {...}, but is not a password encoded as {bcrypt} or another encoding known to Spring Security.");
    }
    return password;
  }

  @Bean
  public CsrfTokenRepository csrfTokenRepository() {
      // Using CookieCsrfTokenRepository as an example
      return CookieCsrfTokenRepository.withHttpOnlyFalse();
  }

  /** Remembers which page to show after the login. Only pages: a report's data or a submit makes no sense there. */
  @Bean
  public RequestCache requestCache(final IdeAccess access) {
    if(access.getMode() != IdeAccess.Mode.LOGIN) {
      return new NullRequestCache();
    }
    final HttpSessionRequestCache cache = new HttpSessionRequestCache();
    cache.setRequestMatcher(new AntPathRequestMatcher("/run/**", "GET"));
    cache.setMatchingRequestParameterName(null); // would become a page parameter
    return cache;
  }

  @Bean
  public SecurityFilterChain filterChain(final HttpSecurity http, final IdeAccess access, final IdeRequestMatcher ideRequests,
          final IdeAccessDenied accessDenied, final RequestCache requestCache) throws Exception {
    http.csrf((csrf) -> csrf
          .csrfTokenRepository(csrfTokenRepository())
          .csrfTokenRequestHandler(new CsrfTokenRequestAttributeHandler())
          // Logging in does not replace the token: forms already open in other tabs stay valid.
          .sessionAuthenticationStrategy(new NullAuthenticatedSessionStrategy()));

    if(access.getMode() == IdeAccess.Mode.OPEN) {
      http.authorizeHttpRequests((requests) -> requests.anyRequest().permitAll());
      return http.build();
    }

    http.requestCache((cache) -> cache.requestCache(requestCache))
        .exceptionHandling((exceptions) -> exceptions.authenticationEntryPoint(accessDenied).accessDeniedHandler(accessDenied));
    if(access.getMode() == IdeAccess.Mode.DISABLED) {
      http.authorizeHttpRequests((requests) -> requests.requestMatchers(ideRequests).denyAll().anyRequest().permitAll());
    }
    else {
      http.authorizeHttpRequests((requests) -> requests
              .requestMatchers(ideRequests).hasAuthority(access.getDeveloperAuthority()).anyRequest().permitAll())
          .formLogin((login) -> login.loginPage("/login").defaultSuccessUrl(IdeAccess.IDE_HOME))
          .logout((logout) -> logout.logoutSuccessUrl("/login?logout"));
    }
    return http.build();
  }

  @Bean
  public PasswordEncoder passwordEncoder() {
      return PasswordEncoderFactories.createDelegatingPasswordEncoder();
  }
}
