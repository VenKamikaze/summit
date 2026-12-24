package org.awiki.kamikaze.summit.service.field;

import static org.junit.jupiter.api.Assertions.assertSame;

import java.util.Set;

import org.awiki.kamikaze.summit.dto.render.DropDownFieldDto;
import org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.TemplateDto;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class TemplateFetchForKeyValuePairItemClosureTest {

    private final TemplateDto standard = template(DropDownOptionItemDto.class);
    private final TemplateFetchForKeyValuePairItemClosure fetcher = new TemplateFetchForKeyValuePairItemClosure();

    @BeforeEach
    void setUp() {
        fetcher.setTemplateService(id -> id == -1063 ? standard : null);
    }

    @Test
    void eachFieldGetsTheOptionTemplateOfItsOwnTemplate() {
        TemplateDto own = template(DropDownOptionItemDto.class);
        assertSame(own, optionTemplate(template(DropDownFieldDto.class, template(FieldDto.class), own)));
        assertSame(standard, optionTemplate(template(DropDownFieldDto.class, template(FieldDto.class))));
        assertSame(standard, optionTemplate(null));
    }

    private TemplateDto optionTemplate(TemplateDto fieldTemplate) {
        DropDownFieldDto field = new DropDownFieldDto();
        field.setTemplate(fieldTemplate);
        DropDownOptionItemDto option = new DropDownOptionItemDto("a", "A");
        fetcher.forField(field).execute(option);
        return option.getTemplateDto();
    }

    private static TemplateDto template(Class<?> forClass, TemplateDto... children) {
        TemplateDto template = new TemplateDto();
        template.setClassName(forClass.getCanonicalName());
        template.setChildren(Set.of(children));
        return template;
    }
}
