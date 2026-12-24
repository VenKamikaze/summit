package org.awiki.kamikaze.summit.security;

import java.net.InetAddress;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.config.IdeAccessProperties;
import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.autoconfigure.web.ServerProperties;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.boot.context.properties.source.InvalidConfigurationPropertyValueException;
import org.springframework.context.event.EventListener;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;

/**
 * Who may use the Summit IDE (summit.ide.access), and what belongs to it.
 */
@Component
public class IdeAccess
{
  public enum Mode { OPEN, LOGIN, DISABLED }

  private static final Logger log = LoggerFactory.getLogger(IdeAccess.class);

  public static final long IDE_APPLICATION_ID = -20000;

  /** The first page of the IDE, relative to the context path. */
  public static final String IDE_HOME = "/run/" + IDE_APPLICATION_ID + "/-21000";

  /**
   * The applications that show or change Summit's own metadata: the IDE and the two
   * internal ones it grew out of (setup-backend.sql, test_form_dml.sql).
   */
  private static final List<Long> IDE_APPLICATION_IDS = List.of(IDE_APPLICATION_ID, -10000L, -1L);

  private static final String IS_IDE_REGION_SQL = "select exists (select 1 from page_region pr"
      + " join application_page ap on ap.page_id = pr.page_id"
      + " where pr.region_id = :id and ap.application_id in (:ide))";

  // Also a page of another application that has one of the IDE's regions: its forms and reports are the IDE's.
  private static final String IS_IDE_PAGE_SQL = "select exists (select 1 from application_page"
      + " where page_id = :id and application_id in (:ide))"
      + " or exists (select 1 from page_region pr join page_region shared on shared.region_id = pr.region_id"
      + " join application_page ap on ap.page_id = shared.page_id"
      + " where pr.page_id = :id and ap.application_id in (:ide))";

  private final Mode mode;
  private final String developerAuthority;
  private final NamedParameterJdbcTemplate jdbc;

  public IdeAccess(final IdeAccessProperties properties, final NamedParameterJdbcTemplate jdbc) {
    this.jdbc = jdbc;
    this.mode = parseMode(properties.access());
    if(mode == Mode.LOGIN) {
      requireValue("summit.ide.username", properties.username());
      requireValue("summit.ide.password", properties.password());
      this.developerAuthority = "SUMMIT_DEVELOPER_" + fingerprint(properties.username(), properties.password());
    }
    else {
      this.developerAuthority = null;
    }
  }

  private static Mode parseMode(final String value) {
    return Arrays.stream(Mode.values()).filter(m -> m.name().equalsIgnoreCase(value.trim())).findFirst()
        .orElseThrow(() -> new InvalidConfigurationPropertyValueException("summit.ide.access", value,
            "It must be one of open, login and disabled."));
  }

  private static void requireValue(final String property, final String value) {
    if(StringUtils.isBlank(value)) {
      throw new InvalidConfigurationPropertyValueException(property, value, "It is required when summit.ide.access is login.");
    }
  }

  /**
   * Sessions are kept in the database and outlive the server, so a login has to be tied to the
   * credentials it was made with: changing them ends it. The derivation is slow because the result is stored.
   */
  private static String fingerprint(final String username, final String password) {
    try {
      final PBEKeySpec spec = new PBEKeySpec(password.toCharArray(), ("summit.ide:" + username).getBytes(StandardCharsets.UTF_8), 210_000, 128);
      return HexFormat.of().formatHex(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded());
    }
    catch(GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  public Mode getMode() {
    return mode;
  }

  /** What a logged-in developer is granted. Null unless the mode is LOGIN. */
  public String getDeveloperAuthority() {
    return developerAuthority;
  }

  /** Whether the current request is from a developer who logged in. Never true unless the mode is LOGIN. */
  public boolean isLoggedIn() {
    final Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
    return developerAuthority != null && authentication != null && authentication.isAuthenticated()
        && authentication.getAuthorities().stream().anyMatch(a -> developerAuthority.equals(a.getAuthority()));
  }

  /** Whether the current request is from someone who may use the IDE. */
  public boolean isDeveloper() {
    return mode == Mode.OPEN || isLoggedIn();
  }

  public static boolean isIdeApplication(final long applicationId) {
    return IDE_APPLICATION_IDS.contains(applicationId);
  }

  public boolean isIdePage(final long pageId) {
    return exists(IS_IDE_PAGE_SQL, pageId);
  }

  public boolean isIdeRegion(final long regionId) {
    return exists(IS_IDE_REGION_SQL, regionId);
  }

  private boolean exists(final String sql, final long id) {
    return Boolean.TRUE.equals(jdbc.queryForObject(sql, Map.of("id", id, "ide", IDE_APPLICATION_IDS), Boolean.class));
  }

  @EventListener
  void logMode(final ApplicationReadyEvent event) {
    final InetAddress address = event.getApplicationContext().getBean(ServerProperties.class).getAddress();
    if(mode == Mode.OPEN && (address == null || !address.isLoopbackAddress())) {
      log.warn("The Summit IDE is open to everyone who can reach this server, including the use of any SQL as the database user."
          + " Set summit.ide.access to login or disabled, or server.address to 127.0.0.1 (see README.md).");
    }
    if(mode == Mode.DISABLED && event.getApplicationContext().getBean(SummitGlobalsConfig.class).getHomePath().startsWith("/run/" + IDE_APPLICATION_ID + "/")) {
      log.warn("GET / leads to the Summit IDE, which is disabled. Set summit.home-path to a page of your application.");
    }
  }
}
