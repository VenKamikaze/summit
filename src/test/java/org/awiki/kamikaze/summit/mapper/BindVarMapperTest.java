package org.awiki.kamikaze.summit.mapper;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.math.BigDecimal;
import java.util.List;

import org.awiki.kamikaze.summit.dto.render.DropDownFieldDto;
import org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.junit.jupiter.api.Test;

class BindVarMapperTest {

    private final BindVarMapper mapper = new BindVarMapper() { };

    private static FieldDto numberField(String value, boolean data) {
        FieldDto field = new FieldDto();
        field.setName("qty");
        field.setCodeFieldType("NUMBER");
        FieldDto.PostProcessedFieldContentDto content = field.new PostProcessedFieldContentDto();
        content.setPostProcessedContent(value);
        content.setData(data);
        field.setPostProcessedSource(content);
        return field;
    }

    @Test
    void numberFieldsBindAsNumbersAndBlanksAsNull() {
        assertEquals(new BigDecimal("12.5"), mapper.map(numberField(" 12.5 ", true)).getValue());
        assertNull(mapper.map(numberField(" ", true)).getValue());
    }

    @Test
    void refusedInputBindsAsNullButAWrongSourceIsReported() {
        assertNull(mapper.map(numberField("12x", true)).getValue());
        assertThrows(IllegalArgumentException.class, () -> mapper.map(numberField("12x", false)));
    }

    @Test
    void dropDownsBindTheirSelectedOption() {
        DropDownFieldDto field = new DropDownFieldDto();
        field.setName("customer_id");
        field.setOptions(List.of(new DropDownOptionItemDto("1", "Ada"), new DropDownOptionItemDto("2", "Grace")));
        assertNull(mapper.map(field).getValue());

        field.setKeyAsSelected("2");
        assertEquals("2", mapper.map(field).getValue());
    }
}
