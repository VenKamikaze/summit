package org.awiki.kamikaze.summit.service;

import java.util.List;

import org.springframework.util.MultiValueMap;


public interface PageRenderingService {

  public String renderPageToString(long applicationId, long pageId, final MultiValueMap<String, String> parameterMap);

  /**
   * Render the page with notification messages substituted into the page
   * template's ##__NOTIFICATION__## placeholder (validation errors after a
   * failed POST, or flashed success messages after a redirect).
   * @param isError true renders the messages with the error style, false with the success style
   */
  public String renderPageToString(long applicationId, long pageId, final MultiValueMap<String, String> parameterMap,
          final List<String> notificationMessages, final boolean isError);

  /**
   * Render the page again after a submit that failed: with the submitted values, the
   * errors in the notification area, and the fields they are about marked.
   */
  public String renderPageAfterFailedSubmit(long applicationId, long pageId, final MultiValueMap<String, String> submittedFormParams,
          final PageSubmitResult failure);

  public PageSubmitResult processPageOnSubmit(long applicationId, long pageId, final MultiValueMap<String, String> submittedFormParams);

}
