// Text and chart regions, regions next to each other, and the region form of the IDE, which shows
// what the chosen type needs. Uses the test application -34900, which is described in
// testing/verify/fixtures/regions-fixture.bash.
const { run, fixture } = require('./lib');

const TYPES = '/run/-34900/-34901';
const NEW_REGION = '/run/-20000/-23100?pageParams=id:0,pageId:-34903';
const TYPE = '[name="code_region_type"]';

const chart = (page, id) => page.locator(`[id="chart-${id}"]`);
const box = (page, id) => page.locator(`[id="${id}"]`).boundingBox();
const visible = async (page) => (await page.locator('form :is(input, select, textarea)[name]:visible').evaluateAll((all) => all.map((e) => e.name)))
  .filter((name) => !/^(Save|Update|Fields|Delete)/.test(name)).join(' ');

run('Text and chart regions in the browser', {
  setup: () => fixture('regions-fixture.bash', 'regions_fixture_load'),
  cleanup: () => fixture('regions-fixture.bash', 'regions_fixture_remove'),
  checks: {
    'bars are drawn from the table': async (t) => {
      const page = await t.open(TYPES);
      const bars = chart(page, -34912);
      await t.eventually('a bar for each number', 4, () => bars.locator('.chart-bar').count());
      t.eq('labels, shortened only where they do not fit', 'Ann <i>', await bars.locator('.chart-label').first().textContent());
      t.eq('values', '12.5|-12.5|3|-3', (await bars.locator('.chart-value').allTextContents()).join('|'));
      const [up, down] = await Promise.all([0, 1].map((i) => bars.locator('.chart-bar').nth(i).boundingBox()));
      t.eq('a negative one goes the other way, just as far', '0 0', [down.x + down.width - up.x, down.width - up.width].map((d) => Math.abs(Math.round(d))).join(' '));
      t.eq('legend', 'Up|Down', (await bars.locator('.chart-legend li').allTextContents()).join('|'));
      const name = await bars.getByRole('img').getAttribute('aria-label');
      t.eq('described', 'Bar chart ZZ Bars: Up, Down by Name. The same data is in the table below.', name);
      await bars.locator('.chart-band').nth(1).hover();
      const tip = bars.locator('.chart-tooltip');
      t.eq('the whole name when pointed at', 'A name that is much too long to be shown next to a bar on a phone', await tip.locator('.chart-tooltip-label').textContent());
      await page.mouse.move(0, 0);
      await t.eventually('gone again', false, () => tip.isVisible());
      await bars.getByText('Show as a table').click();
      t.eq('the table', true, await bars.getByRole('rowheader', { name: 'Ann <i>' }).isVisible());
    },

    'lines have a gap where there is no number': async (t) => {
      const page = await t.open(TYPES);
      const lines = chart(page, -34913);
      await t.eventually('drawn', 1, () => lines.locator('.chart-line').count());
      t.eq('two points, a gap, one point', 1, (await lines.locator('.chart-line').getAttribute('d')).match(/L/g).length);
      t.eq('one series needs no legend', 0, await lines.locator('.chart-legend').count());
      const area = await lines.locator('svg').boundingBox();
      await page.mouse.move(area.x + area.width - 10, area.y + 50);
      await t.eventually('the value where it is pointed at', '2026-0413 Orders', () => lines.locator('.chart-tooltip').textContent());
    },

    'regions stand next to each other, and below each other on a phone': async (t) => {
      const page = await t.open(TYPES);
      const [text, numbers] = [await box(page, 'textRegion--34910'), await box(page, 'chartRegion--34914')];
      t.eq('same line', true, text.y === numbers.y && numbers.x > text.x + text.width);
      t.eq('two thirds and one third', 2, Math.round(text.width / numbers.width));
      t.eq('same height', Math.round(text.height), Math.round(numbers.height));
      const phone = await t.open(TYPES, { phone: true });
      await t.eventually('drawn again for the width', true, async () => (await chart(phone, -34912).locator('svg').boundingBox()).width < 330);
      const [first, second] = [await box(phone, 'textRegion--34910'), await box(phone, 'chartRegion--34914')];
      t.eq('below each other', true, second.y > first.y + first.height && first.width === second.width);
    },

    'the region form shows what the type needs': async (t) => {
      const page = await t.open(NEW_REGION);
      const common = 'region_num width condition_type template_id';
      await t.eventually('report', `name code_region_type source ${common}`, () => visible(page));
      await page.locator(TYPE).selectOption('Form');
      t.eq('form', `name code_region_type ${common}`, await visible(page));
      await page.locator(TYPE).selectOption('Text');
      t.eq('text', `name code_region_type content source ${common}`, await visible(page));
      await page.locator(TYPE).selectOption('Chart');
      t.eq('chart', `name code_region_type chart_type source ${common}`, await visible(page));
      await page.locator('[name="condition_type"]').selectOption('EXISTS');
      t.eq('condition', true, await page.locator('[name="condition_source"]').isVisible());
      await page.locator('[name="source"]').fill('select 1');
      await page.locator(TYPE).selectOption('Form');
      t.eq('what is filled in stays visible', true, await page.locator('[name="source"]').isVisible());
    },

    'every example can be inserted, saved and shown': async (t) => {
      for (const [type, kind] of [['Text'], ['Chart', 'bar'], ['Chart', 'line'], ['Chart', 'number'], ['Report']]) {
        const page = await t.open(NEW_REGION);
        const example = page.getByRole('button', { name: 'Insert an example' });
        await page.locator('[name="name"]').fill(`ZZ Example ${type} ${kind}`);
        await example.click(); // that of a report, which the next one replaces
        await page.locator(TYPE).selectOption(type);
        if (kind) await page.locator('[name="chart_type"]').selectOption(kind);
        await example.click();
        await t.submit(page, 'Save');
        t.eq(`${type} ${kind}: saved`, 'Region created.', (await page.locator('#summit-notification').innerText()).trim());
        const id = await t.value(page, 'id');
        t.eq('an own query is not replaced', false, await (async () => {
          await page.locator('[name="source"]').fill('select 2');
          return example.isEnabled();
        })());
        const shown = await t.open('/run/-34900/-34903');
        const region = shown.locator(`[id$="Region-${id}"]`).first();
        t.eq(`${type} ${kind}: shown`, 1, await region.count());
        t.eq(`${type} ${kind}: without an error`, 0, await shown.locator(`[id="regionError-${id}"]`).count());
        await shown.close();
        await page.close();
      }
    },
  },
});
