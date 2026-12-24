package org.awiki.kamikaze.summit.security;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.function.LongSupplier;

/**
 * Slows down guessing passwords: after some failed attempts under a key, only one a minute is let through. The key is
 * the user, or the browser for one that has logged in as this user before (see KnownBrowser). Kept in memory, so it is
 * per server and forgotten on a restart.
 */
class LoginThrottle
{
  static final int FREE_ATTEMPTS = 5;
  static final long PAUSE_MILLIS = 60_000;
  private static final long FORGET_MILLIS = 60 * PAUSE_MILLIS;
  private static final int MAX_KEYS = 10_000;

  private record Attempts(int count, long last) { }

  private final LongSupplier clock;
  private final Map<String, Attempts> attempts = new LinkedHashMap<>(16, 0.75f, true) {
    private static final long serialVersionUID = 1L;

    @Override
    protected boolean removeEldestEntry(final Map.Entry<String, Attempts> eldest) {
      return size() > MAX_KEYS;
    }
  };

  LoginThrottle(final LongSupplier clock) {
    this.clock = clock;
  }

  /** Call before checking the password: attempts made at the same time count as well. */
  synchronized boolean tryAttempt(final String key) {
    final long now = clock.getAsLong();
    final Attempts previous = attempts.get(key);
    final int count = previous == null || now - previous.last() >= FORGET_MILLIS ? 0 : previous.count();
    if(count >= FREE_ATTEMPTS && now - previous.last() < PAUSE_MILLIS) {
      return false;
    }
    attempts.put(key, new Attempts(count + 1, now));
    return true;
  }

  synchronized void succeeded(final String key) {
    attempts.remove(key);
  }
}
