'use strict';
// Isolated, synthetic Flutter UI journey. No personal browser profile or API.
const { chromium } = require('playwright');
const fs = require('node:fs/promises');
const path = require('node:path');
const { randomUUID } = require('node:crypto');

async function main() {
  const root = path.resolve(__dirname, '../../..');
  const dark = process.argv[2] === 'dark';
  const output = path.join(root, 'outputs/validation/ui-redesign');
  await fs.mkdir(output, { recursive: true });
  const browser = await chromium.launch({
    executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true,
  });
  const receipt = { run: randomUUID(), browser: browser.version(), synthetic: true, phases: [], errors: [], blockedRequests: [] };
  const context = await browser.newContext({ viewport: { width: 1440, height: 960 } });
  await context.route('**/*', route => {
    if (new URL(route.request().url()).origin === 'http://127.0.0.1:18207') return route.continue();
    const origin = new URL(route.request().url()).origin;
    if (!receipt.blockedRequests.includes(origin)) receipt.blockedRequests.push(origin);
    return route.abort();
  });
  const page = await context.newPage();
  page.on('pageerror', error => receipt.errors.push(String(error)));
  page.on('console', message => {
    if (message.type() === 'error' && /overflow|exception|RenderFlex|assertion/i.test(message.text())) receipt.errors.push(message.text());
  });
  try {
    await page.goto(`http://127.0.0.1:18207/?run=${receipt.run}&theme=${dark ? 'dark' : 'light'}`, { waitUntil: 'load' });
    await page.getByText('日常生活 · 合成演示', { exact: true }).first().waitFor({ timeout: 45000 });
    await page.getByRole('button', { name: /^日常生活 · 合成演示 月支出/ }).or(page.getByRole('group', { name: /^日常生活 · 合成演示 月支出/ })).first().waitFor();
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, dark ? 'desktop-home-dark.png' : 'desktop-home.png') });
    await fs.writeFile(path.join(output, 'desktop-home.txt'), await page.locator('body').innerText());
    receipt.phases.push('desktop-home');
    if (process.argv[2] === 'inspect' || dark) return;
    await page.getByRole('button', { name: '统计、日历与预算' }).click();
    await page.getByRole('group', { name: /^期间概览 · CNY 支出 715\.00 收入 12,000\.00 结余 11,285\.00/ }).waitFor();
    await fs.writeFile(path.join(output, 'desktop-statistics-aria.txt'), await page.locator('body').ariaSnapshot());
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, 'desktop-statistics.png') });
    receipt.phases.push('desktop-statistics');
    await page.getByRole('checkbox', { name: '收入', exact: true }).click();
    await page.getByRole('checkbox', { name: '支出', exact: true }).click();
    await page.getByRole('checkbox', { name: '收入', exact: true, checked: true }).waitFor();
    await page.getByRole('checkbox', { name: '支出', exact: true, checked: false }).waitFor();
    await page.getByRole('checkbox', { name: '支出', exact: true }).click();
    await page.getByRole('checkbox', { name: '收入', exact: true }).click();
    await page.getByRole('checkbox', { name: '收入', exact: true, checked: false }).waitFor();
    await page.getByRole('checkbox', { name: '支出', exact: true, checked: true }).waitFor();
    receipt.phases.push('income-expense-filter');
    await page.getByRole('radio', { name: '年', exact: true }).click();
    const months = page.getByRole('button', { name: /^\d{4}-\d{2}-01 至 \d{4}-\d{2}-\d{2}/ });
    await months.first().waitFor();
    if (await months.count() !== 12) throw new Error('Annual chart must contain twelve months');
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, 'desktop-year.png') });
    receipt.phases.push('annual-aggregation');
    await page.getByRole('radio', { name: '折线图', exact: true }).click();
    receipt.phases.push('line-chart');
    await page.getByRole('button', { name: '全屏趋势' }).click();
    await page.getByText('收支趋势', { exact: true }).waitFor();
    await page.setViewportSize({ width: 844, height: 390 });
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, 'landscape-chart.png') });
    receipt.phases.push('short-fullscreen-chart');
    await page.getByRole('button', { name: '返回' }).click();
    await page.setViewportSize({ width: 390, height: 844 });
    await page.getByRole('radio', { name: '月', exact: true }).click();
    await page.waitForTimeout(200);
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, 'mobile-statistics.png') });
    await fs.writeFile(path.join(output, 'mobile-statistics-aria.txt'), await page.locator('body').ariaSnapshot());
    receipt.phases.push('mobile-statistics');
    await page.getByRole('radio', { name: '预算', exact: true }).click();
    await page.getByRole('button', { name: '编辑预算', exact: true }).waitFor();
    receipt.phases.push('budget-navigation');
    await page.getByRole('radio', { name: '日历', exact: true }).click();
    await page.getByRole('checkbox', { name: '周一开始', exact: true }).waitFor();
    receipt.phases.push('calendar-navigation');
    await page.getByRole('button', { name: '返回' }).click();
    await page.getByRole('button', { name: /^本期分析/ }).waitFor();
    await page.waitForTimeout(200);
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, 'mobile-home.png') });
    await fs.writeFile(path.join(output, 'mobile-home-aria.txt'), await page.locator('body').ariaSnapshot());
    receipt.phases.push('mobile-home');
    await page.getByRole('button', { name: /^本期分析/ }).click();
    await page.getByText('全部统计', { exact: true }).waitFor();
    receipt.phases.push('mobile-expand-analysis');
    await page.reload({ waitUntil: 'load' });
    await page.getByRole('button', { name: /^日常生活 · 合成演示 月支出/ }).or(page.getByRole('group', { name: /^日常生活 · 合成演示 月支出/ })).first().waitFor();
    receipt.phases.push('isolated-database-reopen');
    if (receipt.errors.length || receipt.blockedRequests.length) throw new Error('UI errors or non-loopback requests');
  } catch (error) {
    receipt.failure = String(error);
    await page.mouse.move(0, 0);
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, `${receipt.run}-failure.png`) }).catch(() => {});
    await fs.writeFile(path.join(output, `${receipt.run}-failure.txt`), await page.locator('body').innerText()).catch(() => {});
    await fs.writeFile(path.join(output, `${receipt.run}-failure-aria.txt`), await page.locator('body').ariaSnapshot()).catch(() => {});
    process.exitCode = 1;
  } finally {
    await context.close();
    await browser.close();
    await fs.writeFile(path.join(output, `${receipt.run}-receipt.json`), JSON.stringify(receipt, null, 2));
    await fs.writeFile(path.join(output, dark ? 'dark-receipt.json' : process.argv[2] === 'inspect' ? 'inspect.json' : 'browser-receipt.json'), JSON.stringify(receipt, null, 2));
    console.log(JSON.stringify(receipt));
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
