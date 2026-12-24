// Browser checks of the navigation for t_100_navigation_and_titles.bash. Prints PASS/FAIL lines.
const { chromium } = require('playwright');
const base = process.argv[2];

const eq = (name, expected, actual) => {
  const ok = JSON.stringify(expected) === JSON.stringify(actual);
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${ok ? '' : ' -- ' + JSON.stringify(actual)}`);
};

(async () => {
  const browser = await chromium.launch();
  const scriptErrors = [];
  const open = async (width, pageId, height) => {
    const page = await browser.newPage({ viewport: { width, height: height || 800 } });
    page.on('pageerror', e => scriptErrors.push(e.message));
    await page.goto(`${base}/run/-39000/${pageId}`);
    await page.waitForLoadState('networkidle');
    return page;
  };
  const overflow = page => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  const focused = page => page.evaluate(() => document.activeElement.textContent || document.activeElement.getAttribute('aria-label'));

  const expand = async button => { if (await button.getAttribute('aria-expanded') === 'false') { await button.click(); } };

  let page = await open(1000, -39002);
  const sales = page.getByRole('button', { name: 'Sales', exact: true });
  const last = page.getByRole('button', { name: 'More in Linked parent with a rather long label' });
  const invoices = page.getByRole('link', { name: 'Invoices' });
  eq('top bar: lists start closed', [false, 'false'], [await invoices.isVisible(), await sales.getAttribute('aria-expanded')]);
  await sales.click();
  eq('click opens a list', [true, 'true'], [await invoices.isVisible(), await sales.getAttribute('aria-expanded')]);
  await sales.click();
  eq('second click closes it', [false, 'false'], [await invoices.isVisible(), await sales.getAttribute('aria-expanded')]);
  await sales.focus();
  await page.keyboard.press('Enter');
  await page.keyboard.press('Tab');
  eq('keyboard opens it and goes into it', 'Invoices', await focused(page));
  await page.keyboard.press('Escape');
  eq('Escape closes it and returns to the button', [false, 'Sales'], [await invoices.isVisible(), await focused(page)]);
  await sales.click();
  await last.click();
  eq('opening another list closes the first', [false, 'true'], [await invoices.isVisible(), await last.getAttribute('aria-expanded')]);
  const second = page.getByRole('button', { name: 'Second level' });
  const third = page.getByRole('link', { name: 'Third level with a long label' });
  await expand(second);
  const box = await third.boundingBox();
  eq('third level is within the window', [true, 0], [box.x >= 0 && box.x + box.width <= 1000, await overflow(page)]);
  await page.locator('h1').click();
  eq('a click elsewhere closes the list', 'false', await last.getAttribute('aria-expanded'));

  page = await open(1280, -39004);
  const left = async name => page.getByText(name, { exact: true }).evaluate(e => e.getBoundingClientRect().left + parseFloat(getComputedStyle(e).paddingLeft));
  await expand(page.getByRole('button', { name: 'More in Linked parent with a rather long label' }));
  await expand(page.getByRole('button', { name: 'Second level' }));
  const indents = [await left('Linked parent with a rather long label'), await left('Second level'), await left('Third level with a long label')];
  eq('side navigation indents each level', true, indents[0] < indents[1] && indents[1] < indents[2]);

  for (const pageId of [-39002, -39004]) {
    page = await open(390, pageId);
    const menu = page.getByRole('button', { name: 'Menu', exact: true });
    const api = page.getByRole('link', { name: 'API' });
    eq(`phone, ${pageId}: menu starts closed`, [false, 'false', 0], [await api.isVisible(), await menu.getAttribute('aria-expanded'), await overflow(page)]);
    await menu.click();
    eq(`phone, ${pageId}: button opens it`, [true, 'true', 0], [await api.isVisible(), await menu.getAttribute('aria-expanded'), await overflow(page)]);
    await page.keyboard.press('Escape');
    eq(`phone, ${pageId}: Escape closes it`, [false, 'Menu'], [await api.isVisible(), await focused(page)]);
  }
  eq('no script errors', [], scriptErrors);
  await browser.close();
})().catch(e => { console.log('FAIL ' + e.message.split('\n')[0]); process.exit(1); });
