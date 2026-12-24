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

    'extreme and close numbers stay readable': async (t) => {
      for (const options of [{}, { phone: true }]) {
        const page = await t.open('/run/-34900/-34904', options);
        const bars = chart(page, -34942);
        await t.eventually('drawn', 4, () => bars.locator('.chart-bar').count());
        const area = await bars.locator('svg').boundingBox();
        const zero = await bars.locator('.chart-axis').boundingBox();
        const [up, down] = await Promise.all([0, 1].map((i) => bars.locator('.chart-bar').nth(i).boundingBox()));
        t.eq('up is right of zero, down is left', true, up.x >= zero.x - 1 && down.x + down.width <= zero.x + 1);
        t.eq('the bars get a third of the width', true, up.width + down.width >= area.width * 0.29);
        for (const id of [-34942, -34943]) {
          const wide = await chart(page, id).locator('svg').evaluate((svg) => {
            const all = svg.getBoundingClientRect();
            return [...svg.querySelectorAll('text, .chart-bar')].filter((e) => {
              const b = e.getBoundingClientRect();
              return b.left < all.left - 1 || b.right > all.right + 1;
            }).map((e) => e.textContent || 'bar').join('|');
          });
          t.eq(`nothing sticks out of ${id}`, '', wide);
        }
        const overlaps = await bars.locator('.chart-value').evaluateAll((texts) => texts.filter((text) => {
          const a = text.getBoundingClientRect();
          return [...text.parentNode.querySelectorAll('.chart-bar, .chart-label')].some((e) => {
            const b = e.getBoundingClientRect();
            return a.width > 0 && a.left < b.right - 1 && a.right > b.left + 1 && a.top + 4 < b.bottom && a.bottom - 4 > b.top;
          });
        }).length);
        t.eq('no value is on a bar or name', 0, overlaps);
        for (const id of [-34944, -34945]) {
          const ticks = await chart(page, id).locator('.chart-tick[text-anchor="end"]').allTextContents();
          t.eq(`each tick of ${id} is different`, ticks.length, new Set(ticks).size);
        }
        t.eq('exact ticks', '120,100|120,120|120,140|120,160|120,180|120,200', (await chart(page, -34944).locator('.chart-tick[text-anchor="end"]').allTextContents()).join('|'));
        await page.close();
      }
    },

    'numbers are never rounded to something else': async (t) => {
      const page = await t.open(TYPES);
      t.eq('texts', '0|12.5|99.99999|0.667|-0.000123|0.00001|1E-12|1E300|-123,456,789,012.55|2', await page.evaluate(() =>
        [-0, 12.5, 99.99999, 2 / 3, -0.00012345, 0.00001, 1e-12, 1e300, -123456789012.55, 2].map((n) => Summit.Chart.format(n)).join('|')));
      t.eq('ticks', '0 5K 10K 15K|0 0.002 0.004|0 1E-12 2E-12|950,000 1,000,000 1,050,000', await page.evaluate(() =>
        [[0, 5000, 10000, 15000], [0, 0.002, 0.004], [0, 1e-12, 2e-12], [950000, 1000000, 1050000]].map((n) => Summit.Chart.formatTicks(n).join(' ')).join('|')));
    },

    'a tap shows the values until the next one elsewhere': async (t) => {
      const page = await t.open(TYPES);
      for (const [id, target] of [[-34912, '.chart-band'], [-34913, 'svg']]) {
        const tip = chart(page, id).locator('.chart-tooltip');
        await t.eventually('drawn', true, async () => (await chart(page, id).locator(target).count()) > 0);
        const point = await chart(page, id).locator(target).first().boundingBox();
        const event = { pointerType: 'touch', bubbles: true, clientX: point.x + point.width / 2, clientY: point.y + 10 };
        await chart(page, id).locator(target).first().dispatchEvent('pointerdown', event);
        await chart(page, id).locator('svg').dispatchEvent('pointerleave', { ...event, bubbles: false });
        t.eq(`${id}: still there when the finger is gone`, true, await tip.isVisible());
        await page.locator('h1').dispatchEvent('pointerdown', { pointerType: 'touch', bubbles: true });
        t.eq(`${id}: gone after a tap elsewhere`, false, await tip.isVisible());
      }
    },

    'the example of a text gives way to that of a chart': async (t) => {
      const page = await t.open(NEW_REGION);
      const example = page.getByRole('button', { name: 'Insert an example' });
      await page.locator(TYPE).selectOption('Text');
      await example.click();
      await page.locator(TYPE).selectOption('Chart');
      await example.click();
      t.eq('text', '', await t.value(page, 'content'));
      t.eq('needs only what a chart has', false, await page.locator('[name="content"]').isVisible());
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
