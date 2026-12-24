package org.awiki.kamikaze.summit.security;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.servlet.http.HttpSession;

/**
 * The logins of the users of applications (APPLICATION_USER). A browser session can have one for each application.
 *
 * The session only remembers who logged in. The user is read again for every request, so deactivating or deleting a
 * user, other roles and a new password take effect at once.
 */
@Component
public class AppLogins
{
  public enum Result { LOGGED_IN, WRONG, THROTTLED }

  private static final Logger log = LoggerFactory.getLogger(AppLogins.class);

  /** Application ID -> user ID and fingerprint of the password. Plain types, because sessions outlive a release. */
  private static final String LOGINS_ATTRIBUTE = "summit.app-logins";

  /** Application ID -> where to go after the login, relative to the context path. */
  private static final String CONTINUE_ATTRIBUTE = "summit.app-login-continue";

  private static final int MAX_NAME_LENGTH = 100;

  private static final String USER_SQL = "select u.id, u.application_id, u.username, u.password_hash,"
      + " array(select r.role_name from application_user_role r where r.user_id = u.id)::text[] as roles"
      + " from application_user u where u.application_id = :applicationId and u.active = 'Y' and ";

  private record StoredUser(AppUser user, String passwordHash) { }

  private static final RowMapper<StoredUser> USER_MAPPER = (rs, row) -> new StoredUser(new AppUser(rs.getLong("id"), rs.getLong("application_id"),
      rs.getString("username"), Set.copyOf(new LinkedHashSet<>(Arrays.asList((String[]) rs.getArray("roles").getArray())))), rs.getString("password_hash"));

  private final NamedParameterJdbcTemplate jdbc;
  private final PasswordEncoder passwordEncoder;
  private final LoginThrottle throttle = new LoginThrottle(System::currentTimeMillis);
  private final String unknownUsersHash;

  public AppLogins(final NamedParameterJdbcTemplate jdbc, final PasswordEncoder passwordEncoder) {
    this.jdbc = jdbc;
    this.passwordEncoder = passwordEncoder;
    this.unknownUsersHash = passwordEncoder.encode(UUID.randomUUID().toString());
  }

  /** @return the user logged in to an application, null if there is none */
  public AppUser findUser(final HttpServletRequest request, final long applicationId) {
    final String login = getMap(request, LOGINS_ATTRIBUTE).get(applicationId);
    if(login == null) {
      return null;
    }
    final long userId = Long.parseLong(login.substring(0, login.indexOf(' ')));
    return jdbc.query(USER_SQL + "u.id = :userId", Map.of("applicationId", applicationId, "userId", userId), USER_MAPPER).stream()
        .filter(stored -> login.equals(describe(stored))).map(StoredUser::user).findFirst().orElse(null);
  }

  public Result logIn(final HttpServletRequest request, final HttpServletResponse response, final long applicationId, final String username, final String password) {
    final String name = username == null ? "" : username.strip();
    final boolean possible = !name.isEmpty() && name.length() <= MAX_NAME_LENGTH && name.chars().noneMatch(Character::isISOControl);
    final StoredUser stored = !possible ? null : jdbc.query(USER_SQL + "lower(u.username) = lower(:username)",
        Map.of("applicationId", applicationId, "username", name), USER_MAPPER).stream().findFirst().orElse(null);

    final String browser = stored == null ? null : KnownBrowser.find(request, stored.user().id(), stored.passwordHash());
    final String throttled = browser != null ? "browser " + browser + " id " + stored.user().id() : applicationId + (stored != null ? " id " + stored.user().id() : " name " + (possible ? name.toLowerCase() : ""));
    if(!throttle.tryAttempt(throttled)) {
      log.warn("Login to application {} refused after too many failed attempts", applicationId);
      return Result.THROTTLED;
    }
    // Takes as long for a user that does not exist.
    final boolean matches = matches(password, stored == null ? unknownUsersHash : stored.passwordHash());
    if(stored == null || !matches) {
      log.info("Failed login to application {}", applicationId);
      return Result.WRONG;
    }
    throttle.succeeded(throttled);

    request.getSession();
    request.changeSessionId();
    put(request, LOGINS_ATTRIBUTE, applicationId, describe(stored));
    response.addHeader(HttpHeaders.SET_COOKIE, KnownBrowser.create(request, applicationId, stored.user().id(), stored.passwordHash()).toString());
    return Result.LOGGED_IN;
  }

  public void logOut(final HttpServletRequest request, final long applicationId) {
    put(request, LOGINS_ATTRIBUTE, applicationId, null);
  }

  void continueAfterLogin(final HttpServletRequest request, final long applicationId, final String path) {
    put(request, CONTINUE_ATTRIBUTE, applicationId, path);
  }

  /** @return the page that led to the login, once; null if there is none */
  public String takeContinuePath(final HttpServletRequest request, final long applicationId) {
    final String path = getMap(request, CONTINUE_ATTRIBUTE).get(applicationId);
    if(path != null) {
      put(request, CONTINUE_ATTRIBUTE, applicationId, null);
    }
    return path;
  }

  private boolean matches(final String password, final String hash) {
    try {
      return password != null && passwordEncoder.matches(password, hash);
    }
    catch(IllegalArgumentException e) {
      log.error("A user of an application has a password hash that cannot be used", e);
      return false;
    }
  }

  /** Ends with the password, without exposing its hash in the session table. */
  private static String describe(final StoredUser stored) {
    try {
      final byte[] digest = MessageDigest.getInstance("SHA-256").digest(stored.passwordHash().getBytes(StandardCharsets.UTF_8));
      return stored.user().id() + " " + HexFormat.of().formatHex(digest);
    }
    catch(GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  @SuppressWarnings("unchecked")
  private static Map<Long, String> getMap(final HttpServletRequest request, final String attribute) {
    final HttpSession session = request.getSession(false);
    final Object map = session == null ? null : session.getAttribute(attribute);
    return map == null ? Map.of() : (Map<Long, String>) map;
  }

  private static void put(final HttpServletRequest request, final String attribute, final long applicationId, final String value) {
    final Map<Long, String> map = new HashMap<>(getMap(request, attribute));
    if(value == null ? map.remove(applicationId) != null : !value.equals(map.put(applicationId, value))) {
      request.getSession().setAttribute(attribute, map); // sessions are stored when an attribute is set
    }
  }
}
