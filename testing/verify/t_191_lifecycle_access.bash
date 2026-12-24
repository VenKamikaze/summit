#!/bin/bash
# Verifies that a copied, exported or imported application or page is never open to more people than the original,
# and that users stay behind (summitdev-20261224-ide-p9-lifecycle.sql, summit_ide_needed_access).

source "$(dirname "$0")/verify-lib.bash"
require_app

# Applications -39320 (login), -39321 (public) and -39322 (login). Pages of -39320: -39320 as the application,
# -39321 role "desk", -39322 public, -39323 public but with a region of -39321. -39324 is a public page of -39321
# with a region that -39322 protects; -39325 is public there.
A=-39320; B=-39321; C=-39322
RANGE="between -39329 and -39320"
cleanup() {
  sql "select summit_ide_delete_application(id, application_num::text) from application where application_num between 39320 and 39339 and name like 'ZZ %'" > /dev/null
  sql "delete from page_region where id ${RANGE}; delete from application_page where id ${RANGE}; delete from application where id ${RANGE};
       delete from page where id ${RANGE}; delete from region where id ${RANGE}" > /dev/null
}
cleanup
trap 'cleanup; rm -f "${_COOKIE_JAR}"' EXIT
HASH="{bcrypt}\$2a\$10\$$(printf 'x%.0s' $(seq 53))"
sql "insert into application (id, application_num, name, access_code) values (${A}, 39320, 'ZZ Desk', 'LOGIN'), (${B}, 39321, 'ZZ Open', 'PUBLIC'), (${C}, 39322, 'ZZ Closed', 'LOGIN');
     insert into page (id, template_id, name) values (-39320, -100, 'Mine'), (-39321, -100, 'Staff'), (-39322, -100, 'Front'), (-39323, -100, 'Shares'),
       (-39324, -100, 'Borrows'), (-39325, -100, 'Plain'), (-39326, -100, 'Lends');
     insert into application_page (id, application_id, page_id, page_num, access_code, access_role) values (-39320, ${A}, -39320, 1, null, null), (-39321, ${A}, -39321, 2, 'ROLE', 'desk'),
       (-39322, ${A}, -39322, 3, 'PUBLIC', null), (-39323, ${A}, -39323, 4, 'PUBLIC', null), (-39324, ${B}, -39324, 1, null, null), (-39325, ${B}, -39325, 2, null, null),
       (-39326, ${C}, -39326, 1, null, null);
     insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code)
       select id, -103, 'ZZ Region', 'body1', 'Form', 'static' from (values (-39321), (-39326)) x(id);
     insert into page_region (id, page_id, region_id, region_num) values (-39321, -39321, -39321, 1), (-39322, -39323, -39321, 1), (-39323, -39324, -39326, 1), (-39324, -39326, -39326, 1);
     insert into application_user (id, application_id, username, password_hash) values (-39320, ${A}, 'zz-ann', '${HASH}'), (-39321, ${A}, 'zz-bob', '${HASH}');
     insert into application_user_role (user_id, role_name) values (-39320, 'desk')" > /dev/null

# what each page of an application asks for: <page>:<own setting>[:<role>], and what visitors get
settings() { sql "select a.access_code || ' ' || string_agg(p.name || ':' || coalesce(ap.access_code, '') || coalesce(':' || ap.access_role, ''), ' ' order by ap.page_num) from application a join application_page ap on ap.application_id = a.id join page p on p.id = ap.page_id where a.id = $1 group by a.id"; }
visitor() { local page; for page in $(sql "select page_id from application_page where application_id = $1 order by page_num"); do http_get "/run/$1/${page}"; printf '%s ' "${RESPONSE_CODE}"; done; }
number_of() { sql "select id from application where application_num = $1"; }
follow() { http_get "${REDIRECT_URL#"${SUMMIT_URL}"}"; }

echo "Copy an application"
assert_eq "what a visitor may open" "302 302 200 302 " "$(visitor ${A})"
http_get "/run/-20000/-29000?id=${A}"
http_post_form "/run/-20000/-29000" "__SUMMIT_FORM_ID__=form--29000" "id=${A}" "application_num=39330" "name=ZZ Copy" "Copy=Copy"
follow
assert_contains "says that users are missing" "It needs a login like the original, but has no users yet: they are not copied."
COPY="$(number_of 39330)"
assert_eq "same settings" "$(settings ${A})" "$(settings "${COPY}")"
assert_eq "a visitor may open the same" "302 302 200 302 " "$(visitor "${COPY}")"
assert_sql "no users" "0" "select count(*) from application_user where application_id = ${COPY}"
assert_eq "a page that another application protects is closed" "403 200 " "$(visitor ${B})"
http_get "/run/-20000/-29000?id=${B}"
http_post_form "/run/-20000/-29000" "__SUMMIT_FORM_ID__=form--29000" "id=${B}" "application_num=39331" "name=ZZ Copy 2" "Copy=Copy"
follow
assert_contains "said for a single page too" "It needs a login like the original"
COPY="$(number_of 39331)"
assert_eq "its copy needs a login" "PUBLIC Borrows:LOGIN Plain:" "$(settings "${COPY}")"
assert_eq "so that it is not public" "302 200 " "$(visitor "${COPY}")"

echo "Export and import"
EXPORT="$(sql "select summit_ide_export_application(${A})")"
RESPONSE_BODY="${EXPORT}"
assert_not_contains "no users" "zz-ann"
assert_not_contains "no password hashes" "bcrypt"
http_get "/run/-20000/-29200"
http_post_form "/run/-20000/-29200" "__SUMMIT_FORM_ID__=form--29200" "id=" "application_source=${EXPORT}" "application_num=39332" "name=ZZ Import" "Import=Import"
follow
assert_contains "imported" "Application imported."
assert_contains "says that users are missing" "It needs a login, but has no users yet: they are not part of an export."
assert_not_contains "and not that it is open" "Everyone can open it"
IMPORT="$(number_of 39332)"
assert_eq "same settings" "$(settings ${A})" "$(settings "${IMPORT}")"
assert_eq "a visitor may open the same" "302 302 200 302 " "$(visitor "${IMPORT}")"
contents() { jq -S 'del(.application.name, .application.application_num)' <<< "$1"; }
assert_eq "exporting the import gives the same" "$(contents "${EXPORT}")" "$(contents "$(sql "select summit_ide_export_application(${IMPORT})")")"
OLD="$(jq 'del(.application.access_code, .application.pages[].access_code, .application.pages[].access_role)' <<< "${EXPORT}")"
http_get "/run/-20000/-29200"
http_post_form "/run/-20000/-29200" "__SUMMIT_FORM_ID__=form--29200" "id=" "application_source=${OLD}" "application_num=39333" "name=ZZ Old" "Import=Import"
follow
assert_not_contains "nothing about a login" "It needs a login"
assert_contains "but that it is open, and where to change that" "Everyone can open it. You can change that under Users and access."
assert_eq "an export from before there were settings is public" "PUBLIC Mine: Staff: Front: Shares:" "$(settings "$(number_of 39333)")"
MIXED="$(jq '.application.access_code = "PUBLIC"' <<< "${EXPORT}")"
http_get "/run/-20000/-29200"
http_post_form "/run/-20000/-29200" "__SUMMIT_FORM_ID__=form--29200" "id=" "application_source=${MIXED}" "application_num=39334" "name=ZZ Mixed" "Import=Import"
follow
assert_contains "public, with a page that needs a role" "Everyone can open it, except for pages that need a login."

echo "Copy a page"
http_get "/run/-20000/-29400?id=-39320&applicationId=${A}"
http_post_form "/run/-20000/-29400" "__SUMMIT_FORM_ID__=form--29400" "id=-39320" "applicationId=${A}" "to_application=${B}" "page_num=11" "name=Copy" "Copy=Copy"
follow
assert_contains "said" "The original needs a login, and so does the copy."
http_get "/run/-20000/-29400?id=-39325&applicationId=${B}"
http_post_form "/run/-20000/-29400" "__SUMMIT_FORM_ID__=form--29400" "id=-39325" "applicationId=${B}" "to_application=${B}" "page_num=12" "name=Copy" "Copy=Copy"
follow
assert_not_contains "not for a public page" "The original needs a login"
copied() { # <what> <page> <from> <to> <expected>
  local id
  id="$(sql "select summit_ide_copy_page($2, $3, $4, null, 'Copy')")"
  assert_sql "$1" "$5" "select coalesce(access_code, 'as the application') || coalesce(' ' || access_role, '') from application_page where page_id = ${id}"
}
assert_sql "a page that needs a login, into a public application" "LOGIN" "select access_code from application_page where application_id = ${B} and page_num = 11"
copied "in the same application" -39320 ${A} ${A} "as the application"
copied "into another one with a login" -39320 ${A} ${C} "as the application"
copied "a role" -39321 ${A} ${B} "ROLE desk"
copied "a role that comes with a shared region" -39323 ${A} ${A} "ROLE desk"
copied "a page that another application protects" -39324 ${B} ${B} "LOGIN"
copied "a public page of the same application" -39322 ${A} ${A} "PUBLIC"
copied "a public page, into an application with a login" -39322 ${A} ${C} "as the application"
sql "update application_page set access_code = 'ROLE', access_role = 'Boss' where id = -39323" > /dev/null
copied "two roles: closed" -39323 ${A} ${A} "ROLE Boss and desk"

echo "Delete"
http_get_region_json -29300 "id:${A}"
assert_json "the number of users" '[.body[].cells | map(.value) | select(.[0] == "Users who can log in to it") | .[1]] | join(" ")' "2"
http_get_region_json -29300 "id:${B}"
assert_not_contains "not if there are none" "Users who"
sql "insert into application (id, application_num, name) values (-39327, 39327, 'ZZ Empty'); insert into application_user (id, application_id, username, password_hash) values (-39327, -39327, 'x', '${HASH}')" > /dev/null
http_get "/run/-20000/-21100?id=-39327"
assert_contains "Delete of an application without pages says it" 'data-confirm="Delete this application? This also deletes its users: 1."'
http_get "/run/-20000/-21100?id=-39320"
assert_not_contains "which others do not have" 'name="Delete"'
sql "select summit_ide_delete_application(${A}, '39320')" > /dev/null
assert_sql "users go with the application" "0" "select count(*) from application_user where application_id = ${A}"

verify_summary
