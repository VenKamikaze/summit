// lib.js - helpers for browser checks of a running Summit. Plain node plus Playwright.
//
// A b_*.js script calls run() once:
//
//   const { run } = require('./lib');
//   run('what this checks', {
//     setup: (t) => { t.sql("insert ..."); },     // optional; runs after cleanup
//     cleanup: (t) => { t.sql("delete ..."); },   // optional; runs before and after
//     checks: {
//       'rows are rendered': async (t) => {
//         const page = await t.open('/run/-20000/-21000');
//         await t.rows(page, -21000, 'a name').first().waitFor();
//       },
//     },
//   });
//
// Every check gets its own browser session. Besides its own assertions, a check fails on
// uncaught page errors, console errors, failed requests and HTTP errors on any page it opened.
// A check that provokes one lists it in t.expected (patterns, usually of the URL).
// Dialogs are accepted unless t.acceptDialogs is false; their text is collected in t.dialogs.
//
// Start scripts through run-browser.bash, which sets the environment described there.

const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const BASE_URL = (process.env.SUMMIT_URL || 'http://localhost:8080').replace(/\/$/, '');
const TIMEOUT = Number(process.env.SUMMIT_BROWSER_TIMEOUT || 10000);
const SYSTEM_BROWSERS = ['chromium', 'chromium-browser', 'google-chrome-stable', 'google-chrome']
  .map((name) => `/usr/bin/${name}`);

async function launch() {
  const { chromium } = require('playwright');
  if (process.env.SUMMIT_BROWSER) return chromium.launch({ executablePath: process.env.SUMMIT_BROWSER });
  try {
    return await chromium.launch();
  } catch (error) {
    // Playwright without its own browser download: use the one the system has.
    const executablePath = SYSTEM_BROWSERS.find((file) => fs.existsSync(file));
    if (!executablePath) throw error;
    return chromium.launch({ executablePath });
  }
}

// Runs SQL on Summit's database; returns tuples-only output without the final newline.
function sql(query) {
  const env = process.env;
  return execFileSync('psql', ['-X', '-w', '-q', '-tA', '-v', 'ON_ERROR_STOP=1',
    '-h', env.SUMMIT_DB_HOST || 'localhost', '-p', env.SUMMIT_DB_PORT || '5432',
    '-U', env.SUMMIT_DB_USER || 'summit', '-d', env.SUMMIT_DB_NAME || 'summit', '-c', query],
  { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).replace(/\n$/, '');
}

// Calls a function of a fixture that is shared with the curl suite (testing/verify/fixtures).
function fixture(file, name) {
  execFileSync('bash', ['-c', 'source ./verify-lib.bash && source "fixtures/$1" && "$2"', 'fixture', file, name],
    { cwd: path.join(__dirname, '../verify'), stdio: ['ignore', 'ignore', 'pipe'] });
}

function assertEq(what, expected, actual) {
  if (actual !== expected) {
    throw new Error(`${what}\n    expected: ${JSON.stringify(expected)}\n    actual:   ${JSON.stringify(actual)}`);
  }
}

// Polls until actual() returns the expected value; for anything filled in by AJAX.
async function eventually(what, expected, actual) {
  const deadline = Date.now() + TIMEOUT;
  let value;
  do {
    value = await actual();
    if (value === expected) return;
    await new Promise((resolve) => setTimeout(resolve, 50));
  } while (Date.now() < deadline);
  assertEq(what, expected, value);
}

class Session {
  constructor(context) {
    this.context = context;
    this.problems = [];
    this.expected = [];
    this.dialogs = [];
    this.acceptDialogs = true;
    this.sql = sql;
    this.eq = assertEq;
    this.eventually = eventually;
  }

  watch(page) {
    page.setDefaultTimeout(TIMEOUT);
    page.on('pageerror', (error) => this.problems.push(`page error: ${error.message}`));
    page.on('console', (message) => {
      if (message.type() !== 'error') return;
      const at = message.location().url || '';
      if (!at.endsWith('/favicon.ico')) this.problems.push(`console error: ${message.text()} (${at})`);
    });
    page.on('requestfailed', (request) => {
      // Leaving a page cancels its running requests; that is not a fault.
      const reason = (request.failure() || {}).errorText;
      if (reason !== 'net::ERR_ABORTED') this.problems.push(`request failed: ${request.url()} (${reason})`);
    });
    page.on('response', (response) => {
      if (response.status() >= 400 && !response.url().endsWith('/favicon.ico')) {
        this.problems.push(`HTTP ${response.status()}: ${response.url()}`);
      }
    });
    page.on('dialog', (dialog) => {
      this.dialogs.push(dialog.message());
      return this.acceptDialogs ? dialog.accept() : dialog.dismiss();
    });
  }

  // Opens a path in a new tab of this session, on a phone-sized screen (375 pixels) or in a
  // colour scheme ("light" or "dark").
  async open(url, { phone = false, colorScheme } = {}) {
    const page = await this.context.newPage();
    this.watch(page);
    if (phone) await page.setViewportSize({ width: 375, height: 740 });
    if (colorScheme) await page.emulateMedia({ colorScheme });
    await page.goto(BASE_URL + url);
    return page;
  }

  // Path and query of the page's address.
  location(page) { return page.url().slice(BASE_URL.length); }

  // Problems other than those the check expects.
  unexpected() {
    return this.problems.filter((problem) => !this.expected.some((pattern) => pattern.test(problem)));
  }

  // The body rows of a report, optionally only those containing a text.
  rows(page, regionId, text) {
    const rows = page.locator(`[id="mustacheReportRegion-${regionId}"] tr`)
      .filter({ has: page.locator('td') });
    return text === undefined ? rows : rows.filter({ hasText: text });
  }

  // The "1 - 5 of 12" text of a report as "1 5 12", whatever separates the numbers.
  async pagination(page, regionId) {
    const text = await page.locator(`[id="mustacheReportNav-${regionId}"]`).innerText();
    return (text.match(/\d+/g) || []).join(' ');
  }

  async search(page, regionId, { text, type, rows }) {
    const form = page.locator(`[id="searchForm-${regionId}"]`);
    if (type !== undefined) await form.locator('[name="filterType"]').selectOption(type);
    if (rows !== undefined) await form.locator('[name="rows"]').selectOption(String(rows));
    if (text !== undefined) await form.locator('[name="search"]').fill(text);
    await form.getByRole('button', { name: /^(Go|Search)$/ }).click();
  }

  // Clicks a form button by its field name and waits for the page that answers the POST.
  async submit(page, button) {
    await Promise.all([
      page.waitForResponse((response) => response.request().isNavigationRequest() && response.status() < 300),
      page.locator(`[name="${button}"]`).click(),
    ]);
    await page.waitForLoadState();
  }

  value(page, field) { return page.locator(`form [name="${field}"]`).inputValue(); }
}

async function run(title, { setup, cleanup, checks }) {
  console.log(title);
  let failures = 0;
  let browser;
  try {
    browser = await launch();
    if (cleanup) cleanup({ sql });
    if (setup) setup({ sql });
    for (const [name, check] of Object.entries(checks)) {
      const context = await browser.newContext();
      const session = new Session(context);
      try {
        await check(session);
        const problems = session.unexpected();
        if (problems.length > 0) throw new Error(`the page reported problems:\n    ${problems.join('\n    ')}`);
        console.log(`  PASS: ${name}`);
      } catch (error) {
        failures += 1;
        const problems = session.unexpected().filter((problem) => !error.message.includes(problem));
        console.error(`  FAIL: ${name}: ${[error.message, ...problems].join('\n    ')}`);
        console.error(`    at: ${context.pages().map((page) => page.url()).join(', ') || 'no page'}`);
      }
      await context.close();
    }
  } catch (error) {
    failures += 1;
    console.error(`  FAIL: ${error.stderr || error.message}`);
  } finally {
    try {
      if (cleanup) cleanup({ sql });
    } catch (error) {
      failures += 1;
      console.error(`  FAIL: cleanup: ${error.stderr || error.message}`);
    }
    if (browser) await browser.close();
  }
  console.log(`  ${Object.keys(checks).length} checks, ${failures} failed`);
  process.exitCode = failures > 0 ? 1 : 0;
}

module.exports = { run, launch, sql, fixture };
