package org.awiki.kamikaze.summit.exception;

/**
 * Too many requests of a kind are running; the same request can work a little later. The message is shown to the user.
 */
public class ServiceBusyException extends RuntimeException
{
  private static final long serialVersionUID = 2871905530120684127L;

  public ServiceBusyException(final String message) {
    super(message);
  }
}
