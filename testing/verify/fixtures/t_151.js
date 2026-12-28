// Browser checks for t_151_input_items_browser.bash. Prints PASS/FAIL lines.
const { chromium } = require('playwright');
const [, , base, id, shots] = process.argv;

const check = (name, ok, info) => console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${ok ? '' : ' -- ' + JSON.stringify(info)}`);
const eq = (name, expected, actual) => check(name, JSON.stringify(expected) === JSON.stringify(actual), actual);

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const scriptErrors = [];
  page.on('pageerror', e => scriptErrors.push(e.message));
  const form = `${base}/run/-10000/-30210`;
  const submit = async button => {
    await page.click(`input[name="${button}"]`);
    await page.waitForLoadState('networkidle');
  };

  // The shell script compares the row before and after this
  await page.goto(`${form}?id=${id}`);
  eq('the date and time is shown with its seconds', '2027-01-15T09:30:45', await page.locator('[name=starts_at]').inputValue());
  eq('nothing in the unchanged form is invalid', [], await page.$$eval(':invalid:not(form)', all => all.map(e => e.name)));
  await submit('Update');
  eq('the unchanged form is submitted', '/run/-10000/-30200', new URL(page.url()).pathname);

  await page.goto(`${form}?pageParams=id:0`);
  for (const [label, name] of [['Text', 'title'], ['Date', 'due_date'], ['Checkbox', 'is_active'], ['Password', 'access_code']]) {
    eq(`label ${label} names its input`, name, await page.getByLabel(label, { exact: true }).getAttribute('name'));
  }
  eq('the radio group has a name', 1, await page.getByRole('radiogroup', { name: 'Radio group' }).count());
  await page.getByText('Low', { exact: true }).click();
  await page.getByText('Checkbox', { exact: true }).click(); // off: the default is on
  await page.fill('[name=title]', 'x'.repeat(50));
  eq('maximum length', 40, (await page.locator('[name=title]').evaluate(e => { e.value = ''; e.focus(); }), await page.keyboard.type('y'.repeat(45)), await page.locator('[name=title]').inputValue()).length);
  await page.fill('[name=title]', 'ZZ Verify new');
  await page.fill('[name=price]', '1.25');
  await page.fill('[name=due_date]', '2027-02-03');
  await page.fill('[name=starts_at]', '2027-02-04T05:06');
  await submit('Save');
  eq('the date is refused, and the field is marked', 'true', await page.locator('[name=due_date]').getAttribute('aria-invalid'));
  eq('and has the focus', 'due_date', await page.evaluate(() => document.activeElement.name));
  eq('the description of the field is the error', 'Date must not be before the start.',
    await page.locator('[name=due_date]').evaluate(e => document.getElementById(e.getAttribute('aria-describedby')).textContent));
  eq('entered values are kept', ['2027-02-04T05:06', false, '3'], await page.evaluate(() => {
    const e = document.querySelector('form').elements;
    return [e.starts_at.value, document.querySelector('[type=checkbox][name=is_active]').checked, document.querySelector('[name=priority]:checked').value];
  }));
  if (shots) {
    for (const [name, width, scheme] of [['light', 1200, 'light'], ['dark', 1200, 'dark'], ['phone', 390, 'light']]) {
      await page.setViewportSize({ width, height: 900 });
      await page.emulateMedia({ colorScheme: scheme });
      await page.screenshot({ path: `${shots}/t_151-${name}.png`, fullPage: true });
    }
  }
  await page.setViewportSize({ width: 390, height: 800 });
  check('the form fits a phone', await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), await page.evaluate(() => document.documentElement.scrollWidth));
  await page.fill('[name=due_date]', '2027-02-05');
  await submit('Save');
  eq('saved', 1, await page.locator('.summit-success').count());

  // As a form that breaks lines in a text item would have saved it
  await page.goto(`${form}?id=${id}`);
  await page.locator('[name=title]').evaluate(e => { const t = document.createElement('textarea'); t.name = e.name; t.value = 'ZZ Verify\nnew line'; e.replaceWith(t); });
  await submit('Update');
  await page.goto(`${form}?id=${id}`);
  eq('a text with a line break is shown in a textarea', ['TEXTAREA', 'ZZ Verify\nnew line'], await page.locator('[name=title]').evaluate(e => [e.tagName, e.value]));
  await page.fill('[name=title]', 'ZZ Verify');
  await submit('Update');

  eq('no script errors', [], scriptErrors);
  await browser.close();
})().catch(e => { console.log('FAIL browser script: ' + e.message.replace(/\n/g, ' ')); process.exit(1); });
