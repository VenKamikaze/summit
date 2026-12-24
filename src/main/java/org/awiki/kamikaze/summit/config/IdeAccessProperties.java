package org.awiki.kamikaze.summit.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Who may use the Summit IDE. Checked by IdeAccess at startup. An unknown summit.ide.* property
 * is an error, because a misspelled one would leave the IDE open.
 *
 * @param access   open: anyone. login: only after logging in with the username and password below.
 *                 disabled: nobody, the IDE is answered with 404.
 * @param username for access=login
 * @param password for access=login. Plain, or encoded as {bcrypt}... (or another Spring Security encoder id).
 */
@ConfigurationProperties(prefix = "summit.ide", ignoreUnknownFields = false)
public record IdeAccessProperties(@DefaultValue("open") String access, @DefaultValue("developer") String username, String password)
{
  @Override
  public String toString() {
    return "IdeAccessProperties[access=" + access + ", username=" + username + "]";
  }
}
