package org.awiki.kamikaze.summit.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Who may use the Summit IDE. Checked at startup by IdeConfigurationCheck (names), IdeAccess
 * and WebSecurityConfig (values).
 *
 * @param access   open: anyone. login: only after logging in with the username and password below.
 *                 disabled: nobody, the IDE is answered with 404.
 * @param username for access=login
 * @param password for access=login. Plain, or encoded as {bcrypt}... (or another Spring Security encoder id).
 */
@ConfigurationProperties("summit.ide")
public record IdeAccessProperties(@DefaultValue("open") String access, @DefaultValue("developer") String username, String password)
{
  @Override
  public String toString() {
    return "IdeAccessProperties[access=" + access + ", username=" + username + "]";
  }
}
