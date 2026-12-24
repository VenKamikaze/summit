#!/bin/bash
# Verifies the region form of the IDE for text and chart regions, widths and display conditions,
# the page overview, and that copy, export, import and delete take them along.

source "$(dirname "$0")/verify-lib.bash"
source "$(dirname "$0")/fixtures/regions-fixture.bash"
require_app
cleanup() {
  sql "select summit_ide_delete_application(id, application_num::text) from application where application_num between 349001 and 349003" > /dev/null
  regions_fixture_remove
}
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
cleanup
regions_fixture_load
FORM="/run/-20000/-23100"
PAGE=-34903

post() { # <button> <id> [<field>=<value>...] ; the values that are not given are those of a new region
  local -A v=([name]="ZZ New" [region_num]="" [template_id]=auto [code_region_position]=body1 [code_region_type]=Text [source_type_code]=auto [source]="" [width]=full
              [content]="" [chart_type]=bar [condition_type]=none [condition_source]="")
  local button="$1" id="$2" a args=(); shift 2
  for a in "$@"; do v["${a%%=*}"]="${a#*=}"; done
  for a in "${!v[@]}"; do args+=("$a=${v[$a]}"); done
  http_post_form_body "${FORM}" "__SUMMIT_FORM_ID__=form--23100" "id=${id}" "pageId=${PAGE}" "applicationId=-34900" "${args[@]}" "${button}=${button}"
}
refused() { # <description> <message> <post arguments...>
  post Save 0 "${@:3}"
  RESPONSE_BODY="$(python3 -c 'import html, sys; print(html.unescape(sys.stdin.read()))' <<< "${RESPONSE_BODY}")"
  assert_contains "$1" "$2"
}
saved() { # <description> <expected> <post arguments...>
  post "${@:3}"
  assert_eq "$1 is accepted" "302" "${RESPONSE_CODE}"
  ID="$(sql "select id from region where name like 'ZZ New%'")"
  assert_sql "$1" "$2" "select r.template_id, r.source_type_code, r.chart_type, pr.width, r.content, (select source from region_source rs join source s on s.id = rs.source_id where rs.region_id = r.id)
    from region r join page_region pr on pr.region_id = r.id where r.id = ${ID}"
}
condition() { sql "select c.conditional_type_code, c.source_type_code, s.source from region_conditional rc join conditional c on c.id = rc.conditional_id join source s on s.id = c.source_id where rc.region_id = ${ID}"; }

echo "What the form says"
http_get "${FORM}?pageParams=id:0,pageId:${PAGE}"
assert_http_ok "GET form"
assert_contains "every type" 'A text is written by you, and can show values of one row. A chart draws the numbers of a query.'
assert_contains "the binds of a condition" 'Write :shopId for the page parameter shopId.'
assert_contains "a variable is shown, not replaced" '&#35;&#35;__CONTEXTPATH__&#35;&#35; starts the address'
assert_sql "all examples pass the check of the form" "0" "select count(*) from jsonb_each(summit_ide_region_types()::jsonb) t where t.value ? 'example' and summit_ide_sql_error(t.value ->> 'example', 'dml_select') is not null"
assert_sql "there are five with an example" "5" "select count(*) from jsonb_each(summit_ide_region_types()::jsonb) t where t.value ? 'example'"

echo "Refused, with the reason"
refused "text without a text" "Text is required." content=
refused "placeholder without a query" "Text: {{name}} stands for a column of the query of this region, but there is no query." "content=Hi {{name}}"
refused "wrong query" 'Region Source: Column "nme" does not exist' "content=Hi {{nme}}" "source=select nme from zz_region_data"
refused "placeholder that the query lacks" "Text: the query has no column nme for {{nme}}. It has: name, city." "content={{ city }} {{ nme }}" "source=select name, city from zz_region_data where name = :x"
refused "chart without a query" "Region Source is required." code_region_type=Chart
refused "wrong query of a chart" 'Region Source: Relation "zz_nowhere" does not exist' code_region_type=Chart "source=select a, b from zz_nowhere"
refused "a chart with one column" "This query has only one column." code_region_type=Chart "source=select 1 as a"
refused "a chart of texts" "Region Source: b is text, and not a number." code_region_type=Chart "source=select 1 as a, 'x' as b;"
refused "a chart of money" "Region Source: price is money, and has to be cast to numeric." code_region_type=Chart chart_type=line "source=select 1 as a, 2 as b, cast(3 as money) as price"
refused "too many columns" "at most 8 columns with numbers, or they could not be told apart. This query has 9." code_region_type=Chart "source=select 1 as a, 2 as b, 3 as c, 4 as d, 5 as e, 6 as f, 7 as g, 8 as h, 9 as i, 10 as j"
refused "a text for a chart" "Text: only a text region shows this." code_region_type=Chart "source=select 1 as a, 2 as b" "content=x"
refused "a query for a form" "Region Source: a form does not show a query." code_region_type=Form "source=select 1"
refused "the template of another type" "Region Template: a text needs a text template." content=x template_id=-121
refused "and the other way round" "Region Template: a form needs a form template." code_region_type=Form template_id=-120
refused "condition without a query" "Condition Query is required" content=x condition_type=EXISTS
refused "query without a condition" "Show the Region: choose when, or clear the condition query." content=x "condition_source=select 1"
refused "wrong condition" 'Condition Query: Operator does not exist: integer = character varying' content=x condition_type=EXISTS "condition_source=select 1 where 1 = :id"
assert_sql "nothing was left behind by the checks" "0" "select count(*) from pg_class where relname like 'summit_ide_check%'"
assert_sql "nothing was saved" "0" "select count(*) from region where name like 'ZZ New%'"

echo "Text, chart, and changing one into the other"
saved "a text" "-120|static|||Hi|" Save 0 content=Hi
saved "with a query" "-120|dml_selrow|||Hi {{a}}|select 1 as a" Update "${ID}" "content=Hi {{a}}" "source=select 1 as a" template_id=-120 source_type_code=static
saved "a chart instead" "-121|dml_select|line|half||select 1 as a, 2 as b" Update "${ID}" code_region_type=Chart chart_type=line width=half content= "source=select 1 as a, 2 as b" template_id=-120 source_type_code=dml_selrow
http_get "/run/-34900/${PAGE}"
assert_contains "it works" "id=\"chart-${ID}\" data-type=\"line\""
http_get_region_json "-28001" "id:${PAGE}"
assert_json "the overview shows type, width and condition" ".body[] | .cells | map(.value) | select(.[0] == \"${ID}\") | .[3:] | join(\"|\")" "Chart: line|0|Half|Always"
saved "a report instead" "-200|dml_report|line|third||select 1 as a, 2 as b" Update "${ID}" code_region_type=Report width=third "source=select 1 as a, 2 as b" template_id=-121 source_type_code=dml_select

http_get "${FORM}?id=${ID}"
assert_contains "and would be the same chart again" 'selected="selected" value="line"'

echo "The display condition"
post Update "${ID}" code_region_type=Report "source=select 1 as a" condition_type=EXISTS "condition_source=select 1 where :x = 'y'"
assert_eq "added" "EXISTS|dml_selrow|select 1 where :x = 'y'" "$(condition)"
http_get_region_json "${ID}"
assert_eq "works at once" "404" "${RESPONSE_CODE}"
http_get "${FORM}?id=${ID}"
assert_contains "shown in the form" 'selected="selected" value="EXISTS">If the query finds a row'
http_get_region_json "-28001" "id:${PAGE}"
assert_json "and in the overview" ".body[] | .cells | map(.value) | select(.[0] == \"${ID}\") | .[6]" "On a condition"
post Update "${ID}" code_region_type=Report "source=select 1 as a" condition_type=TEXT_TRUE "condition_source=select 'true'"
assert_eq "changed" "TEXT_TRUE|dml_selcel|select 'true'" "$(condition)"
post Update "${ID}" code_region_type=Report "source=select 1 as a"
assert_eq "removed" "" "$(condition)"
assert_sql "with its rows" "0" "select count(*) from source where source in ('select ''true''', 'select 1 where :x = ''y''')"
post Delete "${ID}"
assert_sql "region deleted" "0" "select count(*) from region where id = ${ID}"

post Save 0 content=x code_region_type=Text
ID="$(sql "select id from region where name = 'ZZ New'")"
post Update "${ID}" code_region_type=Chart "source=select 1 as a, :later as b"
assert_eq "a bind without a field yet can be a number" "302" "${RESPONSE_CODE}"
post Update "${ID}" code_region_type=Chart "source=select 1 as a, 'x' as b"
assert_contains "a text is refused" "Region Source: b is text"
post "Save without checking" "${ID}" code_region_type=Chart "source=select 1 as a, 'x' as b"
assert_eq "without checking: accepted" "302" "${RESPONSE_CODE}"
post Delete "${ID}"

echo "Parameters that a form lacks"
assert_sql "is named in the overview" "On a condition. Add a hidden field hide to the form ZZ Form: after a submit, only its own fields are known." "select summit_ide_region_shown(-34921, -34902)"
assert_sql "not if the form has it" "On a condition" "select summit_ide_region_shown(-34922, -34902)"
sql "update source set source = 'select ''true'' where :APP_USER = :hide or :hide is null' where id = -34921" > /dev/null
assert_sql "APP_USER is no parameter" "On a condition. Add a hidden field hide to the form ZZ Form: after a submit, only its own fields are known." "select summit_ide_region_shown(-34921, -34902)"
http_get "/run/-34900/-34902"
assert_contains "a missing parameter is null, whatever is asked about it" "second paragraph"
assert_sql "nor without a form" "On a condition" "select summit_ide_region_shown(-34911, -34901)"
http_get "${FORM}?pageParams=id:0,pageId:${PAGE}"
assert_contains "and explained in the form" "so :role = 'admin' hides nothing from anybody. Use :APP_USER for that"

echo "Copy, export and import"
contents() { # <application id>
  sql "select p.name, ap.access_code, ap.access_role, r.name, r.content, r.chart_type, pr.width, c.conditional_type_code, s.source from application_page ap join page p on p.id = ap.page_id join page_region pr on pr.page_id = p.id
    join region r on r.id = pr.region_id left join region_conditional rc on rc.region_id = r.id left join conditional c on c.id = rc.conditional_id left join source s on s.id = c.source_id
    where ap.application_id = $1 order by ap.page_num, pr.region_num" | sed "s|/run/$1/$(sql "select page_id from application_page where application_id = $1 and page_num = 2")|/run/APP/PAGE|"
}
sql "update application_page set access_code = 'ROLE', access_role = 'clerk' where id = -34903" > /dev/null
[[ "$(contents -34900)" == *"ZZ Broken|ROLE|clerk|"* ]] && _pass "one page has a role" || _fail "no page has a role"
COPY="$(sql "select summit_ide_copy_application(-34900, '349001', 'ZZ Copy')")"
assert_eq "a copy has everything, links to itself" "$(contents -34900)" "$(contents "${COPY}")"
[[ "$(contents "${COPY}")" == *'twothirds'*'/run/APP/PAGE'* || "$(contents "${COPY}")" == *'/run/APP/PAGE'*'twothirds'* ]] && _pass "including width and link" || _fail "no width or link in the copy"
IMPORTED="$(sql "select summit_ide_import_application(summit_ide_export_application(-34900), '349002')")"
assert_eq "so does an import" "$(contents -34900)" "$(contents "${IMPORTED}")"
http_get "/run/${IMPORTED}/$(sql "select page_id from application_page where application_id = ${IMPORTED} and page_num = 1")"
assert_contains "which runs" 'summit-region-twothirds'

verify_summary
