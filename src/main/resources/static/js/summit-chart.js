var Summit = Summit || {};

/**
 * Draws the chart regions. The data comes with the page as a table (see RegionContentService),
 * which stays available below the drawing. Labels and names are data: only ever set as text.
 *
 * Included once per chart region, so everything here must be the same after running again.
 */
Summit.Chart = Summit.Chart || {
  SVG: "http://www.w3.org/2000/svg",
  TITLES: { bar: "Bar chart", line: "Line chart" },

  initialiseRegion : function(regionId) {
    var element = document.getElementById("chart-" + regionId);
    if(element == null || element.querySelector(".chart-plot") != null) {
      return; /* no data, or single numbers */
    }
    var chart = this.readTable(element);
    var title = document.querySelector("#chartRegion-" + regionId + " .region-title");
    chart.description = this.TITLES[chart.type] + (title && title.textContent ? " " + title.textContent : "") + ": "
      + chart.series.map(function(s) { return s.name; }).join(", ") + (chart.labelName ? " by " + chart.labelName : "")
      + ". The same data is in the table below.";

    if(chart.series.length > 1) {
      element.insertBefore(this.buildLegend(chart), element.firstChild);
    }
    chart.plot = document.createElement("div");
    chart.plot.className = "chart-plot";
    element.insertBefore(chart.plot, element.querySelector(".chart-data"));
    chart.tooltip = document.createElement("div");
    chart.tooltip.className = "chart-tooltip";
    chart.tooltip.hidden = true;

    var that = this, drawnWidth = null;
    var draw = function() {
      var width = Math.floor(chart.plot.clientWidth);
      if(width > 0 && width !== drawnWidth) {
        drawnWidth = width;
        chart.plot.replaceChildren(chart.type === "line" ? that.drawLines(chart, width) : that.drawBars(chart, width), chart.tooltip);
        chart.tooltip.hidden = true;
      }
    };
    draw();
    new ResizeObserver(draw).observe(chart.plot);
  },

  readTable : function(element) {
    var headings = Array.from(element.querySelectorAll("thead th"), function(th) { return th.textContent; });
    var rows = Array.from(element.querySelectorAll("tbody tr"));
    var largest = 0;
    var series = headings.slice(1).map(function(name, index) {
      return { name: name, colour: "var(--summit-chart-" + (index + 1) + ")", values: rows.map(function(row) {
        var text = row.cells[index + 1].textContent;
        var value = text === "" ? NaN : Number(text);
        if(isFinite(value)) {
          largest = Math.max(largest, Math.abs(value));
          return value;
        }
        return null;
      }) };
    });
    var language = document.documentElement.lang || "en";
    return {
      type: element.dataset.type,
      labelName: headings[0],
      labels: rows.map(function(row) { return row.cells[0].textContent; }),
      series: series,
      format: new Intl.NumberFormat(language, { maximumFractionDigits: largest < 1 ? 4 : 2 }).format,
      formatTick: new Intl.NumberFormat(language, largest >= 10000 ? { notation: "compact", maximumFractionDigits: 1 } : { maximumFractionDigits: 10 }).format
    };
  },

  buildLegend : function(chart) {
    var legend = document.createElement("ul");
    legend.className = "chart-legend chart-legend-" + chart.type;
    chart.series.forEach(function(series) {
      var entry = document.createElement("li");
      entry.style.setProperty("--chart-colour", series.colour);
      entry.textContent = series.name;
      legend.appendChild(entry);
    });
    return legend;
  },

  /*************** SVG HELPERS ********************/

  add : function(parent, name, attributes, text) {
    var element = document.createElementNS(this.SVG, name);
    Object.keys(attributes).forEach(function(key) { element.setAttribute(key, attributes[key]); });
    if(text !== undefined) {
      element.textContent = text;
    }
    parent.appendChild(element);
    return element;
  },

  createSvg : function(chart, width, height) {
    var svg = document.createElementNS(this.SVG, "svg");
    svg.setAttribute("width", width);
    svg.setAttribute("height", height);
    svg.setAttribute("viewBox", "0 0 " + width + " " + height);
    svg.setAttribute("role", "img");
    svg.setAttribute("aria-label", chart.description);
    return svg;
  },

  /* The width of a text in the font of the chart */
  measure : function(chart, text) {
    if(!chart.context) {
      chart.context = document.createElement("canvas").getContext("2d");
      chart.context.font = "13px " + getComputedStyle(chart.plot).fontFamily;
    }
    return Math.ceil(chart.context.measureText(text).width);
  },

  widest : function(chart, texts) {
    var that = this;
    return texts.reduce(function(widest, text) { return Math.max(widest, that.measure(chart, text)); }, 0);
  },

  shorten : function(chart, text, width) {
    if(this.measure(chart, text) <= width) {
      return text;
    }
    var letters = Array.from(text);
    while(letters.length > 1 && this.measure(chart, letters.join("") + "\u2026") > width) {
      letters.pop();
    }
    return letters.join("").trimEnd() + "\u2026";
  },

  /* Round numbers that enclose min to max, about as many as wanted: { values, min, max } */
  getTicks : function(min, max, wanted) {
    if(min === max) {
      if(min === 0) { max = 1; }
      else if(min > 0) { min = 0; }
      else { max = 0; }
    }
    var raw = (max - min) / Math.max(1, wanted);
    var power = Math.pow(10, Math.floor(Math.log10(raw)));
    var step = [1, 2, 5, 10].find(function(f) { return f * power >= raw * 0.999; }) * power;
    var first = Math.floor(min / step + 1e-9), last = Math.ceil(max / step - 1e-9), values = [];
    for(var i = first; i <= last; i++) {
      values.push(Number((i * step).toPrecision(12)));
    }
    return { values: values, min: values[0], max: values[values.length - 1] };
  },

  getRange : function(chart, fromZero) {
    var all = [].concat.apply([], chart.series.map(function(s) { return s.values; })).filter(function(v) { return v !== null; });
    var min = all.length ? Math.min.apply(null, all) : 0, max = all.length ? Math.max.apply(null, all) : 0;
    /* A line may start above zero if its changes would not be visible otherwise. */
    if(fromZero || (min > 0 && min < max / 2)) { min = Math.min(0, min); }
    if(fromZero || (max < 0 && max > min / 2)) { max = Math.max(0, max); }
    return { min: min, max: max };
  },

  /*************** TOOLTIP ********************/

  showTooltip : function(chart, index, x, y) {
    var tooltip = chart.tooltip;
    tooltip.replaceChildren();
    var heading = document.createElement("div");
    heading.className = "chart-tooltip-label";
    heading.textContent = chart.labels[index];
    tooltip.appendChild(heading);
    chart.series.forEach(function(series) {
      var row = document.createElement("div"), value = document.createElement("strong");
      row.className = "chart-tooltip-row";
      row.style.setProperty("--chart-colour", series.colour);
      value.textContent = series.values[index] === null ? "\u2013" : chart.format(series.values[index]);
      row.append(value, " " + series.name);
      tooltip.appendChild(row);
    });
    tooltip.hidden = false;
    var left = x + 14 + tooltip.offsetWidth > chart.plot.clientWidth ? x - 14 - tooltip.offsetWidth : x + 14;
    tooltip.style.left = Math.max(0, Math.min(left, chart.plot.clientWidth - tooltip.offsetWidth)) + "px";
    tooltip.style.top = Math.max(0, y - tooltip.offsetHeight / 2) + "px";
  },

  /*************** BARS ********************/

  drawBars : function(chart, width) {
    var that = this, count = chart.series.length;
    var thickness = count === 1 ? 20 : 14, gap = 2, space = count === 1 ? 12 : 16, axisHeight = 24;
    var band = count * thickness + (count - 1) * gap + space;
    var height = chart.labels.length * band + axisHeight;
    var svg = this.createSvg(chart, width, height);

    var labelWidth = Math.min(this.widest(chart, chart.labels), Math.floor(width * 0.38));
    var texts = chart.series.map(function(s) { return s.values.map(function(v) { return v === null ? "" : chart.format(v); }); });
    var valueWidth = this.widest(chart, [].concat.apply([], texts)) + 6;
    var range = this.getRange(chart, true);
    var left = labelWidth + 10 + (range.min < 0 ? valueWidth : 0), right = width - (range.max > 0 ? valueWidth : 8);
    var ticks = this.getTicks(range.min, range.max, Math.min(6, Math.max(1, (right - left) / 90)));
    /* The bars use all of the width: only the ticks within the range are drawn. */
    var from = range.min, to = range.max === range.min ? 1 : range.max;
    var x = function(value) { return left + (value - from) / (to - from) * (right - left); };

    ticks.values.filter(function(value) { return value >= from && value <= to; }).forEach(function(value) {
      that.add(svg, "line", { "class": value === 0 ? "chart-axis" : "chart-grid", x1: x(value), x2: x(value), y1: 0, y2: height - axisHeight });
      var text = chart.formatTick(value), half = that.measure(chart, text) / 2;
      that.add(svg, "text", { "class": "chart-tick", x: Math.min(Math.max(x(value), half), width - half), y: height - 6, "text-anchor": "middle" }, text);
    });
    chart.labels.forEach(function(label, index) {
      var top = index * band, group = that.add(svg, "g", { "class": "chart-band" });
      that.add(group, "rect", { "class": "chart-hit", x: 0, y: top, width: width, height: band });
      that.add(group, "text", { "class": "chart-label", x: labelWidth, y: top + (band - 1) / 2, "text-anchor": "end", "dominant-baseline": "central" },
        that.shorten(chart, label, labelWidth));
      chart.series.forEach(function(series, number) {
        var value = series.values[index], y = top + space / 2 + number * (thickness + gap);
        if(value === null) {
          return;
        }
        if(value !== 0) {
          that.add(group, "path", { "class": "chart-bar", d: that.getBarPath(x(0), x(value), y, thickness), style: "fill: " + series.colour });
        }
        that.add(group, "text", { "class": "chart-value", x: x(value) + (value < 0 ? -5 : 5), y: y + thickness / 2, "text-anchor": value < 0 ? "end" : "start",
          "dominant-baseline": "central" }, texts[number][index]);
      });
      group.addEventListener("pointermove", function(event) {
        var box = chart.plot.getBoundingClientRect();
        that.showTooltip(chart, index, event.clientX - box.left, event.clientY - box.top);
      });
    });
    svg.addEventListener("pointerleave", function() { chart.tooltip.hidden = true; });
    return svg;
  },

  /* Square at the zero line, rounded at the other end */
  getBarPath : function(from, to, y, thickness) {
    var direction = to < from ? -1 : 1, radius = Math.min(4, Math.abs(to - from)), end = to - direction * radius;
    var sweep = direction > 0 ? 1 : 0;
    return "M" + from + " " + y + "H" + end + "A" + radius + " " + radius + " 0 0 " + sweep + " " + to + " " + (y + radius)
      + "V" + (y + thickness - radius) + "A" + radius + " " + radius + " 0 0 " + sweep + " " + end + " " + (y + thickness) + "H" + from + "Z";
  },

  /*************** LINES ********************/

  drawLines : function(chart, width) {
    var that = this, count = chart.labels.length, height = 260, top = 12, bottom = height - 28;
    var svg = this.createSvg(chart, width, height);
    var range = this.getRange(chart, false), ticks = this.getTicks(range.min, range.max, 4);
    var tickTexts = ticks.values.map(function(v) { return chart.formatTick(v); });
    var labels = chart.labels.map(function(label) { return that.shorten(chart, label, 110); });
    var labelWidth = this.widest(chart, labels);
    var left = Math.max(this.widest(chart, tickTexts) + 10, this.measure(chart, labels[0]) / 2);
    var right = width - Math.max(8, this.measure(chart, labels[count - 1]) / 2);
    var x = function(index) { return count === 1 ? (left + right) / 2 : left + index / (count - 1) * (right - left); };
    var y = function(value) { return bottom - (value - ticks.min) / (ticks.max - ticks.min) * (bottom - top); };

    ticks.values.forEach(function(value, index) {
      that.add(svg, "line", { "class": value === 0 ? "chart-axis" : "chart-grid", x1: left, x2: right, y1: y(value), y2: y(value) });
      that.add(svg, "text", { "class": "chart-tick", x: left - 8, y: y(value), "text-anchor": "end", "dominant-baseline": "central" }, tickTexts[index]);
    });
    /* As many labels as fit next to each other, at equal distances from the last one, which is usually the latest. */
    var every = count === 1 ? 1 : Math.max(1, Math.ceil((labelWidth + 16) / ((right - left) / (count - 1))));
    for(var i = count - 1; i >= 0; i -= every) {
      this.add(svg, "text", { "class": "chart-tick", x: x(i), y: height - 6, "text-anchor": "middle" }, labels[i]);
    }

    var crosshair = this.add(svg, "line", { "class": "chart-crosshair", y1: top, y2: bottom, visibility: "hidden" });
    chart.series.forEach(function(series) {
      var path = "", previous = null;
      series.values.forEach(function(value, index) {
        if(value !== null) {
          path += (previous === null ? "M" : "L") + x(index) + " " + y(value);
        }
        previous = value;
      });
      that.add(svg, "path", { "class": "chart-line", d: path, style: "stroke: " + series.colour });
      /* The latest point, and any that has no neighbour to draw a line to */
      var last = series.values.reduce(function(found, value, index) { return value !== null ? index : found; }, -1);
      series.values.forEach(function(value, index) {
        var alone = (index === 0 || series.values[index - 1] === null) && (index === count - 1 || series.values[index + 1] === null);
        if(value !== null && (index === last || alone)) {
          that.add(svg, "circle", { "class": "chart-point", cx: x(index), cy: y(value), r: 4, style: "fill: " + series.colour });
        }
      });
    });
    var hovered = chart.series.map(function(series) {
      return that.add(svg, "circle", { "class": "chart-point", r: 5, visibility: "hidden", style: "fill: " + series.colour });
    });
    svg.addEventListener("pointermove", function(event) {
      var box = chart.plot.getBoundingClientRect(), pointer = event.clientX - box.left;
      var index = count === 1 ? 0 : Math.min(count - 1, Math.max(0, Math.round((pointer - left) / (right - left) * (count - 1))));
      crosshair.setAttribute("x1", x(index));
      crosshair.setAttribute("x2", x(index));
      crosshair.setAttribute("visibility", "visible");
      hovered.forEach(function(circle, number) {
        var value = chart.series[number].values[index];
        circle.setAttribute("visibility", value === null ? "hidden" : "visible");
        if(value !== null) {
          circle.setAttribute("cx", x(index));
          circle.setAttribute("cy", y(value));
        }
      });
      that.showTooltip(chart, index, x(index), event.clientY - box.top);
    });
    svg.addEventListener("pointerleave", function() {
      chart.tooltip.hidden = true;
      [crosshair].concat(hovered).forEach(function(element) { element.setAttribute("visibility", "hidden"); });
    });
    return svg;
  }
};
