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
    void aValueThatIsTooLongForTheBrowserCanBeEdited() {
        field.setMaxLength(3);
        setValue("abc");
        assertEquals(" maxlength=\"3\"", variable("ATTRIBUTES"));
        setValue("\uD83D\uDE00\uD83D\uDE00"); // two characters in the database
        assertEquals("", variable("ATTRIBUTES"));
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
        "t,     1,     0,     true,  0",
        "1.00,  1,     0,     true,  0",      // decimal column
        "0.00,  1,     0,     false, 0",
        "1,     null,  null,  false, 1",      // other words for true and false in a text column: kept
        "yes,   null,  null,  false, yes",
        "y,     null,  null,  false, y",
        "n,     null,  null,  false, n",
        "t,     open,  shut,  false, t",
    })
    void checkboxStates(String value, String checkedValue, String uncheckedValue, boolean checked, String submittedIfUnchecked) {
        setValue(value);
        field.setCheckedValue(checkedValue);
        field.setUncheckedValue(uncheckedValue);

        assertEquals(checked ? "checked=\"checked\"" : "", variable("CHECKED"));
        assertEquals(submittedIfUnchecked, variable("UNCHECKED-VALUE"));
    }

    @Test
    void aCopyForAnotherRegionHasItsOwnElementsAndState() {
        LabelDto label = new LabelDto(7, "Label", field);
        label.setCodeLabelType("LEFT_OPT");
        field.setLabel(label);
        field.setHelpText("help");
        FieldDto copy = field.copyForRegion(-3L);
        copy.setErrors(List.of("error"));

        assertEquals("-5", field.getElementId());
        assertEquals("label-7", variable("LABEL-ID"));
        assertEquals(" aria-describedby=\"-5-help\"", variable("ATTRIBUTES"));
        assertEquals("for=\"-5\"", field.getLabel().getLabelFor());

        field = copy;
        assertEquals("-3_-5", field.getElementId());
        assertEquals(-5L, field.getId());
        assertEquals("label--3_-5", variable("LABEL-ID"));
        assertEquals(" aria-invalid=\"true\" aria-describedby=\"-3_-5-error -3_-5-help\"", variable("ATTRIBUTES"));
        assertEquals("for=\"-3_-5\"", field.getLabel().getLabelFor());
        assertEquals(DropDownFieldDto.class, new DropDownFieldDto().copyForRegion(1L).getClass());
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
