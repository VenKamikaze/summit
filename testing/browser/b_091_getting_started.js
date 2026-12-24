// Follows doc/getting-started.md step by step. The SQL and JavaScript come from that file, so what
// is checked is what the reader enters. The checks build on each other: they are the chapters.
//
// Creates and drops the tables of the guide. If you followed it yourself in this database, the
// tables are yours, and this script leaves them alone and fails.
// SUMMIT_SCREENSHOT_DIR=<dir>: also takes the screenshots for doc/images.
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const { run } = require('./lib');

const GUIDE = fs.readFileSync(path.join(__dirname, '../../doc/getting-started.md'), 'utf8');
const [TABLES, VALIDATION, REPORT, OPTIONS, FILTER, CONDITION, ...REST] = [...GUIDE.matchAll(/^( *)```(?:sql|js)\n([\s\S]*?)^ *```/gm)]
  .map(([, indent, code]) => code.split('\n').map((line) => line.replace(indent, '')).join('\n').trim());
const MARK = 'created by b_091_getting_started.js';

let shop; // where the application runs: /run/<id>

const button = (page, name) => page.getByRole('button', { name, exact: true }).first();
const link = (page, name) => page.getByRole('link', { name, exact: true }).first();
const menu = (page, name) => page.getByRole('navigation', { name: 'Main' }).getByRole('link', { name, exact: true });
const trail = (page, name) => page.getByRole('navigation', { name: 'Breadcrumb' }).getByRole('link', { name, exact: true }).first();
const bar = (page) => page.getByRole('complementary', { name: 'Developer toolbar' });
const row = (page, cell) => page.getByRole('row').filter({ has: page.getByRole('cell', { name: cell, exact: true }) });

async function go(page, target) {
  await Promise.all([page.waitForNavigation(), target.click()]);
  await page.waitForLoadState('networkidle');
}

// The input with this label
const field = (page, label) => page.locator('.field', { has: page.locator('label').getByText(label, { exact: true }) })
  .locator('input, select, textarea').first();

async function enter(page, values) {
  for (const [label, value] of Object.entries(values)) {
    const input = field(page, label);
    if (await input.evaluate((element) => element.tagName) === 'SELECT') await input.selectOption({ label: value });
    else await input.fill(value);
  }
}

async function editRegion(page, name) {
  await bar(page).getByText('Edit region').click();
  await go(page, bar(page).getByRole('link', { name, exact: true }));
}

async function openRow(t, page, entry, cell) {
  await page.goto(new URL(shop, page.url()).href);
  await go(page, menu(page, entry));
  await go(page, row(page, cell).getByRole('cell').last());
}

const messages = (page) => page.locator('.summit-error, .summit-success').allInnerTexts().then((texts) => texts.join('|'));

async function screenshot(page, name) {
  if (!process.env.SUMMIT_SCREENSHOT_DIR) return;
  await page.setViewportSize({ width: 960, height: 560 });
  await page.screenshot({ path: path.join(process.env.SUMMIT_SCREENSHOT_DIR, `${name}.png`) });
}

function removeAll({ sql }) {
  const existing = sql("select coalesce(obj_description(to_regclass('shop_customer')), '') from pg_class where relname in ('shop_customer', 'shop_order') limit 1");
  const exists = sql("select count(*) from pg_class where relname in ('shop_customer', 'shop_order')") !== '0';
  if (exists && !existing.startsWith(MARK)) {
    throw new Error('this database has a table shop_customer or shop_order that is not from this script');
  }
  const id = existing.slice(MARK.length).trim();
  if (id) {
    execFileSync('bash', ['-c', `source ./verify-lib.bash && source ./wizard-lib.bash && sql "update application set name = '${MARK}' where id = ${id}" && delete_applications "${MARK}"`],
      { cwd: path.join(__dirname, '../verify'), stdio: ['ignore', 'ignore', 'pipe'] });
  }
  sql('drop table if exists shop_order, shop_customer');
}

run('doc/getting-started.md', {
  setup: (t) => {
    if (!CONDITION || REST.length) throw new Error('the guide no longer has the six sql and js blocks that this script expects');
    t.sql(TABLES);
    t.sql(`comment on table shop_customer is '${MARK}'`);
  },
  cleanup: removeAll,
  checks: {
    '2. create the application': async (t) => {
      const page = await t.open('/');
      await go(page, button(page, 'Create Application'));
      await enter(page, { 'Application Name': 'Shop' });
      await go(page, button(page, 'Create and Choose a Table'));
      shop = `/run/${new URL(page.url()).searchParams.get('applicationId')}`;
      t.sql(`comment on table shop_customer is '${MARK} ${shop.slice('/run/'.length)}'`);
      await enter(page, { Table: 'shop_customer', 'Page Name': 'Customers' });
      await go(page, button(page, 'Generate'));
      await go(page, button(page, 'Add Another Table'));
      await enter(page, { Table: 'shop_order', 'Page Name': 'Orders' });
      await go(page, button(page, 'Generate'));
      await go(page, button(page, 'Run Report'));
      t.eq('address', true, t.location(page).startsWith(`${shop}/`));
      shop = t.location(page);

      for (const name of ['Ada', 'Grace']) {
        await go(page, menu(page, 'Customers'));
        await go(page, button(page, 'Create'));
        await enter(page, { Name: name });
        await go(page, button(page, 'Save'));
        t.eq(`saving ${name}`, 'Record created.', await messages(page));
      }
      for (const [name, amount] of [['Ada', '25'], ['Grace', '7']]) {
        await go(page, menu(page, 'Orders'));
        await go(page, button(page, 'Create'));
        await enter(page, { Customer: name, Amount: amount });
        await go(page, button(page, 'Save'));
        t.eq(`order of ${name}`, 'Record created.', await messages(page));
      }
      await page.reload();
      await screenshot(page, 'shop-order-form');
    },

    '3. change a label': async (t) => {
      const page = await t.open(shop);
      await openRow(t, page, 'Customers', 'Ada');
      await editRegion(page, 'Customers');
      await go(page, button(page, 'Fields'));
      await go(page, row(page, 'email').getByRole('cell').last());
      await enter(page, { Label: 'E-mail address' });
      await go(page, button(page, 'Update'));
      await go(page, trail(page, 'Customers - Create / Edit'));
      const [tab] = await Promise.all([page.context().waitForEvent('page'), button(page, 'Run page').click()]);
      await field(tab, 'E-mail address').waitFor();
    },

    '4. add a validation': async (t) => {
      const page = await t.open(shop);
      await openRow(t, page, 'Orders', 'Ada');
      await go(page, link(page, 'Edit page'));
      await go(page, button(page, 'Create validation'));
      await enter(page, { 'Input is accepted if': 'The query returns the text true', Query: VALIDATION,
        'Error message': 'Amount must be more than 0.', 'Run when button pressed': 'Save, Update' });
      await go(page, button(page, 'Save'));
      t.eq('saving', 'Validation created.', await messages(page));

      await openRow(t, page, 'Orders', 'Ada');
      for (const [amount, message] of [['-1', 'Amount must be more than 0.'], ['x', 'Amount is not a valid number.|Amount must be more than 0.']]) {
        await enter(page, { Amount: amount });
        await go(page, button(page, 'Update'));
        t.eq(`amount ${amount}`, message, await messages(page));
      }
      t.eq('nothing is saved', '25.00', t.sql("select amount from shop_order o join shop_customer c on c.id = customer_id where name = 'Ada'"));
    },

    '5. add a report with a query and a filter': async (t) => {
      const page = await t.open(shop);
      await go(page, link(page, 'New page'));
      await enter(page, { 'Page Name': 'Open Orders', 'Page Number': '5' });
      await go(page, button(page, 'Save'));
      await go(page, button(page, 'Create region'));
      await enter(page, { 'Region Name': 'Open Orders', 'Region Source (SQL)': REPORT });
      await go(page, button(page, 'Save'));
      t.eq('saving the region', 'Region created.', await messages(page));
      await go(page, button(page, 'Fields'));
      await go(page, button(page, 'Create'));
      await enter(page, { 'Field Name': 'customer_id', Label: 'Customer', 'Field Type': 'Drop-Down Field', 'Field Template': 'Input Item - DropDown',
        'Options or Value From': 'Query of several rows (drop-down options)', 'Options or Value Source': OPTIONS });
      await go(page, button(page, 'Save'));
      t.eq('saving the drop-down', 'Field created.', await messages(page));
      await go(page, trail(page, 'Fields'));
      await go(page, button(page, 'Create'));
      await enter(page, { 'Field Name': 'Filter', 'Field Type': 'Submit Button', 'Field Template': 'Input Item - Javascript Button',
        'Default Value From': 'Fixed text', 'Default Value Source': FILTER });
      await go(page, button(page, 'Save'));
      t.eq('saving the button', 'Field created.', await messages(page));
      await go(page, trail(page, 'Open Orders'));

      const [report] = await Promise.all([page.context().waitForEvent('page'), button(page, 'Run page').click()]);
      t.watch(report);
      const customers = async () => (await report.locator('table tbody td:first-child').allInnerTexts()).sort().join();
      await t.eventually('all open orders', 'Ada,Grace', customers);
      await enter(report, { Customer: 'Grace' });
      await go(report, button(report, 'Filter'));
      await t.eventually('those of one customer', 'Grace', customers);
      t.eq('the choice is kept', 'Grace', await field(report, 'Customer').locator('option:checked').innerText());
      await screenshot(report, 'shop-open-orders');
      await enter(report, { Customer: 'All customers' });
      await go(report, button(report, 'Filter'));
      await t.eventually('all again', 'Ada,Grace', customers);
    },

    '6. put it in the menu': async (t) => {
      const page = await t.open(shop);
      t.eq('menu before', 'Customers,Orders', (await page.locator('.summit-nav a').allInnerTexts()).join());
      await go(page, link(page, 'Application'));
      await go(page, trail(page, 'Shop'));
      await go(page, button(page, 'Navigation'));
      for (const [text, target] of [['Customers', 'Customers (1)'], ['Orders', 'Orders (3)'], ['Open Orders', 'Open Orders (5)']]) {
        await go(page, button(page, 'Create entry'));
        await enter(page, { Text: text, 'Opens page': target });
        await go(page, button(page, 'Save'));
        t.eq(`entry ${text}`, 'Navigation entry created.', await messages(page));
      }
      await page.goto(new URL(shop, page.url()).href);
      t.eq('menu', 'Customers,Orders,Open Orders', (await page.locator('.summit-nav a').allInnerTexts()).join());
    },

    '7. show a button on a condition': async (t) => {
      const page = await t.open(shop);
      await openRow(t, page, 'Orders', 'Ada');
      await editRegion(page, 'Orders');
      await go(page, button(page, 'Fields'));
      await go(page, row(page, 'Delete').getByRole('cell').last());
      t.eq('the condition it has', 'Only if the query below finds a row', await field(page, 'Show the Field').locator('option:checked').innerText());
      await enter(page, { 'Condition Query': CONDITION });
      await go(page, button(page, 'Update'));
      await openRow(t, page, 'Orders', 'Ada');
      t.eq('Delete for an open order', 1, await button(page, 'Delete').count());
      await enter(page, { Shipped: 'Yes' });
      await go(page, button(page, 'Update'));
      await openRow(t, page, 'Orders', 'Ada');
      t.eq('Delete for a shipped order', 0, await button(page, 'Delete').count());
      await go(page, menu(page, 'Open Orders'));
      await row(page, 'Grace').waitFor();
      t.eq('shipped order in the report', 0, await row(page, 'Ada').count());
    },

    '8. the backup has the application and its data': async (t) => {
      const env = process.env;
      const dump = execFileSync('pg_dump', ['-w', '-h', env.SUMMIT_DB_HOST || 'localhost', '-p', env.SUMMIT_DB_PORT || '5432', '-U', env.SUMMIT_DB_USER || 'summit',
        env.SUMMIT_DB_NAME || 'summit'], { encoding: 'utf8', maxBuffer: 1 << 30 });
      t.eq('data', true, /COPY public\.shop_customer .*\n1\tAda\t/.test(dump));
      t.eq('application', true, dump.includes('\tOpen Orders\t') && dump.includes('\tShop\n'));
    },
  },
});
