# Summit

Summit is a Free/Libre and Open Source rapid application development tool, modelled on Oracle Application Express (APEX).
Web applications are data, not code: pages, reports, forms, validations and processing are rows in database tables, and Summit renders and
runs them. It is built with Java 17 and Spring Boot, and uses PostgreSQL.

Applications are built in the **Summit IDE**, which is itself a Summit application. From the list of applications you work your way down
through an application's pages, the regions on a page and the fields in a region.

The fastest way to a running application starts from data: under **Tables**, choose **From a Spreadsheet**, paste the cells, check the
column types, and create a report and a form for the new table. See the [authoring guide](doc/metadata-authoring-guide.md#shortcut-generate-the-pages-from-a-table).

## Quick start

You need a JDK (17 or later), Maven, `psql`, and a running PostgreSQL server. On Arch Linux, where a new server has to be initialised and started
once:

```bash
sudo pacman -S jdk17-openjdk maven postgresql
sudo -iu postgres initdb --locale=C.UTF-8 --encoding=UTF8 -D /var/lib/postgres/data
sudo systemctl enable --now postgresql
```

Then:

```bash
git clone https://github.com/VenKamikaze/summit.git
cd summit
./run-ide.bash
```

This creates the database if it does not exist (asking for your sudo password, to act as the `postgres` user), builds Summit and runs it.
Then open the IDE at http://localhost:8080/run/-20000/-21000.

New to Summit? [Getting started](doc/getting-started.md) builds a small application step by step.

To use a PostgreSQL container instead of a local server, with docker or podman:

```bash
./run-ide.bash --container
```

This needs no local server, only `psql`: skip the `initdb` and `systemctl` steps above.

The IDE is open to anyone who can reach the port, and lets them change every application and run any SQL. Read
[Publishing an application](#publishing-an-application) before you let others reach it.

### Settings

Set these in the environment for `run-ide.bash`, the database script and the tests:

| Variable | Default |
| --- | --- |
| `SUMMIT_DB_HOST`, `SUMMIT_DB_PORT`, `SUMMIT_DB_NAME`, `SUMMIT_DB_USER` | `localhost`, `5432`, `summit`, `summit` |
| `SUMMIT_DB_PASSWORD` | `summit_dev` |
| `SUMMIT_ADMIN_PASSWORD` | the `postgres` password; only needed to create a database on a remote or containerised server |
| `SUMMIT_PORT` (`run-ide.bash` only) | `8080` |

## Upgrading

After updating the source, stop Summit, make a backup and upgrade the database:

```bash
pg_dump -h localhost -U summit -f summit-backup.sql summit
./run-ide.bash --upgrade
```

This applies the schema changes that the database does not have yet and reloads the IDE. Your own applications are kept, and it is safe to
repeat. Without `--upgrade`, `run-ide.bash` stops if the database is older than the source.

An upgrade may replace the default templates (those with ids below 0), and your edits to them. To change one, copy it to a template with an id of your
own and use that.

The database can also be managed on its own with `src/main/resources/sql/postgres/create.bash`:

```bash
create.bash install          # new database; refuses to touch one that has tables
create.bash upgrade          # schema changes, then the IDE
create.bash reload           # the IDE pages only
create.bash install --drop   # start again from nothing; asks for confirmation
create.bash status           # does the database need an install or an upgrade?
create.bash --help
```

## Publishing an application

The Summit IDE runs on the same server as the applications built with it, and by default it is open: anyone who can reach the server can change
every application and run any SQL as the database user. Before others can reach it, set at least:

| Property | Environment variable | Production | Shared development server |
| --- | --- | --- | --- |
| `summit.ide.access` | `SUMMIT_IDE_ACCESS` | `disabled` (the IDE is answered with 404) | `login` |
| `summit.ide.username` | `SUMMIT_IDE_USERNAME` | | default: `developer` |
| `summit.ide.password` | `SUMMIT_IDE_PASSWORD` | | required, at least 12 characters |
| `summit.home-path` | `SUMMIT_HOMEPATH` | your start page, e.g. `/run/1/2` | |
| `spring.datasource.password` | `SPRING_DATASOURCE_PASSWORD` | not the default | not the default |

Set passwords in the environment or in an `application.yaml` in the working directory that only the server's user can read. Do not pass them as
arguments: other users of the machine can see those. For the IDE password, use a bcrypt hash, made with `htpasswd -nBC 12 developer` (the part after
the colon). The single quotes matter, because the shell would replace the parts that start with `$`:

```bash
export SUMMIT_IDE_ACCESS=login
export SUMMIT_IDE_PASSWORD='{bcrypt}$2y$12$...the rest of the hash...'
```

**Check it after every deployment**: open `/run/-20000/-21000` on the published address, without being logged in. It must show the login page or a 404,
never the list of applications. The log also has a line `Access to the Summit IDE: ...` at every start.

- Without a login, users do not see error details such as SQL and table names. `summit.show-error-details` overrides that.
- An application is public until you require a login: open it in the IDE and choose **Users and access**. There you create its users,
  give them roles, and can open or close single pages. Everything else in it, reports included, then needs the login too. Its users log
  in at `/app-login/<application id>`; that never gives them access to the IDE. Try it without being logged in.
- Pages of an application have a bar at the bottom that leads to the IDE, for those who may use it. `summit.dev-toolbar=false` removes it.
- `server.address` (`SERVER_ADDRESS`) is the network address Summit listens on; the default is all of them. `127.0.0.1` keeps other machines out, but
  not the visitors of a proxy on the same machine: behind a proxy, the IDE needs `login` or `disabled` just the same.
- Use HTTPS. If a proxy does that, set `server.forward-headers-strategy=native`, so that redirects and cookies use https too.
- Nothing limits the number of login attempts to the IDE. Do not put a server with `login` on the internet without a proxy that does. For
  the users of applications, after 5 failed attempts only one a minute is let through per user name, on each server. A proxy that
  limits requests per address is still useful.

## Tests

```bash
mvn test                             # unit tests; one of them needs the database summit on localhost
./testing/verify/run-verify.bash     # pages, forms and database state, over HTTP
./testing/browser/run-browser.bash   # JavaScript behaviour, in a real browser
```

The last two need Summit to be running, and accept part of a script's name to run only that script. The browser tests need node and Playwright, and
are skipped without them. They create and remove their own rows, so use a development database.

## Documentation

- [doc/getting-started.md](doc/getting-started.md): a tutorial, from two tables to a running application
- [doc/metadata-authoring-guide.md](doc/metadata-authoring-guide.md): writing pages, reports and forms as SQL
- [doc/ide-plan.md](doc/ide-plan.md): how the IDE is built, and what is planned
- [CLAUDE.md](CLAUDE.md): architecture, data model and conventions

## Reporting example

These screenshots show the reporting functionality with the demo application from `src/main/resources/sql/postgres/test_dml.sql`, which is installed by
default.

1) Hit application '1', page '2' (http://localhost:8080/run/1/2) and you should see this screen:
![Screenshot](https://raw.github.com/VenKamikaze/summit/master/doc/screenshots/summit-intro-1.png)

2a) Out of the box, Summit provides pagination capability as we can see if we change the 'rows' drop-down to '5' and hit the 'Go' button:
![Screenshot](https://raw.github.com/VenKamikaze/summit/master/doc/screenshots/summit-intro-2a.png)

2b) Page 2 when hitting the blue 'next' arrow
![Screenshot](https://raw.github.com/VenKamikaze/summit/master/doc/screenshots/summit-intro-2b.png)

3) Summit provides filtering capability across all columns in a report:
![Screenshot](https://raw.github.com/VenKamikaze/summit/master/doc/screenshots/summit-intro-3.png)

4) Plus a few basic filtering options (exact match, contains, starts with, ends with):
![Screenshot](https://raw.github.com/VenKamikaze/summit/master/doc/screenshots/summit-intro-4.png)

5) In it's current state, Summit can link off to other pages on selection/clicking of a row. This can be customised with some minimal changes to the example client side javascript code included in test_dml.sql.
