# Summit metadata authoring guide

How to build application pages and components as Summit metadata SQL. This is
the practical cookbook; architecture and Java internals live in `CLAUDE.md`,
and the history of how these patterns were arrived at is in `doc/ide-plan.md`.
The canonical worked examples are the Summit IDE files in
`src/main/resources/sql/postgres/summitdev/summitdev-20260702-ide-p*.sql` —
copy from those, they encode every rule below.

Most of this can be done in the IDE without SQL files: open a page from the pages report to
see its regions, processing and validations. The forms explain each choice and check your SQL.

## 1. The mental model

Everything a user sees at `/run/{applicationId}/{pageId}` is rows in these
tables:

```
APPLICATION
  ├─ NAVIGATION_ENTRY (navigation_num, parent_id, label, page_id or url)
  ├─ APPLICATION_USER ─ APPLICATION_USER_ROLE (who can log in, §6.4)
  └─ APPLICATION_PAGE (page_num, access_code, access_role)
       └─ PAGE (template_id)
            ├─ PAGE_REGION (region_num)
            │    └─ REGION (template_id, code_region_type, source_type_code)
            │         ├─ REGION_SOURCE ─ SOURCE          (report SQL / static text)
            │         └─ REGION_FIELD (field_num)
            │              └─ FIELD (template_id, field_type_code, source_type_code)
            │                   ├─ FIELD_SOURCE ─ SOURCE (default value / JS / dropdown SQL)
            │                   ├─ FIELD_LABEL ─ LABEL
            │                   └─ FIELD_CONDITIONAL ─ CONDITIONAL (show/hide)
            ├─ PAGE_PROCESSING (RENDER_PG1 | POST1 | BRANCH1, processing_num)
            │    ├─ PAGE_PROCESSING_SOURCE ─ SOURCE (source_type_code)
            │    ├─ PAGE_PROCESSING_SOURCE_SELECT (field_index → field_name)
            │    └─ PAGE_PROCESSING_CONDITIONAL ─ CONDITIONAL (gate)
            ├─ PAGE_BREADCRUMB (parent_page_id, source: label + parameters of the parent page)
            └─ VALIDATION (validation_num, validation_type_code, field_name, error_message)
                 └─ VALIDATION_CONDITIONAL ─ CONDITIONAL (gate)
```

TEMPLATEs are HTML fragments with `##__VAR__##` substitution variables;
each PAGE/REGION/FIELD/LABEL row points at the template that renders it.
CONDITIONALs wrap a SOURCE (a SQL query) with a type: `TEXT_TRUE` (single
value equals the string `true`), `EXISTS` / `NOTEXISTS` (row count; the query may find several rows).

A **report page** is a region with `source_type_code = 'dml_report'` whose
SOURCE is a SELECT; the table renders client-side via `/api/filter/json/{regionId}`.
A **form page** is a static region full of FIELDs, a `RENDER_PG1` processing
that populates them on GET, `POST1` processings that run DML on submit, and
`BRANCH1` processings that decide where to redirect afterwards.

## 2. Ground rules (before writing any SQL)

**ID conventions** (`.junie/guidelines.md`): hand-authored metadata IDs are
negative, in the range **-40000..-20000**. Give each page its own block
(e.g. the IDE uses -21000..-21099 for the applications list, -21100..-21199
for the application form) and use the same block across all tables. Runtime
row creation uses the sequences (`application_seq`, `page_seq`, `region_seq`,
`field_seq`, `spare_seq`, plus per-link-table sequences).

**Default template IDs** (from `setup-backend.sql`):

| id    | template                                   |
|-------|--------------------------------------------|
| -100  | standard page, navigation across the top   |
| -105  | standard page, navigation down the left    |
| -200  | report region (interactive, AJAX table)    |
| -103  | form region                                |
| -120  | text region                                |
| -121  | chart region                               |
| -50   | report row-link field                      |
| -60   | hidden field                               |
| -61   | text input                                 |
| -62   | number input                               |
| -63   | dropdown (select)                          |
| -64   | textarea (e.g. SQL source entry)           |
| -65   | date                                       |
| -66   | date and time                              |
| -67   | checkbox                                   |
| -68   | radio group                                |
| -69   | display only                               |
| -70   | display only, also submitted (hidden)      |
| -71   | password                                   |
| -72   | email                                      |
| -73   | URL                                        |
| -74   | decimal number (-62 takes whole numbers)   |
| -90   | help text: shows its source, has no input  |
| -80   | submit button                              |
| -81   | javascript button (onclick from source)    |
| -83   | submit button that asks first (Delete)     |
| -84   | submit button, secondary look              |
| -1000 | field label                                |
| -32000 | new password: SQL gets its bcrypt hash, blank stays blank |

**One re-runnable file per page.** Every summitdev file starts with a
transaction, deletes its own rows (children first — reverse FK order), then
inserts. When your page links to a page built by another file, that other file
owns the target's PAGE/APPLICATION_PAGE rows; only reference the id. This keeps
every file independently loadable:

```bash
PGPASSWORD=summit_dev psql -h localhost -U summit -d summit -v ON_ERROR_STOP=1 -q -f <file.sql>
```

**Bind variable rules — read this twice.** Which binds a SOURCE receives, and
their SQL types, depend on where the source is attached:

| Source attached to…                                      | Binds come from…                | Types                                     |
|----------------------------------------------------------|---------------------------------|-------------------------------------------|
| source of a report, text or chart region; FIELD conditional | the region's FIELDS             | by field_type_code: NUMBER → NUMERIC, else VARCHAR; unpopulated → NULL |
| REGION conditional                                       | request parameters, on a submit the submitted form; missing → NULL | **always VARCHAR** |
| page-processing source, PAGE_PROCESSING / VALIDATION conditional | parameter map / submitted form  | **always VARCHAR**                         |
| field source, default value source, dropdown options     | request parameters, else values selected by RENDER_PG1; unknown → NULL | **always VARCHAR** |

Consequences:

- In page-processing SQL, compare numeric columns as
  `CAST(col as VARCHAR) = :bind` and cast numeric DML values as
  `CAST(NULLIF(:bind, '') as NUMERIC)`, or a blank input fails. In field-bound SQL, compare directly: `col = :id`.
- In a `RENDER_PG1` source a parameter that was not passed is NULL, so a form opened
  without its id is blank. In processing on submit it is an error ("No value supplied
  for the SQL parameter"): the form lacks that field. Links to a blank form still pass
  `pageParams=id:0` (id 0 never exists), to say that it creates a row.
  Every such bind should also be a field (hidden if need be) of the page's form: when a
  submit is refused, the page is rendered again from the submitted form only, without
  the parameters of the URL.
  An empty value (`id:`) arrives as `''`, which binds as SQL NULL for a NUMBER field.
- `:word` is a bind anywhere except in literals, quoted identifiers, comments and `::casts`.
- An input that was left empty submits `''`, so use `NULLIF(:x, '')` where the column
  should be null, and always inside a cast: `CAST(NULLIF(:x, '') as DATE)`.
- Fields are only visible as binds to sources in the **same region** —
  duplicate hidden fields into every region that needs them.
- `:REQUEST` is reserved: on POST it holds the submitted button's name.
- `:APP_USER` is reserved: the name of the logged-in user, null if there is none (§6.4).

## Shortcut: generate the pages from a table

For a report and form on one table, do not start from the skeletons below. In the
IDE: Applications > **Create Application** or **Create from Table** on an
application or its pages report (page -26000). From SQL:

```sql
select summit_ide_generate_pages(<applicationId>, 'my_table', 'Page name', 'both');  -- or 'report' / 'form'
```

No table yet? **Tables** in the IDE's navigation (also reached from the wizard) creates one, and then opens the
wizard with it:

- **Create Table**: one column per line, such as `price number(10,2) default 0`, `status one of: new, paid` or
  `customer -> customer`. Quote a name that ends like a
  type: `"Phone number" text`. The page lists all types. The resulting statement is shown before it is run.
- **From a Spreadsheet**: paste cells or choose a CSV file (at most 10,000 rows and 1,000,000 characters). Types are
  guessed where the data leaves no doubt, and can be changed in the same format. All rows are loaded or none, with
  the row and column of what does not fit. A reference can be loaded by key or by the name of the row.
  `date mm/dd/yyyy`, `date and time dd/mm/yyyy`, `number decimal comma` and `empty: N/A` say how the data is written.
  **Correct the Data** on the next page goes back to it.
- Choosing a table in the list shows its columns and adds new ones. Tables are not dropped or altered otherwise: use psql.

A column comment `Label: Größe (cm)` is used as the column's label; other comments become its help text.

The wizard writes the rows this guide describes, with ids from the sequences, and the result is
ordinary metadata: adjust it with the IDE forms. What it decides for you:

- The hidden field `id` always holds the key, whatever the key column is called. A key
  the database generates (identity, default, or a sequence named `<table>_<column>_seq`
  or `<table>_seq`) has no other field; any other key is a visible, editable field.
- Field names are the column names, with non-word characters replaced by `_` and a
  `_value` suffix where they collide with `id`, a button or a reserved parameter.
- A blank value is stored as NULL. Not-null columns get a NOT_NULL validation, typed
  columns a `summit_valid_input('<type>', :field)` one, and unique keys a NOTEXISTS one
  that compares values, not text (`summit_clean_input`).
- Input items follow the column: date, timestamp, numeric and not-null boolean (a checkbox; a nullable
  one is a drop-down, as a checkbox would lose the null), and email or URL if the name ends in `email`,
  `url` or `website`. A `timestamptz` is text with its zone. The comment on a column becomes the help text.
- Columns that look like passwords or hashes (`password`, `*_hash`, `secret` ...) are not in the report, and
  password items in the form: never shown, and kept if left empty. The form stores what is typed, so hash it
  yourself in the Save and Update processings, see §5.1.
- Update keeps a text column if `summit_unchanged(col, :field)`: forms cannot tell `''`
  from NULL, and browsers change line breaks. Do the same in your own forms.
- A blank `id` means a new row. 0 can be a key, so do not use it for this.
- New rows start with the column defaults, from a second RENDER_PG1 processing.
- The report has the key as `_id`, which is not shown; a key that people type is a column as well.
- Foreign keys become dropdowns, or a typed key if the other table has over 1000 rows.
- The form's breadcrumb is the report followed by the record's name. The report joins the
  application's navigation if that has entries of its own.
- Without a single-column primary key only a report is possible, nor with a required
  column that a form cannot show (bytea, tsvector).

## 3. Skeleton: application and page

```sql
-- Once per app:
insert into application (id, application_num, name) values (-25000, 250, 'My App');

-- Per page: PAGE + the APPLICATION_PAGE link.
insert into page (id, template_id, "name") values (-25001, -100, 'My Page');
insert into application_page (id, application_id, page_id, page_num)
values (-25001, -25000, -25001, 1);
```

The page now renders (empty) at `/run/-25000/-25001`.

## 4. Report pages

A report needs: a region typed `dml_report`, a SELECT source, and usually a
row-link field and a Create button. Full example:
`summitdev-20260702-ide-p1-applications.sql`.

```sql
insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-25010, -200, 'Widgets', 'body1', 'Report', 'dml_report');
insert into page_region (id, page_id, region_id, region_num) values (-25010, -25001, -25010, 1);

-- Row links need the key as a column aliased _id (not shown) or id (shown), in lowercase:
-- summit-report.js appends its value to the row-link URL prefix.
-- Other column aliases become the table headers.
insert into source (id, "source")
values (-25010, 'select id as _id, name as "Widget Name" from widget order by name, id');
insert into region_source (id, region_id, source_id) values (-25010, -25010, -25010);
```

Rendering is client-side: the page embeds JS that fetches
`/api/filter/json/{regionId}` and mustache-renders the rows into
`#mustacheReportRegion-<regionId>`. These come for free with any query:

- **Paging**, in the order of your `order by`. End it with a unique column, or rows with equal
  values can move between pages.
- **Sorting** by a click on a heading: up, down, back to your order. It sorts by value, so select
  numbers and dates as they are, not as formatted text. NULLs come last, and rows with equal
  values keep your order. Types without an order (json, point, arrays) get no sort button; cast
  them to text to have one.
- **Search** in all visible columns, ignoring case; `%` and `_` are ordinary characters.
- **Download CSV**: all pages of the current search, in the current order, up to
  `summit.report.csv-max-rows` rows (10000); if there are more, the page and the last line of the
  file say so. It is UTF-8 with a byte order mark, for Excel. Text that a spreadsheet would run as
  a formula (starting with `=`, `+`, `-` or `@`, unless it is a number) gets a `'` in front.
- **Values**: NULL is blank, booleans are Yes and No, numbers are aligned to the right, line
  breaks are kept, and a long text is shortened with a button to show it all. So do not cut texts
  or translate booleans in the query. HTML in the data is always shown as text.
- Search, sort and page are still there after going back in the browser.

The parameters of the report API cannot be page parameters of a page with a report:
`filterType`, `search`, `page`, `rows`, `_ignoreCase`, `_sortColumn`, `_sortDirection`.

The key: `_id` is used for row links but left out of the table, the search and the file; the
first visible column shows the link. Use it for generated keys. A key that means something to
people is better shown under a proper heading: `select code as _id, code as "Code", ...`. With
the alias `id` the column is shown, as in older reports.

If the source has binds, they resolve from the region's own fields (typed —
see §2), so a parameterised report needs a hidden field in the same region
populated from a page param.

**Filters** — a field in the region that the user can fill in filters the report as soon as it is
changed, and with Go; Clear empties it. The query uses it like any field of the region, and
a blank filter is null:

```sql
select id as _id, item as "Item", due_on as "Due" from loan
 where (:department is null or CAST(department as VARCHAR) = :department) order by due_on, id
```

Give a drop-down a blank option: `select '', '- All -' union all select distinct ...`. A default
value applies again when the user empties the filter, so add an option for all rows instead.
Because of its binds the page is not in the default menu: add a navigation entry (§6).

**Row link** — a template -50 field whose static default is the URL prefix;
the JS appends the clicked row's `id`:

```sql
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-25011, -50, 'widgets-sprt-link', 'static', 'TEXT', 'static');
insert into region_field (id, region_id, field_id, field_num) values (-25011, -25010, -25011, 1);
insert into source (id, "source") values (-25011, '##__CONTEXTPATH__##/run/-25000/-25002?pageParams=id:');
insert into field_source (id, field_id, source_id, flag_default_value) values (-25011, -25011, -25011, 'Y');
```

**Create button** — a javascript button (template -81) navigating to the form
in create mode (`id:0`):

```sql
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-25012, -81, 'Create', 'static', 'SUBMIT', 'static');
insert into region_field (id, region_id, field_id, field_num) values (-25012, -25010, -25012, 2);
insert into source (id, "source")
values (-25012, 'location.href=''##__CONTEXTPATH__##/run/-25000/-25002?pageParams=id:0'';');
insert into field_source (id, field_id, source_id, flag_default_value) values (-25012, -25012, -25012, 'Y');
```

Notes:
- There is no `BUTTON` in CODE_FIELD_TYPE — all buttons are `field_type_code
  'SUBMIT'`; *button behaviour* comes from the template id being in -80..-89
  (`FieldService.BUTTONS_PREDICATE`).
- Any field with `field_source.flag_default_value = 'Y'` **must** set
  `field.default_source_type_code` (usually `'static'`) or rendering fails with
  "No service found for sourceType=null".
- Region fields render in the `regionFields-<id>` div, a *sibling* of the
  JS-owned `mustacheReportRegion-<id>` div. Keep that structure in any custom
  report template, or the AJAX table load clobbers your buttons.

### 4.1 Text regions

`code_region_type 'Text'`, template -120. `REGION.CONTENT` is HTML written by the developer (without any
tag: plain text, in which blank lines separate paragraphs). `##__X__##` variables are replaced; a `:name`
means nothing in it. With `source_type_code 'dml_selrow'` and a query as region source, the first row of
the query fills `{{column}}`, always escaped; without a row they are blank. An unknown column is an error
in place of the region. Without a query the source type is `static`.

Escaped values are safe as text and inside a quoted attribute (`title="{{name}}"`), not in an attribute without
quotes, a script or a style. Do not use data that users enter as a whole address: `href="{{website}}"` could be
`javascript:...`. Write the start of the address yourself: `href="##__CONTEXTPATH__##/run/1/2?id={{id}}"`.

```sql
insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code, content) values
  (-25060, -120, 'Customer', 'body1', 'Text', 'dml_selrow', '<p><strong>{{name}}</strong>, customer since {{since}}</p>');
insert into source (id, source) values (-25060, 'select name, since from customer where id = :id'); -- :id is a field of this region
```

### 4.2 Chart regions

`code_region_type 'Chart'`, `source_type_code 'dml_select'`, template -121, and `REGION.CHART_TYPE`:

| chart_type | query                                                                     | shows                        |
|------------|---------------------------------------------------------------------------|------------------------------|
| `bar`      | name, then 1 to 8 number columns (their aliases are the legend); 100 rows | horizontal bars, in query order |
| `line`     | the same, the first column usually a date; 1000 rows                      | lines; a null leaves a gap   |
| `number`   | one row; every column is a figure with its alias as the name              | large numbers                |

The page contains the data as a table (`RegionContentService`), from which `js/summit-chart.js` draws an
SVG, and which users can open below it. So a chart has no data address of its own. Points and bars stand at
equal distances (a `money` column has to be cast to numeric): a month without orders needs a row (`generate_series` with a left join). `date_trunc`
values are shown without the parts that say nothing. Colours are the `--summit-chart-1..8` of
`styles/regions.css`, given out in the order of the columns.

### 4.3 Regions next to each other

`PAGE_REGION.WIDTH` is `full` (or null), `half`, `third` or `twothirds`. Regions fill a line in the order of
`region_num` as long as they fit; on a phone all have the full width. If no region of a page has a width, the
markup is as if the column did not exist.

### 4.4 Display condition of a region

A `REGION_CONDITIONAL` links a region to a CONDITIONAL, as for fields (`TEXT_TRUE` with `dml_selcel`, `EXISTS`
and `NOTEXISTS` with `dml_selrow`). If it is not met, the region is not rendered, none of its sources run,
`/api/filter` answers 404 for its data and CSV download, and a submit of its form is refused. If the condition
itself fails, the region is hidden as well, and developers (`summit.show-error-details`) see why.

- Its binds are the page parameters, as text: `CAST(id as VARCHAR) = :id`. Not the region's fields, nor what
  `RENDER_PG1` selected, because neither has run when it is evaluated.
- After a submit that is refused or has no branch, only the submitted values are known (a value that the submit changed: the new one, if the form has the field and the page loads it). So every form of the page
  needs a hidden field for every parameter that any condition on the page uses, or those regions vanish then, and a
  form whose own condition lacks one is refused. The page overview of the IDE names the missing fields.
- Processings belong to the page, not to a form. A processing for a form with a condition needs a condition of its own
  (`:REQUEST = 'Save'` and the same check): otherwise another form of the page with a button of that name runs it.
- On a page with such a condition, a submit must name exactly one form region of the page (`__SUMMIT_FORM_ID__`), or it is
  refused. On other pages it has no button (`:REQUEST` is empty), but processings without a condition run.
- Users can change parameters. A condition such as `:role = 'admin'` arranges a page, but protects nothing. For that,
  use `:APP_USER` (§6.4), which only the login sets. This shows a region, its data, its download and its form to managers only:

```sql
insert into source (id, source) values (-25070, 'select 1 from application_user_role r join application_user u on u.id = r.user_id
  where u.application_id = -25000 and u.username = :APP_USER and r.role_name = ''manager''');
insert into conditional (id, source_id, source_type_code, conditional_type_code) values (-25070, -25070, 'dml_selrow', 'EXISTS');
insert into region_conditional (id, region_id, conditional_id) values (-25070, -25060, -25070);
```

The page `/run/-10000/-34200` of the demo application (`test_form_dml.sql`) uses all of this.

## 5. Form pages

The complete pattern — every piece below in one file — is
`summitdev-20260702-ide-p2-application-form.sql` (single-table) and
`summitdev-20260702-ide-p5-regions.sql` (multi-table Save CTE, dropdowns,
textarea). A form page has one static region:

```sql
insert into region (id, template_id, "name", code_region_position, code_region_type, source_type_code)
values (-25020, -103, 'Widget Form', 'body1', 'Form', 'static');
insert into page_region (id, page_id, region_id, region_num) values (-25020, -25002, -25020, 1);
```

### 5.1 Fields and labels

```sql
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code) values
  (-25020, -60, 'id',     'static', 'NUMBER', null),   -- hidden; carries the pk
  (-25021, -61, 'name',   'static', 'TEXT',   null),
  (-25022, -80, 'Save',   'static', 'SUBMIT', null),
  (-25023, -80, 'Update', 'static', 'SUBMIT', null),
  (-25024, -83, 'Delete', 'static', 'SUBMIT', null);
-- region_field rows give each a field_num ordering (omitted for brevity).

insert into label (id, template_id, label_type_code, text, notes)
values (-25020, -1000, 'LEFT_MAND', 'Widget Name', 'Display name');
insert into field_label (id, field_id, label_id) values (-25020, -25021, -25020);
```

Field names double as: the HTML input name, the bind-variable name, the
`source_select` target, and (for buttons) the `:REQUEST` value. Keep them
lowercase-snake-case matching the DB columns and life is easy.
`label_type_code`: `LEFT_MAND` / `LEFT_OPT` (mandatory adds the marker).

`field.help_text` is shown below the input, `placeholder` in it while it is empty,
and `max_length` limits typing (only in the browser: add a validation if it matters).

#### Input items

The demo form `/run/-10000/-30210?pageParams=id:0` (`test_form_dml.sql`) has one of each.
The field type is TEXT unless noted; the select returns the plain column.

| item                | template   | in the Save/Update SQL                                              |
|---------------------|------------|---------------------------------------------------------------------|
| date                | -65        | `CAST(NULLIF(:x, '') as DATE)`                                      |
| date and time       | -66        | `CAST(NULLIF(:x, '') as TIMESTAMP)`                                 |
| checkbox            | -67        | `:x` (Y or N), boolean column: `CAST(:x as BOOLEAN)`                |
| radio group         | -68        | `NULLIF(:x, '')`; type DROPDOWN, options as in §5.7                 |
| decimal, whole number | -74, -62 | `CAST(NULLIF(:x, '') as NUMERIC)`; type NUMBER                      |
| password            | -71        | keep the current one if empty: `coalesce(<hash of NULLIF(:x, '')>, password_hash)` |

- **Dates** are ISO in both directions (`2027-01-15`, `2027-01-15T09:30`), so neither
  the select nor the save needs a format. In your own `to_char` use `YYYY-MM-DD"T"HH24:MI`.
- A **time with time zone** needs a choice of zone, in both directions: select
  `starts_at at time zone 'Europe/Berlin'`, and save
  `CAST(NULLIF(:starts_at, '') as TIMESTAMP) at time zone 'Europe/Berlin'`.
  Without it the item is a text input with the zone in it.
- `now()` has microseconds, which the item cannot hold. Store `date_trunc('second', now())`, or make
  the column a `timestamp(0)`. As a default value, use `select date_trunc('minute', localtimestamp)`.
- A value that an input cannot hold (microseconds, a time zone, `infinity`, a time in a date
  item, an invalid email address or URL) is shown in a text input instead, a value with line breaks
  in a textarea, and an unknown value of a list becomes an extra option. So submitting an unchanged
  form does not change it. The exception is null in a checkbox.
- **Checkbox**: `field.checked_value` and `unchecked_value` replace Y and N. A checkbox has no
  third state: null is shown unchecked, and saving the form stores the unchecked value, also if the
  user did not touch it. Use a radio group if that matters. Any other value that is neither is
  kept until the user checks the box.
- `t` and `f`, which a boolean column returns, match any word that PostgreSQL casts to the same
  boolean, and `1.00` matches 1: in checked values and in options. Otherwise the text must be equal.
- A **radio group** with nothing selected submits `''`. Offer an option with the key `''` if the
  user must be able to undo a choice.
- **Display only** (-69) is not submitted. -70 is, but the user can change what is submitted,
  as with any hidden field: read the value from the database if it matters.
- A **password** is never shown. If a submit is refused, the user is asked to enter it again. It is left out of
  the URL of a redirect without a branch.
- A message of RAISE EXCEPTION that starts with the label of a field marks that field, as a validation does:
  `raise exception 'Due Date: ...'`.
- A **default value** (`field_source` with flag Y) is for new rows. If a RENDER_PG1 processing
  finds a row, its value counts, also if it is null. A static one is plain text: no entities, no markup.
- A field can be in several regions of a page. The first has the field ID as its element ID, any further one
  `<region ID>_<field ID>`.
- In your own select template the options come from a child template (`parent_id`), see -68/-1068 and
  `InternalReplacementVariables.txt`.

### 5.2 GET: populate the form (RENDER_PG1)

A `dml_selrow` source selects the row; `page_processing_source_select` maps
result columns (by index) onto field names:

```sql
insert into source (id, "source")
values (-25025, 'select id, name from widget where CAST(id as VARCHAR) = :id');
insert into page_processing (id, page_id, processing_type_code, processing_num)
values (-25020, -25002, 'RENDER_PG1', 1);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code)
values (-25020, -25020, -25025, 'dml_selrow');
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-25020, -25020, 0, 'id'),
  (-25021, -25020, 1, 'name');
```

With `pageParams=id:0` the query returns nothing and the form renders blank —
that *is* create mode. Prefer render queries that need only `:id`, deriving
parent ids via joins: then a post-Save redirect to `?id=<newid>` renders fully.

### 5.3 POST: Save / Update / Delete (POST1 + conditionals)

Each action is a POST1 processing gated by a `:REQUEST` conditional. The
**Save is `dml_selcel`**, a data-modifying CTE ending in a SELECT of the
generated id — `dml_modify` runs via `jdbc.update()` and cannot return values,
but Postgres executes every data-modifying CTE exactly once even if the final
SELECT is all you keep. The `source_select` row writes the id back into the
parameter map (replacing the submitted `:id`) before branches run — that is
how Save lands on the new row's edit page.

```sql
insert into source (id, "source") values
  (-25026, 'with new_w as (insert into widget (id, name) values (nextval(''spare_seq''), :name) returning id) select id from new_w'),
  (-25027, 'update widget set name = :name where CAST(id as VARCHAR) = :id'),
  (-25028, 'delete from widget where CAST(id as VARCHAR) = :id');

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-25021, -25002, 'POST1', 1, 'Widget created.'),
  (-25022, -25002, 'POST1', 2, 'Widget updated.'),
  (-25023, -25002, 'POST1', 3, 'Widget deleted.');

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-25021, -25021, -25026, 'dml_selcel'),
  (-25022, -25022, -25027, 'dml_modify'),
  (-25023, -25023, -25028, 'dml_modify');

-- Write the generated id back into :id (APEX "returning into item"):
insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name)
values (-25022, -25021, 0, 'id');

-- Gates: each processing runs only for its button.
insert into source (id, "source") values
  (-25029, 'select ''true'' where :REQUEST = ''Save'''),
  (-25030, 'select ''true'' where :REQUEST = ''Update'''),
  (-25031, 'select ''true'' where :REQUEST = ''Delete''');
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-25020, -25029, 'dml_selcel', 'TEXT_TRUE'),
  (-25021, -25030, 'dml_selcel', 'TEXT_TRUE'),
  (-25022, -25031, 'dml_selcel', 'TEXT_TRUE');
insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-25020, -25021, -25020),
  (-25021, -25022, -25021),
  (-25022, -25023, -25022);
```

The form MUST contain a submit field whose name matches the intended
`:REQUEST` value, or the POST is ignored (`determineSubmittedButton`).
`success_message` values from passing processings are flashed across the
redirect and rendered into the page template's `##__NOTIFICATION__##` div
(consumed once).

For **multi-table creates** (e.g. REGION + PAGE_REGION + SOURCE +
REGION_SOURCE), chain data-modifying CTEs in one Save source — see the p4/p5/p6
files. A CTE insert can be made conditional with a `where` clause on a bind
(p6 inserts FIELD_SOURCE only `where length(:default_source) > 0`).

### 5.4 Branches: where to land after the POST (BRANCH1)

BRANCH1 processings evaluate after all POST1, in processing_num order; the
first whose conditional passes wins. A `'static'` source is a URL template
whose `:name` variables substitute (URL-encoded) from the post-write-back form;
a `'dml_selcel'` source is a query returning the URL. No branch → redirect back
to the same page with the form values as query params. Values that the page itself
loads (RENDER_PG1), and loads differently after the processing than before it, are left out: the page
shows what the button changed, and all other input stays.

```sql
insert into source (id, "source") values
  (-25032, '/run/-25000/-25002?id=:id'),                          -- Save → new row's edit page
  (-25033, '/run/-25000/-25001'),                                 -- Update/Delete → report page
  (-25034, 'select ''true'' where :REQUEST in (''Update'', ''Delete'')');

insert into page_processing (id, page_id, processing_type_code, processing_num) values
  (-25024, -25002, 'BRANCH1', 4),
  (-25025, -25002, 'BRANCH1', 5);
insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-25024, -25024, -25032, 'static'),
  (-25025, -25025, -25033, 'static');
-- Gate branch 4 with the existing :REQUEST='Save' conditional source, branch 5 with -25034
-- (new CONDITIONAL rows may reuse an existing SOURCE).
```

### 5.5 Validations

Validations run before any POST1; a failure skips all processing and
re-renders the page inline (HTTP 200) with submitted values preserved and the
error in `##__NOTIFICATION__##`. Gate them to the mutating buttons so Delete
isn't blocked by an empty form:

```sql
insert into source (id, "source")
values (-25035, 'select ''true'' where :REQUEST in (''Save'', ''Update'')');
insert into conditional (id, source_id, source_type_code, conditional_type_code)
values (-25023, -25035, 'dml_selcel', 'TEXT_TRUE');
insert into validation (id, page_id, "name", validation_num, validation_type_code, field_name, error_message)
values (-25020, -25002, 'name not null', 1, 'NOT_NULL', 'name', 'Widget Name is required.');
insert into validation_conditional (id, validation_id, conditional_id)
values (-25020, -25020, -25023);
```

The error is also shown at the field that `field_name` names. Set it for source-backed
validations too, if they are about one field.

`NOT_NULL` checks the submitted parameter; source-backed validation types go
through the conditional evaluator.

### 5.6 Conditional field display

FIELD conditionals get **field-typed** binds (§2), so compare directly. The
classic Save-vs-Update toggle, plus hiding Delete while children exist:

```sql
insert into source (id, "source") values
  (-25036, 'select 1 from widget where id = :id');
insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-25024, -25036, 'dml_selcel', 'NOTEXISTS'),   -- row absent  → creating
  (-25025, -25036, 'dml_selcel', 'EXISTS');      -- row present → editing
insert into field_conditional (id, field_id, conditional_id) values
  (-25024, -25022, -25024),   -- Save shown when creating
  (-25025, -25023, -25025),   -- Update shown when editing
  (-25026, -25024, -25025);   -- Delete shown when editing (add a no-children EXISTS query if needed)
```

An unpopulated `id` field binds as NULL → matches nothing → NOTEXISTS passes:
blank form shows Save.

### 5.7 Dropdowns

Recipe (dropdowns only work because of the `FieldMapper` @ObjectFactory —
dispatch is by DTO class): template **-63**, `field_type_code 'DROPDOWN'`,
`source_type_code 'dml_select'`, field_source `flag_default_value = 'N'`, and a
two-column source (key, display value). It can use `:name` for a parameter or a value
of the page, always VARCHAR and NULL if there is none, e.g. for the pages of one application:

```sql
insert into field (id, template_id, "name", source_type_code, field_type_code, default_source_type_code)
values (-25026, -63, 'template_id', 'dml_select', 'DROPDOWN', null);
insert into source (id, "source")
values (-25037, 'select CAST(id as VARCHAR), name from template where class_name like ''%RegionDto'' order by id desc');
insert into field_source (id, field_id, source_id, flag_default_value) values (-25026, -25026, -25037, 'N');
```

The selected option is the one whose key equals the field's populated value
(from RENDER_PG1 source_select or a page param; `t` and `1.00` see §5.1), else the default value: its key as static
text, or a query for it. For an *optional* dropdown,
add an empty key (`select '', '- None -' union all ...`) and save it with
`NULLIF(:bind, '')`. Without one, a row whose value is null shows a blank option that
a new row does not have.

In the region's queries and field conditions, `:name` is the key of the selected option (VARCHAR), so a dropdown in a report
region can filter it: see `doc/getting-started.md`, chapter 5. With no option selected (the page was opened without the parameter, and there is no
default value) it is null, while the browser shows the first option. So give a filter an empty first option, such as
`select '', 'All customers' union all ...`, or a default value.

Other fields can have such a query too, for one value: `source_type_code 'dml_selcel'` with a
field_source flag `'N'` always decides the value unless a parameter does;
`default_source_type_code 'dml_selcel'` with flag `'Y'` only fills an empty field.

## 6. Navigating between pages

- Report row → form: row-link field (§4) with URL prefix ending `id:`.
- Button → other page: javascript button (template -81) whose static source is
  a `location.href=...` snippet; read the current row's pk from the hidden id
  field, whose HTML element id is the *field id*:
  `document.getElementById(''-25020'').value`.
- Child pages derive parent ids by joining up from the row id rather than
  passing extra params (keeps render sources single-bind, §5.2).

### 6.1 Navigation

Page templates -100 and -105 show the application's navigation. Without any
setup it lists the application's pages that can be opened without parameters, in
`page_num` order: pages without RENDER_PG1 processing whose region queries have
no binds. If there are more than eight, the first seven are shown and
the rest go in a "More" group. To choose the entries yourself, use Navigation on the
application form in the IDE, or insert `NAVIGATION_ENTRY` rows; one row
replaces the whole default list. The IDE offers to make entries of that list along with
the first one (`summit_ide_default_navigation`, which has to list the same pages as
`NavigationServiceImpl`).

```sql
insert into navigation_entry (id, application_id, parent_id, navigation_num, label, page_id, url) values
  (-25060, -25000, null,   10, 'Widgets',   -25001, null),              -- a page of this application
  (-25061, -25000, null,   20, 'Reports',   null,   null),              -- a heading for its children
  (-25062, -25000, -25061, 10, 'Late ones', null,   '/run/-25000/-25002?status=late'); -- relative to the context path
```

An entry is shown without a link if its page is not in the application, or its URL is
not relative, http(s) or mailto. The entry of the current page is highlighted. On a page without an entry it is the
closest page above it in the breadcrumb.

### 6.2 Breadcrumb

A `PAGE_BREADCRUMB` row names the page above and has a query that returns one row:
this page's own label, then the parameters the page above needs (column name =
parameter name, quoted if it has capitals). The renderer runs the page above's
query with those parameters, and so on up to a page without a row or a parent.

```sql
-- Widget form (id:<id>, or id:0,shopId:<id> to create) below the widgets report (shopId:<id>)
insert into page_breadcrumb (id, page_id, parent_page_id, source) values (-25060, -25020, -25001,
  'select coalesce(w.name, ''New widget''), coalesce(CAST(w.shop_id as VARCHAR), :shopId) as "shopId" from (select 1) one left join widget w on CAST(w.id as VARCHAR) = :id');
```

- Binds are the page's parameters, always VARCHAR. One that was not passed is null, not
  an error.
- Return a row in create mode too (the `(select 1) one left join` above).
- A page above cannot be opened if one of its parameters is null (or there is no row).
  The trail then leaves it out and goes on with the one above that.
- An error in the query is logged, and the page renders with the trail found so far.

Deleting a page also deletes its navigation entries and breadcrumb. A file that deletes
and re-inserts its page in one transaction keeps them, so these rows can live in any
file. Deleting an application does delete its navigation: put the entries in the file that
owns the application if that file deletes it.

### 6.3 Look and feel

The styles are plain CSS in `static/styles`. Colours, fonts and spacing are custom
properties in `theme.css`; its header shows how an application overrides them from its
own page template. Submit buttons (-80) look primary and JavaScript buttons (-81)
secondary, but a button named Create... is primary and Delete... or Remove...
destructive. In a template of your own, the classes `summit-button-primary`,
`-secondary` and `-danger` choose explicitly. A textarea is monospace if its field
name contains source, sql, html or script.

### 6.4 Login, users and roles

An application is public by default. **Users and access** on the application form in the IDE sets who can open it, a page of it,
and who its users are. In SQL:

```sql
update application set access_code = 'LOGIN' where id = -25000;                 -- PUBLIC or LOGIN
update application_page set access_code = 'PUBLIC' where id = -25001;           -- null: as the application
update application_page set access_code = 'ROLE', access_role = 'manager' where id = -25002; -- LOGIN: any user
```

- Pages, submits and report data are all covered. Visitors are sent to the login page and then to the page they
  wanted. The menu leaves out what the user cannot open, and shows their name with Log out, or Log in.
- Settings follow the content: a page that shares a region with another page, or is in several applications, needs
  what each of them needs. Give a public page regions of its own. What two applications protect cannot be opened.
- Each application has its own users. Role names are free, and compared without regard to case.
- Create users in the IDE. Passwords are hashed by Summit; the table refuses anything but a bcrypt hash. Any form can set one
  with a field that has template -32000.
- Developers get no special treatment: create a user to try a protected application.
- After 5 failed attempts for a user, one a minute is let through. A browser that this user has logged in from before counts on its own,
  so others cannot keep them out of it. They can delay a login from a new browser.
- Copies, exports and imports (§7.1) keep the settings, but not the users.
- A file that deletes and re-inserts its pages has to include their `access_code` and `access_role`, or they go back to the setting
  of the application. One that deletes its application makes it public again unless it sets the `access_code`, and deletes its users.

`:APP_USER` is the user's name in every source, condition, validation and branch, always VARCHAR, and null if nobody is logged in.
A field or parameter of that name cannot change it. Use it to show or change only a user's own rows; requiring a login
does not do that for you:

```sql
'select id, title from ticket where owner = :APP_USER'
'update ticket set title = :title where CAST(id as VARCHAR) = :id and owner = :APP_USER'
'select 1 from application_user_role r join application_user u on u.id = r.user_id where u.application_id = -25000 and u.username = :APP_USER and r.role_name = ''manager'''
```

Use `:APP_USER` in the SQL itself. A field that is filled from it, such as a hidden `owner`, holds whatever the request says: `:owner` can be
anyone. Rows that hold a user name keep the old one if you change it.

The last example, as an `EXISTS` condition of a button and of the processing behind it, limits an action to a role. It has the id of the application, which a copy
or import keeps: change it there. Hiding only the button
does not: the submit can be sent without it. In a page template, `##__APP_USER__##` is the name as HTML text. A template without
`##__NAVIGATION__##` needs a log out form of its own, which posts `_csrf` to `/app-logout/<application id>`.

## 7. Loading and verifying

1. Load the file: `PGPASSWORD=summit_dev psql -h localhost -U summit -d summit -v ON_ERROR_STOP=1 -q -f <file.sql>` — no app restart needed for metadata-only changes.
   For the IDE's own files: `src/main/resources/sql/postgres/create.bash reload`.
2. GET the page and grep the HTML; POST with the CSRF dance.
3. Add a `testing/verify/t_*.bash` script using `verify-lib.bash` (asserts on
   rendered HTML, `/api/filter/json/<regionId>`, and DB state; handles CSRF).
   Run the suite: `./testing/verify/run-verify.bash`.
   Gotcha: GET each POST's redirect target before the next POST — Spring
   consumes one FlashMap per matching request (path + query params), and a
   stale same-target flash shadows the next one.

When something is wrong, the page says so (to those who may use the IDE, unless `summit.show-error-details` is set):

- A region with broken SQL, a broken field or conditional is replaced by an error that names
  the metadata row and shows the cause and the source. The other regions still render.
- A broken `RENDER_PG1` processing fails the whole page, with an error page that does the same.
- All `POST1` processings and branches of a submit run in one transaction. If one fails, nothing
  is saved and the form comes back with the entered values and the error. To reject input from a
  PL/pgSQL function, `raise exception 'Your message'`: the user sees exactly that message.

### 7.1 Moving applications

The IDE copies, exports, imports and deletes whole applications (buttons on the application
form and the applications list), copies and deletes single pages, and deletes regions with
their contents. The same functions work from psql, for example to keep applications in git:

```bash
psql -tA -c "select summit_ide_export_application(-25000)" > my-app.json     # application id

psql <<'EOF'                                                                 # in another database
\set export `cat my-app.json`
select summit_ide_import_application(:'export');                              -- number and name as exported
select summit_ide_import_application(:'export', '251', 'My App, test');       -- or others
EOF
```

- An export is JSON without ids: the same metadata gives the same text in every database, so
  a diff shows what changed. It has the metadata only, not your tables or their data.
- An import makes a new application with new ids. It does not update one that exists: delete
  that first (`select summit_ide_delete_application(<id>, '<number>')`) to keep the number.
- Copies and imports lead to themselves: `/run/<app>/<page>` for a page that is part of it,
  `<page>?...` (a link relative to the page), `/filter/json/<region>` or `/filter/json/<app>/<page>`, and the field and region ids in
  `getElementById('...')` and in the selectors of `$()`, `jQuery()` and `querySelector()`.
  Ids in any other form (computed URLs, URLs with a host, ids as SQL values) stay as they are.
- `summit.ide.access` protects the IDE by the ids of its applications, so a copy or import of the IDE
  is open to everyone. The IDE has no Copy button for its own pages; the psql functions do copy them.
- Copies and exports keep who may open the application and its pages (§6.4). A page that also needs what another application, or for a
  copied page another page, asks for, because they share it or a region, gets that as its own setting: a copy is never open to more people. If that takes
  several roles, it gets a role that nobody has. Users are not copied or exported: create them, or nobody can log in. An export from
  before these settings existed is imported as public. Deleting an application deletes its users.
- A delete can open what stays: a public page that shares a region with a protected one no longer needs what that one asked for. The delete
  pages say what becomes open before you confirm, plain **Delete** refuses, and the psql functions raise a notice.
  `summit_ide_delete_opens('page', <page id>, <application id>)` lists it.
- Templates of your own are included in an export, and created on import unless an equal one
  exists. Copies use the same templates. Deleting never deletes templates. An import never
  adds below a standard template (-1..-1999), and refuses templates that nothing in it uses.
- A dropdown's options use the child of the field's template with class `DropDownOptionItemDto`,
  or else the standard -1063.
- Deleting keeps a page, region, field, label, source or conditional that something else uses.
  A page in several applications has to be chosen in one of them first, as does a region on
  several pages. Navigation headings go with the last entry below them.
- A new metadata table or reference column has to be described in `summit_ide_metadata_tables()`
  (`summitdev-20261224-ide-p9-lifecycle.sql`); `t_140` fails until it is.

## 8. Gotcha checklist (fast reference)

- [ ] Binds: field-typed vs parameter-map-VARCHAR — CAST accordingly (§2).
- [ ] `CAST(NULLIF(:x, '') as ...)` for optional dates and numbers: an empty input submits `''`.
- [ ] Create links pass `id:0`; every bind of a POST1 source has a field in the form.
- [ ] `flag_default_value='Y'` ⇒ `default_source_type_code` set.
- [ ] Buttons: field_type `SUBMIT`, template in -80..-89; form has a button named for each `:REQUEST` it handles.
- [ ] Delete buttons use template -83, which asks first. A static field source replaces the question
      (`flag_default_value='Y'`; plain text without double quotes).
- [ ] Report link column aliased plain lowercase `_id` (hidden) or `id` (shown); row-link field uses template -50.
- [ ] The condition of a region uses page parameters (VARCHAR), not fields; a form needs them as hidden fields too.
- [ ] Report templates keep fields in a sibling `regionFields-<id>` div.
- [ ] Need a value back from DML (generated id)? `dml_selcel` CTE, not `dml_modify`.
- [ ] Hidden bind fields duplicated into every region whose source needs them.
- [ ] Dropdown option sources have two columns; their binds are VARCHAR.
- [ ] File is re-runnable: deletes own rows (children first), owns its own page rows, references (not creates) other files' pages.
- [ ] Sequences bumped past manual ids before `nextval` inserts (`select setval(...)` guard, see p2 file).
