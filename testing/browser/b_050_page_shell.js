// What surrounds the regions: navigation and breadcrumb links, narrow screens, and the light
// and dark colour schemes. Uses the IDE's own pages and the test application -19000.
const { run, fixture } = require('./lib');

const LIST = '/run/-20000/-21000';
const APP = '/run/-20000/-21100?pageParams=id:-20000';
const REGION = '/run/-20000/-23100?pageParams=id:-21000';
const FIELD = '/run/-20000/-24100?pageParams=id:-21002';
// One of every kind of page: reports and forms, few and many fields, long texts, errors.
const PAGES = [LIST, APP, '/run/-20000/-20002?pageParams=applicationId:-20000', '/run/-20000/-20102?pageParams=id:-21000',
  '/run/-20000/-23000?pageParams=pageId:-21000', REGION, '/run/-20000/-24000?pageParams=regionId:-21000', FIELD,
  '/run/-20000/-28000?pageParams=id:-21100', '/run/-20000/-28100?pageParams=id:-21101', '/run/-20000/-28200?pageParams=id:-21100',
  '/run/-20000/-28300?pageParams=applicationId:-20000', '/run/-20000/-28400?pageParams=id:-30000',
  '/run/-20000/-32000?applicationId=-19000', '/run/-20000/-32100?pageParams=id:0,applicationId:-19000', '/run/-20000/-32200?pageParams=id:-19001',
  '/run/-20000/-26200', '/run/-20000/-26000?pageParams=applicationId:-19000', '/run/-20000/-26100?pageParams=applicationId:-19000',
  '/run/-20000/-29100?pageParams=id:-19000', '/run/-20000/-29200', '/run/-20000/-29400?pageParams=id:-19001', '/run/-20000/-29500?pageParams=id:-19001',
  '/run/-20000/-24100?pageParams=id:0,regionId:-21000', '/run/-20000/-28000?id=-21000', '/run/-20000/-28100?id=0&pageId=-21000',
  '/run/-20000/-28200?id=0&pageId=-21000', '/run/-20000/-28300?applicationId=-20000', '/run/-20000/-28400?id=0&applicationId=-20000',
  '/run/-20000/-28400?id=0&applicationId=-19000', // for the first entry
  '/run/-20000/-31000', '/run/-20000/-31000?draft=gone', '/run/-20000/-31100', '/run/-20000/-31200', '/run/-20000/-31300?table=1',
  '/run/-10000/-30210?pageParams=id:0', // every input item
  '/run/-20000/-23100?pageParams=id:-34200', '/run/-20000/-23100?pageParams=id:-34202', '/run/-20000/-23100?pageParams=id:-34203', // text, condition, chart
  '/run/-10000/-34200?status=Open',
  '/run/-19000/-19001', '/run/-19000/-19002'];

const trail = (page) => page.getByRole('navigation', { name: 'Breadcrumb' });
const heading = (page) => page.getByRole('heading', { level: 1 }).innerText();

async function openLoaded(t, url, options) {
  const page = await t.open(url, options);
  await page.waitForLoadState('networkidle');
  return page;
}

run('Page shell in the browser', {
  setup: () => fixture('runtime-fixture.bash', 'runtime_fixture_load'),
  cleanup: () => fixture('runtime-fixture.bash', 'runtime_fixture_remove'),
  checks: {
    'the breadcrumb leads back up from a field to the applications': async (t) => {
      const page = await t.open(FIELD);
      const steps = await trail(page).getByRole('link').evaluateAll((links) => links.map((link) => link.getAttribute('href')));
      t.eq('steps above a field', 6, steps.length);
      for (let i = steps.length - 1; i >= 0; i -= 1) {
        await trail(page).getByRole('link').nth(i).click();
        await page.waitForURL((url) => url.pathname + url.search === steps[i]);
        t.eq(`links left on ${steps[i]}`, i, await trail(page).getByRole('link').count());
      }
      t.eq('the top is the list of applications', LIST, t.location(page));
    },

    'a drill-down through the reports builds the same trail': async (t) => {
      const page = await t.open(LIST);
      await t.search(page, -21000, { text: 'Summit - IDE' });
      await t.rows(page, -21000, 'Summit - IDE').first().click();
      await page.waitForURL(/-21100/);
      await page.locator('[name="Pages"]').click();
      await page.waitForURL(/-20002/);
      t.eq('trail', 'Applications|Summit - IDE|Pages', (await trail(page).locator('li').allInnerTexts()).join('|'));
    },

    'navigation and application name lead to the start page': async (t) => {
      const page = await t.open(FIELD);
      const main = page.getByRole('navigation', { name: 'Main' });
      await main.getByRole('link', { name: 'Applications', exact: true }).click();
      await page.waitForURL((url) => url.pathname === LIST);
      t.eq('heading', 'Applications', await heading(page));
      await page.goto(new URL(APP, page.url()).href);
      await page.locator('header').getByRole('link', { name: 'Summit - IDE' }).click();
      await page.waitForURL((url) => url.pathname === LIST);
    },

    'the navigation of an application without entries works': async (t) => {
      const page = await t.open('/run/-19000/-19001');
      const main = page.getByRole('navigation', { name: 'Main' });
      await main.getByRole('link', { name: 'ZZ Form' }).click();
      await page.waitForURL(/-19002/);
      t.eq('marked entry', 'ZZ Form', await main.locator('[aria-current="page"]').innerText());
    },

    'no page scrolls sideways on a phone': async (t) => {
      const wide = [];
      for (const url of PAGES) {
        const page = await openLoaded(t, url, { phone: true });
        const [content, screen] = await page.evaluate(() => [document.documentElement.scrollWidth, document.documentElement.clientWidth]);
        if (content > screen) wide.push(`${url}: ${content} > ${screen}`);
        await page.close();
      }
      t.eq('pages wider than the screen', '', wide.join('\n'));
    },

    'light and dark both load, and differ': async (t) => {
      const colours = {};
      for (const colorScheme of ['light', 'dark']) {
        for (const url of [LIST, REGION]) {
          const page = await openLoaded(t, url, { colorScheme });
          // Lightness of background and text, 0 to 255.
          colours[`${colorScheme} ${url}`] = await page.evaluate(() => {
            const lightness = (colour) => colour.match(/[\d.]+/g).slice(0, 3).reduce((sum, part) => sum + Number(part), 0) / 3;
            const style = getComputedStyle(document.body);
            return [lightness(style.backgroundColor), lightness(style.color)];
          });
          await page.close();
        }
      }
      for (const [name, [background, text]] of Object.entries(colours)) {
        t.eq(`dark text on a light page: ${name}`, name.startsWith('light'), background > text);
        t.eq(`text stands out: ${name}`, true, Math.abs(background - text) > 100);
      }
    },
  },
});
