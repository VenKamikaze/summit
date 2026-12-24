// Browser checks for t_091_report_regions_browser.bash. Prints PASS/FAIL lines.
const { chromium } = require('playwright');
const base = process.argv[2], shots = process.argv[3];

const check = (name, ok, info) => console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${ok ? '' : ' -- ' + JSON.stringify(info)}`);
const eq = (name, expected, actual) => check(name, JSON.stringify(expected) === JSON.stringify(actual), actual);

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const scriptErrors = [];
  page.on('pageerror', e => scriptErrors.push(e.message));
  const region = id => page.locator(`#mustacheReportRegion-${id}`);
  const names = async id => (await region(id).locator('tbody tr td:nth-child(2)').allTextContents());
  const nav = async id => (await page.locator(`#mustacheReportNav-${id}`).textContent());
  const settle = () => page.waitForLoadState('networkidle');
  // Do something that makes a report load, and wait for the result to be shown.
  const load = async action => {
    const response = page.waitForResponse(/\/api\/filter\//);
    await action();
    await (await response).finished();
    await page.evaluate(() => new Promise(done => setTimeout(done, 50)));
  };

  await page.goto(`${base}/run/-19000/-19001`); await settle();
  eq('first report shows one page', 15, (await names(-19010)).length);
  eq('second report has its own data', ['unlinked 1', 'unlinked 2', 'unlinked 3'], await names(-19011));
  eq('report without search form has its data', ['plain 1', 'plain 2'], await names(-19014));
  eq('its row range has no total', '1 - 2', await nav(-19014));
  eq('report without rows says so', 'No rows to show.', await region(-19012).locator('.report-empty').textContent());
  eq('report without rows has a header', ['id', 'name'], await region(-19012).locator('th').allTextContents());
  eq('report without rows has no row range', '', await nav(-19012));
  eq('row range of the first report', '1 - 15 of 20', await nav(-19010));

  await load(() => page.click('#navNext--19010'));
  eq('paging moves on', ['linked 16', 'linked 20'], (await names(-19010)).filter((_, i, a) => i === 0 || i === a.length - 1));
  eq('row range of the last page', '16 - 20 of 20', await nav(-19010));
  eq('no next link on the last page', 0, await page.locator('#navNext--19010').count());
  eq('paging does not affect the other report', 3, (await names(-19011)).length);

  await page.fill('#searchInput--19010', 'linked 3'); await load(() => page.click('#searchButton--19010'));
  eq('a search starts at the first page', ['linked 3'], await names(-19010));
  eq('a search does not affect the other report', 3, (await names(-19011)).length);
  await page.fill('#searchInput--19011', 'unlinked 2'); await load(() => page.press('#searchInput--19011', 'Enter'));
  eq('second report searches its own data', ['unlinked 2'], await names(-19011));
  eq('and leaves the first alone', ['linked 3'], await names(-19010));

  await page.fill('#searchInput--19010', '<i>zz'); await load(() => page.click('#searchButton--19010'));
  eq('no match is explained', 'No rows match your search.', await region(-19010).locator('.report-empty').textContent());
  await load(() => page.click('#clearSearchButton--19010'));
  eq('clear resets the first report', 15, (await names(-19010)).length);
  eq('clear empties its search field', '', await page.inputValue('#searchInput--19010'));
  eq('clear leaves the second report alone', ['unlinked 2'], await names(-19011));
  await page.selectOption('#searchRows--19010', '0'); await load(() => page.click('#searchButton--19010'));
  eq('all rows on request', '1 - 20 of 20', await nav(-19010));
  if (shots) { await page.screenshot({ path: `${shots}/reports.png`, fullPage: true }); }

  const cursor = l => l.evaluate(e => getComputedStyle(e).cursor);
  eq('rows without a link do not look clickable', 'default', await cursor(region(-19011).locator('tbody tr').first()));
  await region(-19011).locator('tbody tr').first().click();
  eq('and do nothing', `${base}/run/-19000/-19001`, page.url());
  eq('linked rows look clickable', 'pointer', await cursor(region(-19010).locator('tbody tr').first()));
  await region(-19010).locator('tbody tr').nth(6).click(); await page.waitForURL(/-19002/);
  eq('a linked row opens its page', `${base}/run/-19000/-19002?name=7`, page.url());

  let question = null, answer = false, posts = 0;
  page.on('dialog', d => { question = d.message(); answer ? d.accept() : d.dismiss(); });
  page.on('request', r => { if (r.method() === 'POST') { posts++; } });
  await page.click('input[name=Delete]'); await settle();
  eq('delete asks', 'Delete: are you sure? This cannot be undone.', question);
  eq('cancelling does not submit', 0, posts);
  answer = true; await page.fill('input[name=name]', 'browser'); await page.click('input[name=Delete]'); await settle();
  eq('confirming submits', 1, posts);

  await page.goto(`${base}/run/-19000/-19002`); await settle();
  await page.fill('input[name=name]', 'Größe → 日本 €'); await page.click('input[name=Save]'); await settle();
  eq('text outside ASCII survives a submit', 'Größe → 日本 €', await page.inputValue('input[name=name]'));

  await page.goto(`${base}/run/-19000/-19004`); await settle();
  const message = await region(-19040).locator('.report-error').textContent();
  check('a failed request is explained', message.startsWith('This report could not be loaded. WITH clause') && message.includes("region 'ZZ No Subquery'"), message);
  await page.route('**/api/filter/**', r => r.abort());
  await page.goto(`${base}/run/-19000/-19001`); await settle();
  eq('an unreachable server is explained', 'This report could not be loaded. The server could not be reached.', await region(-19010).locator('.report-error').textContent());
  eq('no script errors', [], scriptErrors);
  await browser.close();
})().catch(e => { console.log('FAIL browser script -- ' + e.message.split('\n')[0]); process.exit(1); });
