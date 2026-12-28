# IDE expansion: decisions log (2026-12-24)

- Work starts from `feature/test_ai_assist`, which already contains #32. Each topic has its own `claude/ide-*` branch, because #31 still tracks
  `claude/clever-maxwell-5mr33l`. PRs form a linear stack so each diff stays small; merge from the bottom up. No PR was merged on your behalf.
- Heavier IDE logic is written as PL/pgSQL functions called from metadata sources. This keeps the IDE self-hosted (as APEX is with PL/SQL),
  and one function call is one transaction. The IDE is already Postgres-only because of its data-modifying CTEs; Oracle needs its own port.
- Failed submits (validation or database error) return HTTP 200 with the form re-rendered, values kept, nothing saved. All POST1 processing and branches of one submit run in one transaction.
- Error details (failing region/processing, SQL, database message) are shown by default because Summit is a development tool: `summit.show-error-details=false` hides them.
- Reports show 15 rows by default (was "All").
- Database setup never drops an existing database without an explicit flag.
- Navigation is metadata for any app (`NAVIGATION_ENTRY`); an app without entries lists its pages that need no parameters. Breadcrumbs come from `PAGE_BREADCRUMB`.
- The theme uses system fonts and plain CSS only: no build step, no CDN. The delta file overwrites local edits to the default page/form/button templates.
- The CRUD wizard writes ordinary metadata, so everything it creates can be edited in the IDE. Blank input is stored as NULL. Foreign keys become dropdowns up to 1000 rows.
- `dba_ddl.sql` was removed: `create.bash install|upgrade|reload` replaces it. Demo data is installed by default because the verify suite needs it.
- `compose.yaml` (Postgres only) could only be syntax-checked here: no container engine was available.
- IDE access control is added as an opt-in switch, so existing local setups keep working without a login.
- Applications are exported as versioned JSON without database ids, so exports can be diffed in git. Import always creates an application: it never updates an existing one. Copy = export + import.
- Delete-with-contents keeps anything still used elsewhere, never deletes templates, and refuses the IDE itself.
- A page parameter that is missing from the URL binds as null when a page is opened (it used to be a 500).
- `summit.ide.access` defaults to `open` with a startup warning. With `login`, there is one shared developer login. Access is decided by the page or region being served, not by the URL.
- Inputs that cannot show a stored value exactly (microseconds, infinity, odd URLs) fall back to a text box, so an unchanged save never alters data. Exception: a checkbox saves NULL as its unchecked value; the wizard therefore only uses checkboxes for NOT NULL booleans.
- Reports: a key column aliased `_id` links rows but stays hidden; `id` keeps showing. CSV files start text that looks like a formula with `'`, and stop at 10,000 rows by default (`summit.report.csv-max-rows`).
- Sources, labels or conditions shared by several objects are copied when one of them is edited in the IDE; deleting an object used in several places only unlinks it.
- The IDE can create tables and add columns, but never drops a table. In the column format, `text` means varchar(255), and "one of" makes an enum type.
- App logins are opt-in per application, and users belong to one application. App users never get IDE access, and developers get no bypass: they need an app user to open a protected app.
- `open-in-view` is off: a request needs only one database connection at a time. Before, as many parallel requests as the pool size could block each other until they timed out.
- A developer toolbar shows on running app pages for anyone who may use the IDE. Switch it off with `summit.dev-toolbar=false`.
- A region's display condition sees page parameters only. If the condition fails with an error, the region stays hidden. Charts are inline SVG without a library.
- After 5 failed logins for a user name, only one attempt a minute is let through. A browser that has logged in as that user before gets attempts of its own, so others cannot lock the user out of it.
- Copies and exports keep an app's access settings but never its users. If a copied page cannot keep its exact restriction, it stays closed instead of becoming public.
- Opening a page no longer runs its reports; they run when their rows are requested. A report query that also writes data no longer works.
- The start page of an app opens at `/run/<application id>`.
- After a button that stays on the page, unsaved input is kept, except for values that the button itself changed.
- "Edit as list" refuses a save if somebody else changed the fields in the meantime.
- Each branch was reviewed by an agent that had not written it. Serious findings were fixed before its PR, and known gaps are listed in the PR.

## Not done, and worth considering next

- File uploads and `.xlsx` import.
- Filters on "one of" columns need a cast, because those columns are enums.
- Save and Update land on different pages in the IDE, and most settings forms have no Cancel button.
- Every report request still counts all rows.
- Oracle: the IDE's functions are Postgres only.
- Not tried: `run-ide.bash --container`, and the Arch Linux steps on a real Arch system.
