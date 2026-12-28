package org.awiki.kamikaze.summit.security;

import org.springframework.boot.diagnostics.AbstractFailureAnalyzer;
import org.springframework.boot.diagnostics.FailureAnalysis;

/**
 * The summit.ide.* configuration is wrong, so Summit does not start. The message must not contain configured
 * values: they may be passwords. Spring Boot's own exceptions for this print them.
 */
public class IdeConfigurationException extends RuntimeException
{
  private static final long serialVersionUID = 1L;

  public IdeConfigurationException(final String message) {
    super(message);
  }

  /** Registered in META-INF/spring.factories. Prints the message without a stack trace. */
  static class Analyzer extends AbstractFailureAnalyzer<IdeConfigurationException>
  {
    @Override
    protected FailureAnalysis analyze(final Throwable rootFailure, final IdeConfigurationException cause) {
      return new FailureAnalysis(cause.getMessage(), "Correct the setting. See 'Publishing an application' in README.md.", cause);
    }
  }
}
