package org.awiki.kamikaze.summit.service.report;

import org.apache.commons.lang3.StringUtils;
import org.awiki.kamikaze.summit.exception.BadRequestException;

public enum FilterTypeEnum
{
  EXACT("exact", "="),
  CONTAINS("contains", "LIKE"),
  STARTSWITH("startsWith", "LIKE"),
  ENDSWITH("endsWith", "LIKE");
  
  private String type;
  private String sql;
  
  FilterTypeEnum(final String type, final String sql) {
    this.type = type;
    this.sql = sql;
  }
  
  /**
   * @param type in any case; exact if not given
   */
  public static FilterTypeEnum parse(final String type) {
    if(StringUtils.isBlank(type)) {
      return EXACT;
    }
    for(final FilterTypeEnum filterType : values()) {
      if(filterType.type.equalsIgnoreCase(type)) {
        return filterType;
      }
    }
    throw new BadRequestException("Unknown filterType '" + type + "'. Use exact, contains, startsWith or endsWith.");
  }

  public String getType() {
    return type;
  }
  
  public String getSql() {
    return sql;
  }
  
  @Override
  public String toString() {
    return getType();
  }
}
