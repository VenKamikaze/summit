package org.awiki.kamikaze.summit.config;

import org.awiki.kamikaze.summit.security.AppAccessInterceptor;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@Configuration
public class AppAccessConfig implements WebMvcConfigurer
{
  private final AppAccessInterceptor appAccess;

  public AppAccessConfig(final AppAccessInterceptor appAccess) {
    this.appAccess = appAccess;
  }

  @Override
  public void addInterceptors(final InterceptorRegistry registry) {
    registry.addInterceptor(appAccess);
  }
}
