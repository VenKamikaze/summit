package org.awiki.kamikaze.summit.service.formatter;

import java.time.DateTimeException;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.regex.Pattern;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.dto.render.TemplateDto;

/**
 * An input template and its value (both unescaped), fitted to each other. Browsers replace a
 * value that an input type cannot hold by a blank, and submitting the unchanged form would
 * then delete it. This prevents that: a value that the input can hold in another notation is
 * converted, for any other the input becomes a text input.
 */
public record InputValue(String template, String value)
{
  private static final String DATA = FormatEnums.REPLACEMENT_DATA_AND_SUBREGION_VARIABLE.toString();
  private static final String TEXT = "type=\"text\"";
  private static final String NUMBER = "type=\"number\"";
  private static final String DATE = "type=\"date\"";
  private static final String DATE_TIME = "type=\"datetime-local\"";
  private static final String PASSWORD = "type=\"password\"";

  private static final Pattern NUMBER_VALUE = Pattern.compile("-?(\\d+(\\.\\d+)?|\\.\\d+)([eE][-+]?\\d+)?");
  // Browsers take milliseconds at most, and years of four digits are safe in all of them
  private static final Pattern DATE_TIME_VALUE = Pattern.compile("\\d{4}-\\d{2}-\\d{2}([T ]\\d{2}:\\d{2}(:\\d{2}(\\.\\d{1,3})?)?)?");

  public static InputValue fit(final String template, final String value)
  {
    if(StringUtils.isEmpty(value)) {
      return new InputValue(template, value);
    }
    if(template.contains(NUMBER)) {
      return NUMBER_VALUE.matcher(value).matches() ? new InputValue(template, value) : asText(template, NUMBER, value);
    }
    if(template.contains(DATE)) {
      final LocalDateTime date = parse(value);
      return date != null && date.toLocalTime().equals(LocalTime.MIDNIGHT)
              ? new InputValue(template, date.toLocalDate().toString()) : asText(template, DATE, value);
    }
    if(template.contains(DATE_TIME)) {
      final LocalDateTime dateTime = parse(value);
      if(dateTime == null) {
        return asText(template, DATE_TIME, value);
      }
      // By default only the minutes can be edited, and any other change of the seconds is an error
      final boolean hasSeconds = dateTime.getSecond() != 0 || dateTime.getNano() != 0;
      return new InputValue(hasSeconds && ! template.contains("step=")
              ? template.replace(DATE_TIME, DATE_TIME + " step=\"any\"") : template, dateTime.toString());
    }
    return new InputValue(template, value);
  }

  /** @return true if the data in the template is the value of an input, so that it is text and never markup. */
  public static boolean isInput(final String template)
  {
    return template.contains("value=\"" + DATA + "\"") || template.contains(DATA + "</textarea>");
  }

  public static boolean isPassword(final TemplateDto template)
  {
    return template != null && StringUtils.contains(template.getSource(), PASSWORD);
  }

  private static InputValue asText(final String template, final String type, final String value)
  {
    return new InputValue(template.replace(type, TEXT), value);
  }

  private static LocalDateTime parse(final String value)
  {
    if(! DATE_TIME_VALUE.matcher(value).matches() || value.startsWith("0000")) {
      return null;
    }
    try {
      return value.length() == 10 ? LocalDate.parse(value).atStartOfDay() : LocalDateTime.parse(value.replace(' ', 'T'));
    }
    catch(DateTimeException e) {
      return null;
    }
  }
}
