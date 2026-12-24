# Summit — developer context

Summit is a FLOSS metadata-driven rapid application development tool modelled on
Oracle APEX: web applications (pages, reports, forms, processing) are defined as
rows in database tables, not code. Spring Boot 3.3.x / Java 17 / Maven / Lombok /
MapStruct. PostgreSQL is the primary database (Oracle aspirational).
Base package: `org.awiki.kamikaze.summit`.

Companion docs:
- `doc/getting-started.md` — tutorial for the IDE. `testing/browser/b_091_getting_started.js` follows it step by
  step, so an IDE label, button or flow that it uses changes in both.
- `doc/metadata-authoring-guide.md` — cookbook for building pages/reports/forms
  in metadata SQL (patterns + gotcha checklist; READ THIS before writing page SQL).
- `doc/ide-expansion-log.md` — decisions behind the 2026-12-24 IDE work, and what is not done yet.
- `doc/ide-plan.md` — plan + progress for the in-progress "IDE" builder app, and
  the full list of metadata-authoring gotchas.
- `doc/claude-prompt.txt` — self-contained project context blurb for pasting
  into an LLM that can't read this repo.
- `.junie/guidelines.md` — build/test conventions, default template IDs, ID ranges.
- `notes.txt` — historical TODOs. Partially stale (e.g. PAGE_PROCESSING
  conditionals ARE implemented and verified).

## Build / run / verify

```bash
./run-ide.bash [--container] [--upgrade]  # clone → running IDE: database if missing, build if stale, run
mvn clean package                    # build; NOTE: tests hit the REAL local postgres (not H2) — apply DDL deltas first or SummitApplicationTests fails
java -jar target/summit-sb-*.jar     # run; expects postgres summit/summit_dev@localhost:5432/summit
./testing/verify/run-verify.bash [name...]    # end-to-end suite (needs running app + DB)
./testing/browser/run-browser.bash [name...]  # JS behaviour via Playwright (same; skipped without node/playwright)
```

- Config defaults (DB connection, `summit.*`) are in `src/main/resources/application.properties`, so the jar
  runs from any directory; an `application.yaml` in the working directory overrides them (the one in the repo
  root is an example). `summit.home-path`: where `GET /` goes; `summit.ide.access` and
  `summit.show-error-details`: see Security state.
- Database: `src/main/resources/sql/postgres/create.bash` — `install` (new database: `ddl.sql`,
  session tables, `setup-codetables.sql`, `setup-backend.sql` (templates), IDE, demo data),
  `upgrade` (existing one: dated deltas, then the IDE), `reload` (IDE only). `--help` lists the
  settings (`SUMMIT_DB_*`, `SUMMIT_ADMIN_PASSWORD`). `compose.yaml` runs PostgreSQL in a container.
- Files are picked up by name, there is no list to maintain: deltas are `ddl-<topic>-YYYYMMDD.sql`
  (run in date order), IDE files `summitdev/summitdev-YYYYMMDD*.sql` (run in name order).
  Each file runs in one transaction; its own START TRANSACTION/COMMIT lines are ignored.
- SUMMIT_SQL_FILE (made by create.bash only, not in ddl.sql) records the files a database has, with
  checksums. `upgrade` runs the first delta that is new or changed and all later ones; `status` says
  `behind` if a delta or IDE file is not recorded, and run-ide.bash then wants `--upgrade`. After
  loading IDE files with psql by hand, `create.bash reload` records them.
- A schema, code table or template change goes into the install file AND a re-runnable delta.
  Upgrading a fresh database must change nothing (t_120 compares dumps).
- All summitdev SQL files are re-runnable (delete-their-own-rows-then-insert).
- An upgrade does not load new demo pages. Before running `testing/verify` on an upgraded database, load `test_form_dml.sql` (re-runnable), or
  t_133, t_142, t_150, t_151 and t_220 fail.
- Reload a metadata file into the running DB: `PGPASSWORD=summit_dev psql -h localhost -U summit -d summit -v ON_ERROR_STOP=1 -q -f <file.sql>`.
- Restart dance: `pkill -f "summit-sb-.*jar"` (exit 144 is normal), wait for
  8080 to free, then start the new jar — if the old JVM still holds 8080 the
  new one dies at startup and requests silently hit the OLD jar.
- The verification harness (`testing/verify/verify-lib.bash`) asserts on rendered
  HTML, the report JSON API, and DB state, and handles the CSRF cookie/token dance
  for POSTs. Every IDE page gets a `t_*.bash` script. Env overrides: SUMMIT_URL,
  SUMMIT_DB_HOST/PORT/USER/NAME/PASSWORD.
- Verify-script gotcha: Spring consumes only ONE FlashMap per request, and flash
  maps match on target path AND query params — GET each POST's redirect target
  before the next POST, or a stale same-target flash shadows the next one (bit
  t_040; flashes for different `?id=` targets don't collide, see t_070).
- Browser checks (`testing/browser/b_*.js`, helpers and usage in `lib.js`) fail on any page error,
  console error or failed request as well as on their own assertions. Use them for what curl
  cannot see: report tables, search, pagination, row links, field round trips, layout. A new kind of page
  belongs in the PAGES list of `b_050_page_shell.js` (phone width).

## Data model (metadata tables)

APPLICATION → APPLICATION_PAGE → PAGE → PAGE_REGION → REGION → REGION_FIELD → FIELD,
with SOURCE (SQL/static text, linked via REGION_SOURCE / FIELD_SOURCE /
PAGE_PROCESSING_SOURCE), TEMPLATE (HTML with `##__VAR__##` substitution variables,
hierarchical via parent_id), LABEL + FIELD_LABEL, PAGE_PROCESSING (+_SOURCE,
+_SOURCE_SELECT, +_CONDITIONAL, and a SUCCESS_MESSAGE column since 2026-07-11),
CONDITIONAL, FIELD_CONDITIONAL, VALIDATION + VALIDATION_CONDITIONAL (since
2026-07-11), NAVIGATION_ENTRY and PAGE_BREADCRUMB (since 2026-12-24, see the authoring guide §6),
APPLICATION_USER + APPLICATION_USER_ROLE (since 2026-12-24, see Security state),
and CODE_* lookup tables. Sequences exist for
application/page/region/field (+ spare_seq), for the link/child tables (source,
application_page, page_region, region_field, ... — added 2026-07-02), and for
the validation tables.

Styles: `static/styles/` (tokens in theme.css, imported by main/form/table.css).
Navigation and breadcrumb rows go with their page through a deferred trigger, not a foreign
key, so reloading a page file (delete + insert in one transaction) keeps them.

Conventions (`.junie/guidelines.md`): hand-authored metadata IDs live in
-40000..-20000 (IDE app itself is -20000; its pages use blocks: -21000 list,
-21100 app form, -20002 pages report, -20102 page-form stub). Default templates:
page -100, report region -200, form region -103, hidden field -60, text -61,
number -62, dropdown -63, textarea -64, date and other items -65..-74, submit button -80, JS button -81, submit with confirmation -83, new password -32000, label -1000,
report row-link -50.

## Request flow

- `GET /run/{applicationId}/{pageId}` → `PageRenderController.view()` →
  `PageRenderingServiceImpl.renderPageToString`: maps ApplicationPage→PageDto
  (MapStruct `PageMapper` + CycleAvoidingMappingContext), runs RENDER_PG1 page
  processing (populates fields via `dml_selrow` + PAGE_PROCESSING_SOURCE_SELECT
  column-index→field-name mapping), processes region/field sources, then
  formatters build the HTML. Page parameters arrive as `?pageParams=key:value,key2:v2`
  **and** (since 2026-07-02) as plain query parameters (pageParams wins on
  duplicates) — the latter so post-submit redirects render.
- A request holds ONE connection at a time (`spring.jpa.open-in-view=false`), otherwise as many requests as the
  pool has connections block each other. So metadata is loaded and mapped in a short read-only transaction
  (`loadPage`), and there is no lazy loading after it. Region/field SQL runs outside any transaction, as Postgres
  refuses everything after the first failure in one. Only POST1 processings + branches share a transaction.
- Rendering a report region runs its source without rows (`buildColumnsQuery`), which shows mistakes in it; the
  rows come from the filter API. That also asks for the columns first, every time: a table can change.
- Report regions render their table CLIENT-side: the page embeds JS that calls
  `GET/POST /api/filter/json/{regionId}` (`PageRestController`) and mustache-renders
  the JSON into `#mustacheReportRegion-<regionId>`. Search, sort and pages are a query
  around the report's own (`SQLReportQueryBuilderServiceImpl`); the JSON has `columnInfo`
  (type, sortable, hidden) next to header and body. `GET /api/filter/csv/{regionId}` streams
  the same rows as a file. The search form sends `_ignoreCase=true`; without it the API
  compares as is. State is kept in `history.state`. See section 4 of the authoring guide.
- `POST /run/{applicationId}/{pageId}` → `processPageOnSubmit` (returns a
  `PageSubmitResult`): the submitted button name (validated against the
  region's buttons via `__SUMMIT_FORM_ID__`) becomes the reserved `:REQUEST`
  bind; page VALIDATIONs run next (since 2026-07-11, each gated by
  VALIDATION_CONDITIONAL; NOT_NULL checks the submitted param, source-backed
  types go through ConditionalEvaluatorService) — any failure skips all
  processing and the controller re-renders the page inline (HTTP 200) with the
  submitted values preserved and the errors in the page template's
  `##__NOTIFICATION__##` div; otherwise POST1 processings run in
  processing_num order, each gated by PAGE_PROCESSING_CONDITIONAL, and each
  passing processing's SUCCESS_MESSAGE is collected and flashed across the
  redirect (flash attribute `summitSuccessMessages`, rendered into
  `##__NOTIFICATION__##` by the next GET, consumed once); values a POST1
  processing selects into PAGE_PROCESSING_SOURCE_SELECT rows are written back
  into the parameter map replacing same-named submitted params (since
  2026-07-12, APEX "returning into item" — a dml_selcel Save CTE ending in
  `select id from <insert-cte>` feeds the generated id into :id); then
  redirect back to the same page with the form data as query params — unless
  a BRANCH1 processing fires (since 2026-07-11): branches evaluate after
  POST1 in processing_num order, gated by PAGE_PROCESSING_CONDITIONAL, first
  passing branch wins; a 'static' source is a URL template with URL-encoded
  :param substitution from the (post-write-back) submitted form, a
  'dml_selcel' source is a query returning the target URL. The IDE forms
  branch to the new row's edit page (`?id=:id`) on Save, and back to their
  report page on Update/Delete.

- Errors: unknown application/page → 404 page; anything unexpected during a render → `templates/error.mustache`
  naming application, page, metadata at fault (`PageItemException`), cause and SQL. A region that fails (fields,
  source or conditionals) is replaced by an inline error, the rest of the page renders. The filter API answers
  errors as JSON (`message`, `location`, `source`) with a 4xx/5xx status. `ErrorDescriber` decides what is shown.
- A non-numeric value for a NUMBER field is refused: an error in the form on submit, HTTP 400 in a URL or API call.
- A submit's POST1 processings and branches share one transaction. On any error it is rolled back and the page
  re-renders (HTTP 200) with the submitted values and the error in the notification area. The message of a
  PL/pgSQL `RAISE EXCEPTION` is shown as is, so functions can use it to talk to the user.
- `DevToolbar` adds a bar with links to the IDE to the pages of applications (before `</body>`; also on error pages) and an
  "Edit this ..." link to errors, for those who may use the IDE (`IdeAccess.isDeveloper`), unless `summit.dev-toolbar=false`.
- Rendering maps only the page itself: the mappers do not follow references to the application, or to other
  pages/regions sharing a region, field or source (`PageDto.applicationPages` etc. are empty).

## Copy, export, import, delete (since 2026-12-24)

PL/pgSQL functions in `summitdev-20261224-ide-p9-lifecycle.sql` (IDE pages -29000..-29600,
usage in the authoring guide §7.1). All work on the model in `summit_ide_metadata_tables()`:
which table belongs to which, and what its `*_id` columns mean. **Describe every new metadata
table or reference column there**, or copies and exports miss it (`t_140` checks). A copy is an
export plus an import, so both have the same coverage. Every delete in the IDE goes through
`summit_ide_run_delete`: a page, region or field that is used in several places is only taken out of the one
it was opened from, so links to these forms pass `applicationId`, `pageId` or `regionId`. Tables that are not exported on purpose
(codes, sessions, `summit_sql_file`, drafts of tables) are listed in `t_140`.

## Processor / formatter dispatch

- SOURCE_TYPE_CODE → processor (`ProxySourceProcessorServiceImpl`, keyed by
  "responsibilities"): `static` StaticTextProcessor; `dml_select`/`dml_selrow`
  SQLQuerySourceProcessor; `dml_selcel` SqlDMLCellProcessor; `dml_modify`
  SqlDML batch processors; `dml_report` SQLQueryReportRegionSourceProcessor;
  `ddl_exec` DDL processors.
- `dml_modify` executes via `jdbc.update()` and CANNOT return values; to capture
  RETURNING output (e.g. a generated id), run the data-modifying CTE as
  `dml_selcel` with a final `SELECT` — Postgres executes every data-modifying
  CTE exactly once even if the final SELECT doesn't reference it.
- DTO class canonical name → formatter (`ProxyFormatterService`):
  `GenericFormatterServiceImpl` handles Page/Region/Label/DropDownOption/result
  tables; `FieldFormatterServiceImpl` handles fields. Templates come from each
  row's template_id; template.class_name records which DTO class it is for.
- Conditionals (`ConditionalEvaluatorServiceImpl`): source_type `dml_selcel`
  (single value) or `dml_selrow` (row count). Types: `TEXT_TRUE` (result equals
  'true'), `EXISTS`, `NOTEXISTS` (of any number of rows). Field conditionals evaluate with FIELD binds;
  page-processing conditionals evaluate with parameter-map binds (see below).
- Internal replacement variables in templates: `##__DATA__##` (child content),
  `##__REGION-ID__##`, `##__PAGE-ID__##`, `##__ID__##`, `##__NAME__##`,
  `##__CONTEXTPATH__##`, `##__APIPATH__##` (globals from application.properties),
  `##__CSRF__##` (hidden input via CsrfTokenProvider), and the page shell set by
  `NavigationServiceImpl`/`PageDto`/`RegionDto` (page, region and application name,
  navigation, breadcrumb; already escaped). See
  `doc/InternalReplacementVariables.txt`.

## Data vs. authored content

- Field values from request parameters or page processing are DATA: the formatter
  HTML-escapes them and does not substitute `##__VAR__##` inside them. Field sources and
  default sources are authored metadata if static: substituted, and escaped only as the value of an
  input. The result of a query is data.
- `InputValue` fits a value to its input type: what a date, date-time or number input cannot hold is shown in a
  text input, because a browser would blank it, change it or refuse to submit it. A list gets an extra option
  for an unknown value. `ValueComparison`: `t` is the option `true`, and `1.00` is `1`.
- Only the first value of a parameter counts: a hidden companion of a checkbox or radio group goes after it.
- A failed validation marks the field named by VALIDATION.FIELD_NAME (`##__FIELD-ERROR__##`, `aria-invalid`).
- Request parameters never override buttons (-80..-89) or row links (-50).
- On POST only the body counts; query-string values are dropped. The no-branch
  redirect carries the form data without the CSRF token, form id and button.

## Bind variable rules (CRITICAL — wrong choice = runtime 500)

- Report, text and chart region sources and FIELD conditional sources get binds from the region's
  FIELDS, typed by field_type_code: NUMBER → BigDecimal/NUMERIC, else VARCHAR;
  unpopulated field → SQL NULL of the same type. Compare numeric columns directly: `col = :bind`.
- On a page that has a region with a condition, a submit without exactly one `__SUMMIT_FORM_ID__` of a form region
  of the page is refused (`getSubmittedForm`).
- REGION conditionals get the request parameters (submitted form on a submit), ALWAYS VARCHAR, missing →
  NULL; never fields or RENDER_PG1 values. To protect data, a condition has to use :APP_USER. Evaluate them only through `RegionConditionService`, before anything
  of the region runs: whatever serves data of a region (page, `/api/filter`, CSV, submit) must ask it first.
- Page-processing sources (dml_selrow/dml_modify) and PAGE_PROCESSING conditionals
  get binds from the parameter map / submitted form — ALWAYS VARCHAR. Compare
  numeric columns with `CAST(col as VARCHAR) = :bind`; numeric DML values need
  `CAST(NULLIF(:bind, '') as NUMERIC)`, or a blank input fails.
- A page parameter that was not passed binds as NULL in render processing (blank form),
  but fails a submit ("No value supplied for the SQL parameter"). "Create" links pass
  `pageParams=id:0` (id 0 never exists → blank form, NOTEXISTS → Save).
- Field sources, default sources and dropdown options (since 2026-12-24): binds come from the
  request parameters, else the values RENDER_PG1 selected, ALWAYS VARCHAR; unknown → NULL.
- `BindVarServiceImpl` finds binds with a tokenizer: `:x` in literals, comments and `::casts` is not a
  bind. `summit_ide_sql_tokens` (p8-1) must agree with it.
- Empty inputs submit `''`: use `CAST(NULLIF(:x, '') as DATE)`.
- An empty pageParams value (`id:`) is an empty string; a blank NUMBER field binds as
  SQL NULL. Create links should still pass `id:0`, see above.
- `:APP_USER` is reserved in every source, whatever its case: the logged-in user's name as VARCHAR, or NULL.
  A field or request parameter of that name is ignored. Use it in the SQL itself: a field filled from it can be
  overridden by a parameter.
- Fields are only visible as binds to sources in the SAME region — duplicate
  hidden fields into every region that needs them.

## Metadata authoring gotchas

- `field_source.flag_default_value = 'Y'` requires the field's
  `default_source_type_code` to be set (usually 'static'), or rendering fails
  with "No service found for sourceType=null".
- CODE_FIELD_TYPE has no BUTTON — buttons use field_type_code 'SUBMIT'; button
  behaviour comes from the template id range -80..-89 (FieldService.BUTTONS_PREDICATE).
- Report row-linking: a column of the report source must be aliased plain lowercase
  `_id` (not shown, `ReportColumn.HIDDEN_KEY`) or `id` (shown); a template -50 field renders `region-<regionId>-sprt-link`
  whose value is the URL prefix the JS appends the row id to.
- Report region fields must render OUTSIDE `#mustacheReportRegion-<id>` (the JS
  replaces that div's contents). Templates -200/-102 render `##__DATA__##` into a
  sibling `regionFields-<id>` div — keep that structure in new report templates.
- Forms MUST contain a submit-type field whose name matches the intended
  :REQUEST action, or the POST is ignored (`determineSubmittedButton`).
- Region types: Report, Form (its region source is ignored), Text (`REGION.CONTENT` with `{{column}}`s, -120), Chart
  (`REGION.CHART_TYPE`, -121), both by `RegionContentService`; `PAGE_REGION.WIDTH` puts them next to each other (guide §4.1-4.4).
- Report templates: every element id must end in `##__REGION-ID__##` (several reports share a page); the script
  is just a call to `Summit.Report.initialiseRegion`. Rows are only clickable if the region has a -50 field and
  the report an `id` column; those get the class `row-link`.

## Security state

Applications are public unless APPLICATION.ACCESS_CODE is `LOGIN` or APPLICATION_PAGE.ACCESS_CODE (null = as the
application) is `LOGIN` or `ROLE`. Users are per application (APPLICATION_USER, APPLICATION_USER_ROLE). This login is
unrelated to the one of the IDE: it is not a Spring Security authentication, and a logged-in developer has to log in to a
protected application like everyone else.
- `AppAccessInterceptor` checks every request, by the path variables of the controller mapping: `{regionId}`, or
  `{applicationId}` and `{pageId}`. **Use those names in new mappings**; one below `/run` or `/api/filter` without them is refused.
- `AppAccess` has the rules. What is served counts, not the URL: a page is subject to its setting in every application
  it is in and to that of pages that share a region with it, a region to that of all its pages. What two applications protect,
  nobody can open. Region data that is on no page of an application is a 404. `summit_ide_page_access` (p12) shows the
  same to the developer.
- `AppLogins`: `/app-login/{applicationId}`, `/app-logout/{applicationId}`. The session keeps the user id and a digest of the password
  hash per application; user, roles and active flag are read again for each request. `LoginThrottle` is in memory;
  `KnownBrowser` is the cookie that gives a browser with an earlier login attempts of its own.
- Copy and export (p9) must not open anything: `summit_ide_needed_access` there and `summit_ide_page_access` have to agree with `AppAccess`.
  Users are never copied or exported. `summit_ide_delete_opens` says what a delete opens to more people; it has the same rules once more.
- Passwords (-71 and -32000) are blank for branches and left out of redirects: both make URLs.
- `NewPasswordFields`: the submitted value of a field with template -32000 is replaced by its bcrypt hash before any
  validation or SQL sees it, and removed afterwards. A check constraint refuses anything else in PASSWORD_HASH.
- `AppUser.currentName()` is `:APP_USER`. All binds must go through `BindVarService` for it to be reserved.

`summit.ide.access` (`IdeAccess`, `WebSecurityConfig`) decides who may use the IDE, i.e. see and change metadata and
run any SQL as the database user:
- `open` (default, for local development): anyone. Logs a WARN unless `server.address` is a loopback address.
- `login`: needs `summit.ide.username` (default `developer`) and `summit.ide.password` (`{bcrypt}...` or plain with at
  least 12 characters, no default). One shared login. Changing the credentials ends existing logins, a restart does not (sessions are in the
  database). `server.servlet.session.timeout` (default 30 minutes without a request) sets when it expires.
- `disabled`: the IDE is answered with 404.
- Any other value stops the start-up, and so does any setting that looks like `summit.ide` but has another name
  (`IdeConfigurationCheck`; Spring Boot ignores misspelled environment variables). Throw `IdeConfigurationException` for
  such errors: Spring Boot's own exceptions print the value, which may be the password.
- `spring.mvc.servlet.path` is not supported.

`IdeRequestMatcher` decides what belongs to the IDE by looking at the page or region that is served: the pages of
applications -20000, -10000 and -1, also when requested through another application; pages and report data with a region
that is on such a page (so never put an IDE region on a public page); and all of `/edit/**` and `/api/field/**`. **A new
controller mapping is public unless you add it there**; `IdeLoginTest.everyMappingIsDecidedOn` fails until you decide.
Without a login, pages redirect to `/login`, `/api/**` answers 401 with a JSON message, and a submit answers 401 with a
page that keeps the entered values and can submit them again. Verify scripts expect `open`; t_160 starts a server of its own.

`summit.show-error-details` shows SQL, table names and database messages. If it is not set, those who may use the IDE see
them: everyone with `open`, otherwise only logged-in developers.

CSRF is real: CookieCsrfTokenRepository(httpOnly=false), token inlined
into forms via `##__CSRF__##` (`summit.csrf-key-name` in application.properties).
Rendering must reuse the request's token, never generate one: a new token replaces the
cookie and breaks forms that are already open. Logging in keeps the token for the same reason.
Session storage is spring-session-jdbc (its tables are in
`sql/postgres/ddl-session-table-*.sql`; create.bash loads them). POST to /api/filter/json without a
token is rejected 403 (verified) — but report search/pagination still work
because `Summit.Report.doRequest` uses `$.ajax` with the default GET method,
even though the search form says method="post".

## Current work state (2026-07-02, branch feature/test_ai_assist)

CSRF substitution work is merged into this branch's history. The active effort is
the **Summit IDE** (app -20000) — see `doc/ide-plan.md` for the build order.
Done + verified: applications list (-21000, t_020), application create/edit form
(-21100, t_040), pages-in-application report (-20002, t_030), page create/edit
form (-20102, t_050 — Save INSERTs PAGE + APPLICATION_PAGE via one Postgres
data-modifying CTE), regions-on-page report (-23000) +
region create/edit form (-23100, t_060 — 4-table Save CTE: REGION + PAGE_REGION
+ SOURCE + REGION_SOURCE; SQL source edited in new textarea template -64),
fields-on-region report (-24000) + field create/edit form (-24100, t_070 —
optional default source via a 'none' sentinel dropdown option +
`NULLIF(:bind, 'none')`, conditional SOURCE/FIELD_SOURCE insert inside the
CTE), plus t_010 locking in conditional-processing behaviour. Navigation:
applications list rows → app form (`pageParams=id:<id>`), Create → app form
(`id:0`), app form's Pages button → pages report, pages report rows → page
form (`id:<pageId>`; child forms derive parent ids from the row id), page
form's Regions button → regions report → region form, region form's Fields
button → fields report → field form. The full APPLICATION → PAGE → REGION →
FIELD chain is maintainable from the IDE.

Enabling changes landed with page 4: link/child-table sequences
(`ddl-link-table-sequences-20260702.sql`, mirrored in ddl.sql) and a
`FieldMapper` @ObjectFactory so DROPDOWN fields map to `DropDownFieldDto` —
dropdowns had never worked on the render path before this (dispatch is by DTO
class; plain FieldDto fell into SimpleFieldProcessor which can't run
`dml_select`). Dropdown recipe + CTE/bind-scraper notes: `doc/ide-plan.md`.

**2026-07-11**: post-POST branching implemented (BRANCH1, see Request flow
above). Delete actions added to all four forms — bottom-up only
(Delete button hidden while children exist via field conditionals; field
deletes cascade the field's own child rows in one CTE). Validations +
success/error messages implemented, APEX-3.2 style (see Request flow above and
the CLOSED entry in `doc/ide-plan.md`): VALIDATION / VALIDATION_CONDITIONAL /
CODE_VALIDATION_TYPE tables + PAGE_PROCESSING.SUCCESS_MESSAGE
(`ddl-validations-20260711.sql`, mirrored in ddl.sql/setup-codetables.sql),
`ValidationService`, `PageSubmitResult`, `##__NOTIFICATION__##` in page
template -100 (summit-error/summit-success styles in main.css), NOT_NULL
validations gated to Save/Update + success messages on all four IDE forms,
and a `BindVarMapper` fix so a blank NUMBER field binds as SQL NULL instead
of crashing. All verified (t_040–t_070; suite green).

**2026-07-12**: generated-id write-back implemented (APEX "returning into
item", see Request flow above and the CLOSED entry in `doc/ide-plan.md`):
POST1 source_select results replace same-named parameter-map entries before
branches run; the four IDE Save sources became dml_selcel data-modifying CTEs
ending in `select id from <insert-cte>` with a source_select row mapping the
id onto :id, and each form gained a Save-gated branch to its own page with
`?id=:id` (the old report-page branch is re-gated to Update/Delete). Save now
lands on the new row's edit page with the 'created' flash. All verified
(t_040–t_070; suite green). Next agreed scope: none yet — candidates are the
deferred items:
Oracle pagination ordering; `dto/edit` + `PageEditController` are an older
abandoned approach (`Old*` services too) — ignore them.

**2026-12-24**: pages from a table (`summitdev-20261224-ide-p7-wizard.sql`, block
-26000..-26299): quick start (-26200, application from just a name), wizard (-26000,
table → report and/or form), result page (-26100). The generator is PL/pgSQL
(`summit_ide_*` functions, entry point `summit_ide_generate_pages`); see the
shortcut section in `doc/metadata-authoring-guide.md` for its decisions. Generated
pages use the helpers `summit_clean_input`, `summit_valid_input` and
`summit_unchanged`, so their databases need those functions. New Summit metadata tables must be added to the exclusion list
in `summit_ide_tables()`, or the wizard offers them. Verified by t_110-t_112.
Line breaks in submitted values are normalised to LF, and textarea template -64 starts
with a line break of its own (`ddl-textarea-template-20261224.sql`).

**2026-12-24**: IDE pages for what a page does (`summitdev-20261224-ide-p8-*.sql`, ids -28000..-28499,
t_130–t_133): page overview (-28000, target of the pages report), processing form (-28100), validation
form (-28200), navigation report and form (-28300, -28400). The field form also maintains label, dropdown
options and display condition. The forms call PL/pgSQL functions `summit_ide_*`; `p8-1-functions.sql` has
the shared ones. `summit_ide_sql_error` checks SQL by creating a function with it that is rolled back, so
it is never executed; never replace that by EXPLAIN or PREPARE with the text concatenated. `Save without
checking` skips the check. A SOURCE, CONDITIONAL or LABEL that others use too is copied, not changed.
The IDE forms must write only what was edited: an unedited Update leaves every metadata row as it is, with
its id (t_133 submits all forms of all applications). So a dropdown always lists the current value too, and
save functions compare with what the form showed (`summit_ide_same`).

**2026-12-24**: all fields of a region as lines of text (-36000, `summitdev-20261224-ide-p15-field-list.sql`,
block -36000..-36199): order, labels, types and new fields at once (t_230). Fields that the user can fill in
filter their report (b_110). `/run/<applicationId>` only redirects: to the first page of the
navigation that the user can open, or to the login of a protected application. After a submit
without a branch, values that the page loads differently after the processing than before it are loaded again instead of
shown as submitted (t_231). A blank text field binds as NULL in the source of a report,
text or chart region, elsewhere as `''`.

**2026-12-24**: creating tables (`summitdev-20261224-ide-p11-tables.sql`, block -31000..-31399): list
(-31200), one table and adding a column (-31300), create from a description (-31000) or from spreadsheet
data (-31100); all lead to the wizard. `summit_ide_parse_columns` reads the column format into a fixed set of
types; nothing typed reaches SQL without `quote_ident`/`quote_literal`. A draft is kept in `summit_ide_draft`
and `summit_ide_draft_row` (created by that file) between review and creation, and only the reviewed
statement is run. There is deliberately no way to drop a table. Verified by t_180-t_182 and b_070.
