// Two tabs of one browser session share the CSRF cookie and the HTTP session. Neither may
// break the form that is already open in the other tab.
const { run } = require('./lib');

const APP_FORM = '/run/-20000/-21100';
const NAME = 'ZZ Browser Tabs';
const NUM = 999140;

const nameOf = (t, n) => t.sql(`select name from application where application_num = ${NUM + n}`);
const form = (t, n) => `${APP_FORM}?pageParams=id:${t.sql(`select id from application where application_num = ${NUM + n}`)}`;

run('Two tabs submitting forms', {
  setup: (t) => t.sql(`insert into application (id, application_num, name)
    select nextval('application_seq'), ${NUM} + n, '${NAME} ' || n from generate_series(1, 2) n`),
  cleanup: (t) => t.sql(`delete from application where name like '${NAME}%'`),
  checks: {
    'both tabs save their own record': async (t) => {
      const first = await t.open(form(t, 1));
      const second = await t.open(form(t, 2));
      await first.locator('form [name="name"]').fill(`${NAME} first`);
      await second.locator('form [name="name"]').fill(`${NAME} second`);
      await t.submit(first, 'Update');
      await t.submit(second, 'Update');
      t.eq('record of the first tab', `${NAME} first`, nameOf(t, 1));
      t.eq('record of the second tab', `${NAME} second`, nameOf(t, 2));
      await t.rows(second, -21000, `${NAME} second`).waitFor();
    },

    'a form stays usable while another tab browses and submits': async (t) => {
      const waiting = await t.open(form(t, 1));
      const busy = await t.open('/run/-20000/-21000');
      await t.rows(busy, -21000, NAME).first().click();
      await busy.waitForURL(/\/-21100\?/);
      await t.submit(busy, 'Update');
      await busy.goto(new URL(`${APP_FORM}?pageParams=id:0`, busy.url()).href);
      await waiting.locator('form [name="name"]').fill(`${NAME} later`);
      await t.submit(waiting, 'Update');
      t.eq('record of the waiting tab', `${NAME} later`, nameOf(t, 1));
    },
  },
});
