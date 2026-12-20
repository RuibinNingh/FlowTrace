'use strict';
// Paper-ledger UI acceptance on the isolated synthetic preview (tool/ui_preview.dart).
// No API, no personal browser profile; every non-loopback request is blocked.
// Usage: node tests/e2e/ux-overhaul/journey.cjs [light|dark] [port]
const { chromium } = require('playwright');
const fs = require('node:fs/promises');
const path = require('node:path');
const { randomUUID } = require('node:crypto');

async function main() {
  const root = path.resolve(__dirname, '../../..');
  const theme = process.argv[2] === 'dark' ? 'dark' : 'light';
  const port = Number(process.argv[3] || 18207);
  const origin = `http://127.0.0.1:${port}`;
  const output = path.join(root, 'outputs/validation/ux-overhaul-flutter');
  await fs.mkdir(output, { recursive: true });
  const browser = await chromium.launch({
    executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless: true,
  });
  const receipt = { run: randomUUID(), theme, browser: browser.version(), passed: [], failed: [], errors: [], blocked: [] };
  const context = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  await context.route('**/*', (route) => {
    const o = new URL(route.request().url()).origin;
    if (o === origin) return route.continue();
    if (!receipt.blocked.includes(o)) receipt.blocked.push(o);
    return route.abort();
  });
  const page = await context.newPage();
  page.on('pageerror', (e) => receipt.errors.push(String(e)));
  page.on('console', (m) => {
    if (m.type() === 'error' && /overflow|exception|RenderFlex|assertion/i.test(m.text())) receipt.errors.push(m.text());
  });

  const shot = async (name) => {
    await page.mouse.move(1, 1);
    await page.waitForTimeout(450);
    await page.screenshot({ path: path.join(output, `${theme}-${name}.png`) });
  };
  const click = async (name) => {
    const target = page
      .getByRole('button', { name: new RegExp('^' + name) })
      .or(page.getByRole('tab', { name, exact: true }))
      .or(page.getByText(name, { exact: true }))
      .first();
    await target.click({ timeout: 8000 });
    await page.waitForTimeout(500);
  };
  const step = async (name, fn) => {
    try {
      await fn();
      receipt.passed.push(name);
    } catch (error) {
      receipt.failed.push({ name, error: String(error).split('\n')[0] });
      await page.screenshot({ path: path.join(output, `${theme}-FAILED-${name}.png`) }).catch(() => {});
    }
  };

  await page.goto(`${origin}/?run=${receipt.run}&theme=${theme}`, { waitUntil: 'load' });
  await page.getByText('流水', { exact: true }).first().waitFor({ timeout: 60000 });
  await page.waitForTimeout(1200);

  await step('desktop-home', () => shot('desktop-home'));
  await step('desktop-calendar', async () => {
    await page.getByRole('button', { name: '日历' }).first().click({ timeout: 8000 });
    await page.waitForTimeout(500);
    await shot('desktop-calendar');
    await page.getByRole('button', { name: '列表' }).first().click({ timeout: 8000 });
  });
  await step('desktop-stats', async () => { await click('统计'); await shot('desktop-stats'); });
  await step('desktop-assets', async () => { await click('资产'); await shot('desktop-assets'); });
  await step('desktop-me', async () => { await click('我的'); await shot('desktop-me'); });
  await step('desktop-settings', async () => {
    await click('设置');
    await shot('desktop-settings');
    await page.keyboard.press('Escape').catch(() => {});
    await page.getByRole('button', { name: '返回' }).or(page.getByRole('button', { name: 'Back' })).first().click({ timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(500);
  });
  await step('desktop-gallery', async () => {
    await click('我的');
    await click('帮助与反馈');
    await click('界面组件');
    await shot('desktop-gallery');
    await page.getByRole('button', { name: '返回' }).or(page.getByRole('button', { name: 'Back' })).first().click({ timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(500);
  });
  await step('desktop-entry', async () => {
    await click('流水');
    await page.getByRole('button', { name: /记一笔/ }).first().click({ timeout: 8000 });
    await page.waitForTimeout(700);
    for (const key of ['3', '2', '.', '5']) await page.keyboard.press(key);
    await shot('desktop-entry');
    await page.keyboard.press('Escape');
    await page.waitForTimeout(600);
  });

  await page.setViewportSize({ width: 390, height: 844 });
  await page.waitForTimeout(800);
  await step('mobile-home', async () => { await click('流水'); await shot('mobile-home'); });
  await step('mobile-stats', async () => { await click('统计'); await shot('mobile-stats'); });
  await step('mobile-me', async () => { await click('我的'); await shot('mobile-me'); });
  await step('mobile-entry', async () => {
    await click('流水');
    await page.getByRole('button', { name: /记一笔/ }).first().click({ timeout: 8000 });
    await page.waitForTimeout(700);
    await shot('mobile-entry');
    await page.keyboard.press('Escape');
    await page.waitForTimeout(600);
  });

  await fs.writeFile(path.join(output, `${theme}-receipt.json`), JSON.stringify(receipt, null, 2));
  await context.close();
  await browser.close();
  console.log(JSON.stringify({ passed: receipt.passed.length, failed: receipt.failed, errors: receipt.errors.length, blocked: receipt.blocked }, null, 1));
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
