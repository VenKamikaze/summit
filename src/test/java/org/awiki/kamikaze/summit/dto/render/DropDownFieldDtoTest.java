package org.awiki.kamikaze.summit.dto.render;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.List;

import org.junit.jupiter.api.Test;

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
}
