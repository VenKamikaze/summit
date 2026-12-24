// The developer toolbar on the pages of an application (testing/verify/t_200 checks its links).
const { run, fixture } = require('./lib');

const FORM = '/run/-19000/-19002';
const REPORTS = '/run/-19000/-19001';

const bar = (page) => page.getByRole('complementary', { name: 'Developer toolbar' });
const toggle = (page) => bar(page).getByRole('button');
const link = (page, name) => bar(page).getByRole('link', { name, exact: true });

run('Developer toolbar', {
  setup: () => fixture('runtime-fixture.bash', 'runtime_fixture_load'),
  cleanup: () => fixture('runtime-fixture.bash', 'runtime_fixture_remove'),
  checks: {
    'it does not move or change the page': async (t) => {
      const page = await t.open(FORM);
      const layout = () => page.evaluate(() => JSON.stringify([document.documentElement.scrollHeight,
        ...[...document.querySelectorAll('header, main, form, input')].map((e) => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width, r.height]; })]));
      const fields = () => page.locator('form').evaluate((form) => [...new FormData(form).keys()].join());
      t.eq('shown', true, await link(page, 'Edit page').isVisible());
      const [layoutWith, fieldsWith] = [await layout(), await fields()];
      await bar(page).evaluate((element) => element.remove());
      t.eq('layout', await layout(), layoutWith);
      t.eq('submitted fields', await fields(), fieldsWith);
    },

    'collapsing it is remembered': async (t) => {
      const page = await t.open(FORM);
      await toggle(page).click();
      t.eq('links are hidden', false, await link(page, 'Edit page').isVisible());
      t.eq('state', 'false', await toggle(page).getAttribute('aria-expanded'));
      await page.goto(new URL(REPORTS, page.url()).href);
      t.eq('still hidden on the next page', false, await link(page, 'Edit page').isVisible());
      await toggle(page).click();
      await page.reload();
      t.eq('shown again', true, await link(page, 'Edit page').isVisible());
    },

    'the keyboard reaches a region, which is marked': async (t) => {
      const page = await t.open(REPORTS);
      const list = bar(page).locator('summary');
      await list.focus();
      await page.keyboard.press('Enter');
      await page.keyboard.press('Tab');
      t.eq('marked region', 'regionFields--19010', await page.locator('.summit-dev-region .regionContent').first().getAttribute('id'));
      await page.keyboard.press('Escape');
      t.eq('the list is closed', false, await link(page, 'ZZ Linked').isVisible());
      t.eq('and has the focus', true, await list.evaluate((element) => element === document.activeElement));
      t.eq('nothing is marked', 0, await page.locator('.summit-dev-region').count());
      await page.keyboard.press('Enter');
      await link(page, 'ZZ <Broken>').press('Enter');
      await page.waitForURL(/-23100\?/);
      t.eq('region form', 'ZZ <Broken>', await t.value(page, 'name'));
    },

    'on a phone it starts collapsed, and fits': async (t) => {
      const page = await t.open(REPORTS, { phone: true });
      t.eq('links', false, await link(page, 'Edit page').isVisible());
      await toggle(page).click();
      await bar(page).locator('summary').click();
      for (const name of ['Edit page', 'New page', 'ZZ Plain']) {
        const box = await link(page, name).boundingBox();
        t.eq(`${name} is on the screen`, true, box.x >= 0 && box.x + box.width <= 375 && box.y >= 0 && box.y + box.height <= 740);
      }
      const [content, screen] = await page.evaluate(() => [document.documentElement.scrollWidth, document.documentElement.clientWidth]);
      t.eq('width of the page', screen, content);
    },

    'it is not printed': async (t) => {
      const page = await t.open(FORM);
      await page.emulateMedia({ media: 'print' });
      t.eq('visible', false, await bar(page).isVisible());
    },

    'an error page leads to the cause': async (t) => {
      t.expected.push(/500/);
      const page = await t.open('/run/-19000/-19003');
      t.eq('toolbar', true, await link(page, 'Edit page').isVisible());
      await page.getByRole('link', { name: 'Edit this processing' }).click();
      await page.waitForURL(/-28100\?/);
      t.eq('its SQL', 'select nope from zz_verify_runtime', await t.value(page, 'source'));
    },
  },
});
