var Summit = Summit || {};

/**
 * Contains helper methods for all summit pages
 */
Summit.Page = Summit.Page || {
  contextPath: null,
  apiPath: null,
  PAGE_PARAMETER_KEY: "pageParams",
  /* Names the report filter API uses itself, so these can never be passed on as page parameters. */
  RESERVED_API_PARAMETERS: ["filterType", "search", "_ignoreCase", "_sortColumn", "_sortDirection", "page", "rows"],

  /* Initialise function for Summit.Report */
  initialise : function(contextPath, apiPath) {
    this.contextPath = contextPath;
    this.apiPath = apiPath;
    this.initialiseNavigation($(".summit-nav"));
    this.focusFirstError();
  },

  /* After a refused submit, continue with the first field to correct. */
  focusFirstError : function() {
    var field = $("[aria-invalid='true']").first();
    (field.is("[role='radiogroup']") ? field.find("input").first() : field).trigger("focus");
  },

  /* Entries with children, and on small screens the navigation as a whole, open and close with a
   * button. In the top bar the children drop down: one list at a time, closed by Escape or by going elsewhere. */
  initialiseNavigation : function(nav) {
    var setOpen = function(items, open) {
      items.toggleClass("open", open).children("button[aria-expanded]").attr("aria-expanded", String(open));
    };
    var dropDowns = function() {
      return nav.find("li.open").filter(function() { return $(this).children("ul").css("position") === "absolute"; });
    };
    /* Show where the current page is, except in a drop-down */
    var reset = function() {
      setOpen(nav, false);
      nav.find("li:has(> ul)").each(function() {
        setOpen($(this), $(this).hasClass("active") && $(this).children("ul").css("position") !== "absolute");
      });
    };
    reset();
    window.matchMedia("(max-width: 48rem)").addEventListener("change", reset);

    nav.on("click", "button[aria-expanded]", function() {
      var item = $(this).parent();
      setOpen(item, !item.hasClass("open"));
      var list = item.children("ul").removeClass("align-end");
      if(dropDowns().is(item) && list[0].getBoundingClientRect().right > document.documentElement.clientWidth) {
        list.addClass("align-end");
      }
    });
    $(document).on("click focusin", function(event) {
      setOpen(dropDowns().filter(function() { return !this.contains(event.target); }), false);
    });
    $(document).on("keydown", function(event) {
      if(event.key !== "Escape") {
        return;
      }
      var open = dropDowns();
      if(open.length === 0) {
        open = nav.filter(".open");
      }
      var hadFocus = open.filter(function() { return this.contains(document.activeElement); });
      setOpen(open, false);
      hadFocus.children("button[aria-expanded]").trigger("focus");
    });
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
