package org.awiki.kamikaze.summit.service.formatter;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.awiki.kamikaze.summit.dto.render.TemplateDto;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

class InputValueTest {

    private static String template(String type) {
        return "<input type=\"" + type + "\" value=\"##__DATA__##\" />";
    }

    @ParameterizedTest
    @CsvSource({
        "date, 2027-01-15, 2027-01-15",
        "date, 2027-01-15 00:00:00, 2027-01-15",
        "date, 2027-01-15T00:00, 2027-01-15",
        "datetime-local, 2027-01-15 09:30:00, 2027-01-15T09:30",
        "datetime-local, 2027-01-15T09:30, 2027-01-15T09:30",
        "datetime-local, 2027-01-15, 2027-01-15T00:00",
        "number, -12.50, -12.50",
        "number, 1e3, 1e3",
        "number, 1e+30, 1e+30",
        "text, anything, anything",
        "email, first.last+tag@mail.example.com, first.last+tag@mail.example.com",
        "url, https://example.com/a?b=c&d=1#e, https://example.com/a?b=c&d=1#e",
        "url, mailto:a@example.com, mailto:a@example.com",
    })
    void convertsWhatTheInputCanHold(String type, String value, String expected) {
        assertEquals(new InputValue(template(type), expected), InputValue.fit(template(type), value));
    }

    @ParameterizedTest
    @CsvSource({"2027-01-15 09:30:45, 2027-01-15T09:30:45", "2027-01-15 09:30:45.5, 2027-01-15T09:30:45.500", "2027-01-15 09:30:00.001, 2027-01-15T09:30:00.001"})
    void secondsCanBeEditedIfTheValueHasThem(String value, String expected) {
        InputValue input = InputValue.fit(template("datetime-local"), value);

        assertEquals(expected, input.value());
        assertTrue(input.template().contains("type=\"datetime-local\" step=\"any\""));
    }

    @ParameterizedTest
    @CsvSource({
        "date, 2027-01-15 09:30:00",         // would lose the time
        "date, 2027-02-30",                  // submitted by hand, shown again with the error
        "date, 0044-03-15 BC",
        "date, infinity",
        "date, 12027-01-15",
        "date, 15/01/2027",
        "datetime-local, 2027-01-15 09:30:00.123456",
        "datetime-local, 2027-01-15 09:30:00+00",
        "datetime-local, 2027-01-15 25:30",
        "number, NaN",
        "number, 1e999",                     // more than a browser can count
        "number, twelve",
        "email, ' a@example.com'",           // the browser would cut off the space
        "email, ann",                        // the browser would not submit the form
        "email, Ann <a@example.com>",
        "email, a@-example.com",
        "url, 'https://example.com '",
        "url, www.example.com",
        "url, https://",
        "url, https://exa mple.com",
        "url, https://example.com:99999",
    })
    void showsAnyOtherValueAsText(String type, String value) {
        assertEquals(new InputValue(template("text"), value), InputValue.fit(template(type), value));
    }

    @ParameterizedTest
    @ValueSource(strings = {"date", "datetime-local", "number"})
    void blankStaysBlank(String type) {
        assertEquals(new InputValue(template(type), ""), InputValue.fit(template(type), ""));
    }

    @ParameterizedTest
    @ValueSource(strings = {"text", "email", "url", "date"})
    void lineBreaksNeedATextarea(String type) {
        String template = "<input type=\"" + type + "\" name=\"##__NAME__##\" value=\"##__DATA__##\"##__ATTRIBUTES__## />";
        assertEquals(new InputValue("<textarea rows=\"3\" name=\"##__NAME__##\"##__ATTRIBUTES__## >\n##__DATA__##</textarea>", "\na\nb"),
                InputValue.fit(template, "\na\nb"));
        assertEquals(new InputValue("<textarea>##__DATA__##</textarea>", "a\nb"), InputValue.fit("<textarea>##__DATA__##</textarea>", "a\nb"));
    }

    @Test
    void recognisesInputsAndPasswords() {
        assertTrue(InputValue.isInput(template("text")));
        assertTrue(InputValue.isInput("<textarea>##__DATA__##</textarea>"));
        assertFalse(InputValue.isInput("<div>##__DATA__##</div>"));

        TemplateDto password = new TemplateDto();
        password.setSource("<input type=\"password\" />");
        assertTrue(InputValue.isPassword(password));
        assertFalse(InputValue.isPassword(new TemplateDto()));
        assertFalse(InputValue.isPassword(null));
    }
}
