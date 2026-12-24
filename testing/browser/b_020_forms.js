// The IDE forms: creating, updating and deleting through real form posts, and what the
// browser does to field values on the way.
const { run } = require('./lib');

const APP_FORM = '/run/-20000/-21100';
const REGION_FORM = '/run/-20000/-23100';
const PAGES_REPORT = -20000;
const REGIONS_REPORT = -28001;
const NAME = 'ZZ Browser Form';
const NUM = 999120;

// Everything that HTML, JavaScript, URLs, SQL or Summit's own substitution could trip over.
const SPECIAL = `${NAME} <b>"it's"</b> & &amp; 100% +1 a=b;c,d:e \\n é 漢 \u{1F600} ##__DATA__## :id`;

const pages = `select id from page where name like '${NAME}%'`;
const regions = `select id from region where name like '${NAME}%'`;

// Parameters in the address of a page that have several values, or several joined with a comma.
const repeated = (page) => {
  const parameters = [...new URL(page.url()).searchParams];
  return parameters.filter(([name, value], i) => /,/.test(value) || parameters.findIndex((p) => p[0] === name) !== i).join(' ');
};
const DEMO_BRANCHES = '-30304, -30305'; // of the demo form of input items

function cleanup(t) {
  t.sql(`update page_processing set page_id = -30210 where id in (${DEMO_BRANCHES});
    delete from demo_item where title = '${NAME}'`);
  t.sql(`create temp table zz_sources as select source_id from region_source where region_id in (${regions});
    delete from region_source where region_id in (${regions});
    delete from source where id in (select source_id from zz_sources);
    delete from page_region where region_id in (${regions});
    delete from region where id in (${regions});
    delete from application_page where page_id in (${pages});
    delete from page where id in (${pages});
    delete from application where name like '${NAME}%' or application_num = ${NUM}`);
}

function setup(t) {
  t.sql(`insert into application (id, application_num, name) values (nextval('application_seq'), ${NUM}, '${NAME}');
    insert into page (id, template_id, name) select nextval('page_seq'), -100, '${NAME} Page ' || n from generate_series(1, 2) n;
    insert into application_page (id, application_id, page_id, page_num)
      select nextval('application_page_seq'), (select id from application where application_num = ${NUM}), id, row_number() over (order by name) from page where name like '${NAME}%'`);
}

const appId = (t) => t.sql(`select id from application where application_num = ${NUM}`);
const pageId = (t, n) => t.sql(`select id from page where name = '${NAME} Page ${n}'`);

run('Forms in the browser', {
  setup,
  cleanup,
  checks: {
    'Create, Save, Update and Delete an application': async (t) => {
      const page = await t.open('/run/-20000/-21000');
      await page.locator('[name="New with Details"]').click();
      await page.waitForURL(/\/-21100\?/);
      await page.locator('form [name="application_num"]').fill(String(NUM + 1));
      await page.locator('form [name="name"]').fill(`${NAME} New`);
      await t.submit(page, 'Save');
      t.eq('name after Save', `${NAME} New`, await t.value(page, 'name'));
      t.eq('Save is gone', 0, await page.locator('[name="Save"]').count());

      await page.locator('form [name="name"]').fill(`${NAME} Renamed`);
      await t.submit(page, 'Update');
      await t.rows(page, -21000, `${NAME} Renamed`).click();
      await page.waitForURL(/\/-21100\?/);
      await t.submit(page, 'Delete');
      t.eq('rows left', '0', t.sql(`select count(*) from application where application_num = ${NUM + 1}`));
    },

    'a page is renamed by way of the report and its overview': async (t) => {
      const page = await t.open(`/run/-20000/-20002?pageParams=applicationId:${appId(t)}`);
      await t.rows(page, PAGES_REPORT, `${NAME} Page 1`).click();
      await page.waitForURL(/\/-28000\?/);
      await page.locator('[name="Page settings"]').click();
      await page.waitForURL(/\/-20102\?/);
      await page.locator('form [name="name"]').fill(`${NAME} Page 1b`);
      await t.submit(page, 'Update');
      await page.waitForURL(/\/-28000\?/);
      await page.getByRole('navigation', { name: 'Breadcrumb' }).getByRole('link', { name: 'Pages' }).click();
      await t.rows(page, PAGES_REPORT, `${NAME} Page 1b`).waitFor();
      t.eq('rows of this application only', 2, await t.rows(page, PAGES_REPORT).count());
      t.sql(`update page set name = '${NAME} Page 1' where name = '${NAME} Page 1b'`);
    },

    'special characters survive a text field': async (t) => {
      const page = await t.open(`${APP_FORM}?pageParams=id:${appId(t)}`);
      await page.locator('form [name="name"]').fill(SPECIAL);
      await t.submit(page, 'Update');
      t.eq('stored value', SPECIAL, t.sql(`select name from application where application_num = ${NUM}`));
      await page.goto(new URL(`${APP_FORM}?pageParams=id:${appId(t)}`, page.url()).href);
      t.eq('value shown again', SPECIAL, await t.value(page, 'name'));
      t.eq('dialogs', 0, t.dialogs.length);
    },

    'special characters and line breaks survive a text area': async (t) => {
      const text = `select '</textarea><script>alert(1)</script>' as x,\n\n\t  '${SPECIAL.replace(/'/g, "''")}'\n  -- end`;
      const page = await t.open(`${REGION_FORM}?pageParams=id:0,pageId:${pageId(t, 1)}`);
      await page.locator('form [name="name"]').fill(`${NAME} Region`);
      await page.locator('form [name="region_num"]').fill('1');
      await page.locator('form [name="source"]').fill(text);
      await t.submit(page, 'Save');
      const id = t.sql(regions);
      t.eq('text area after Save', text, await t.value(page, 'source'));
      t.eq('stored value', text, t.sql(`select replace(source, chr(13), '') from source where id =
        (select source_id from region_source where region_id = ${id})`));

      await t.submit(page, 'Update');
      await t.rows(page, REGIONS_REPORT, `${NAME} Region`).click();
      await page.waitForURL(/\/-23100\?/);
      t.eq('text area after saving it unchanged', text, await t.value(page, 'source'));
      t.eq('dialogs', 0, t.dialogs.length);
    },

    'a page without a branch keeps a ticked checkbox': async (t) => {
      const row = `select to_jsonb(d) - 'id' - 'created_at' from demo_item d where title = '${NAME}'`;
      t.sql(`update page_processing set page_id = -30200 where id in (${DEMO_BRANCHES})`);
      const page = await t.open('/run/-10000/-30210?pageParams=id:0');
      await page.locator('[name="title"]').fill(NAME);
      await page.locator('[type="checkbox"][name="is_active"]').check();
      await page.locator('[type="checkbox"][name="is_featured"]').check();
      await page.locator('[type="radio"][name="priority"]').first().check();
      await t.submit(page, 'Save');
      const saved = t.sql(row);
      for (const time of ['first', 'second']) {
        t.eq(`parameters given twice before the ${time} update`, '', repeated(page));
        t.eq(`ticked before the ${time} update`, true, await page.locator('[type="checkbox"][name="is_active"]').isChecked());
        await t.submit(page, 'Update');
        t.eq(`message of the ${time} update`, 1, await page.locator('.summit-success').count());
        t.eq(`row after the ${time} update`, saved, t.sql(row));
      }
      t.eq('stored', 'Y|t', t.sql(`select is_active, is_featured from demo_item where title = '${NAME}'`));
    },

    'a refused form keeps what was typed': async (t) => {
      const page = await t.open(`${REGION_FORM}?pageParams=id:0,pageId:${pageId(t, 2)}`);
      await page.locator('form [name="name"]').fill('');
      // Not valid SQL, so nothing can be saved here.
      await page.locator('form [name="source"]').fill(`select '${NAME}'\n&lt;`);
      await t.submit(page, 'Save');
      t.eq('text area after the refusal', `select '${NAME}'\n&lt;`, await t.value(page, 'source'));
      t.eq('regions created', '0', t.sql(`select count(*) from page_region where page_id = ${pageId(t, 2)}`));
    },
  },
});
