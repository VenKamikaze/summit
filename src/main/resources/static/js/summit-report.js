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

  /* Filled in with the result of buildView */
  DEFAULT_TEMPLATE: "<table id=\"reportTable-{{regionId}}\" class=\"rounded-corner\"><thead>{{#header}}<tr class=\"tablerowheader\">{{#cells}}"
    + "<th scope=\"col\" class=\"tablecell {{type}}\"{{#sorted}} aria-sort=\"{{sorted}}\"{{/sorted}}>{{#sortable}}<button type=\"button\" class=\"report-sort\" id=\"reportSort-{{regionId}}-{{index}}\" data-column=\"{{value}}\">{{value}}</button>{{/sortable}}{{^sortable}}{{value}}{{/sortable}}</th>"
    + "{{/cells}}</tr>{{/header}}</thead><tbody>{{#body}}<tr class=\"tablerowdata\">{{#cells}}"
    + "<td class=\"tablecell {{type}}\">{{#link}}<a href=\"{{link}}\" tabindex=\"-1\">{{/link}}<span class=\"report-value\">{{value}}</span>{{#link}}</a>{{/link}}"
    + "{{#isLong}}<span class=\"report-value\" hidden>{{fullValue}}</span> <button type=\"button\" class=\"report-more\" aria-expanded=\"false\">Show all</button>{{/isLong}}</td>"
    + "{{/cells}}</tr>{{/body}}</tbody></table>",

  /* Longer texts, or texts with more lines, are shortened to this. */
  MAX_TEXT_LENGTH: 160,
  MAX_TEXT_LINES: 4,

  /* A column with this name is the key for row links as well, but is not shown (see ReportColumn.HIDDEN_KEY) */
  HIDDEN_KEY: "_id",

  /* Initialise function for Summit.Report */
  initialise : function(reportInstances) {
    if(reportInstances != null) {
      this.reportInstances = reportInstances;
    }
  },

  /*************** HELPER METHODS FOR Summit.Report BELOW ********************/

  /**
   * Find the 0-based column index that has the column name (value) of 'id', or '_id' if the report has that
   * This lets us link returned rows in a report to other pages based on this 'id' value
   * Params : data - the JSON table data returned via a server API call for this report region
   */
  getIdColumnIndex : function(data) {
    var columnIndexForId = null, columnIndexForHiddenId = null;
    if(data != undefined && data.header != undefined && data.header.cells != undefined) {
      var that = this;
      $.each(data.header.cells, function(index, cell) {
        if("id" === cell.value) {
          columnIndexForId = index;
        }
        if(that.HIDDEN_KEY === cell.value) {
          columnIndexForHiddenId = index;
        }
      });
    }
    return columnIndexForHiddenId != null ? columnIndexForHiddenId : columnIndexForId;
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
        .on("click", function(event) {
          /* Links and buttons in the row act for themselves; selecting text is no click either. */
          if($(event.target).closest("a, button").length === 0 && String(window.getSelection()) === "") {
            reportInstance.select(id);
          }
        })
        .on("keydown", function(event) {
          if(event.key === "Enter" && event.target === this) {
            reportInstance.select(id);
          }
        });
    });
  },

  /**
   * Performs the actual AJAX request to the server,
   * on success, will call processJsonResponse which handles the DOM manipulation with the result
   * Params : reportInstance - an initialised Summit.Report.ReportInstance object, without JSON data (or with JSON data that can be replaced).
   *        : newSearch - true to read the search form and start at the first page. Otherwise the search of the last request
   *                      stays as it is, whatever has been typed since.
   */
  doRequest : function(reportInstance, newSearch) {
    if(reportInstance == null || !reportInstance.isInitialised()) {
      return;
    }
    if(newSearch) {
      this.resetPagination(reportInstance.regionId);
    }
    if(newSearch || reportInstance.search == null) {
      reportInstance.search = (reportInstance.formId != null ? this.getSearchForm(reportInstance).serializeArray() : []).concat(this.getFilterValues(reportInstance));
    }
    var page = $("#searchPage-" + reportInstance.regionId).val();
    var formData = $.param(this.getSearch(reportInstance, ["page"]).concat(page ? [{ name: "page", value: page }] : []));
    var pageParams = Summit.Page.getPageParameterQuery(this.getFilterNames(reportInstance));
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
          if(that.goToLastPage(reportInstance)) {
            return;
          }
          that.processJsonResponse(reportInstance);
        }
      })
      .fail(function(xhr) {
        if(isCurrent()) {
          if(xhr.status === 400 && reportInstance.sort != null) {
            /* The sort column may have been renamed since it was chosen. */
            reportInstance.sort = null;
            that.doRequest(reportInstance, false);
            that.saveState(reportInstance);
            return;
          }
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
      that.startSearch(instance);
    });
    $("#clearSearchButton-" + regionId).on("click", function() {
      searchForm[0].reset();
      that.clearFilters(instance);
      that.startSearch(instance);
    });
    $("#searchRows-" + regionId).on("change", function() { that.startSearch(instance); });
    this.getFilters(instance).on("change", function() { that.startSearch(instance); });
    $("#mustacheReportRegion-" + regionId)
      .on("click", ".report-sort", function() { that.toggleSort(instance, $(this).attr("data-column")); })
      .on("click", ".report-more", function() {
        var expand = $(this).attr("aria-expanded") !== "true";
        $(this).attr("aria-expanded", String(expand)).text(expand ? "Show less" : "Show all");
        $(this).parent().find(".report-value").each(function() { this.hidden = !this.hidden; });
      });
    this.addToolElements(regionId);
    this.restoreState(instance);
    this.doRequest(instance, false);
    return instance;
  },

  /* The search status and the download link have elements of their own, so that report templates need not know them. */
  addToolElements : function(regionId) {
    $("<div class=\"report-status\" role=\"status\"></div>").attr("id", "reportStatus-" + regionId).insertBefore("#mustacheReportRegion-" + regionId);
    $("<div class=\"report-tools\"></div>").attr("id", "reportTools-" + regionId).insertAfter("#mustacheReportNav-" + regionId);
  },

  /* The fields of the region that the user can fill in. They filter the report, whose query has them as :name. */
  getFilters : function(reportInstance) {
    return $("#regionFields-" + reportInstance.regionId).find("select, textarea, input:not([type='hidden'], [type='button'], [type='submit'], [type='reset'])")
      .filter("[name]").filter(function() { return Summit.Page.RESERVED_API_PARAMETERS.indexOf(this.name) < 0; });
  },

  getFilterNames : function(reportInstance) {
    return $.makeArray(this.getFilters(reportInstance).map(function() { return this.name; }));
  },

  /* A blank filter is left out, so that its value is null in the query. */
  getFilterValues : function(reportInstance) {
    var names = this.getFilterNames(reportInstance);
    return $("#regionFields-" + reportInstance.regionId).find(":input").serializeArray()
      .filter(function(item) { return item.value !== "" && names.indexOf(item.name) >= 0; });
  },

  clearFilters : function(reportInstance) {
    this.getFilters(reportInstance).each(function() {
      if(this.type === "checkbox" || this.type === "radio") {
        this.checked = this.type === "radio" && this.value === "";
      }
      else {
        this.value = "";
        if(this.tagName === "SELECT" && this.selectedIndex < 0) {
          this.selectedIndex = 0;
        }
      }
    });
  },

  restoreFilters : function(reportInstance, search) {
    this.clearFilters(reportInstance);
    this.getFilters(reportInstance).each(function() {
      var that = this;
      var item = search.find(function(each) { return each.name === that.name; });
      if(item == null) {
        return;
      }
      if(this.type === "checkbox" || this.type === "radio") {
        this.checked = this.value === item.value;
      }
      else {
        this.value = item.value;
      }
    });
  },

  getSearchForm : function(reportInstance) {
    return $("#" + reportInstance.formId.replace(/^#/, ""));
  },

  /* The search and sort of the last request as name/value pairs, without the given names */
  getSearch : function(reportInstance, without) {
    var search = reportInstance.search || [];
    if(reportInstance.sort != null) {
      search = search.concat([{ name: "_sortColumn", value: reportInstance.sort.column }, { name: "_sortDirection", value: reportInstance.sort.direction }]);
    }
    return search.filter(function(item) { return without.indexOf(item.name) < 0; });
  },

  startSearch : function(reportInstance) {
    this.doRequest(reportInstance, true);
    this.saveState(reportInstance);
  },

  /* From ascending to descending to the report's own order. */
  toggleSort : function(reportInstance, column) {
    var sort = reportInstance.sort;
    if(sort == null || sort.column !== column) {
      reportInstance.sort = { column: column, direction: "asc" };
    }
    else {
      reportInstance.sort = sort.direction === "asc" ? { column: column, direction: "desc" } : null;
    }
    this.resetPagination(reportInstance.regionId);
    this.doRequest(reportInstance, false);
    this.saveState(reportInstance);
  },

  /**
   * Search, sort and page belong to the browser's history entry of this page. So they are there again
   * after going to another page and back, or a reload, but not in a page that is opened anew.
   */
  saveState : function(reportInstance) {
    var state = $.extend({}, window.history.state);
    state.summitReports = $.extend({}, state.summitReports);
    state.summitReports[reportInstance.regionId] = {
      search: reportInstance.search,
      sort: reportInstance.sort,
      page: $("#searchPage-" + reportInstance.regionId).val()
    };
    window.history.replaceState(state, "");
  },

  restoreState : function(reportInstance) {
    var state = ((window.history.state || {}).summitReports || {})[reportInstance.regionId];
    if(state == null) {
      return;
    }
    if(reportInstance.formId != null) {
      var form = this.getSearchForm(reportInstance);
      $.each(state.search || [], function(index, item) {
        form.find("[name]").filter(function() { return this.name === item.name; }).val(item.value);
      });
      $("#searchPage-" + reportInstance.regionId).val(state.page);
    }
    this.restoreFilters(reportInstance, state.search || []);
    reportInstance.sort = state.sort;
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
    var focused = document.activeElement != null ? document.activeElement.id : "";
    this.buildHtmlTable(reportInstance);
    this.linkRowsToViewPage(reportInstance, container);
    var searchText = this.getSearchValue(reportInstance, "search");
    if(reportInstance.data.count == 0) {
      container.append($("<div role=\"status\"></div>").addClass("report-empty").text(searchText || this.getFilterValues(reportInstance).length > 0 ? "No rows match your search." : "No rows to show."));
    }
    this.buildStatus(reportInstance, searchText);
    this.buildPagination(reportInstance, true);
    this.buildDownloadLink(reportInstance);
    this.restoreFocus(reportInstance, focused);
  },

  getSearchValue : function(reportInstance, name) {
    var item = (reportInstance.search || []).find(function(each) { return each.name === name; });
    return item != null ? item.value : "";
  },

  /* What the table is limited to, and how many rows that are. */
  buildStatus : function(reportInstance, searchText) {
    var totalCount = reportInstance.data.totalCount;
    var text = "";
    if(searchText) {
      var match = { contains: "contains", startsWith: "starts with", endsWith: "ends with" }[this.getSearchValue(reportInstance, "filterType")] || "is";
      text = "Search: " + match + " \u201c" + searchText + "\u201d"
        + (totalCount != null ? " (" + totalCount + (totalCount == 1 ? " row)" : " rows)") : "");
    }
    $("#reportStatus-" + reportInstance.regionId).text(text);
  },

  /* All rows of the current search in the current order, as a file. */
  buildDownloadLink : function(reportInstance) {
    var tools = $("#reportTools-" + reportInstance.regionId).empty();
    var data = reportInstance.data;
    var path = reportInstance.filterPath.replace("/filter/json/", "/filter/csv/");
    if(data.count == 0 || path === reportInstance.filterPath) {
      return;
    }
    var query = [$.param(this.getSearch(reportInstance, ["page", "rows"])), Summit.Page.getPageParameterQuery(this.getFilterNames(reportInstance))].filter(Boolean).join("&");
    var total = data.totalCount != null ? data.totalCount : data.count;
    $("<a></a>").attr("href", path + (query ? "?" + query : "")).text("Download CSV").appendTo(tools);
    if(data.csvMaxRows != null && total > data.csvMaxRows) {
      tools.append(document.createTextNode(" (only the first " + data.csvMaxRows + " of " + total + " rows)"));
    }
  },

  /* The table and the page links are built anew: give the focus back to the one that had it. */
  restoreFocus : function(reportInstance, id) {
    var regionId = reportInstance.regionId;
    if(!id || document.activeElement !== document.body) {
      return;
    }
    var candidates = id === "navNext-" + regionId || id === "navPrev-" + regionId
      ? [id, "navPrev-" + regionId, "navNext-" + regionId] : [id];
    var element = candidates.map(function(each) { return document.getElementById(each); }).find(Boolean);
    if(element != null) {
      element.focus();
    }
  },

  /* Rows may be gone since the page was last shown. */
  goToLastPage : function(reportInstance) {
    var data = reportInstance.data;
    var pageElement = $("#searchPage-" + reportInstance.regionId);
    var rowsPerPage = Number(this.getSearchValue(reportInstance, "rows"));
    var lastPage = rowsPerPage > 0 ? Math.max(1, Math.ceil((data.totalCount || 0) / rowsPerPage)) : 1;
    if(data.count > 0 || !(Number(pageElement.val()) > lastPage)) {
      return false;
    }
    pageElement.val(lastPage);
    this.doRequest(reportInstance, false);
    this.saveState(reportInstance);
    return true;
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
    $("#mustacheReportNav-" + reportInstance.regionId + ", #reportTools-" + reportInstance.regionId + ", #reportStatus-" + reportInstance.regionId).empty();
  },

  /* What the table template shows: the JSON data without hidden columns, and with what depends on the column. */
  buildView : function(reportInstance) {
    var that = this;
    var data = reportInstance.data;
    var names = data.header.cells.map(function(cell) { return cell.value; });
    var columns = names.map(function(name, index) {
      return $.extend({ type: "text", sortable: false, hidden: false }, (data.columnInfo || [])[index]);
    });
    var visible = function(cell, index) { return !columns[index].hidden; };
    var firstVisible = columns.findIndex(function(column) { return !column.hidden; });
    var sort = reportInstance.sort;
    return {
      regionId: reportInstance.regionId,
      header: {
        cells: data.header.cells.map(function(cell, index) {
          var isFirst = names.indexOf(cell.value) === index; /* sorting is by name */
          return { index: index, value: cell.value, type: columns[index].type, sortable: columns[index].sortable && isFirst,
            sorted: isFirst && sort != null && sort.column === cell.value ? sort.direction + "ending" : false };
        }).filter(visible)
      },
      body: data.body.map(function(row) {
        var id = reportInstance.columnIndexForId != null ? row.cells[reportInstance.columnIndexForId].value : null;
        var link = reportInstance.viewPath && id != null ? reportInstance.getViewUrl(id) : false;
        return {
          cells: row.cells.map(function(cell, index) {
            var view = that.formatValue(cell.value, columns[index].type);
            view.type = columns[index].type;
            view.link = index === firstVisible && link;
            if(view.link && view.value.trim() === "") {
              view.value = "(blank)"; /* a link needs a text */
            }
            return view;
          }).filter(visible)
        };
      })
    };
  },

  formatValue : function(value, type) {
    var text = value == null ? "" : String(value);
    if(type === "boolean" && text !== "") {
      text = ["t", "true", "1"].indexOf(text) >= 0 ? "Yes" : "No";
    }
    var lines = text.split("\n");
    var shorter = lines.slice(0, this.MAX_TEXT_LINES).join("\n").slice(0, this.MAX_TEXT_LENGTH);
    var isLong = shorter.length < text.trimEnd().length;
    return { value: isLong ? shorter.trimEnd() + "\u2026" : text, fullValue: text, isLong: isLong };
  },

  /**
   * Performs the DOM manpulation using a template that we define, combines it with the JSON data
   *   and renders the result on the page.
   * Params : reportInstance - the initialised report instance including JSON data.
   */
  buildHtmlTable : function(reportInstance) {
    // TODO : should make it easy for the template to be retrieved via a server side AJAX call
    var template = reportInstance.template != null ? reportInstance.template : this.DEFAULT_TEMPLATE;
    var html = Mustache.to_html(template, this.buildView(reportInstance));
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
    var rowsPerPage = Number(this.getSearchValue(reportInstance, "rows")) || 0;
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
    var reportInstance = this.getReportInstance(regionId);
    this.doRequest(reportInstance, false);
    this.saveState(reportInstance);
  }
}
