package org.awiki.kamikaze.summit.exception;

import java.sql.SQLException;
import java.util.List;
import java.util.stream.Collectors;

import org.apache.commons.lang3.StringUtils;
import org.apache.commons.lang3.exception.ExceptionUtils;
import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.awiki.kamikaze.summit.security.IdeAccess;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.BadSqlGrammarException;
import org.springframework.stereotype.Component;

/**
 * Turns exceptions into text for users. How much they get to see depends on
 * summit.show-error-details; the log always has everything.
 */
@Component
public class ErrorDescriber
{
  /** SQLSTATE of a plain RAISE EXCEPTION in PL/pgSQL: its message was written for the user. */
  private static final String SQLSTATE_RAISE_EXCEPTION = "P0001";

  private final SummitGlobalsConfig config;
  private final IdeAccess ideAccess;

  public ErrorDescriber(final SummitGlobalsConfig config, final IdeAccess ideAccess) {
    this.config = config;
    this.ideAccess = ideAccess;
  }

  /** For the user of the current request. */
  public boolean isShowDetails() {
    return config.getShowErrorDetails() != null ? config.getShowErrorDetails() : ideAccess.isDeveloper();
  }

  /**
   * @param summary the message to use when details are not shown
   */
  public ErrorDescription describe(final Throwable error, final String summary) {
    if(! isShowDetails()) {
      return new ErrorDescription(isRaisedByAuthor(error) ? rootMessage(error) : summary, null, null);
    }
    return new ErrorDescription(rootMessage(error), location(error), source(error));
  }

  /** One line for the notification area: why a submit was not carried out. */
  public String describeFailedSubmit(final Throwable error) {
    if(isRaisedByAuthor(error)) {
      return databaseMessage(ExceptionUtils.getRootCause(error)); // may list several problems, one per line
    }
    final String summary;
    if(ExceptionUtils.indexOfType(error, DuplicateKeyException.class) >= 0) {
      summary = "Nothing was changed: a record with the same value already exists.";
    }
    else if(ExceptionUtils.indexOfType(error, DataIntegrityViolationException.class) >= 0) {
      summary = "Nothing was changed: a value is missing or not allowed, or other data still depends on this record.";
    }
    else {
      summary = "Nothing was changed: the request could not be processed.";
    }
    if(! isShowDetails()) {
      return summary;
    }
    final String location = location(error);
    return summary + " " + rootMessage(error) + (location == null ? "" : " [" + location + "]");
  }

  /** Whether SQL of the page refused the input with RAISE EXCEPTION, as opposed to something being broken. */
  public boolean isRaisedByAuthor(final Throwable error) {
    return ExceptionUtils.getRootCause(error) instanceof SQLException sqlException
            && SQLSTATE_RAISE_EXCEPTION.equals(sqlException.getSQLState());
  }

  private String rootMessage(final Throwable error) {
    final Throwable root = ExceptionUtils.getRootCause(error);
    if(StringUtils.isBlank(root.getMessage())) {
      return root.getClass().getSimpleName();
    }
    // Detail, Hint and Position each start on a line of their own.
    return StringUtils.normalizeSpace(databaseMessage(root).replaceAll("(?<![.:;,!?])\\s*\\n\\s*", ". "));
  }

  /**
   * Without the PL/pgSQL call stack, which Postgres appends to the message, and without password hashes: it also
   * quotes the row that it refused. application.properties masks those in the log.
   */
  private static String databaseMessage(final Throwable root) {
    return StringUtils.substringBefore(StringUtils.removeStart(root.getMessage(), "ERROR: "), "\n  Where: ").strip()
            .replaceAll("\\$2[aby]?\\$\\d\\d\\$[./0-9A-Za-z]{1,53}", "***");
  }

  private String location(final Throwable error) {
    final String location = pageItemExceptions(error).stream().map(PageItemException::getLocation).collect(Collectors.joining(", "));
    return StringUtils.trimToNull(location);
  }

  private String source(final Throwable error) {
    final List<PageItemException> items = pageItemExceptions(error);
    for(int i = items.size() - 1; i >= 0; i--) { // innermost is the most specific
      if(StringUtils.isNotBlank(items.get(i).getSource())) {
        return items.get(i).getSource();
      }
    }
    return ExceptionUtils.getThrowableList(error).stream().filter(BadSqlGrammarException.class::isInstance)
            .map(e -> ((BadSqlGrammarException) e).getSql()).findFirst().orElse(null);
  }

  private List<PageItemException> pageItemExceptions(final Throwable error) {
    return ExceptionUtils.getThrowableList(error).stream().filter(PageItemException.class::isInstance)
            .map(PageItemException.class::cast).collect(Collectors.toList());
  }
}
