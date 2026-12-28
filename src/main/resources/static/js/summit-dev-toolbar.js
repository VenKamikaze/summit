/* The bar that links an application's pages to the IDE (DevToolbar.java). It stands on its own, without jQuery or
 * Summit.Page: the page's template decides what else is loaded, and error pages load nothing. Loaded right after
 * the bar, so that a collapsed one is never seen open. */
(function() {
  var KEY = "summit.devToolbar";
  var bar = document.getElementById("summit-dev-toolbar");
  var toggle = bar.querySelector(".toggle");
  var regions = bar.querySelector("details");

  /* localStorage can be blocked. Until there is a choice, the bar is only open where it does not take much of the screen. */
  function remembered() {
    try {
      return window.localStorage.getItem(KEY);
    } catch(e) {
      return null;
    }
  }

  function setOpen(open) {
    bar.classList.toggle("collapsed", !open);
    toggle.setAttribute("aria-expanded", String(open));
    toggle.textContent = open ? "Hide" : "Edit";
    toggle.setAttribute("aria-label", open ? "Hide the developer toolbar" : "Edit: show the developer toolbar");
  }

  setOpen((remembered() || (window.matchMedia("(max-width: 48rem)").matches ? "collapsed" : "open")) === "open");
  toggle.hidden = false;
  toggle.addEventListener("click", function() {
    var open = bar.classList.contains("collapsed");
    setOpen(open);
    try {
      window.localStorage.setItem(KEY, open ? "open" : "collapsed");
    } catch(e) { /* not remembered */ }
  });

  /* The bar wraps on a narrow screen, so its height varies. */
  function reserveRoom() {
    var root = document.documentElement;
    if(/flex|grid/.test(getComputedStyle(document.body).display)) {
      root.classList.add("summit-dev-toolbar-room");
    }
    else {
      var space = document.createElement("div");
      space.id = "summit-dev-toolbar-space";
      document.body.appendChild(space);
    }
    function update() {
      root.style.setProperty("--summit-dev-toolbar-height", Math.ceil(bar.getBoundingClientRect().height) + "px");
    }
    update();
    new ResizeObserver(update).observe(bar);
  }
  /* What follows the script in the page (nothing, normally) comes before the room */
  if(document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", reserveRoom);
  }
  else {
    reserveRoom();
  }

  if(!regions) {
    return;
  }

  document.addEventListener("click", function(event) {
    if(!regions.contains(event.target)) {
      regions.open = false;
    }
  });
  regions.addEventListener("keydown", function(event) {
    if(event.key === "Escape" && regions.open) {
      event.stopPropagation();
      regions.open = false;
      regions.querySelector("summary").focus();
    }
  });

  /* Show which region a link is for, if the region's template has one of the usual elements. */
  function findRegion(id) {
    var element = ["formRegion-", "regionError-", "regionFields-", "mustacheReportRegion-"].map(function(prefix) {
      return document.getElementById(prefix + id);
    }).find(Boolean);
    return element && (element.closest(".region") || element);
  }

  function mark(event, on) {
    var link = event.target.closest("a[data-region]");
    var region = link && findRegion(link.getAttribute("data-region"));
    if(region) {
      region.classList.toggle("summit-dev-region", on);
      if(on) {
        region.scrollIntoView({ block: "nearest" });
      }
    }
  }
  regions.addEventListener("focusin", function(event) { mark(event, true); });
  regions.addEventListener("focusout", function(event) { mark(event, false); });
  regions.addEventListener("mouseover", function(event) { mark(event, true); });
  regions.addEventListener("mouseout", function(event) { mark(event, false); });
})();
