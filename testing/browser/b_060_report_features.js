// What every report offers: sorting, searching, readable values, CSV download, and finding it all
// again after going back. Uses the test application -17000, which is described in
// testing/verify/fixtures/reports-fixture.bash.
const fs = require('fs');
const { run, fixture } = require('./lib');

const PAGE = '/run/-17000/-17001?max=9';
const REPORT = -17010;
const MANY = -17011; // 10001 rows, hidden key

const region = (page, id) => page.locator(`[id="mustacheReportRegion-${id}"]`);
const nav = (page, id) => page.locator(`[id="mustacheReportNav-${id}"]`).innerText();
const heading = (page, id, name) => region(page, id).getByRole('button', { name, exact: true });
const ariaSort = (page, id, name) => region(page, id).locator('th', { hasText: name }).getAttribute('aria-sort');
const first = async (page, id) => (await region(page, id).locator('tbody tr td:first-child').allTextContents()).join(',');
const cell = (page, row, column) => region(page, REPORT).locator('tbody tr').nth(row).locator('td').nth(column);

async function open(t, options) {
  const page = await t.open(PAGE, options);
  await t.eventually('rows', '1,2,3,4,5,6', () => first(page, REPORT));
  await t.eventually('rows of the second report', '1 - 15 of 10001', () => nav(page, MANY));
  return page;
}

async function download(page, id) {
  const [file] = await Promise.all([page.waitForEvent('download'),
    page.locator(`[id="reportTools-${id}"]`).getByRole('link', { name: 'Download CSV' }).click()]);
  return { name: file.suggestedFilename(), text: fs.readFileSync(await file.path(), 'utf8') };
}

run('Report features in the browser', {
  setup: () => fixture('reports-fixture.bash', 'reports_fixture_load'),
  cleanup: () => fixture('reports-fixture.bash', 'reports_fixture_remove'),
  checks: {
    'a heading sorts up, down and not at all': async (t) => {
      const page = await open(t);
      await heading(page, REPORT, 'Amount').click();
      await t.eventually('ascending', '6,2,3,1,4,5', () => first(page, REPORT));
      t.eq('is told', 'ascending', await ariaSort(page, REPORT, 'Amount'));
      await heading(page, REPORT, 'Amount').click();
      await t.eventually('descending', '4,1,2,3,6,5', () => first(page, REPORT));
      t.eq('is told', 'descending', await ariaSort(page, REPORT, 'Amount'));
      await heading(page, REPORT, 'Amount').click();
      await t.eventually('own order', '1,2,3,4,5,6', () => first(page, REPORT));
      t.eq('is told', null, await ariaSort(page, REPORT, 'Amount'));
      t.eq('json has no order, so no button', 0, await heading(page, REPORT, 'Data').count());
    },

    'sorting works with the keyboard, which stays on the heading': async (t) => {
      const page = await open(t);
      await heading(page, REPORT, 'Due').focus();
      await page.keyboard.press('Enter');
      await t.eventually('ascending', '3,2,1,4,5,6', () => first(page, REPORT));
      await page.keyboard.press('Enter');
      await t.eventually('descending', '4,1,2,3,5,6', () => first(page, REPORT));
    },

    'sort, search and page work together': async (t) => {
      const page = await open(t);
      await heading(page, MANY, 'Name').click();
      await t.eventually('sorted up', 'row 1', async () => (await first(page, MANY)).split(',')[0]);
      await heading(page, MANY, 'Name').click();
      await t.eventually('sorted down', 'row 9999', async () => (await first(page, MANY)).split(',')[0]);
      await page.locator(`[id="searchInput-${MANY}"]`).fill('ROW 10');
      await page.keyboard.press('Enter');
      await t.eventually('matches, whatever their case', '1 - 15 of 113', () => nav(page, MANY));
      t.eq('are described', 'Search: contains “ROW 10” (113 rows)', await page.locator(`[id="reportStatus-${MANY}"]`).innerText());
      t.eq('and still sorted', 'row 1099', (await first(page, MANY)).split(',')[0]);
      await page.locator(`[id="navNext-${MANY}"]`).click();
      await t.eventually('second page', '16 - 30 of 113', () => nav(page, MANY));
      t.eq('goes on where the first ended', 'row 1085', (await first(page, MANY)).split(',')[0]);
      await heading(page, MANY, 'Name').click();
      await t.eventually('another order starts at the first page', '1 - 15 of 113', () => nav(page, MANY));
      await page.locator(`[id="searchRows-${MANY}"]`).selectOption('200');
      await t.eventually('the number of rows applies at once', '1 - 113 of 113', () => nav(page, MANY));
      t.eq('the other report is as it was', '1,2,3,4,5,6', await first(page, REPORT));
    },

    'typed text does not count until it is searched for': async (t) => {
      const page = await open(t);
      await page.locator(`[id="searchInput-${MANY}"]`).fill('nothing like this');
      await page.locator(`[id="navNext-${MANY}"]`).click();
      await t.eventually('second page', '16 - 30 of 10001', () => nav(page, MANY));
    },

    'values are readable': async (t) => {
      const page = await open(t);
      t.eq('booleans', 'Yes,No,', [await cell(page, 0, 4).innerText(), await cell(page, 1, 4).innerText(), await cell(page, 4, 4).innerText()].join(','));
      t.eq('line breaks', 'two\nlines', await cell(page, 1, 6).innerText());
      t.eq('markup is text', '<b>bold</b> & "q"', await cell(page, 2, 6).innerText());
      t.eq('numbers to the right', 'right', await cell(page, 0, 2).evaluate((e) => getComputedStyle(e).textAlign));
      t.eq('a blank cell', '', await cell(page, 4, 1).innerText());
      const note = cell(page, 3, 6);
      t.eq('a long text is cut', false, (await note.innerText()).includes('END'));
      await note.getByRole('button', { name: 'Show all' }).click();
      t.eq('and shown on request', true, (await note.innerText()).includes('END'));
      t.eq('without opening the row', PAGE, t.location(page));
      await note.getByRole('button', { name: 'Show less' }).click();
      t.eq('and cut again', false, (await note.innerText()).includes('END'));
    },

    'a key called _id links rows but is not shown': async (t) => {
      const page = await open(t);
      t.eq('headings', 'Name', (await region(page, MANY).locator('th').allTextContents()).join(','));
      await region(page, MANY).getByRole('link', { name: 'row 3', exact: true }).click();
      await page.waitForURL(/-17002/);
      t.eq('address', '/run/-17000/-17002?bad=-1&key=3', t.location(page));
    },

    'the CSV file is what the report shows, on all pages': async (t) => {
      const page = await open(t);
      await heading(page, REPORT, 'Amount').click();
      await t.search(page, REPORT, { text: 'B', rows: 5 });
      await t.eventually('rows', '2,3,1', () => first(page, REPORT));
      const file = await download(page, REPORT);
      t.eq('contents', '\uFEFFid,Name,Amount,Due,Active,Data,Note\r\n2,abc,-2.5,2026-01-09,No,,"two\nlines"\r\n3,a_c,-2.5,2025-12-31,Yes,,"<b>bold</b> & ""q"""\r\n1,b 10%,10,2026-01-10,Yes,"{""a"": 1}",\'=1+1\r\n',
        file.text);
      const cut = await download(page, MANY);
      t.eq('file name', 'ZZ Many.csv', cut.name);
      t.eq('last line of a cut file', 'Only the first 10000 rows are included.', cut.text.trimEnd().split('\r\n').pop());
      t.eq('a cut is announced on the page too', 'Download CSV (only the first 10000 of 10001 rows)', await page.locator(`[id="reportTools-${MANY}"]`).innerText());
      await t.search(page, MANY, { text: 'zz' });
      await t.eventually('nothing to download', '', () => page.locator(`[id="reportTools-${MANY}"]`).textContent());
    },

    'going back finds search, sort and page as they were': async (t) => {
      const page = await open(t);
      await t.search(page, MANY, { text: '99', type: 'endsWith', rows: 10 });
      await t.eventually('matches', '1 - 10 of 100', () => nav(page, MANY));
      await heading(page, MANY, 'Name').click();
      await t.eventually('sorted', 'row 1099', async () => (await first(page, MANY)).split(',')[0]);
      await page.locator(`[id="navNext-${MANY}"]`).click();
      await t.eventually('second page', '11 - 20 of 100', () => nav(page, MANY));
      const rows = await first(page, MANY);
      await region(page, MANY).locator('tbody tr').nth(2).click();
      await page.waitForURL(/-17002/);
      await page.goBack();
      await t.eventually('rows after going back', rows, () => first(page, MANY));
      t.eq('row range', '11 - 20 of 100', await nav(page, MANY));
      t.eq('search form', '99 endsWith', `${await page.locator(`[id="searchInput-${MANY}"]`).inputValue()} ${await page.locator(`[id="filterType-${MANY}"]`).inputValue()}`);
      t.eq('sort', 'ascending', await ariaSort(page, MANY, 'Name'));
      await page.reload();
      await t.eventually('rows after a reload', rows, () => first(page, MANY));
      await page.goto(new URL(PAGE, page.url()).href + '&x=1');
      await t.eventually('opened anew it starts afresh', '1 - 15 of 10001', () => nav(page, MANY));
    },

    'a sort column that is renamed is forgotten': async (t) => {
      t.expected.push(/\/api\/filter\/json\/-17010.*_sortColumn/);
      const setUp = (template, name) => t.sql(`update region set template_id = ${template} where id = ${REPORT};
        update source set source = regexp_replace(source, 'name as "[A-Za-z]*"', 'name as "${name}"') where id = ${REPORT}`);
      try {
        for (const template of [-200, -102]) {
          setUp(template, 'Name');
          const page = await open(t);
          await heading(page, REPORT, 'Name').click();
          await t.eventually('sorted', '3,2,1,4,6,5', () => first(page, REPORT));
          setUp(template, 'Title');
          await page.reload();
          await t.eventually('own order', '1,2,3,4,5,6', () => first(page, REPORT));
          await heading(page, REPORT, 'Title').click();
          await t.eventually('sorted by the new name', '3,2,1,4,6,5', () => first(page, REPORT));
          await page.close();
        }
      } finally {
        setUp(-200, 'Name');
      }
    },

    'a page that is gone leads to the last one there is': async (t) => {
      const page = await open(t);
      await t.search(page, REPORT, { rows: 5 });
      await t.eventually('first page', '1 - 5 of 6', () => nav(page, REPORT));
      await page.locator(`[id="navNext-${REPORT}"]`).click();
      await t.eventually('second page', '6 - 6 of 6', () => nav(page, REPORT));
      t.sql('delete from zz_verify_reports where id = 6');
      await page.reload();
      await t.eventually('first page again', '1 - 5 of 5', () => nav(page, REPORT));
      t.sql("insert into zz_verify_reports values (6, 'zz', -1000, null, null, null, '')");
    },

    'a phone shows it all without scrolling the page sideways': async (t) => {
      const page = await open(t, { phone: true });
      const [content, screen] = await page.evaluate(() => [document.documentElement.scrollWidth, document.documentElement.clientWidth]);
      t.eq('width', screen, content);
    },
  },
});
