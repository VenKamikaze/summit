package org.awiki.kamikaze.summit.security;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.time.Duration;
import java.util.HexFormat;
import java.util.UUID;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

import org.springframework.http.ResponseCookie;
import org.springframework.web.util.WebUtils;

import jakarta.servlet.http.Cookie;
import jakarta.servlet.http.HttpServletRequest;

/**
 * A cookie that says that a browser has logged in as a user before. It has failed attempts of its own in LoginThrottle,
 * so that others who guess passwords cannot keep the user out. It does not log anyone in.
 *
 * Signed with the hash of the user's password: it needs no key of its own, and ends with the password.
 */
final class KnownBrowser
{
  private static final String COOKIE = "SUMMIT_KNOWN_BROWSER";
  private static final Duration MAX_AGE = Duration.ofDays(365);

  private KnownBrowser() { }

  /** @return what identifies the browser, null if it is not known to have logged in as this user */
  static String find(final HttpServletRequest request, final long userId, final String passwordHash) {
    final Cookie cookie = WebUtils.getCookie(request, COOKIE);
    final String[] parts = cookie == null || cookie.getValue() == null ? new String[0] : cookie.getValue().split("\\.", -1);
    final boolean known = parts.length == 2 && parts[0].length() == 36
        && MessageDigest.isEqual(sign(parts[0], userId, passwordHash).getBytes(StandardCharsets.UTF_8), parts[1].getBytes(StandardCharsets.UTF_8));
    return known ? parts[0] : null;
  }

  /** Only sent to the login page of the application. */
  static ResponseCookie create(final HttpServletRequest request, final long applicationId, final long userId, final String passwordHash) {
    final String known = find(request, userId, passwordHash);
    final String browser = known != null ? known : UUID.randomUUID().toString();
    return ResponseCookie.from(COOKIE, browser + "." + sign(browser, userId, passwordHash)).httpOnly(true).secure(request.isSecure()).sameSite("Lax")
        .path(request.getContextPath() + AppAccessInterceptor.getLoginPath(applicationId)).maxAge(MAX_AGE).build();
  }

  private static String sign(final String browser, final long userId, final String passwordHash) {
    try {
      final Mac mac = Mac.getInstance("HmacSHA256");
      mac.init(new SecretKeySpec(passwordHash.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
      return HexFormat.of().formatHex(mac.doFinal(("known browser " + userId + " " + browser).getBytes(StandardCharsets.UTF_8)));
    }
    catch(GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }
}
