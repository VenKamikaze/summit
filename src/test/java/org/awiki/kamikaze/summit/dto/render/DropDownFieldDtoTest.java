package org.awiki.kamikaze.summit.dto.render;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.Arrays;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class DropDownFieldDtoTest {

    @Test
    void lastSelectedKeyWins() {
        DropDownOptionItemDto a = new DropDownOptionItemDto("a", "A");
        DropDownOptionItemDto b = new DropDownOptionItemDto("b", "B");
        DropDownFieldDto field = new DropDownFieldDto();
        field.setOptions(List.of(a, b));

        field.setKeyAsSelected("b"); // value from the database
        field.setKeyAsSelected("a"); // submitted value, on a re-render after a failed validation

        assertEquals(DropDownOptionItemDto.SELECTED_TRUE, a.getSelected());
        assertEquals("", b.getSelected());

        field.setKeyAsSelected(null); // a null column value selects nothing
        assertEquals("", a.getSelected());
    }

    @ParameterizedTest
    @CsvSource(nullValues = "null", value = {
        // options, value, key
        "true|false,   t,    true",          // boolean column
        "true|false,   f,    false",
        "Y|N,          t,    Y",
        "|1|0,         f,    0",
        "1|2|10,       2.00, 2",             // decimal column
        "1|2|10,       10,   10",
        "1.0|1,        1,    1",             // the same text comes first
        "1|2,          t,    null",
        "1|2,          01,   null",          // a code
        "Y|N,          y,    null",          // text column
        "Y|N,          null, null",
        "a|b,          '',   null",
    })
    void findsTheOptionByMeaning(String keys, String value, String expected) {
        DropDownFieldDto field = new DropDownFieldDto();
        field.setOptions(Arrays.stream(keys.split("\\|")).map(key -> new DropDownOptionItemDto(key, key)).toList());

        assertEquals(expected, field.findKey(value));
    }

    @Test
    void anAddedBlankOptionIsTheFirst() {
        DropDownFieldDto field = new DropDownFieldDto();
        field.setOptions(List.of(new DropDownOptionItemDto("a", "A")));

        field.addOption(new DropDownOptionItemDto("", ""));
        field.addOption(new DropDownOptionItemDto("z", "z"));

        assertEquals(List.of("", "a", "z"), field.getChildPageItems().stream().map(o -> ((DropDownOptionItemDto) o).getKey()).toList());
        field.setKeyAsSelected("z");
        assertEquals("checked=\"checked\"", field.getChildPageItems().get(2).getCustomReplacementVariables().get("##__CHECKED__##"));
        assertEquals("", field.getChildPageItems().get(1).getCustomReplacementVariables().get("##__CHECKED__##"));
    }
}
