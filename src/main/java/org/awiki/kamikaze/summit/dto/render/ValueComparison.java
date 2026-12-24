package org.awiki.kamikaze.summit.dto.render;

import java.math.BigDecimal;
import java.util.List;
import java.util.Set;
import java.util.regex.Pattern;

import org.apache.commons.lang3.StringUtils;

/**
 * Compares a value of a field with one from its metadata (the key of an option, the checked value
 * of a checkbox), which can be written differently: a boolean column arrives as t or f, and a
 * numeric(5,2) column as 1.00. Anything else must be equal, because it can be a text column, where
 * saving the other notation would change the data.
 */
final class ValueComparison
{
  // What PostgreSQL casts to a boolean
  private static final Set<String> TRUE_VALUES = Set.of("t", "true", "y", "yes", "on", "1");
  private static final Set<String> FALSE_VALUES = Set.of("f", "false", "n", "no", "off", "0");

  // Without leading zeros, which only codes have
  private static final Pattern NUMBER = Pattern.compile("-?(0|[1-9]\\d*)(\\.\\d+)?");

  private ValueComparison() {
  }

  static boolean isSame(final String value, final String authored)
  {
    return value != null && authored != null && (value.equals(authored) || isSameBoolean(value, authored) || isSameNumber(value, authored));
  }

  /** @return the one of the authored values that is the same, or null */
  static String findSame(final String value, final List<String> authored)
  {
    if(authored.contains(value)) {
      return value;
    }
    // A list like 1, 2, 3 is not one of booleans, so its 1 does not mean true
    final boolean isBooleanList = authored.stream().allMatch(key -> StringUtils.isEmpty(key)
            || TRUE_VALUES.contains(key.toLowerCase()) || FALSE_VALUES.contains(key.toLowerCase()));
    return authored.stream().filter(key -> isBooleanList ? isSame(value, key) : isSameNumber(value, key)).findFirst().orElse(null);
  }

  private static boolean isSameBoolean(final String value, final String authored)
  {
    return switch(value) {
      case "t", "true" -> TRUE_VALUES.contains(authored.toLowerCase());
      case "f", "false" -> FALSE_VALUES.contains(authored.toLowerCase());
      default -> false;
    };
  }

  private static boolean isSameNumber(final String value, final String authored)
  {
    return value != null && authored != null && NUMBER.matcher(value).matches() && NUMBER.matcher(authored).matches()
            && new BigDecimal(value).compareTo(new BigDecimal(authored)) == 0;
  }
}
