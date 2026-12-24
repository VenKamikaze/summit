#!/bin/bash
# Verifies the IDE pages for the users and access of an application (-32000, -32100, -32200) and what they do to
# the application: login, roles, :APP_USER. AppLoginTest checks every route and who gets what.
# Built by summitdev/summitdev-20261224-ide-p12-app-login.sql

source "$(dirname "$0")/verify-lib.bash"
require_app

APP=-39300 # scratch application; ids -39301..-39300
cleanup() {
  sql "delete from page_processing_source where id = -39300; delete from page_processing where page_id in (-39301, -39300);
       delete from region_field where id between -39301 and -39300; delete from field where id between -39301 and -39300;
       delete from application_page where application_id = ${APP}; delete from application where id = ${APP}; delete from page_region where id between -39301 and -39300;
       delete from page where id between -39301 and -39300; delete from region_source where id between -39301 and -39300; delete from region where id between -39301 and -39300;
       delete from source where id between -39302 and -39300" > /dev/null
}
cleanup
APP_COOKIES="$(mktemp /tmp/summit-verify-cookies.XXXXXX)"
IDE_COOKIES="${_COOKIE_JAR}"
trap 'cleanup; rm -f "${IDE_COOKIES}" "${APP_COOKIES}"' EXIT
sql "insert into application (id, application_num, name) values (${APP}, ${APP}, 'ZZ Desk');
     insert into page (id, template_id, name) values (-39300, -100, 'ZZ Mine'), (-39301, -100, 'ZZ Staff');
     insert into application_page (id, application_id, page_id, page_num) values (-39300, ${APP}, -39300, 1), (-39301, ${APP}, -39301, 2);
     insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
       (-39300, -200, 'ZZ Mine', 'body1', 'Report', 'dml_report'), (-39301, -200, 'ZZ Staff', 'body1', 'Report', 'dml_report');
     insert into source (id, source) values (-39300, 'select 1 as id, :APP_USER as who'), (-39301, 'select 2 as id, :APP_USER as who');
     insert into region_source (id, region_id, source_id) values (-39300, -39300, -39300), (-39301, -39301, -39301);
     insert into page_region (id, page_id, region_id, region_num) values (-39300, -39300, -39300, 1), (-39301, -39301, -39301, 1)" > /dev/null

as_developer() { _COOKIE_JAR="${IDE_COOKIES}"; }
as_visitor() { _COOKIE_JAR="${APP_COOKIES}"; }
app_access() { # <PUBLIC|LOGIN>
  http_post_form_body "/run/-20000/-32000" "__SUMMIT_FORM_ID__=form--32000" "applicationId=${2:-${APP}}" "access_code=$1" "Update=Update"
}
user() { # <button> <id> <name> <password> <roles> <active>
  http_post_form_body "/run/-20000/-32100" "__SUMMIT_FORM_ID__=form--32100" "id=$2" "applicationId=${APP}" "username=$3" "password=$4" "roles=$5" "active=$6" "$1=$1"
}
page_access() { # <id> <access> <role>
  http_post_form_body "/run/-20000/-32200" "__SUMMIT_FORM_ID__=form--32200" "id=$1" "applicationId=${APP}" "access_code=$2" "access_role=$3" "Update=Update"
}
log_in() { # <name> <password>
  http_get "/app-login/${APP}"
  http_post_form "/app-login/${APP}" "username=$1" "password=$2"
}
id_of() { sql "select id from application_user where application_id = ${APP} and username = '$1'"; }

echo "Require a login"
http_get "/run/-20000/-21100?pageParams=id:${APP}"
assert_contains "the application form leads to the page" "/run/-20000/-32000?applicationId="
http_get "/run/-20000/-32000?applicationId=${APP}"
assert_http_ok "GET Users and access"
assert_contains "public by default" 'selected="selected" value="PUBLIC"'
assert_contains "a button opens the application" 'name="Open the application"'
assert_contains "at its first page" "value=\"../${APP}/-39300\""
http_get "/run/${APP}/-39300"
assert_http_ok "the application is public"
assert_not_contains "and does not offer a login" "Log in"
app_access LOGIN
http_get "/run/-20000/-32000?applicationId=${APP}"
assert_contains "success message" "Access updated."
assert_contains "says that users are missing" "Nobody can log in yet"
assert_contains "and that developers need one" "Developers need one as well."
app_access LOGIN -20000
assert_contains "not for the IDE itself" "Set summit.ide.access to protect it."
assert_sql "which did not change" "PUBLIC" "select access_code from application where id = -20000"
app_access OTHER
assert_contains "unknown setting refused" "Choose who can open the application."

echo "Users"
http_get "/run/-20000/-32100?pageParams=id:0,applicationId:${APP}"
assert_http_ok "GET form"
assert_contains "password input" 'type="password" name="password"'
assert_contains "what it has to be" "Required. At least 8 characters."
assert_contains "what another name means" "rows of your tables that hold the old name keep it"
assert_contains "Save shown" 'name="Save"'
user Save 0 "" "" "" Y
assert_contains "name required" "User Name is required."
assert_contains "password required" "Password is required."
user Save 0 ann short "" Y
assert_contains "password too short" "Password must have at least 8 characters."
assert_not_contains "it is not shown again" '"short"'
user Save 0 " Ann " "zz-secret-1" "staff, Staff , desk," Y
http_get "/run/-20000/-32000?applicationId=${APP}"
assert_contains "success message" "User created."
ANN="$(id_of Ann)"
assert_sql "stored as a bcrypt hash" "t" "select password_hash like '{bcrypt}\$2%' from application_user where id = ${ANN}"
assert_sql "roles, once each" "desk,staff" "select string_agg(lower(role_name), ',' order by lower(role_name)) from application_user_role where user_id = ${ANN}"
user Save 0 ANN "zz-secret-2" "" Y
assert_contains "names are unique whatever their case" "This application already has a user ANN."
user Save 0 "bob" "zz-secret-2" "" Y
http_get "/run/-20000/-32000?applicationId=${APP}" # consumes the success message
BOB="$(id_of bob)"
http_get_region_json -32010 "applicationId:${APP}"
assert_json "report" '[.body[].cells | map(.value) | .[1] + ":" + .[3]] | join(" ")' "Ann:Yes bob:Yes"
assert_not_contains "without the hashes" "bcrypt"
http_get "/run/-20000/-32100?id=${ANN}"
assert_contains "form has the name" 'value="Ann"'
assert_contains "the password may be left blank" "Leave it blank to keep the current password."
assert_not_contains "no hash in the form" "bcrypt"

echo "The application"
as_visitor
http_get "/run/${APP}/-39300?x=1"
assert_eq "needs a login" "302" "${RESPONSE_CODE}"
http_get "/api/filter/json/-39300"
assert_eq "its reports too" "401" "${RESPONSE_CODE}"
http_get "/app-login/${APP}"
assert_contains "the login page has the application's name" "ZZ Desk"
log_in Ann wrong-password
assert_eq "wrong password" "${SUMMIT_URL}/app-login/${APP}?error" "${REDIRECT_URL}"
http_get "/app-login/${APP}?error"
assert_contains "message" "The username or password is wrong."
log_in ann zz-secret-1
assert_eq "login leads to the requested page" "${SUMMIT_URL}/run/${APP}/-39300?x=1" "${REDIRECT_URL}"
http_get "/run/${APP}/-39300"
assert_http_ok "page shown"
assert_contains "with the user" '<span class="summit-user">Ann</span>'
http_get "/api/filter/json/-39300?APP_USER=mallory&pageParams=APP_USER:mallory"
assert_json ":APP_USER is the user, whatever the request says" '.body[0].cells[1].value' "Ann"

echo "Roles"
as_developer
page_access -39301 ROLE ""
assert_contains "role required" "Enter the role that users need"
page_access -39301 LOGIN staff
assert_contains "role without effect refused" "A role only counts for"
page_access -39301 ROLE staff
http_get "/run/-20000/-32000?applicationId=${APP}"
assert_contains "success message" "Access to the page updated."
http_get "/run/-20000/-32200?id=-39301"
assert_contains "form shows the setting" 'selected="selected" value="ROLE"'
assert_contains "and the role" 'value="staff"'
http_get_region_json -32020 "applicationId:${APP}"
assert_json "report" '[.body[].cells | map(.value) | .[2:4] | join(": ")] | join("; ")' "ZZ Mine: As the application: Any user; ZZ Staff: Users with the role staff"
as_visitor
http_get "/run/${APP}/-39301"
assert_http_ok "a user with the role"
http_post_form "/app-logout/${APP}"
assert_eq "log out" "${SUMMIT_URL}/app-login/${APP}?logout" "${REDIRECT_URL}"
http_get "/run/${APP}/-39300"
assert_eq "logged out" "302" "${RESPONSE_CODE}"
log_in bob zz-secret-2
http_get "/run/${APP}/-39300"
assert_not_contains "the menu of another user lacks the page" "ZZ Staff"
http_get "/run/${APP}/-39301"
assert_eq "which is refused" "403" "${RESPONSE_CODE}"
http_get "/api/filter/json/-39301"
assert_eq "and its report" "403" "${RESPONSE_CODE}"
http_get "/api/filter/csv/-39301"
assert_eq "also as a file" "403" "${RESPONSE_CODE}"

echo "Sharing"
sql "insert into page_region (id, page_id, region_id, region_num) values (-39302, -39300, -39301, 2)" > /dev/null
as_developer
http_get_region_json -32020 "applicationId:${APP}"
assert_json "the report warns about a shared region" '.body[0].cells[4].value' "ZZ Staff (Users with the role staff)"
as_visitor
http_get "/run/${APP}/-39300"
assert_eq "the other page needs the role as well" "403" "${RESPONSE_CODE}"
sql "delete from page_region where id = -39302" > /dev/null
http_get "/run/${APP}/-39300"
assert_http_ok "without it"

echo "Change a user"
as_developer
user Update "${BOB}" bob "" "staff" Y
as_visitor
http_get "/run/${APP}/-39301"
assert_http_ok "a new role counts at once, and the login remains"
as_developer
user Update "${BOB}" bob "zz-secret-3" "staff" Y
as_visitor
http_get "/run/${APP}/-39300"
assert_eq "a new password ends the login" "302" "${RESPONSE_CODE}"
log_in bob zz-secret-3
http_get "/run/${APP}/-39300"
assert_http_ok "until the next one"
as_developer
user Update "${BOB}" bob "" "staff" N
as_visitor
http_get "/run/${APP}/-39300"
assert_eq "a user who may not log in is out" "302" "${RESPONSE_CODE}"
log_in bob zz-secret-3
assert_eq "and stays out" "${SUMMIT_URL}/app-login/${APP}?error" "${REDIRECT_URL}"
as_developer
user Delete "${BOB}" bob "" "" N
assert_sql "deleted with the roles" "0" "select count(*) from application_user u full join application_user_role r on r.user_id = u.id where coalesce(u.id, r.user_id) = ${BOB}"
user Update "${BOB}" bob "" "" Y
assert_contains "no longer there" "This user no longer exists."

echo "SQL check of the IDE"
assert_sql ":APP_USER is known on every page" "" "select summit_ide_assert_binds(-39300, 'SQL', 'select :APP_USER')"
assert_sql "and is text" "" "select summit_ide_sql_error('select 1 where :APP_USER is null or upper(:APP_USER) = ''X''', 'dml_selcel', '{}', '{}')"

verify_summary
