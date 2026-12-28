// Follows doc/getting-started.md step by step. The columns, data, SQL and JavaScript come from that file, so what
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
const [CUSTOMERS, ORDERS, ORDER_COLUMNS, VALIDATION, REPORT, OPTIONS, FILTER, CONDITION, ...REST] = [...GUIDE.matchAll(/^( *)```(?:text|csv|sql|js)\n([\s\S]*?)^ *```/gm)]
  .map(([, indent, code]) => code.split('\n').map((line) => line.replace(indent, '')).join('\n').trim());
const MARK = 'created by b_091_getting_started.js';

let shop; // where the application runs: /run/<id>
let ids; // of the applications to remove afterwards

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

// The comment outlives a script that was stopped, so that the next run can clean up.
function remember({ sql }, id) {
  if (id) ids = `${ids},${id}`;
  sql(`comment on table shop_customer is '${MARK} ${ids}'`);
}

async function openSettings(page) {
  await page.goto(new URL(shop, page.url()).href);
  await go(page, link(page, 'Application'));
  await go(page, trail(page, 'Shop'));
}

function removeAll({ sql }) {
  const existing = sql("select coalesce(obj_description(to_regclass('shop_customer')), '') from pg_class where relname in ('shop_customer', 'shop_order') limit 1");
  const exists = sql("select count(*) from pg_class where relname in ('shop_customer', 'shop_order')") !== '0';
  if (exists && !existing.startsWith(MARK)) {
    throw new Error('this database has a table shop_customer or shop_order that is not from this script');
  }
  const remembered = existing.slice(MARK.length).trim() || ids;
  if (remembered) {
    execFileSync('bash', ['-c', `source ./verify-lib.bash && source ./wizard-lib.bash && sql "update application set name = '${MARK}' where id in (${remembered})" && delete_applications "${MARK}"`],
      { cwd: path.join(__dirname, '../verify'), stdio: ['ignore', 'ignore', 'pipe'] });
  }
  sql('drop table if exists shop_order, shop_customer');
}

run('doc/getting-started.md', {
  setup: () => {
    if (!CONDITION || REST.length) throw new Error('the guide no longer has the eight text, csv, sql and js blocks that this script expects');
  },
  cleanup: removeAll,
  checks: {
    '1. create the application and its first table': async (t) => {
      const page = await t.open('/');
      await go(page, button(page, 'Create Application'));
      await enter(page, { 'Application Name': 'Shop' });
      await go(page, button(page, 'Create and Choose a Table'));
      const id = new URL(page.url()).searchParams.get('applicationId');
      ids = id;
      await go(page, button(page, 'New Table'));
      await enter(page, { 'Table Name': 'Shop Customer', Columns: CUSTOMERS });
      await go(page, button(page, 'Review'));
      t.eq('a key is added', true, (await page.locator('body').innerText()).includes('id bigint generated'));
      await go(page, button(page, 'Create Table'));
      remember(t);
      await enter(page, { 'Page Name': 'Customers' });
      await go(page, button(page, 'Generate'));
      await go(page, button(page, 'Run Report'));
      shop = t.location(page);
      t.eq('address', true, shop.startsWith(`/run/${id}/`));

      for (const name of ['Ada', 'Grace']) {
        await go(page, menu(page, 'Customers'));
        await go(page, button(page, 'Create'));
        await enter(page, { Name: name });
        await go(page, button(page, 'Save'));
        t.eq(`saving ${name}`, 'Record created.', await messages(page));
      }
    },

    '2. make a table from a spreadsheet': async (t) => {
      const page = await t.open(shop);
      await go(page, link(page, 'Page from table'));
      await go(page, button(page, 'From a Spreadsheet'));
      await enter(page, { 'Table Name': 'Shop Order', Data: ORDERS });
      await go(page, button(page, 'Continue'));
      t.eq('proposed columns', 'Customer text\n"Ordered On" date\nAmount number\nShipped yes/no', await field(page, 'Columns').inputValue());
      await enter(page, { Columns: ORDER_COLUMNS });
      await go(page, button(page, 'Review'));
      await go(page, button(page, 'Create Table'));
      t.eq('orders', 'Ada|25.00,Grace|7.50', t.sql("select string_agg(name || '|' || amount, ',' order by o.id) from shop_order o join shop_customer c on c.id = o.customer"));
      await enter(page, { 'Page Name': 'Orders' });
      await go(page, button(page, 'Generate'));
      await go(page, button(page, 'Run Report'));
      t.eq('in the same application', shop.split('/')[2], t.location(page).split('/')[2]);
      await go(page, row(page, 'Ada').getByRole('cell').last());
      t.eq('customer', 'Ada', await field(page, 'Customer').locator('option:checked').innerText());
      t.eq('item types', 'date checkbox', `${await field(page, 'Ordered On').getAttribute('type')} ${await field(page, 'Shipped').getAttribute('type')}`);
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
      t.eq('for a new customer', 1, await button(tab, 'Save').count());
      t.eq('without a message', '', await messages(tab));
      await page.goto(new URL(shop, page.url()).href);
      await go(page, menu(page, 'Customers'));
      await page.getByRole('button', { name: 'Email', exact: true }).waitFor(); // the heading of the report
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
      for (const [amount, message] of [['-1', 'Amount must be more than 0.'], ['', 'Amount is required.|Amount must be more than 0.']]) {
        await enter(page, { Amount: amount });
        await go(page, button(page, 'Update'));
        t.eq(`amount ${amount}`, message, await messages(page));
      }
      t.eq('nothing is saved', '25.00', t.sql("select amount from shop_order o join shop_customer c on c.id = customer where name = 'Ada'"));
    },

    '5. add a report with a query and a filter': async (t) => {
      const page = await t.open(shop);
      await go(page, link(page, 'New page'));
      t.eq('page number', '5', await field(page, 'Page Number').inputValue());
      await enter(page, { 'Page Name': 'Open Orders' });
      await go(page, button(page, 'Save'));
      await go(page, button(page, 'Create region'));
      await enter(page, { 'Region Name': 'Open Orders', 'Region Source (SQL)': REPORT });
      await go(page, button(page, 'Save'));
      t.eq('saving the region', 'Region created.', await messages(page));
      await go(page, button(page, 'Fields'));
      await go(page, button(page, 'Create'));
      await enter(page, { 'Field Name': 'customer', Label: 'Customer', 'Item Type': 'Input Item - DropDown', 'Options or Value Source': OPTIONS });
      await go(page, button(page, 'Save'));
      t.eq('saving the drop-down', 'Field created.', await messages(page));
      await go(page, trail(page, 'Fields'));
      await go(page, button(page, 'Create'));
      await enter(page, { 'Field Name': 'Filter', 'Item Type': 'Input Item - Javascript Button', 'Default Value Source': FILTER });
      await go(page, button(page, 'Save'));
      t.eq('saving the button', 'Field created.', await messages(page));
      const fields = page.url();
      await go(page, trail(page, 'Open Orders'));

      const [report] = await Promise.all([page.context().waitForEvent('page'), button(page, 'Run page').click()]);
      t.watch(report);
      const customers = async () => (await report.locator('table tbody td:first-child').allInnerTexts()).sort().join();
      await t.eventually('all open orders', 'Ada,Grace', customers);
      t.eq('the filter agrees', 'All customers', await field(report, 'Customer').locator('option:checked').innerText());
      await enter(report, { Customer: 'Grace' });
      await go(report, button(report, 'Filter'));
      await t.eventually('those of one customer', 'Grace', customers);
      t.eq('the choice is kept', 'Grace', await field(report, 'Customer').locator('option:checked').innerText());
      await screenshot(report, 'shop-open-orders');
      await enter(report, { Customer: 'All customers' });
      await go(report, button(report, 'Filter'));
      await t.eventually('all again', 'Ada,Grace', customers);
      const inOrder = async () => (await report.locator('table tbody td:first-child').allInnerTexts()).join();
      for (const order of ['Ada,Grace', 'Grace,Ada']) {
        await report.getByRole('button', { name: 'Customer', exact: true }).click();
        await t.eventually('sorted by the heading', order, inOrder);
      }
      await report.getByRole('link', { name: 'Download CSV' }).waitFor();

      await openRow(t, page, 'Orders', 'Ada');
      const form = new URL(page.url()).pathname.split('/').pop();
      await page.goto(fields);
      await go(page, trail(page, 'Fields'));
      await go(page, button(page, 'Create'));
      await enter(page, { 'Field Name': 'order_link', 'Item Type': 'Link table rows to URL - Hidden', 'Default Value Source': `${form}?id=` });
      await go(page, button(page, 'Save'));
      t.eq('saving the link', 'Field created.', await messages(page));
      await report.reload();
      await go(report, row(report, 'Grace').getByRole('cell').last());
      t.eq('the row opens the order', 'Grace', await field(report, 'Customer').locator('option:checked').innerText());
    },

    '6. put it in the menu': async (t) => {
      const page = await t.open(shop);
      t.eq('menu before', 'Customers,Orders', (await page.locator('.summit-nav a').allInnerTexts()).join());
      await openSettings(page);
      await go(page, button(page, 'Navigation'));
      await go(page, button(page, 'Create entry'));
      await enter(page, { Text: 'Open Orders', 'Opens page': 'Open Orders (5)' });
      t.eq('the current menu is kept', true, await page.getByLabel('Keep the current menu').isChecked());
      await go(page, button(page, 'Save'));
      t.eq('saving', 'Navigation entry created.', await messages(page));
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
      await page.getByLabel('Shipped').check();
      await go(page, button(page, 'Update'));
      await openRow(t, page, 'Orders', 'Ada');
      t.eq('Delete for a shipped order', 0, await button(page, 'Delete').count());
      await go(page, menu(page, 'Open Orders'));
      await row(page, 'Grace').waitFor();
      t.eq('shipped order in the report', 0, await row(page, 'Ada').count());
    },

    '8. try a change on a copy': async (t) => {
      const page = await t.open(shop);
      await openSettings(page);
      await go(page, button(page, 'Copy'));
      await enter(page, { 'Application Name': 'Shop Test' });
      await go(page, button(page, 'Copy'));
      const copy = new URL(page.url()).searchParams.get('id');
      remember(t, copy);
      t.eq('its name', 'Shop Test', await field(page, 'Application Name').inputValue());
      await go(page, button(page, 'Delete with contents'));
      await enter(page, { 'Enter its number or name to confirm': 'Shop Test' });
      await go(page, button(page, 'Delete'));
      t.eq('applications left', 'Shop', t.sql(`select string_agg(name, ',') from application where id in (${ids})`));
      t.eq('orders left', '2', t.sql('select count(*) from shop_order'));
    },

    '9. export and import': async (t) => {
      const page = await t.open(shop);
      await openSettings(page);
      await go(page, button(page, 'Export'));
      const [download] = await Promise.all([page.waitForEvent('download'), button(page, 'Download').click()]);
      const file = await download.path();
      await page.goto(new URL('/', page.url()).href);
      await go(page, button(page, 'Import'));
      const [chooser] = await Promise.all([page.waitForEvent('filechooser'), button(page, 'Load from file').click()]);
      await chooser.setFiles(file);
      await t.eventually('the file is loaded', true, async () => (await field(page, 'Exported text').inputValue()).includes('Open Orders'));
      // Here the database is the same one, which has the number already
      await enter(page, { 'Application Number (blank: as exported)': t.sql('select summit_ide_next_application_num()'), 'Application Name (blank: as exported)': 'Shop Import' });
      await go(page, button(page, 'Import'));
      const id = new URL(page.url()).searchParams.get('id');
      remember(t, id);
      const start = t.sql(`select page_id from application_page where application_id = ${id} and page_num = 1`);
      await page.goto(new URL(`/run/${id}/${start}`, page.url()).href);
      t.eq('its menu', 'Customers,Orders,Open Orders', (await page.locator('.summit-nav a').allInnerTexts()).join());
    },

    '9. the backup has the application and its data': async (t) => {
      const env = process.env;
      const dump = execFileSync('pg_dump', ['-w', '-h', env.SUMMIT_DB_HOST || 'localhost', '-p', env.SUMMIT_DB_PORT || '5432', '-U', env.SUMMIT_DB_USER || 'summit',
        env.SUMMIT_DB_NAME || 'summit'], { encoding: 'utf8', maxBuffer: 1 << 30 });
      t.eq('data', true, /COPY public\.shop_customer .*\n1\tAda\t/.test(dump));
      t.eq('application', true, dump.includes('\tOpen Orders\t') && /\tShop[\t\n]/.test(dump));
    },
  },
});
