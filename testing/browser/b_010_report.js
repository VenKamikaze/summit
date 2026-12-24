// The applications list (-21000): table, search, pagination and row links, all built by
// summit-report.js from the JSON API.
const { run } = require('./lib');

const LIST = '/run/-20000/-21000';
const REGION = -21000;
const NAME = 'ZZ Browser Report';
const NUM = 999100;

run('Report regions in the browser', {
  setup: (t) => t.sql(`insert into application (id, application_num, name)
    select nextval('application_seq'), ${NUM} + n, '${NAME} ' || lpad(n::text, 2, '0') from generate_series(1, 12) n`),
  cleanup: (t) => t.sql(`delete from application where name like '${NAME}%'`),
  checks: {
    'the table is rendered with the rows of the query': async (t) => {
      const total = t.sql('select count(*) from application');
      const page = await t.open(LIST);
      await t.search(page, REGION, { rows: 0 });
      await t.eventually('number of rows', Number(total), () => t.rows(page, REGION).count());
      t.eq('row found by name', 1, await t.rows(page, REGION, `${NAME} 07`).count());
      t.eq('pagination text', `1 ${total} ${total}`, await t.pagination(page, REGION));
    },

    'search narrows the rows, Clear restores them': async (t) => {
      const page = await t.open(LIST);
      await t.rows(page, REGION).first().waitFor();
      const total = await t.rows(page, REGION).count();
      await t.search(page, REGION, { text: `${NAME} 1`, type: 'contains' });
      await t.eventually('rows found', 3, () => t.rows(page, REGION).count());
      await t.search(page, REGION, { text: `${NAME} 04`, type: 'exact' });
      await t.eventually('rows found by exact match', 1, () => t.rows(page, REGION).count());
      t.eq('the right one', 1, await t.rows(page, REGION, `${NAME} 04`).count());
      await page.locator(`[id="searchForm-${REGION}"]`).getByRole('button', { name: /^(Clear|Reset)$/ }).click();
      await t.eventually('rows after Clear', total, () => t.rows(page, REGION).count());
      t.eq('search text after Clear', '', await t.value(page, 'search'));
    },

    'a search without matches leaves a working report': async (t) => {
      const page = await t.open(LIST);
      await t.search(page, REGION, { text: 'zz no such application', type: 'contains' });
      await t.eventually('rows with an application', 0, () => t.rows(page, REGION, NAME).count());
      await t.search(page, REGION, { text: NAME, type: 'startsWith' });
      await t.eventually('rows found next', 12, () => t.rows(page, REGION, NAME).count());
    },

    'next and prev page through the rows': async (t) => {
      const page = await t.open(LIST);
      const next = page.locator(`[id="navNext-${REGION}"]`);
      const prev = page.locator(`[id="navPrev-${REGION}"]`);
      const names = () => t.rows(page, REGION).allInnerTexts()
        .then((rows) => rows.map((row) => (row.match(/ZZ Browser Report (\d+)/) || [])[1]).join(' '));

      await t.search(page, REGION, { text: NAME, type: 'startsWith', rows: 5 });
      await t.eventually('first page', '01 02 03 04 05', names);
      // The rows are the same before the search is done: applications of one's own come first
      await t.eventually('text on the first page', '1 5 12', () => t.pagination(page, REGION));
      t.eq('prev on the first page', false, await prev.isVisible());
      await next.click();
      await t.eventually('second page', '06 07 08 09 10', names);
      t.eq('text on the second page', '6 10 12', await t.pagination(page, REGION));
      await next.click();
      await t.eventually('last page', '11 12', names);
      t.eq('next on the last page', false, await next.isVisible());
      await prev.click();
      await t.eventually('back on the second page', '06 07 08 09 10', names);
      await t.search(page, REGION, { text: `${NAME} 1` });
      await t.eventually('a new search starts at its first page', '10 11 12', names);
    },

    'clicking a row opens its form': async (t) => {
      const page = await t.open(LIST);
      await t.rows(page, REGION, `${NAME} 03`).locator('td').last().click();
      await page.waitForURL(/\/-21100\?/);
      t.eq('name in the form', `${NAME} 03`, await t.value(page, 'name'));
      t.eq('number in the form', String(NUM + 3), await t.value(page, 'application_num'));
    },

    'markup in the data is shown as text': async (t) => {
      const name = `${NAME} <img src=x onerror=alert(1)> & "q"`;
      t.sql(`insert into application (id, application_num, name) values (nextval('application_seq'), ${NUM + 50}, '${name}')`);
      const page = await t.open(LIST);
      await t.search(page, REGION, { rows: 0 });
      await t.rows(page, REGION, name).first().waitFor();
      t.eq('dialogs', 0, t.dialogs.length);
    },
  },
});
