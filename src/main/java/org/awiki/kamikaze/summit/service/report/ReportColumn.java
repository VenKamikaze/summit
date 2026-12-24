package org.awiki.kamikaze.summit.service.report;

import java.sql.Types;
import java.util.Locale;
import java.util.Set;

import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * A column of a report's query, and what a report can do with it.
 *
 * @param name     as in the query's result, so any alias
 * @param sqlType  from java.sql.Types
 * @param typeName the database's own name of the type
 */
public record ReportColumn(@JsonProperty String name, @JsonIgnore int sqlType, @JsonIgnore String typeName) {

  /** A column with this alias is the key for row links, but not part of the report that people see. */
  public static final String HIDDEN_KEY = "_id";

  /** Types the driver has no name for, but that the database can compare. */
  private static final Set<String> SORTABLE_OTHER_TYPES = Set.of("uuid", "interval", "jsonb", "inet", "cidr", "macaddr", "macaddr8");
  private static final Set<String> PLAIN_TEXT_TYPES = Set.of("text", "varchar", "bpchar", "varchar2", "char");

  private static final String TEXT = "text", NUMBER = "number", DATE = "date", BOOLEAN = "boolean", OTHER = "other";

  /** text, number, date (also with a time), boolean or other. */
  @JsonProperty
  public String type() {
    switch(sqlType) {
      case Types.TINYINT: case Types.SMALLINT: case Types.INTEGER: case Types.BIGINT:
      case Types.REAL: case Types.FLOAT: case Types.DOUBLE: case Types.NUMERIC: case Types.DECIMAL:
        return NUMBER;
      case Types.DATE: case Types.TIME: case Types.TIMESTAMP: case Types.TIME_WITH_TIMEZONE: case Types.TIMESTAMP_WITH_TIMEZONE:
        return DATE;
      case Types.BOOLEAN:
        return BOOLEAN;
      case Types.BIT: // Postgres has both boolean and bit strings here
        return "bool".equals(lowerTypeName()) ? BOOLEAN : TEXT;
      case Types.CHAR: case Types.VARCHAR: case Types.NCHAR: case Types.NVARCHAR: case Types.LONGVARCHAR: case Types.LONGNVARCHAR:
        return TEXT;
      default:
        return OTHER;
    }
  }

  /** False for types without an order, such as json and point: the database refuses to sort those. */
  @JsonProperty
  public boolean sortable() {
    return ! OTHER.equals(type()) || (sqlType == Types.OTHER && SORTABLE_OTHER_TYPES.contains(lowerTypeName()));
  }

  @JsonProperty
  public boolean hidden() {
    return HIDDEN_KEY.equals(name);
  }

  @JsonIgnore
  public boolean isBoolean() {
    return BOOLEAN.equals(type());
  }

  @JsonIgnore
  public boolean isNumber() {
    return NUMBER.equals(type());
  }

  /** Not an enum, which has an order of its own. */
  @JsonIgnore
  public boolean isPlainText() {
    return PLAIN_TEXT_TYPES.contains(lowerTypeName());
  }

  private String lowerTypeName() {
    return typeName == null ? "" : typeName.toLowerCase(Locale.ROOT);
  }
}
