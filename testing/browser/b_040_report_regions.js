// Report regions sharing a page work independently, and explain missing rows and failed
// requests; destructive buttons ask first. Uses the test application -19000, which is
// described in testing/verify/fixtures/runtime-fixture.bash.
const { run, fixture } = require('./lib');

const REPORTS = '/run/-19000/-19001';
const FORM = '/run/-19000/-19002';
const LINKED = -19010;
const UNLINKED = -19011;
const EMPTY = -19012;
const PLAIN = -19014; // template -102: no search form
const BROKEN_FILTER = -19041;

const region = (page, id) => page.locator(`[id="mustacheReportRegion-${id}"]`);
const nav = (page, id) => page.locator(`[id="mustacheReportNav-${id}"]`).textContent();
const names = async (page, id) => (await region(page, id).locator('tbody tr td:nth-child(2)').allTextContents()).join(', ');
const cursor = (locator) => locator.evaluate((element) => getComputedStyle(element).cursor);

async function openReports(t) {
  const page = await t.open(REPORTS);
  await t.eventually('rows of the first report', 15, () => t.rows(page, LINKED).count());
  await t.eventually('rows of the second report', 'unlinked 1, unlinked 2, unlinked 3', () => names(page, UNLINKED));
  await t.eventually('rows of the report without search form', 'plain 1, plain 2', () => names(page, PLAIN));
  return page;
}

run('Several report regions, and buttons that ask', {
  setup: () => fixture('runtime-fixture.bash', 'runtime_fixture_load'),
  cleanup: () => fixture('runtime-fixture.bash', 'runtime_fixture_remove'),
  checks: {
    'each region shows its own data and row range': async (t) => {
      const page = await openReports(t);
      t.eq('row range of the first report', '1 - 15 of 20', await nav(page, LINKED));
      t.eq('a report without search form has no total', '1 - 2', await nav(page, PLAIN));
      await region(page, EMPTY).locator('.report-empty').waitFor();
      t.eq('no rows are explained', 'No rows to show.', await region(page, EMPTY).locator('.report-empty').textContent());
      t.eq('and still have a header', 'id, name', (await region(page, EMPTY).locator('th').allTextContents()).join(', '));
      t.eq('but no row range', '', await nav(page, EMPTY));
    },

    'paging and searching one report leaves the other alone': async (t) => {
      const page = await openReports(t);
      await page.locator(`[id="navNext-${LINKED}"]`).click();
      await t.eventually('second page', 'linked 16, linked 17, linked 18, linked 19, linked 20', () => names(page, LINKED));
      t.eq('its row range', '16 - 20 of 20', await nav(page, LINKED));
      t.eq('no next link on the last page', 0, await page.locator(`[id="navNext-${LINKED}"]`).count());
      t.eq('second report after paging the first', 3, await t.rows(page, UNLINKED).count());

      await t.search(page, LINKED, { text: 'linked 3' });
      await t.eventually('a search starts at the first page', 'linked 3', () => names(page, LINKED));
      t.eq('second report after searching the first', 3, await t.rows(page, UNLINKED).count());

      await page.locator(`[id="searchForm-${UNLINKED}"] [name="search"]`).fill('unlinked 2');
      await page.keyboard.press('Enter');
      await t.eventually('second report searches its own data', 'unlinked 2', () => names(page, UNLINKED));
      t.eq('first report after searching the second', 'linked 3', await names(page, LINKED));

      await t.search(page, LINKED, { text: '<i>zz' });
      await region(page, LINKED).locator('.report-empty').waitFor();
      t.eq('no match is explained', 'No rows match your search.', await region(page, LINKED).locator('.report-empty').textContent());

      const form = page.locator(`[id="searchForm-${LINKED}"]`);
      await form.getByRole('button', { name: 'Clear' }).click();
      await t.eventually('rows after Clear', 15, () => t.rows(page, LINKED).count());
      t.eq('search text after Clear', '', await form.locator('[name="search"]').inputValue());
      t.eq('second report after clearing the first', 'unlinked 2', await names(page, UNLINKED));

      await t.search(page, LINKED, { rows: 0 });
      await t.eventually('all rows on request', '1 - 20 of 20', () => nav(page, LINKED));
    },

    'only rows with a link look and act like one': async (t) => {
      const page = await openReports(t);
      t.eq('cursor on a row without a link', 'default', await cursor(t.rows(page, UNLINKED).first()));
      await t.rows(page, UNLINKED).first().click();
      t.eq('address after clicking it', REPORTS, t.location(page));
      t.eq('cursor on a linked row', 'pointer', await cursor(t.rows(page, LINKED).first()));
      await t.rows(page, LINKED).nth(6).click();
      await page.waitForURL(/-19002/);
      t.eq('address after clicking a linked row', `${FORM}?name=7`, t.location(page));
    },

    'rows can be opened with the keyboard': async (t) => {
      const page = await openReports(t);
      await t.rows(page, LINKED).nth(1).focus();
      await page.keyboard.press('Enter');
      await page.waitForURL(/-19002/);
      t.eq('address', `${FORM}?name=2`, t.location(page));
    },

    'Delete asks, and only submits when confirmed': async (t) => {
      const page = await t.open(`${FORM}?name=browser`);
      let posts = 0;
      page.on('request', (request) => { if (request.method() === 'POST') posts += 1; });
      t.acceptDialogs = false;
      await page.locator('[name="Delete"]').click();
      t.eq('question', 'Delete: are you sure? This cannot be undone.', t.dialogs.join('|'));
      // A submit would be under way by now; reading the page back gives it time to show.
      await page.waitForLoadState('networkidle');
      t.eq('submits after cancelling', 0, posts);
      t.eq('the form is left as it was', 'browser', await t.value(page, 'name'));
      t.acceptDialogs = true;
      await t.submit(page, 'Delete');
      t.eq('submits after confirming', 1, posts);
    },

    'text outside ASCII survives a form that redirects to itself': async (t) => {
      const page = await t.open(FORM);
      await page.locator('form [name="name"]').fill('Größe → 日本 €');
      await t.submit(page, 'Save');
      t.eq('value', 'Größe → 日本 €', await t.value(page, 'name'));
    },

    'a region that cannot be rendered does not affect the others': async (t) => {
      const page = await openReports(t);
      const error = page.locator('.summit-error', { hasText: 'zz_no_such_table' });
      t.eq('regions with an error', 1, await error.count());
      t.eq('it names the region', true, (await error.innerText()).includes("In region 'ZZ <Broken>'"));
    },

    'a failed data request is explained in the region': async (t) => {
      t.expected.push(/\/api\/filter\/json\/-19041/);
      const page = await t.open('/run/-19000/-19004');
      const message = await region(page, BROKEN_FILTER).locator('.report-error').textContent();
      t.eq('says what failed', true, message.startsWith('This report could not be loaded. division by zero'));
      t.eq('and where', true, message.includes("region 'ZZ Fails Later'"));
      const unusable = await page.locator('#regionError--19040').textContent();
      t.eq('SQL that no report can use is refused by the page itself', true, unusable.includes('WITH clause'));
    },

    'an unreachable server is explained in the region': async (t) => {
      t.expected.push(/\/api\/filter\//);
      const page = await t.open(FORM);
      await page.route('**/api/filter/**', (route) => route.abort());
      await page.goto(new URL(REPORTS, page.url()).href);
      t.eq('message', 'This report could not be loaded. The server could not be reached.',
        await region(page, LINKED).locator('.report-error').textContent());
    },
  },
});
