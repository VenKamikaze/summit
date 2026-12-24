package org.awiki.kamikaze.summit.security;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.dto.render.FieldDto;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;
import org.springframework.util.MultiValueMap;

/**
 * Fields with the "New password" template. Validations and processing only get to see the hash of what was typed;
 * a field that was left blank stays blank. Their values are never shown again and never end up in a URL.
 */
@Component
public class NewPasswordFields
{
  static final long TEMPLATE_ID = -32000;
  static final int MINIMUM_LENGTH = 8;
  private static final int MAXIMUM_BYTES = 72; // bcrypt ignores the rest

  private final PasswordEncoder passwordEncoder;

  public NewPasswordFields(final PasswordEncoder passwordEncoder) {
    this.passwordEncoder = passwordEncoder;
  }

  /**
   * Replaces the submitted passwords by their hashes.
   * @return messages about unsuitable ones, which are removed
   */
  public List<String> encode(final PageDto page, final MultiValueMap<String, String> parameterMap) {
    final List<String> errors = new ArrayList<>();
    for(final FieldDto field : findFields(page)) {
      final List<String> values = parameterMap.get(field.getName());
      if(values == null) {
        continue;
      }
      final List<String> encoded = new ArrayList<>();
      for(final String password : values) {
        final String error = findError(password);
        if(error != null) {
          errors.add((field.getLabel() != null && StringUtils.isNotBlank(field.getLabel().getText()) ? field.getLabel().getText() : field.getName()) + error);
        }
        encoded.add(StringUtils.isEmpty(password) || error != null ? "" : passwordEncoder.encode(password));
      }
      parameterMap.put(field.getName(), encoded);
    }
    return errors;
  }

  public void remove(final PageDto page, final MultiValueMap<String, String> parameterMap) {
    findFields(page).forEach(field -> parameterMap.remove(field.getName()));
  }

  public static boolean isNewPassword(final FieldDto field) {
    return field.getTemplate() != null && field.getTemplate().getId() == TEMPLATE_ID;
  }

  private static String findError(final String password) {
    if(StringUtils.isEmpty(password)) {
      return null;
    }
    if(password.length() < MINIMUM_LENGTH || StringUtils.isBlank(password)) {
      return " must have at least " + MINIMUM_LENGTH + " characters.";
    }
    return password.getBytes(StandardCharsets.UTF_8).length > MAXIMUM_BYTES ? " is too long: use at most " + MAXIMUM_BYTES + " characters." : null;
  }

  /** One per name: the same name in two regions must not be encoded twice. */
  private static List<FieldDto> findFields(final PageDto page) {
    final List<FieldDto> fields = new ArrayList<>();
    page.getPageRegions().stream().flatMap(pageRegion -> pageRegion.getRegionDto().getRegionFields().stream()).map(regionField -> regionField.getField())
        .filter(NewPasswordFields::isNewPassword)
        .filter(field -> fields.stream().noneMatch(other -> other.getName().equals(field.getName())))
        .forEach(fields::add);
    return fields;
  }
}
