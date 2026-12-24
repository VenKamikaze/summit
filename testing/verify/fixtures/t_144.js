// Browser part of t_144. Usage: node t_144.js <url> <working directory>
const { chromium } = require('playwright');
const fs = require('fs');
const [url, dir] = process.argv.slice(2);
const check = (name, ok, info) => console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${ok ? '' : ` (${info})`}`);

(async () => {
  const browser = await chromium.launch();
  const context = await browser.newContext({ acceptDownloads: true, permissions: ['clipboard-read', 'clipboard-write'] });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));

  await page.goto(`${url}/run/-20000/-21100?id=-37000`);
  await page.click('input[name="Export"]');
  await page.waitForURL(/-29100/);
  const text = await page.inputValue('textarea[name="application_source"]');
  const [download] = await Promise.all([page.waitForEvent('download'), page.click('input[name="Download"]')]);
  check('download has the name of the application', download.suggestedFilename() === 'application-37000.json', download.suggestedFilename());
  await download.saveAs(`${dir}/export.json`);
  const saved = fs.readFileSync(`${dir}/export.json`, 'utf8');
  check('download has the text of the page', saved === text && JSON.parse(saved).version === 1, `${saved.length} and ${text.length} characters`);
  await page.click('input[name="Copy to clipboard"]');
  await page.waitForSelector('input[value="Copied"]');
  check('clipboard has the text', await page.evaluate(() => navigator.clipboard.readText()) === text, 'different');

  await page.goto(`${url}/run/-20000/-21000`);
  await page.click('input[name="Import"]');
  await page.waitForURL(/-29200/);
  const [chooser] = await Promise.all([page.waitForEvent('filechooser'), page.click('input[name="Load from file"]')]);
  await chooser.setFiles(`${dir}/export.json`);
  await page.waitForFunction(() => document.querySelector('textarea[name="application_source"]').value.length > 0);
  await page.fill('input[name="application_num"]', '37080');
  await page.fill('input[name="name"]', 'ZZ From file');
  await page.click('input[name="Import"]');
  await page.waitForURL(/-21100\?id=/);
  check('file is imported', await page.inputValue('input[name="name"]') === 'ZZ From file', page.url());

  await page.click('input[name="Delete with contents"]');
  await page.waitForURL(/-29300/);
  await page.waitForSelector('td:has-text("Fields and buttons")');
  await page.fill('input[name="confirm"]', '37080');
  let question = '';
  page.once('dialog', d => { question = d.message(); d.dismiss(); });
  await page.click('input[name="Delete"]');
  check('deleting asks first', question.startsWith('Delete this application and everything listed above?'), question);
  check('and stays if the answer is no', /-29300/.test(page.url()), page.url());
  page.once('dialog', d => d.accept());
  await page.click('input[name="Delete"]');
  await page.waitForURL(/-21000$/);
  await page.waitForSelector('td:has-text("ZZ Neighbour")');
  check('application is gone from the list', await page.locator('td:has-text("ZZ From file")').count() === 0, 'still there');

  // The shared page: choose the application, then delete it there.
  await page.goto(`${url}/run/-20000/-20002?applicationId=-37000`);
  await page.click('td:has-text("Shared page")');
  await page.waitForURL(/-28000\?pageParams=applicationId:-37000,id:-37004/);
  await page.click('input[name="Delete page"]');
  await page.waitForURL(/-29500.*applicationId=-37000/);
  await page.click('td:has-text("ZZ Neighbour")');
  await page.waitForURL(/applicationId:-37050/);
  await page.fill('input[name="confirm"]', '9');
  page.once('dialog', d => d.accept());
  await page.click('input[name="Delete"]');
  await page.waitForURL(/-20002/);
  check('a page in two applications is deleted from the chosen one', page.url().includes('-37050'), page.url());

  check('no script errors', errors.length === 0, errors.join('; '));
  await browser.close();
})().catch(e => { console.log(`FAIL ${e.message.split('\n')[0]}`); process.exit(1); });
