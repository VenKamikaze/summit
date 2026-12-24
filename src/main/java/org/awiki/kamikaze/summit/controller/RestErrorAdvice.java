package org.awiki.kamikaze.summit.controller;

import java.util.LinkedHashMap;
import java.util.Map;

import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.exception.ErrorDescriber;
import org.awiki.kamikaze.summit.exception.ErrorDescription;
import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.exception.ServiceBusyException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.util.DisconnectedClientHelper;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * Error responses of the report filter API. summit-report.js shows message and location in the region.
 */
@RestControllerAdvice(assignableTypes = PageRestController.class)
public class RestErrorAdvice {

  private static final Logger logger = LoggerFactory.getLogger(RestErrorAdvice.class);

  private final ErrorDescriber errorDescriber;

  public RestErrorAdvice(final ErrorDescriber errorDescriber) {
    this.errorDescriber = errorDescriber;
  }

  @ExceptionHandler(ResourceNotFoundException.class)
  public ResponseEntity<Map<String, Object>> notFound(final ResourceNotFoundException e) {
    return error(HttpStatus.NOT_FOUND, new ErrorDescription(e.getMessage(), null, null));
  }

  @ExceptionHandler(BadRequestException.class)
  public ResponseEntity<Map<String, Object>> badRequest(final BadRequestException e) {
    return error(HttpStatus.BAD_REQUEST, new ErrorDescription(e.getMessage(), null, null));
  }

  @ExceptionHandler(ServiceBusyException.class)
  public ResponseEntity<Map<String, Object>> busy(final ServiceBusyException e) {
    return error(HttpStatus.SERVICE_UNAVAILABLE, new ErrorDescription(e.getMessage(), null, null));
  }

  /** From the controller's own parameters; numbers in report data fail inside a PageItemException. */
  @ExceptionHandler(NumberFormatException.class)
  public ResponseEntity<Map<String, Object>> badNumber(final NumberFormatException e) {
    return error(HttpStatus.BAD_REQUEST, new ErrorDescription("Not a valid number. " + e.getMessage(), null, null));
  }

  @ExceptionHandler(Exception.class)
  public ResponseEntity<Map<String, Object>> failed(final Exception e, final HttpServletRequest request, final HttpServletResponse response) throws Exception {
    if(DisconnectedClientHelper.isClientDisconnectedException(e)) {
      logger.debug("Cancelled by the client: " + request.getMethod() + " " + request.getRequestURI(), e);
      return null;
    }
    logger.error("Failed: " + request.getMethod() + " " + request.getRequestURI(), e);
    if(response.isCommitted()) {
      throw e; // part of a file is sent: the server drops the connection, so that it is not taken for a complete one
    }
    return error(HttpStatus.INTERNAL_SERVER_ERROR, errorDescriber.describe(e, "The report could not be loaded."));
  }

  private ResponseEntity<Map<String, Object>> error(final HttpStatus status, final ErrorDescription error) {
    final Map<String, Object> body = new LinkedHashMap<>();
    body.put("status", status.value());
    body.put("error", status.getReasonPhrase());
    body.put("message", error.message());
    if(error.location() != null) {
      body.put("location", error.location());
    }
    if(error.source() != null) {
      body.put("source", error.source());
    }
    return ResponseEntity.status(status).contentType(MediaType.APPLICATION_JSON).body(body);
  }
}
