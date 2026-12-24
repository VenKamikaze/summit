// From a spreadsheet file to a running application, and from a description of columns to a table.
const fs = require('fs');
const os = require('os');
const path = require('path');
const { run, fixture } = require('./lib');

const CREATE = '/run/-20000/-31000';
const FROM_DATA = '/run/-20000/-31100';
const TABLES = '/run/-20000/-31200';

function file(name, content, encoding) {
  const target = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'summit-browser-')), name);
  fs.writeFileSync(target, Buffer.from(content, encoding));
  return target;
}

const choose = (page, target) => page.getByLabel('File with the data').setInputFiles(target);

// A label and its field with the same HTML id break every script that looks up the field.
const repeatedIds = (page) => page.evaluate(() => {
  const ids = [...document.querySelectorAll('label[id], input:not([type=hidden])[id], select[id], textarea[id], .summit-field-html[id]')].map((e) => e.id);
  return ids.filter((id, i) => ids.indexOf(id) !== i).join(',');
});

run('Creating tables in the browser', {
  cleanup: () => fixture('tables-fixture.bash', 'tables_fixture_remove'),
  checks: {
    'a file from Excel becomes an application with a report and a form': async (t) => {
      const page = await t.open(FROM_DATA);
      await choose(page, file('ZZ Browser Sheet.csv', 'Name;Größe;Seit\r\n"Müller; Söhne";180;2020-02-03\r\nÄnne;165;\r\n', 'latin1'));
      await page.waitForFunction(() => document.querySelector('[name=data]').value !== '');
      t.eq('table name from the file name', 'ZZ Browser Sheet', await t.value(page, 'table_name'));
      await t.submit(page, 'Continue');
      t.eq('columns, read as windows-1252', 'Name text\n"Größe" whole number\nSeit date', await t.value(page, 'columns'));
      await t.submit(page, 'Create Table');
      await t.submit(page, 'Generate');
      await page.locator('[name="Run Report"]').click();
      await t.rows(page, t.sql("select region_id from page_region r join page p on p.id = r.page_id where p.name = 'ZZ Browser Sheet' order by p.id desc limit 1"), 'Müller; Söhne').click();
      await page.locator('[name="Update"]').waitFor();
      t.eq('the row opens in the form', 'Müller; Söhne', await t.value(page, 'name'));
    },
    'pasted data is corrected without starting over': async (t) => {
      const page = await t.open(FROM_DATA);
      await page.locator('[name=table_name]').fill('ZZ Browser Correction');
      await page.locator('[name=data]').fill('2024,x\n2025,y');
      await t.submit(page, 'Continue');
      await page.locator('.summit-warning', { hasText: 'The first row looks like data' }).waitFor();
      await page.locator('[name="Correct the Data"]').click();
      await page.waitForURL(`**${FROM_DATA}?draft=*`);
      t.eq('the data is there', '2024,x\n2025,y', await t.value(page, 'data'));
      await page.locator('[name=first_row]').selectOption('names');
      await t.submit(page, 'Continue');
      t.eq('read again', '2024 whole number\nx text', await t.value(page, 'columns'));
    },
    'files that are no text or too large are refused': async (t) => {
      const page = await t.open(FROM_DATA);
      await choose(page, file('book.xlsx', 'PK\x03\x04xx', 'latin1'));
      await t.eventually('xlsx', 'This is a spreadsheet file.', async () => (t.dialogs[0] || '').slice(0, 27));
      await choose(page, file('big.csv', 'x'.repeat(1000001), 'latin1'));
      await page.waitForFunction(() => document.querySelector('[name=data]').value !== '');
      await page.locator('[name=Continue]').click();
      await t.eventually('too large', 'This is too much data: 1,000,001', async () => (t.dialogs[1] || '').slice(0, 32));
      t.eq('not submitted', FROM_DATA, t.location(page));
      await page.locator('[name=data]').fill('');
      await choose(page, file('cyrillic.csv', 'Имя,n\nя,1', 'utf8'));
      await page.waitForFunction(() => document.querySelector('[name=data]').value !== '');
      t.eq('UTF-8 stays UTF-8', 'Имя,n\nя,1', await t.value(page, 'data'));
    },
    'a table is described, corrected, reviewed and created': async (t) => {
      const page = await t.open(TABLES);
      await page.locator('[name="Create Table"]').click();
      await page.waitForURL(`**${CREATE}`);
      await page.locator('[name=table_name]').fill('ZZ Browser Item');
      await page.locator('[name=columns]').fill('name text required\nprice nubmer');
      await t.submit(page, 'Review');
      await page.getByText('Line 2: no type recognised in "price nubmer".').waitFor();
      await page.locator('[name=columns]').fill('name text required\nprice number');
      await t.submit(page, 'Review');
      await t.submit(page, 'Create Table');
      t.eq('the wizard has the table', 'zz_browser_item', await t.value(page, 'table_name'));
    },
    'the wizard passes its application on': async (t) => {
      const page = await t.open('/run/-20000/-26000?applicationId=-10000');
      await page.locator('[name="New Table"]').click();
      await page.waitForURL(`**${CREATE}?applicationId=-10000`);
      t.eq('preselected', '-10000', await t.value(page, 'applicationId'));
      await page.locator('[name="From a Spreadsheet"]').click();
      await page.waitForURL(`**${FROM_DATA}?applicationId=-10000`);
      t.eq('preselected', '-10000', await t.value(page, 'applicationId'));
    },
    'pages fit a phone, and no HTML id is used twice': async (t) => {
      for (const url of [CREATE, FROM_DATA, TABLES, '/run/-20000/-31300?table=1', '/run/-20000/-26000']) {
        const page = await t.open(url, { phone: true });
        await page.waitForLoadState('networkidle');
        t.eq(`${url} is not wider than the screen`, true, await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
        t.eq(`${url} repeated ids`, '', await repeatedIds(page));
      }
    },
  },
});
