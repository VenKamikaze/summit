/**
 * The region form of the Summit IDE (page -23100): shows only the inputs that the chosen region type
 * uses, what the type is for, and an example. The texts are from summit_ide_region_types().
 * An input with a value is never hidden: it may have to be cleared before the region can be saved.
 */
$(function() {
  var types = JSON.parse(document.getElementById("summit-ide-region-types").textContent);
  var input = function(name) { return $("[name='" + name + "']"); };
  var help = function(name) { return $("#" + { type: "-23191", source: "-23192", content: "-34005", condition: "-34006" }[name]); };
  var usualSourceHelp = help("source").text();
  var usualSourceTypes = { Report: ["auto", "dml_report"], Form: ["auto", "static"] };
  var exampleButton = $("<input type='button' class='summit-button-secondary' value='Insert an example' />");
  help("source").after($("<div class='field field-help'></div>").append(exampleButton));

  var show = function(name, applies) {
    var shown = applies || ($.trim(input(name).val()) !== "" && !input(name).is("select"));
    input(name).closest(".field").toggle(shown);
    return shown;
  };
  var current = function() {
    var type = input("code_region_type").val();
    return types[type === "Chart" ? type + " " + input("chart_type").val() : type] || {};
  };
  var isExample = function(value, key) {
    return $.trim(value) === "" || Object.keys(types).some(function(type) { return $.trim(types[type][key]) === $.trim(value); });
  };

  var update = function() {
    var type = input("code_region_type").val(), texts = current();
    help("type").text(texts.help || "");
    help("source").text(texts.source_help || usualSourceHelp).toggle(show("source", type !== "Form"));
    exampleButton.parent().toggle(texts.example !== undefined);
    /* Only offered where it replaces nothing that somebody wrote */
    exampleButton.prop("disabled", !isExample(input("source").val(), "example") || !isExample(input("content").val(), "content"));
    help("content").toggle(show("content", type === "Text"));
    show("chart_type", type === "Chart");
    help("condition").toggle(show("condition_source", input("condition_type").val() !== "none"));
    /* Nothing to choose */
    input("code_region_position").closest(".field").toggle(input("code_region_position").children().length > 1);
    /* There is only one that works */
    input("source_type_code").closest(".field").toggle(usualSourceTypes[type] !== undefined && usualSourceTypes[type].indexOf(input("source_type_code").val()) < 0);
  };
  exampleButton.on("click", function() {
    var texts = current();
    input("source").val(texts.example);
    input("content").val(texts.content || ""); /* the button is only enabled if that was an example, too */
    update();
    input(texts.content !== undefined ? "content" : "source").trigger("focus");
  });
  input("code_region_type").add(input("chart_type")).add(input("condition_type")).on("change", update);
  input("source").add(input("content")).add(input("condition_source")).on("input", update);
  update();
});
