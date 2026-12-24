package org.awiki.kamikaze.summit.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Map;

import org.apache.commons.lang3.exception.ExceptionUtils;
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
import org.springframework.boot.diagnostics.FailureAnalysis;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.env.SystemEnvironmentPropertySource;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;

/** What the summit.ide.* properties accept, and what follows from them. */
class IdeAccessConfigurationTest
{
    private static final String BCRYPT_OF_SECRET = new WebSecurityConfig().passwordEncoder().encode("a long secret");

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

        @Bean
        static IdeConfigurationCheck check(final ConfigurableEnvironment environment) {
            return new IdeConfigurationCheck(environment);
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
        CONTEXT.withPropertyValues("summit.ide.access=" + value, "summit.ide.password=a long secret")
                .run(context -> assertEquals(mode, context.getBean(IdeAccess.class).getMode()));
    }

    @ParameterizedTest
    @ValueSource(strings = { "summit.ide.access=closed", "summit.ide.access=", "summit.ide.access=true",
            "summit.ide.acces=login", "summit.ide-access=login", "summit.ide.Access=login", "summit.ide.user-name=x", "SUMMIT_IDE_ACCESS=login",
            "summit.ide=login", "spring.mvc.servlet.path=/app" })
    void mistakesDoNotLeaveTheIdeOpen(final String property) {
        CONTEXT.withPropertyValues(property).run(context -> assertNotNull(context.getStartupFailure()));
    }

    @ParameterizedTest
    @ValueSource(strings = { "summit.ide.username=dev", "summit.ide.password=", "summit.ide.password={bcrypt}secret", "summit.ide.password={nonsense}secret",
            "summit.ide.password=y2", "summit.ide.password=11 secret c", "summit.ide.password={noop}secret", "summit.ide.pasword=a long secret",
            "summit.ide.password=y2/secretsecretsecret.secret", "summit.ide.password={bcrypt}y2/secretsecretsecret" })
    void loginNeedsAUsablePassword(final String property) {
        CONTEXT.withPropertyValues("summit.ide.access=login", property).run(context -> {
            assertNotNull(context.getStartupFailure());
            for(Throwable e = context.getStartupFailure(); e != null; e = e.getCause()) {
                assertFalse(e.getMessage().contains("secret"), e.getMessage());
            }
        });
        CONTEXT.withPropertyValues("summit.ide.access=login", "summit.ide.password=a long secret", "summit.ide.username=")
                .run(context -> assertNotNull(context.getStartupFailure()));
    }

    /** Spring Boot ignores a misspelled environment variable. */
    @ParameterizedTest
    @CsvSource({ "SUMMIT_IDE_ACCESS,true", "SUMMIT_IDE_ACESS,false", "SUMMIT_IDEACCESS,false", "SUMMIT_IDE__ACCESS,false", "summit_ide_access,false",
            "summit.ide.access,false", "SUMMIT_IDE_PASWORD,false", "SUMMIT_HOMEPATH,true", "SUMMIT_ID,true" })
    void environmentVariablesMustBeSpelledRight(final String name, final boolean accepted) {
        final StandardEnvironment environment = new StandardEnvironment();
        environment.getPropertySources().addFirst(new SystemEnvironmentPropertySource("test-systemEnvironment", Map.of(name, "disabled value")));
        final IdeConfigurationCheck check = new IdeConfigurationCheck(environment);
        if(accepted) {
            check.postProcessBeanFactory(null);
            return;
        }
        final IdeConfigurationException e = assertThrows(IdeConfigurationException.class, () -> check.postProcessBeanFactory(null));
        assertTrue(e.getMessage().contains(name));
        final FailureAnalysis analysis = new IdeConfigurationException.Analyzer().analyze(e);
        assertFalse((analysis.getDescription() + analysis.getAction()).contains("disabled value"));
    }

    @ParameterizedTest // as bash leaves them: "$2y$12$..." without single quotes
    @ValueSource(strings = { "y2", "y0", "a2/Wt.abcdefghijklmnopqrstuvwxyz", "y2bcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0" })
    void theRemainsOfAnUnquotedHashAreExplained(final String password) {
        CONTEXT.withPropertyValues("summit.ide.access=login", "summit.ide.password=" + password).run(context ->
            assertTrue(ExceptionUtils.getRootCauseMessage(context.getStartupFailure()).contains("single quotes")));
    }

    @Test
    void passwordsArePlainOrEncoded() {
        assertTrue(canLogIn("a long secret", "a long secret"));
        assertFalse(canLogIn("a long secret", "A long secret"));
        assertTrue(canLogIn(BCRYPT_OF_SECRET, "a long secret"));
        assertFalse(canLogIn(BCRYPT_OF_SECRET, BCRYPT_OF_SECRET));
        assertTrue(canLogIn(BCRYPT_OF_SECRET.substring("{bcrypt}".length()), "a long secret"));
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
        CONTEXT.withPropertyValues("summit.ide.access=disabled", "summit.ide.password=a long secret")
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
