package org.awiki.kamikaze.summit.controller;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Set;

import org.awiki.kamikaze.summit.exception.ResourceNotFoundException;
import org.awiki.kamikaze.summit.exception.SubmitNotShownException;
import org.awiki.kamikaze.summit.security.AppAccess;
import org.awiki.kamikaze.summit.security.AppAccessInterceptor;
import org.awiki.kamikaze.summit.security.AppUser;
import org.awiki.kamikaze.summit.service.DevToolbar;
import org.awiki.kamikaze.summit.service.NavigationService;
import org.awiki.kamikaze.summit.service.PageRenderingService;
import org.awiki.kamikaze.summit.service.PageRenderingServiceImpl;
import org.awiki.kamikaze.summit.service.PageSubmitResult;
import org.awiki.kamikaze.summit.service.field.FieldService;
import org.awiki.kamikaze.summit.util.StringUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestMethod;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;
import org.springframework.web.servlet.view.RedirectView;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Handles requests for the application home page.
 */
@Controller
public class PageRenderController {

  /** Flash attribute carrying process success messages across the post-POST redirect. */
  public static final String FLASH_SUCCESS_MESSAGES = "summitSuccessMessages";

  /** The charset must be explicit: browsers take plain text/html as windows-1252, and submit forms in it as well. */
  private static final MediaType HTML_UTF8 = new MediaType(MediaType.TEXT_HTML, StandardCharsets.UTF_8);

  private static final String CSRF_PARAMETER = "_csrf"; // as named in the form region templates

  private static final Logger logger = LoggerFactory.getLogger(PageRenderController.class);

  private PageRenderingService renderService;
  private DevToolbar devToolbar;
  private NavigationService navigationService;
  private AppAccess appAccess;

  @Autowired
  public void setRenderService(PageRenderingService renderService) {
    this.renderService = renderService;
  }

  @Autowired
  public void setDevToolbar(DevToolbar devToolbar) {
    this.devToolbar = devToolbar;
  }

  @Autowired
  public void setNavigationService(NavigationService navigationService) {
    this.navigationService = navigationService;
  }

  @Autowired
  public void setAppAccess(AppAccess appAccess) {
    this.appAccess = appAccess;
  }

  /**
   * Leads to the first page in the navigation of an application that the user can open, or to its login if one is
   * needed first. It must stay a mere redirect: AppAccessInterceptor lets it through, as access is decided on at the target.
   */
  @GetMapping("/run/{applicationId}")
  public RedirectView start(@PathVariable String applicationId, HttpServletRequest request) {
    final long id = toId(applicationId);
    final AppUser user = AppUser.current();
    String url = user == null && appAccess.isProtected(id) ? null : navigationService.getHomeUrl(id, user);
    if(url == null && user == null && !appAccess.findClosedPages(id, null).isEmpty()) {
      url = request.getContextPath() + AppAccessInterceptor.getLoginPath(id);
    }
    if(url == null) {
      throw new ResourceNotFoundException("Application " + applicationId + " has no page to start with: there is none in its navigation, or none that can be opened without parameters.");
    }
    final RedirectView redirect = new RedirectView(url); // has the context path already
    redirect.setExpandUriTemplateVariables(false);
    return redirect;
  }

  /**
   * This renders the application pages to a String
   */
  @RequestMapping(value = "/run/{applicationId}/{pageId}", method = RequestMethod.GET)
  public ResponseEntity<String> view(@PathVariable String applicationId, @PathVariable String pageId,
          @RequestParam(required=false,name="pageParams") final String pageParams,
          @RequestParam final MultiValueMap<String, String> requestParams,
          final Model model) {
    logger.info("Hit page /run/" + applicationId + "/" + pageId);
    // The redirect after a form POST carries the submitted form data as plain query
    // parameters, so without accepting those any page whose render processing uses bind
    // variables fails after a submit.
    final MultiValueMap<String, String> parameterMap = StringUtils.toParameterMap(pageParams, requestParams, Set.of("pageParams"));
    // Process success messages flashed across the redirect from a POST; shown once.
    @SuppressWarnings("unchecked")
    final List<String> successMessages = (List<String>) model.asMap().get(FLASH_SUCCESS_MESSAGES);
    final String page = successMessages == null
            ? renderService.renderPageToString(toId(applicationId), toId(pageId), parameterMap)
            : renderService.renderPageToString(toId(applicationId), toId(pageId), parameterMap, successMessages, false);
    return ResponseEntity.ok().contentType(HTML_UTF8).body(devToolbar.addTo(page, toId(applicationId), toId(pageId)));
  }

  /**
  * This processes submitted form values on a page: validations first (a failure
  * re-renders the page inline with the error messages and the submitted values),
  * then any associated post processing (a failure rolls all of it back and
  * re-renders the page in the same way), then a redirect to the branch target
  * (or back to the current page) carrying the process success messages as
  * flash attributes.
  * Note: handle file uploads through a separate method, and use plupload to submit async (or something similar)
  */
 @RequestMapping(value = "/run/{applicationId}/{pageId}", method = RequestMethod.POST)
 public Object process(@PathVariable String applicationId, @PathVariable String pageId,
         @RequestParam MultiValueMap<String, String> requestParams, final HttpServletRequest request,
         final RedirectAttributes redirectAttributes) {
   logger.info("Hit POST on page /run/" + applicationId + "/" + pageId);
   final MultiValueMap<String, String> formData = StringUtils.normaliseLineBreaks(
           StringUtils.withoutQueryParameters(requestParams, request.getQueryString()));

   final PageSubmitResult result = renderService.processPageOnSubmit(toId(applicationId), toId(pageId), formData);

   if(result.hasErrors()) {
     // Re-render this page directly (no redirect): the submitted values are the
     // parameter map, so the fields keep what the user typed, and the errors
     // render in the notification area.
     try {
       final String page = renderService.renderPageAfterFailedSubmit(toId(applicationId), toId(pageId), formData, result);
       return ResponseEntity.ok().contentType(HTML_UTF8).body(devToolbar.addTo(page, toId(applicationId), toId(pageId)));
     }
     catch(RuntimeException e) {
       throw new SubmitNotShownException(result.getErrors(), e);
     }
   }

   if(!result.getSuccessMessages().isEmpty()) {
     redirectAttributes.addFlashAttribute(FLASH_SUCCESS_MESSAGES, result.getSuccessMessages());
   }

   if(result.getBranchTarget() == null) {
     // If we have no branch target, redirect back to this page including the specified form data.
     // Leave out the request plumbing: the CSRF token must not end up in URLs, and the
     // form id/button describe the submit that was just handled, not the page's state.
     formData.remove(formData.getFirst(PageRenderingServiceImpl.REQUEST));
     formData.remove(PageRenderingServiceImpl.REQUEST);
     formData.remove(FieldService.FIELD_SUBMITTED_FORM_NAME);
     formData.remove(CSRF_PARAMETER);
     // The first value counts, as everywhere: a checkbox also submits its unchecked value, and
     // Spring would join the two into one.
     redirectAttributes.addAllAttributes(formData.toSingleValueMap());
     return "redirect:/run/" + applicationId + "/" + pageId;
   }
   // Branch targets are context-relative paths with their parameters already substituted
   // into the URL by the branch processing, so no redirect attributes are added here.
   return "redirect:" + result.getBranchTarget();
 }

  private static long toId(final String id) {
    try {
      return Long.parseLong(id);
    }
    catch(NumberFormatException e) {
      throw new ResourceNotFoundException("'" + id + "' is not a valid application or page ID.");
    }
  }

}
