// Fields in a report region that the user can fill in filter the report.
// Uses the application of testing/verify/fixtures/lending-fixture.bash.
const { run, fixture } = require('./lib');

const PAGE = '/run/-17500/-17502';
const REPORT = -17502;
const ids = async (page) => (await page.locator(`[id="mustacheReportRegion-${REPORT}"] tbody tr td:first-child`).allTextContents()).join(',');
const status = (page) => page.locator('select[name="status"]');
const person = (page) => page.locator('input[name="person"]');
const csv = (page) => page.getByRole('link', { name: 'Download CSV' }).getAttribute('href');

run('Report filters in the browser', {
  setup: () => fixture('lending-fixture.bash', 'lending_fixture_load'),
  cleanup: () => fixture('lending-fixture.bash', 'lending_fixture_remove'),
  checks: {
    'a filter applies when it is changed': async (t) => {
      const page = await t.open(PAGE);
      await t.eventually('all rows at first', '1,2,3', () => ids(page));
      await status(page).selectOption('lent');
      await t.eventually('the chosen option', '1,2', () => ids(page));
      await person(page).fill('Bo');
      await page.keyboard.press('Enter');
      await t.eventually('with a text', '2', () => ids(page));
      t.eq('the CSV has the same rows', true, /status=lent/.test(await csv(page)) && /person=Bo/.test(await csv(page)));
      await person(page).fill('Nobody');
      await page.getByRole('button', { name: 'Go' }).click();
      await page.getByText('No rows match your search.').waitFor();
      await page.getByRole('button', { name: 'Clear' }).click();
      await t.eventually('Clear clears them too', '1,2,3', () => ids(page));
      t.eq('and shows it', '', await status(page).inputValue());
    },

    'they are kept on a reload, and win over the address': async (t) => {
      const page = await t.open(`${PAGE}?status=returned`);
      await t.eventually('from the address', '3', () => ids(page));
      await status(page).selectOption('');
      await t.eventually('all', '1,2,3', () => ids(page));
      await status(page).selectOption('lent');
      await t.eventually('another option', '1,2', () => ids(page));
      await page.reload();
      await t.eventually('after a reload', '1,2', () => ids(page));
      t.eq('the filter shows it', 'lent', await status(page).inputValue());
    },
  },
});
