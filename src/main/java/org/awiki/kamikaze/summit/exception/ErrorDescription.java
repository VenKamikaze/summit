package org.awiki.kamikaze.summit.exception;

/**
 * An error as it may be shown to a user. Plain text, so escape it for the output format.
 *
 * @param message  what went wrong
 * @param location the metadata at fault, outermost first; null if unknown or not to be shown
 * @param source   the authored source (usually SQL) at fault; null if unknown or not to be shown
 */
public record ErrorDescription(String message, String location, String source) { }
