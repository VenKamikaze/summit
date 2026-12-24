package org.awiki.kamikaze.summit.exception;

/**
 * The request itself is at fault, e.g. a parameter that is not a number. The message is shown to the user.
 */
public class BadRequestException extends RuntimeException
{
  private static final long serialVersionUID = 6120337458913307415L;

  public BadRequestException(final String message) {
    super(message);
  }
}
