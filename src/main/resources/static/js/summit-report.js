var Summit = Summit || {};

/**
 * Contains helper methods for summit reports
 * Also contains ReportInstance "class" for holding report data.
 *
 * A page can have any number of report regions. Everything here is looked up by region ID,
 * and every element ID in a report template ends in the region ID, so they work independently.
 */
Summit.Report = Summit.Report || {
  reportInstances: [], /* The report instances on this page */

  DEFAULT_TEMPLATE: "<table id=\"reportTable-{{regionId}}\" class=\"rounded-corner\"><thead>{{#header}}<tr class=\"tablerowheader\">{{#cells}}<th class=\"tablecell\">{{value}}</th>{{/cells}}</tr>{{/header}}</thead><tbody>{{#body}}<tr class=\"tablerowdata\">{{#cells}}<td class=\"tablecell\">{{value}}</td>{{/cells}}</tr>{{/body}}</tbody></table>",

  /* Initialise function for Summit.Report */
  initialise : function(reportInstances) {
    if(reportInstances != null) {
      this.reportInstances = reportInstances;
    }
  },

  /*************** HELPER METHODS FOR Summit.Report BELOW ********************/

  /**
   * Find the 0-based column index that has the column name (value) of 'id'
   * This lets us link returned rows in a report to other pages based on this 'id' value
   * Params : data - the JSON table data returned via a server API call for this report region
   */
  getIdColumnIndex : function(data) {
    var columnIndexForId = null;
    if(data != undefined && data.header != undefined && data.header.cells != undefined) {
      $.each(data.header.cells, function(index, cell) {
        if("id" === cell.value) {
          columnIndexForId = index;
        }
      });
    }
    return columnIndexForId;
  },

  getReportInstance : function(regionId) {
    return this.reportInstances.find(function(instance) { return String(instance.regionId) === String(regionId); }) || null;
  },

  /**
   * Make each row of data that has an 'id' value clickable, and link it to the region's view page.
   * Does nothing for a region without a row link field: its rows must not look like links.
   * Params: reportInstance - the initialised report instance including JSON data.
   *         elementContainingTable - the parent element (usually a div) that sits above the table we are manipulating.
   */
  linkRowsToViewPage : function(reportInstance, elementContainingTable) {
    var rowElements = elementContainingTable.find("tbody tr");
    rowElements.css("cursor", "default");
    if(!reportInstance.viewPath || reportInstance.columnIndexForId == null) {
      return;
    }
    $.each(reportInstance.data.body, function(index, row) {
      var id = row.cells[reportInstance.columnIndexForId].value;
      if(id == null) {
        return;
      }
      rowElements.eq(index).addClass("row-link").css("cursor", "pointer").attr("tabindex", "0")
        .on("click", function() { reportInstance.select(id); })
        .on("keydown", function(event) {
          if(event.key === "Enter") {
            reportInstance.select(id);
          }
        });
    });
  },

  /**
   * Performs the actual AJAX request to the server,
   * on success, will call processJsonResponse which handles the DOM manipulation with the result
   * Params : reportInstance - an initialised Summit.Report.ReportInstance object, without JSON data (or with JSON data that can be replaced).
   *        : resetPagination - true to go back to the first page, as after a change to the search
   */
  doRequest : function(reportInstance, resetPagination) {
    if(reportInstance == null || !reportInstance.isInitialised()) {
      return;
    }
    if (resetPagination) {
      this.resetPagination(reportInstance.regionId);
    }
    var formData = reportInstance.formId != null ? $("#" + reportInstance.formId.replace(/^#/, "")).serialize() : "";
    var pageParams = Summit.Page.getPageParameterQuery();
    if (pageParams) {
      formData = (formData ? formData + "&" : "") + pageParams;
    }
    if(!reportInstance.hasData()) {
      this.showMessage(reportInstance, "report-loading", "Loading\u2026");
    }
    var that = this;
    var requestNumber = ++reportInstance.requestNumber;
    /* A slow response to an earlier request must not replace the result of a later one. */
    var isCurrent = function() { return requestNumber === reportInstance.requestNumber; };
    $.ajax({ url: reportInstance.filterPath,
             data: formData,
             dataType: "json",
             cache: false })
      .done(function(response) {
        if(isCurrent()) {
          reportInstance.setData(response);
          that.processJsonResponse(reportInstance);
        }
      })
      .fail(function(xhr) {
        if(isCurrent()) {
          that.processFailedRequest(reportInstance, xhr);
        }
      });
  },

  /**
   * Set up the report of a region: its data, and its search form if it has one.
   * This is what report region templates call.
   */
  initialiseRegion : function(regionId, filterPath) {
    var that = this;
    var searchForm = $("#searchForm-" + regionId);
    var rowLink = document.getElementById("region-" + regionId + "-sprt-link");
    var instance = this.createNewReportInstance(regionId, searchForm.length > 0 ? "searchForm-" + regionId : null, null,
      rowLink != null ? rowLink.value : null, filterPath, false);
    searchForm.on("submit", function(event) {
      event.preventDefault();
      that.doRequest(instance, true);
    });
    $("#clearSearchButton-" + regionId).on("click", function() {
      searchForm[0].reset();
      that.doRequest(instance, true);
    });
    this.doRequest(instance, false);
    return instance;
  },

  createNewReportInstance : function(regionId, formId, template, viewPath, filterPath, getData) {
    var instance = Object.create(Summit.Report.ReportInstance);
    instance.initialise(regionId, formId, null, template, viewPath, filterPath);
    this.reportInstances.push(instance);
    if(getData) {
      this.doRequest(instance, false);
    }
    return instance;
  },

  /**
   * Processes the JSON response of tabular data for the region identified by the regionId.
   * Params : reportInstance - the initialised report instance including JSON data.
   */
  processJsonResponse : function(reportInstance) {
    var container = $("#mustacheReportRegion-" + reportInstance.regionId);
    this.buildHtmlTable(reportInstance);
    this.linkRowsToViewPage(reportInstance, container);
    if(reportInstance.data.count == 0) {
      var searched = $("#searchInput-" + reportInstance.regionId).val();
      container.append($("<div role=\"status\"></div>").addClass("report-empty").text(searched ? "No rows match your search." : "No rows to show."));
    }
    this.buildPagination(reportInstance, true);
  },

  /**
   * Shows why the data could not be loaded, in place of the table. The server explains errors as JSON.
   */
  processFailedRequest : function(reportInstance, xhr) {
    var message = "This report could not be loaded.";
    var details = xhr.responseJSON;
    if(details != null && details.message) {
      message += " " + details.message + (details.location ? " [" + details.location + "]" : "");
    }
    else {
      message += xhr.status ? " The server answered with status " + xhr.status + "." : " The server could not be reached.";
    }
    reportInstance.setData(null);
    this.showMessage(reportInstance, "report-error", message);
  },

  showMessage : function(reportInstance, cssClass, message) {
    $("#mustacheReportRegion-" + reportInstance.regionId).empty()
      .append($("<div></div>").addClass(cssClass).attr("role", cssClass === "report-error" ? "alert" : "status").text(message));
    $("#mustacheReportNav-" + reportInstance.regionId).empty();
  },

  /**
   * Performs the DOM manpulation using a template that we define, combines it with the JSON data
   *   and renders the result on the page.
   * Params : reportInstance - the initialised report instance including JSON data.
   */
  buildHtmlTable : function(reportInstance) {
    // TODO : should make it easy for the template to be retrieved via a server side AJAX call
    var template = reportInstance.template != null ? reportInstance.template : this.DEFAULT_TEMPLATE;
    var html = Mustache.to_html(template, $.extend({ regionId: reportInstance.regionId }, reportInstance.data));
    $("#mustacheReportRegion-" + reportInstance.regionId).html(html);
  },

  /**
   * Performs the DOM manpulation using a template that we define, combines it with the JSON data
   *   and renders the pagination section on the page.
   * Params : reportInstance - the initialised report instance including JSON data.
   *        : withTotalCount - boolean true/false, if true will show the total count of rows from the current query, but imposes a performance penalty.
   */
  buildPagination : function(reportInstance, withTotalCount) {
    var regionId = reportInstance.regionId;
    var navElement = $("#mustacheReportNav-" + regionId).empty();
    var count = reportInstance.data.count;
    var currentPage = Number($("#searchPage-" + regionId).val()) || 1;
    if(count == 0 && currentPage == 1) {
      return;
    }
    var totalCount = reportInstance.data.totalCount; /* not present if the request did not ask for pages of rows */
    var rowsPerPage = Number($("#searchRows-" + regionId).val()) || 0;
    var rowFrom = ((currentPage - 1) * rowsPerPage) + 1;
    var rowTo = rowFrom + count - 1;

    var that = this;
    var addLink = function(idPrefix, direction, title, image) {
      $("<a href=\"#\"></a>").attr("id", idPrefix + "-" + regionId)
        .append($("<img align=\"absmiddle\">").attr({ src: Summit.Page.contextPath + "/images/" + image, title: title, alt: title }))
        .on("click", function(event) {
          event.preventDefault();
          that.navigate(regionId, direction);
        })
        .appendTo(navElement);
    };
    if(currentPage > 1) {
      addLink("navPrev", "prev", "Prev", "arrow-left-xs.png");
    }
    if(count > 0) {
      navElement.append(document.createTextNode(rowFrom + " - " + rowTo + (withTotalCount && totalCount != null ? " of " + totalCount : "")));
    }
    if(totalCount != null && rowTo < totalCount && count > 0) {
      addLink("navNext", "next", "Next", "arrow-right-xs.png");
    }
  },

  /**
   * Resets the pagination to search from the first page
   * Avoids pagination errors when performing new searches (always defaults to first page)
   */
  resetPagination: function(regionId) {
    $("#searchPage-" + regionId).val("1");
  },

  /**
   * Performs page navigation in the report
   * Params : regionId  - the ID of the region we want to perform the navigation on.
   *          direction - the direction as a string, either 'prev' or 'next' is supported.
   */
  navigate : function(regionId, direction) {
    var pageElement = $("#searchPage-" + regionId);
    var currentPage = Number(pageElement.val()) || 1;
    pageElement.val(Math.max(1, currentPage + (direction == "prev" ? -1 : 1)));
    this.doRequest(this.getReportInstance(regionId), false);
  }
}
