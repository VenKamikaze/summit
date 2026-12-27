package org.awiki.kamikaze.summit.exception;

import java.util.List;

/**
 * A submit was refused, and the page could not be rendered again to say so. Keeps the
 * reasons of the refusal, which matter more to the user than the rendering failure (the cause).
 */
public class SubmitNotShownException extends RuntimeException
{
  private static final long serialVersionUID = -4093471185260178852L;

  private final List<String> submitErrors;

  public SubmitNotShownException(final List<String> submitErrors, final RuntimeException renderFailure) {
    super("Submit refused: " + submitErrors, renderFailure);
    this.submitErrors = List.copyOf(submitErrors);
  }

  public List<String> getSubmitErrors() {
    return submitErrors;
  }
}
