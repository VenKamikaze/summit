package org.awiki.kamikaze.summit.security;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class LoginThrottleTest
{
    private long now = 1_000_000;
    private final LoginThrottle throttle = new LoginThrottle(() -> now);

    private void useFreeAttempts() {
        for(int i = 0; i < LoginThrottle.FREE_ATTEMPTS; i++) {
            assertTrue(throttle.tryAttempt("ann"));
        }
    }

    @Test
    void oneAttemptAMinuteAfterTheFreeOnes() {
        useFreeAttempts();
        assertFalse(throttle.tryAttempt("ann"));
        assertTrue(throttle.tryAttempt("bob"));
        now += LoginThrottle.PAUSE_MILLIS;
        assertTrue(throttle.tryAttempt("ann"));
        assertFalse(throttle.tryAttempt("ann"));
    }

    @Test
    void refusedAttemptsDoNotProlongThePause() {
        useFreeAttempts();
        now += LoginThrottle.PAUSE_MILLIS - 1;
        assertFalse(throttle.tryAttempt("ann"));
        now += 1;
        assertTrue(throttle.tryAttempt("ann"));
    }

    @Test
    void aLoginOrAnHourStartsAgain() {
        useFreeAttempts();
        throttle.succeeded("ann");
        useFreeAttempts();
        now += 60 * LoginThrottle.PAUSE_MILLIS;
        useFreeAttempts();
    }
}
