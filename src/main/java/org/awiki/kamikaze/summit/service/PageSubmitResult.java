package org.awiki.kamikaze.summit.service;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Outcome of processing a page POST.
 * - errors non-empty: a validation failed, or processing failed and was rolled
 *   back, so nothing was changed; the page should re-render inline with the
 *   errors in the notification area.
 * - otherwise: branchTarget (nullable, null = redirect back to the same page)
 *   and the success messages of the POST1 processings that ran, to be shown
 *   once after the redirect.
 */
public class PageSubmitResult
{
  private String branchTarget;
  private final List<String> errors = new ArrayList<>();
  private final Map<String, List<String>> fieldErrors = new HashMap<>();
  private final List<String> successMessages = new ArrayList<>();

  public String getBranchTarget()
  {
    return branchTarget;
  }

  public void setBranchTarget(String branchTarget)
  {
    this.branchTarget = branchTarget;
  }

  /**
   * @param fieldName the field the error is about, null if it is not about one
   */
  public void addError(String message, String fieldName)
  {
    errors.add(message);
    if(fieldName != null) {
      addFieldError(message, fieldName);
    }
  }

  /**
   * Adds something to correct in a field that is not a reason for refusing the submit.
   */
  public void addFieldError(String message, String fieldName)
  {
    fieldErrors.computeIfAbsent(fieldName, name -> new ArrayList<>()).add(message);
  }

  /**
   * @return the errors that are about a field, by field name. Those that refused the submit are in getErrors() as well.
   */
  public Map<String, List<String>> getFieldErrors()
  {
    return fieldErrors;
  }

  public List<String> getErrors()
  {
    return errors;
  }

  public boolean hasErrors()
  {
    return !errors.isEmpty();
  }

  public List<String> getSuccessMessages()
  {
    return successMessages;
  }
}
