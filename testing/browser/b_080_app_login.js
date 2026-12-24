// An application with a login, from the IDE pages that set it up to the page of a user.
const { run } = require('./lib');

const APP = -39310;
const PASSWORD = 'zz browser secret';

run('Applications with a login', {
  setup: (t) => t.sql(`insert into application (id, application_num, name) values (${APP}, ${APP}, 'ZZ Browser Desk');
    insert into page (id, template_id, name) values (-39310, -100, 'ZZ Welcome'), (-39311, -105, 'ZZ Report');
    insert into application_page (id, application_id, page_id, page_num, access_code) values (-39310, ${APP}, -39310, 1, 'PUBLIC'), (-39311, ${APP}, -39311, 2, null);
    insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values (-39311, -200, 'ZZ Report', 'body1', 'Report', 'dml_report');
    insert into source (id, source) values (-39311, 'select 1 as id, ''hello '' || :APP_USER as greeting');
    insert into region_source (id, region_id, source_id) values (-39311, -39311, -39311);
    insert into page_region (id, page_id, region_id, region_num) values (-39311, -39311, -39311, 1)`),
  cleanup: (t) => t.sql(`delete from application_page where application_id = ${APP}; delete from application where id = ${APP};
    delete from page_region where id = -39311; delete from page where id in (-39310, -39311); delete from region_source where id = -39311;
    delete from region where id = -39311; delete from source where id = -39311`),
  checks: {
    'a developer requires a login and creates a user': async (t) => {
      const page = await t.open(`/run/-20000/-21100?pageParams=id:${APP}`);
      await page.getByRole('button', { name: 'Users and access' }).click();
      await page.waitForURL(/-32000/);
      await page.locator('form [name="access_code"]').selectOption('LOGIN');
      await t.submit(page, 'Update');
      await page.getByText('Access updated.').waitFor();
      await page.getByRole('button', { name: 'Create user' }).click();
      await page.waitForURL(/-32100/);
      await page.locator('form [name="username"]').fill('ann');
      t.eq('password input', 'password', await page.locator('form [name="password"]').getAttribute('type'));
      await page.locator('form [name="password"]').fill(PASSWORD);
      await page.locator('form [name="roles"]').fill('staff');
      await t.submit(page, 'Save');
      await t.rows(page, -32010, 'ann').first().waitFor();
      await t.rows(page, -32010, 'ann').first().click();
      await page.waitForURL(/-32100/);
      t.eq('the password is not shown', '', await page.locator('form [name="password"]').inputValue());
    },

    'a developer opens the application from the IDE': async (t) => {
      const page = await t.open(`/run/-20000/-32000?applicationId=${APP}`);
      await page.getByRole('button', { name: 'Open the application' }).click();
      await page.waitForURL((url) => url.pathname === `/run/${APP}/-39310`);
      await page.getByRole('link', { name: 'Log in' }).waitFor();
    },

    'a visitor logs in from a public page, and out again': async (t) => {
      const page = await t.open(`/run/${APP}/-39310`);
      t.eq('the protected page is not in the menu', 0, await page.getByRole('link', { name: 'ZZ Report' }).count());
      await page.getByRole('link', { name: 'Log in' }).click();
      await page.getByLabel('Username').fill('ann');
      await page.getByLabel('Password').fill('wrong');
      await page.getByRole('button', { name: 'Log in' }).click();
      await page.getByText('The username or password is wrong.').waitFor();
      await page.getByLabel('Username').fill('ann');
      await page.getByLabel('Password').fill(PASSWORD);
      await page.getByRole('button', { name: 'Log in' }).click();
      await page.getByRole('link', { name: 'ZZ Report' }).click();
      await t.rows(page, -39311, 'hello ann').waitFor();
      await page.getByRole('button', { name: 'Log out' }).click();
      await page.getByText('You are logged out.').waitFor();
      await page.goBack();
      await page.reload();
      await page.getByRole('heading', { name: 'Log in' }).waitFor();
    },

    'an open report says so when the login is gone': async (t) => {
      t.expected.push(/401/);
      const page = await t.open(`/run/${APP}/-39311`);
      await page.getByLabel('Username').fill('ann');
      await page.getByLabel('Password').fill(PASSWORD);
      await page.getByRole('button', { name: 'Log in' }).click();
      await t.rows(page, -39311, 'hello ann').waitFor();
      const other = await t.open(`/run/${APP}/-39310`);
      await other.getByRole('button', { name: 'Log out' }).click();
      await t.search(page, -39311, { text: 'hello' });
      await page.getByText('your login has expired').waitFor();
    },

    'the pages fit on a phone': async (t) => {
      for (const url of [`/app-login/${APP}`, `/run/-20000/-32000?applicationId=${APP}`, `/run/${APP}/-39310`]) {
        const page = await t.open(url, { phone: true });
        t.eq(`no sideways scrolling on ${url}`, true, await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
      }
    },
  },
});
