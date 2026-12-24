// Used by t_112_ide_wizard_browser.bash: opens a generated form, changes the field
// "touched" (and "notes" if a value is given), presses Update, prints the notification.
const { chromium } = require('playwright');
const [url, notes] = process.argv.slice(2);

(async () => {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.goto(url);
    await page.fill('[name="touched"]', 'after');
    if (notes) { await page.fill('[name="notes"]', notes); }
    await page.click('[name="Update"]');
    await page.waitForSelector('.summit-success, .summit-error');
    console.log((await page.locator('.summit-success, .summit-error').allTextContents()).join(' '));
  } finally {
    await browser.close();
  }
})().catch(e => { console.log(e.message); process.exitCode = 1; });
