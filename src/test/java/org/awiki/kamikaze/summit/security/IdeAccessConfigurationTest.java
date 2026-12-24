package org.awiki.kamikaze.summit.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.awiki.kamikaze.summit.config.IdeAccessProperties;
import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.awiki.kamikaze.summit.config.WebSecurityConfig;
import org.awiki.kamikaze.summit.exception.ErrorDescriber;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;

/** What the summit.ide.* properties accept, and what follows from them. */
class IdeAccessConfigurationTest
{
    private static final String BCRYPT_OF_SECRET = new WebSecurityConfig().passwordEncoder().encode("secret");

    @EnableConfigurationProperties(IdeAccessProperties.class)
    static class Configuration
    {
        @Bean
        IdeAccess ideAccess(final IdeAccessProperties properties) {
            return new IdeAccess(properties, null);
        }

        @Bean
        InMemoryUserDetailsManager users(final IdeAccess access, final IdeAccessProperties properties) {
            final WebSecurityConfig config = new WebSecurityConfig();
            return config.userDetailsService(config.passwordEncoder(), access, properties);
        }
    }

    private static final ApplicationContextRunner CONTEXT = new ApplicationContextRunner().withUserConfiguration(Configuration.class);

    private static boolean canLogIn(final String configuredPassword, final String entered) {
        final boolean[] matches = new boolean[1];
        CONTEXT.withPropertyValues("summit.ide.access=login", "summit.ide.password=" + configuredPassword).run(context -> {
            assertNull(context.getStartupFailure());
            final PasswordEncoder encoder = new WebSecurityConfig().passwordEncoder();
            matches[0] = encoder.matches(entered, context.getBean(InMemoryUserDetailsManager.class).loadUserByUsername("developer").getPassword());
        });
        return matches[0];
    }

    @Test
    void openIsTheDefaultAndHasNoUsers() {
        CONTEXT.run(context -> {
            assertEquals(IdeAccess.Mode.OPEN, context.getBean(IdeAccess.class).getMode());
            final InMemoryUserDetailsManager users = context.getBean(InMemoryUserDetailsManager.class);
            assertFalse(users.userExists("admin") || users.userExists("developer"));
        });
    }

    @ParameterizedTest
    @CsvSource({ "open,OPEN", "Login,LOGIN", "DISABLED,DISABLED" })
    void knownModes(final String value, final IdeAccess.Mode mode) {
        CONTEXT.withPropertyValues("summit.ide.access=" + value, "summit.ide.password=x")
                .run(context -> assertEquals(mode, context.getBean(IdeAccess.class).getMode()));
    }

    @ParameterizedTest
    @ValueSource(strings = { "summit.ide.access=closed", "summit.ide.access=", "summit.ide.access=true", "summit.ide.acces=login" })
    void mistakesDoNotLeaveTheIdeOpen(final String property) {
        CONTEXT.withPropertyValues(property).run(context -> assertNotNull(context.getStartupFailure()));
    }

    @ParameterizedTest
    @ValueSource(strings = { "summit.ide.username=dev", "summit.ide.password=", "summit.ide.password={bcrypt}secret", "summit.ide.password={nonsense}secret" })
    void loginNeedsAUsablePassword(final String property) {
        CONTEXT.withPropertyValues("summit.ide.access=login", property).run(context -> {
            assertNotNull(context.getStartupFailure());
            for(Throwable e = context.getStartupFailure(); e != null; e = e.getCause()) {
                assertFalse(e.getMessage().contains("secret"), e.getMessage());
            }
        });
        CONTEXT.withPropertyValues("summit.ide.access=login", "summit.ide.password=x", "summit.ide.username=")
                .run(context -> assertNotNull(context.getStartupFailure()));
    }

    @Test
    void passwordsArePlainOrEncoded() {
        assertTrue(canLogIn("secret", "secret"));
        assertFalse(canLogIn("secret", "Secret"));
        assertTrue(canLogIn(BCRYPT_OF_SECRET, "secret"));
        assertFalse(canLogIn(BCRYPT_OF_SECRET, BCRYPT_OF_SECRET));
        assertTrue(canLogIn(BCRYPT_OF_SECRET.substring("{bcrypt}".length()), "secret"));
    }

    @Test
    void aLoginIsTiedToTheCredentials() {
        final String authority = access("login", "dev", "one").getDeveloperAuthority();

        assertEquals(authority, access("login", "dev", "one").getDeveloperAuthority()); // survives a restart
        assertNotEquals(authority, access("login", "dev", "two").getDeveloperAuthority());
        assertNotEquals(authority, access("login", "other", "one").getDeveloperAuthority());
        assertNull(access("open", "dev", "one").getDeveloperAuthority());
    }

    @Test
    void credentialsMeanNothingUnlessThereIsALogin() {
        CONTEXT.withPropertyValues("summit.ide.access=disabled", "summit.ide.password=x")
                .run(context -> assertFalse(context.getBean(InMemoryUserDetailsManager.class).userExists("developer")));
    }

    private static IdeAccess access(final String mode, final String username, final String password) {
        return new IdeAccess(new IdeAccessProperties(mode, username, password), null);
    }

    @ParameterizedTest // nobody is logged in here
    @CsvSource({ "open,,true", "login,,false", "disabled,,false", "open,false,false", "login,true,true", "disabled,true,true" })
    void errorDetailsFollowTheAccessUnlessSet(final String mode, final Boolean showErrorDetails, final boolean expected) {
        final SummitGlobalsConfig config = new SummitGlobalsConfig();
        config.setShowErrorDetails(showErrorDetails);
        assertEquals(expected, new ErrorDescriber(config, access(mode, "dev", "one")).isShowDetails());
    }
}
