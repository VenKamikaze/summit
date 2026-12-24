package org.awiki.kamikaze.summit.controller;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;

import org.awiki.kamikaze.summit.domain.Application;
import org.awiki.kamikaze.summit.domain.Page;
import org.awiki.kamikaze.summit.exception.BadRequestException;
import org.awiki.kamikaze.summit.exception.ErrorDescriber;
import org.awiki.kamikaze.summit.exception.ErrorDescription;
import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.exception.SubmitNotShownException;
import org.awiki.kamikaze.summit.repository.ApplicationRepository;
import org.awiki.kamikaze.summit.repository.PageRepository;
import org.awiki.kamikaze.summit.service.DevToolbar;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.servlet.HandlerMapping;
import org.springframework.web.servlet.ModelAndView;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Error pages for /run: templates/error.mustache, which escapes everything it shows.
 */
@ControllerAdvice(assignableTypes = PageRenderController.class)
public class PageErrorAdvice {

  private static final Logger logger = LoggerFactory.getLogger(PageErrorAdvice.class);

  private final ErrorDescriber errorDescriber;
  private final ApplicationRepository applications;
  private final PageRepository pages;
  private final DevToolbar devToolbar;

  public PageErrorAdvice(final ErrorDescriber errorDescriber, final ApplicationRepository applications, final PageRepository pages,
          final DevToolbar devToolbar) {
    this.errorDescriber = errorDescriber;
    this.applications = applications;
    this.pages = pages;
    this.devToolbar = devToolbar;
  }

  @ExceptionHandler(ResourceNotFoundException.class)
  public ModelAndView notFound(final ResourceNotFoundException e, final HttpServletRequest request) {
    logger.info("Not found: " + e.getMessage());
    return errorPage(HttpStatus.NOT_FOUND, "Page not found", new ErrorDescription(e.getMessage(), null, null), request);
  }

  @ExceptionHandler(BadRequestException.class)
  public ModelAndView badRequest(final BadRequestException e, final HttpServletRequest request) {
    logger.info("Bad request: " + e.getMessage());
    return errorPage(HttpStatus.BAD_REQUEST, "This request is not valid", new ErrorDescription(e.getMessage(), null, null), request);
  }

  @ExceptionHandler(SubmitNotShownException.class)
  public ModelAndView submitNotShown(final SubmitNotShownException e, final HttpServletRequest request) {
    logger.error("Failed to show the form again after a refused submit: " + request.getRequestURI(), e);
    final ErrorDescription renderFailure = errorDescriber.describe(e.getCause(), "An unexpected error occurred.");
    final ModelAndView page = errorPage(HttpStatus.INTERNAL_SERVER_ERROR, "Your changes were not saved",
            new ErrorDescription("The form could not be shown again: " + renderFailure.message(), renderFailure.location(), renderFailure.source()), request);
    return page.addObject("submitErrors", e.getSubmitErrors()).addObject("edit", devToolbar.findEditLink(e));
  }

  @ExceptionHandler(Exception.class)
  public ModelAndView failed(final Exception e, final HttpServletRequest request) {
    logger.error("Failed: " + request.getMethod() + " " + request.getRequestURI(), e);
    return errorPage(HttpStatus.INTERNAL_SERVER_ERROR, "This page could not be displayed",
            errorDescriber.describe(e, "An unexpected error occurred."), request).addObject("edit", devToolbar.findEditLink(e));
  }

  private ModelAndView errorPage(final HttpStatus status, final String heading, final ErrorDescription error, final HttpServletRequest request) {
    final Map<String, Object> model = new LinkedHashMap<>();
    model.put("status", status.value());
    model.put("heading", heading);
    model.put("message", error.message());
    model.put("location", error.location());
    model.put("source", error.source());
    model.put("contextPath", request.getContextPath());
    if(errorDescriber.isShowDetails()) {
      model.put("application", describe(request, "applicationId", id -> applications.findById(id).map(Application::getName)));
      model.put("page", describe(request, "pageId", id -> pages.findById(id).map(Page::getName)));
    }
    model.put("devToolbar", devToolbar(request));
    return new ModelAndView("error", model, status);
  }

  private String devToolbar(final HttpServletRequest request) {
    final Map<?, ?> pathVariables = (Map<?, ?>) request.getAttribute(HandlerMapping.URI_TEMPLATE_VARIABLES_ATTRIBUTE);
    try {
      return devToolbar.format(Long.parseLong((String) pathVariables.get("applicationId")), Long.parseLong((String) pathVariables.get("pageId")));
    }
    catch(NumberFormatException | NullPointerException e) {
      return null; // not the address of a page
    }
  }

  private interface NameLookup {
    Optional<String> nameOf(long id);
  }

  private String describe(final HttpServletRequest request, final String pathVariable, final NameLookup lookup) {
    final Map<?, ?> pathVariables = (Map<?, ?>) request.getAttribute(HandlerMapping.URI_TEMPLATE_VARIABLES_ATTRIBUTE);
    final Object id = pathVariables == null ? null : pathVariables.get(pathVariable);
    if(id == null) {
      return null;
    }
    try {
      return lookup.nameOf(Long.parseLong(id.toString())).map(name -> name + " (id " + id + ")").orElse(id.toString());
    }
    catch(RuntimeException e) {
      return id.toString(); // the database may be what failed; still show the page
    }
  }
}
