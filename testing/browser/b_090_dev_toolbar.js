// The developer toolbar on the pages of an application (testing/verify/t_200 checks its links).
const { run, fixture } = require('./lib');

const FORM = '/run/-19000/-19002';
const REPORTS = '/run/-19000/-19001';

const bar = (page) => page.getByRole('complementary', { name: 'Developer toolbar' });
const toggle = (page) => bar(page).getByRole('button');
const link = (page, name) => bar(page).getByRole('link', { name, exact: true });

// Opens a page as if its own template had this CSS.
async function openWithStyle(t, url, css, options) {
  const page = await t.open('/run/-19000/-19001', options);
  await page.route(`**${url}`, async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, body: (await response.text()).replace('</head>', `<style>${css}</style></head>`) });
  });
  await page.goto(new URL(url, page.url()).href);
  return page;
}

run('Developer toolbar', {
  setup: () => fixture('runtime-fixture.bash', 'runtime_fixture_load'),
  cleanup: () => fixture('runtime-fixture.bash', 'runtime_fixture_remove'),
  checks: {
    'it does not move or change the page': async (t) => {
      const page = await t.open(FORM);
      const layout = () => page.evaluate(() => JSON.stringify([...document.querySelectorAll('header, main, form, input')]
        .map((e) => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width, r.height]; })));
      const fields = () => page.locator('form').evaluate((form) => [...new FormData(form).keys()].join());
      t.eq('shown', true, await link(page, 'Edit page').isVisible());
      const [layoutWith, fieldsWith] = [await layout(), await fields()];
      await bar(page).evaluate((element) => element.remove());
      t.eq('layout', await layout(), layoutWith);
      t.eq('submitted fields', await fields(), fieldsWith);
    },

    'the last control can be scrolled clear of the bar': async (t) => {
      const LONG = 'form { padding-top: 70rem } main, .region, form, .field { margin-bottom: 0 !important; padding-bottom: 0 !important }';
      const templates = {
        standard: '',
        'fixed height': 'html, body { height: 100%; margin: 0 }',
        column: 'body { display: flex; flex-direction: column; min-height: 100vh; margin: 0 }',
        'side navigation': 'body { display: grid; grid-template-columns: 5rem minmax(0, 1fr); min-height: 100vh; margin: 0 }',
        floats: 'main { float: left; width: 100% }',
      };
      for (const [name, css] of Object.entries(templates)) {
        for (const phone of [false, true]) {
          const page = await openWithStyle(t, FORM, LONG + css, { phone });
          for (const state of ['as it opens', 'after the toggle']) {
            const covered = await page.evaluate(() => {
              window.scrollTo(0, document.documentElement.scrollHeight);
              const last = [...document.querySelectorAll('main input:not([type=hidden]), main button')].pop().getBoundingClientRect();
              return last.bottom - document.getElementById('summit-dev-toolbar').getBoundingClientRect().top;
            });
            t.eq(`${name}, ${phone ? 'phone' : 'desktop'}, ${state}: covered pixels`, 0, Math.max(0, covered));
            await toggle(page).click();
            await page.evaluate(() => new Promise((resolve) => { requestAnimationFrame(() => requestAnimationFrame(resolve)); })); // to make room
          }
          await page.evaluate(() => localStorage.clear());
          await page.close();
        }
      }
    },

    'styles of the application do not reach it': async (t) => {
      const height = async (page) => (await bar(page).boundingBox()).height;
      const plain = await height(await t.open(FORM));
      const page = await openWithStyle(t, FORM, `aside, a, li, p, button { padding: 2rem; opacity: 0.5; text-transform: uppercase }
        aside::before, aside::after, body a::before, body li::after, body p span::after, body button::before { content: "leak"; display: block; height: 3rem }`);
      t.eq('height', plain, await height(page));
      const leaks = await bar(page).evaluate((element) => [element, ...element.querySelectorAll('*')].flatMap((e) => ['::before', '::after']
        .filter((pseudo) => getComputedStyle(e, pseudo).content.includes('leak')).map((pseudo) => e.tagName + pseudo)).join());
      t.eq('generated content', '', leaks);
      t.eq('opacity', '1', await bar(page).evaluate((element) => getComputedStyle(element).opacity));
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
      for (const name of ['Edit page', 'New page', 'Page from table', 'ZZ Plain']) {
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
