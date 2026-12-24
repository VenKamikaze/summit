package org.awiki.kamikaze.summit.dto.render;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class FieldDtoTest {

    private FieldDto field;

    @BeforeEach
    void createField() {
        field = new FieldDto();
        field.setId(-5L);
        field.setName("item");
    }

    private void setValue(String value) {
        FieldDto.PostProcessedFieldContentDto content = field.new PostProcessedFieldContentDto();
        content.setPostProcessedContent(value);
        field.setPostProcessedSource(content);
    }

    private String variable(String name) {
        return field.getCustomReplacementVariables().get("##__" + name + "__##");
    }

    @Test
    void hasNoMarkupForSettingsThatAreNotSet() {
        assertEquals("", variable("ATTRIBUTES"));
        assertEquals("", variable("HELP"));
        assertEquals("", variable("FIELD-ERROR"));
        assertEquals("", variable("LABEL-ID"));
    }

    @Test
    void escapesHelpPlaceholderAndError() {
        field.setHelpText("<b> ##__ID__##");
        field.setPlaceholder("\"x\"");
        field.setMaxLength(5);
        field.setErrors(List.of("a < b", "c"));

        assertEquals("<div class=\"field-help\" id=\"-5-help\">&lt;b&gt; &#35;&#35;__ID__##</div>", variable("HELP"));
        assertEquals("<div class=\"fielderror\" id=\"-5-error\">a &lt; b c</div>", variable("FIELD-ERROR"));
        assertEquals(" placeholder=\"&quot;x&quot;\" maxlength=\"5\" aria-invalid=\"true\" aria-describedby=\"-5-error -5-help\"",
                variable("ATTRIBUTES"));
    }

    @Test
    void describesTheInputByWhatIsThere() {
        field.setHelpText("help");
        assertEquals(" aria-describedby=\"-5-help\"", variable("ATTRIBUTES"));
        field.setHelpText(null);
        field.setErrors(List.of("error"));
        assertEquals(" aria-invalid=\"true\" aria-describedby=\"-5-error\"", variable("ATTRIBUTES"));
    }

    @ParameterizedTest
    @CsvSource(nullValues = "null", value = {
        // value, checked value, unchecked value, is checked, submitted if unchecked
        "Y,     null,  null,  true,  N",
        "N,     null,  null,  false, N",
        "null,  null,  null,  false, N",
        "'',    null,  null,  false, N",
        "t,     null,  null,  true,  N",      // boolean column
        "f,     null,  null,  false, N",
        "true,  true,  false, true,  false",
        "f,     true,  false, false, false",
        "open,  open,  shut,  true,  shut",
        "shut,  open,  shut,  false, shut",
        "ajar,  open,  shut,  false, ajar",   // neither: kept
        "1,     1,     0,     true,  0",
        "0,     0,     1,     true,  1",      // inverted: checked means 0
        "1,     0,     1,     false, 1",
        "Y,     yes,   Y,     false, Y",
    })
    void checkboxStates(String value, String checkedValue, String uncheckedValue, boolean checked, String submittedIfUnchecked) {
        setValue(value);
        field.setCheckedValue(checkedValue);
        field.setUncheckedValue(uncheckedValue);

        assertEquals(checked ? "checked=\"checked\"" : "", variable("CHECKED"));
        assertEquals(submittedIfUnchecked, variable("UNCHECKED-VALUE"));
    }

    @Test
    void nullInAnExistingRowIsNotTheDefault() {
        FieldDto.PostProcessedFieldContentDto defaultValue = field.new PostProcessedFieldContentDto();
        defaultValue.setPostProcessedContent("Y");
        field.setPostProcessedDefaultValue(defaultValue);
        assertEquals("checked=\"checked\"", variable("CHECKED"));

        setValue(null);
        assertEquals("", variable("CHECKED"));
    }
}
