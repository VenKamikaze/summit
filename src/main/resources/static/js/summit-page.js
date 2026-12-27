var Summit = Summit || {};

/**
 * Contains helper methods for all summit pages
 */
Summit.Page = Summit.Page || {
  contextPath: null,
  apiPath: null,
  PAGE_PARAMETER_KEY: "pageParams",
  /* Names the report filter API uses itself, so these can never be passed on as page parameters. */
  RESERVED_API_PARAMETERS: ["filterType", "search", "page", "rows"],

  /* Initialise function for Summit.Report */
  initialise : function(contextPath, apiPath) {
    this.contextPath = contextPath;
    this.apiPath = apiPath;
  },

  /* Thanks to Sameer Kazi on Stackoverflow: https://stackoverflow.com/questions/19491336/get-url-parameter-jquery-or-how-to-get-query-string-values-in-js */
  getUrlParameter : function(key) {
    var sPageURL = decodeURIComponent(window.location.search.substring(1)),
        sURLVariables = sPageURL.split('&'),
        sParameterName,
        i;

    for (i = 0; i < sURLVariables.length; i++) {
      sParameterName = sURLVariables[i].split('=');

      if (sParameterName[0] === key) {
        return sParameterName[1] === undefined ? true : sParameterName[1];
      }
    }

  },

  /* The parameters of the current page as a query string for API requests. Pages accept both the
   * pageParams=key:value format and plain query parameters (e.g. after a post-submit branch). */
  getPageParameterQuery : function() {
    var params = new URLSearchParams(window.location.search);
    this.RESERVED_API_PARAMETERS.forEach(function(name) { params.delete(name); });
    return params.toString();
  },

  /* For submit buttons that destroy something (template -83): only a confirmed click submits.
   * The question is the button's field source, or a general one if it has none. */
  confirmSubmit : function(button) {
    return window.confirm(button.getAttribute("data-confirm") || (button.value + ": are you sure? This cannot be undone."));
  },

  submit : function(el) {
    var form = (el != null && el.length > 0) ? el.form : $();
    if (form) {
      form.submit();
      return true;
    }
    return false;
  }

}
