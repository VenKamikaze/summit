package org.awiki.kamikaze.summit.security;

import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.TreeSet;

import org.springframework.beans.factory.config.BeanFactoryPostProcessor;
import org.springframework.beans.factory.config.ConfigurableListableBeanFactory;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.EnumerablePropertySource;
import org.springframework.core.env.PropertySource;
import org.springframework.core.env.SystemEnvironmentPropertySource;

/**
 * Refuses to start with a summit.ide.* setting, from any source, whose name is not exactly right. Spring Boot
 * ignores most of these, and always ignores environment variables, which would leave the IDE open.
 * Runs before the settings are used.
 */
public class IdeConfigurationCheck implements BeanFactoryPostProcessor
{
  private static final List<String> PROPERTIES = List.of("summit.ide.access", "summit.ide.username", "summit.ide.password");
  private static final List<String> VARIABLES = List.of("SUMMIT_IDE_ACCESS", "SUMMIT_IDE_USERNAME", "SUMMIT_IDE_PASSWORD");

  private final ConfigurableEnvironment environment;

  public IdeConfigurationCheck(final ConfigurableEnvironment environment) {
    this.environment = environment;
  }

  @Override
  public void postProcessBeanFactory(final ConfigurableListableBeanFactory beanFactory) {
    final Set<String> unknown = new TreeSet<>();
    for(final PropertySource<?> source : environment.getPropertySources()) {
      if(source instanceof EnumerablePropertySource<?> enumerable) {
        final List<String> known = source instanceof SystemEnvironmentPropertySource ? VARIABLES : PROPERTIES;
        for(final String name : enumerable.getPropertyNames()) {
          // Whatever the case and punctuation: summit.ide-access, SUMMIT_IDEACCESS, -DSUMMIT_IDE_ACCESS
          if(name.toLowerCase(Locale.ROOT).replaceAll("[^a-z0-9]", "").startsWith("summitide") && !known.contains(name)) {
            unknown.add(name);
          }
        }
      }
    }
    if(!unknown.isEmpty()) {
      throw new IdeConfigurationException("Unknown setting: " + String.join(", ", unknown) + ". The settings for access to the IDE are "
          + String.join(", ", PROPERTIES) + ", or as environment variables " + String.join(", ", VARIABLES) + ".");
    }
    // The access rules and the login expect Summit's URLs at the root of the web application.
    final String servletPath = environment.getProperty("spring.mvc.servlet.path", "/");
    if(!"/".equals(servletPath) && !"".equals(servletPath)) {
      throw new IdeConfigurationException("Summit does not support spring.mvc.servlet.path. Use server.servlet.context-path.");
    }
  }
}
