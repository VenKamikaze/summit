// Browser checks for t_160_ide_login.bash. Prints PASS/FAIL lines.
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const [, , base, user, password, shots] = process.argv;

const check = (name, ok, info) => console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${ok ? '' : ' -- ' + JSON.stringify(info)}`);
const eq = (name, expected, actual) => check(name, JSON.stringify(expected) === JSON.stringify(actual), actual);
const sql = statement => execFileSync('psql', ['-h', process.env.SUMMIT_DB_HOST, '-p', process.env.SUMMIT_DB_PORT, '-U', process.env.SUMMIT_DB_USER,
  '-d', process.env.SUMMIT_DB_NAME, '-tAc', statement]).toString().trim();
const endSessions = () => sql(`delete from spring_session where principal_name = '${user}'`);

(async () => {
  const browser = await chromium.launch();
  for (const scheme of ['light', 'dark']) {
    const context = await browser.newContext({ colorScheme: scheme, viewport: { width: 1000, height: 700 } });
    const page = await context.newPage();
    const shot = async name => shots && page.screenshot({ path: `${shots}/t_160_${name}_${scheme}.png` });
    const logIn = async (on, word) => {
      await on.fill('#username', user); await on.fill('#password', word);
      await on.click('input[type=submit]'); await on.waitForLoadState('networkidle');
    };
    const form = `${base}/run/-20000/-21100?pageParams=id:0`;

    await page.goto(form);
    eq(`${scheme}: an IDE page leads to the login`, `${base}/login`, page.url());
    await logIn(page, 'wrong');
    eq(`${scheme}: a wrong password is refused`, 'The username or password is wrong. Try again.', await page.textContent('.summit-error'));
    await shot('login');
    await logIn(page, password);
    eq(`${scheme}: the login leads to the requested page`, form, page.url());
    await shot('header');

    if (scheme === 'light') {
      await page.fill('input[name=application_num]', '-30060');
      await page.fill('input[name=name]', 'ZZ kept <b>');
      endSessions();
      await page.click('input[name=Save]');
      eq('a submit after the login expired is not lost', 'Your login has expired', await page.textContent('h1'));
      eq('nothing is changed yet', '0', sql('select count(*) from application where application_num = -30060'));
      await shot('expired');
      const [tab] = await Promise.all([page.waitForEvent('popup'), page.click('a.summit-button')]);
      await tab.waitForLoadState();
      await logIn(tab, password);
      await tab.close();
      await page.click('input[value="Submit again"]'); await page.waitForLoadState('networkidle');
      eq('after a login in another tab it can be submitted again', 'ZZ kept <b>', sql('select name from application where application_num = -30060'));
    }

    await page.goto(`${base}/run/-20000/-21000`); await page.waitForLoadState('networkidle');
    check(`${scheme}: the report loads`, await page.locator('#mustacheReportRegion--21000 tbody tr').count() > 0);
    endSessions();
    await page.click('#searchForm--21000 input[type=submit]'); await page.waitForSelector('.report-error');
    check(`${scheme}: the report says that the login expired`, (await page.textContent('.report-error')).includes('Reload this page to log in.'));
    await page.reload();
    await logIn(page, password);
    eq(`${scheme}: reloading leads back after the login`, `${base}/run/-20000/-21000`, page.url());
    await page.setViewportSize({ width: 375, height: 700 }); await shot('phone');
    check(`${scheme}: no sideways scrolling on a phone`, await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
    await page.click('.summit-logout button');
    eq(`${scheme}: log out`, 'You are logged out.', await page.textContent('.summit-success'));
    await page.goto(form);
    eq(`${scheme}: the IDE is closed again`, `${base}/login`, page.url());
    await context.close();
  }
  await browser.close();
})().catch(e => { console.log('FAIL browser script -- ' + e.message.split('\n')[0]); process.exit(1); });
