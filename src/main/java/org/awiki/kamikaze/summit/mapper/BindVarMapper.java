package org.awiki.kamikaze.summit.mapper;

import java.math.BigDecimal;

import org.awiki.kamikaze.summit.constants.FieldConstants;
import org.awiki.kamikaze.summit.dto.render.DropDownFieldDto;
import org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.mapstruct.InjectionStrategy;
import org.mapstruct.Mapper;

import lombok.NonNull;

@Mapper(componentModel = "spring", injectionStrategy = InjectionStrategy.SETTER)
public interface BindVarMapper 
{
  default BindVar mapFieldDto(@NonNull FieldDto f) {
    if(f instanceof DropDownFieldDto dropdown) { // its value is the selected option, it has no processed source
      return dropdown.getChildPageItems().stream().map(DropDownOptionItemDto.class::cast)
          .filter(option -> DropDownOptionItemDto.SELECTED_TRUE.equals(option.getSelected())).findFirst()
          .map(option -> new BindVar(option.getKey(), java.sql.Types.VARCHAR, f.getName())).orElseGet(() -> mapNull(f));
    }
    if(f.getProcessedSource() != null)
	{
      if(FieldConstants.TYPE_NUMBER.equals(f.getCodeFieldType())) {
        // A NUMBER field populated with a blank value (e.g. a form re-rendered
        // after a failed validation) binds as SQL NULL, same as an unpopulated
        // field - new BigDecimal("") can only ever throw.
        final String value = f.getProcessedSource().toString().trim();
        if(value.isEmpty()) {
          return mapNull(f);
        }
        if(! isNumber(value)) {
          // Data: the request was already refused because of it, and the form is being shown again.
          if(f.isProcessedSourceData()) {
            return mapNull(f);
          }
          throw new IllegalArgumentException("Field '" + f.getName() + "' is a NUMBER field, but its source gives '" + value + "'.");
        }
        return new BindVar(new BigDecimal(value), java.sql.Types.NUMERIC, f.getName());
      }
      return new BindVar(f.getProcessedSource(), java.sql.Types.VARCHAR, f.getName());
	}
    return mapNull(f);
  }

  /**
   * With a type, so that a query can test :name is null. It is the type of the field's
   * values, so a comparison that fails with a value fails without one too.
   */
  default BindVar mapNull(@NonNull FieldDto f) {
    return new BindVar(null, FieldConstants.TYPE_NUMBER.equals(f.getCodeFieldType()) ? java.sql.Types.NUMERIC : java.sql.Types.VARCHAR, f.getName());
  }
  
  static boolean isNumber(final String value) {
    try {
      new BigDecimal(value.trim());
      return true;
    }
    catch(NumberFormatException e) {
      return false;
    }
  }

  default BindVar mapOther(@NonNull PageItem<?> p) {
    return new BindVar(null, java.sql.Types.NULL, p.getName());
  }
  
  default BindVar map(@NonNull PageItem<?> p) {
    if(p instanceof FieldDto) {
      return mapFieldDto((FieldDto) p);   	
    }
    return mapOther(p);
  }
}
