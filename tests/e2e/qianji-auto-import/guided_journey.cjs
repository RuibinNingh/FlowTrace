'use strict';
const { chromium } = require('playwright');
const fs = require('node:fs/promises');
const path = require('node:path');
const { randomUUID } = require('node:crypto');

async function main() {
  const root = path.resolve(__dirname, '../../..');
  const output = path.join(root, 'outputs/validation/humanized-import-20261115');
  const receipt = { run: randomUUID(), fixture: 'real parser, simulated stage/jobs; no database', requests: [], errors: [], phases: [] };
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true });
  const context = await browser.newContext({ viewport: { width: 1280, height: 960 } });
  await context.route('**/*', route => new URL(route.request().url()).origin === 'http://127.0.0.1:18208' ? route.continue() : route.abort());
  const page = await context.newPage();
  page.on('pageerror', error => receipt.errors.push(String(error)));
  page.on('request', request => { if (['POST','PUT'].includes(request.method())) receipt.requests.push(`${request.method()} ${new URL(request.url()).pathname}`); });
  try {
    await page.goto(`http://127.0.0.1:18208/?run=${receipt.run}`, { waitUntil: 'load' });
    const choose = page.getByRole('button', { name: '选择账单文件', exact: true });
    await choose.waitFor({ timeout: 45000 });
    const hideShellHint = page.getByRole('button', { name: '收起提示', exact: true });
    if (await hideShellHint.count()) await hideShellHint.click();
    await page.screenshot({ path: path.join(output, 'guide-start-desktop.png') });
    const chooser = page.waitForEvent('filechooser');
    await choose.click();
    await (await chooser).setFiles(path.join(output, 'QianJi_synthetic_105.xlsx'));
    await page.getByRole('button', { name: '分类：支出 · 餐饮', exact: true }).waitFor({ timeout: 30000 });
    if (!(await page.locator('body').ariaSnapshot()).includes('已识别 105 条账单')) throw Error('Missing row count');
    await page.screenshot({ path: path.join(output, 'guide-categories-desktop.png') });
    await fs.writeFile(path.join(output, 'guide-categories-aria.txt'), await page.locator('body').ariaSnapshot());
    receipt.phases.push('single-picker', 'automatic-upload-and-parse', 'categories-visible');
    if (receipt.requests.some(request => request.endsWith('/apply'))) throw Error('Applied before confirmation');
    // Flutter exposes material dropdowns as buttons in the accessibility tree.
    for (const label of ['支出 · 餐饮', '支出 · 交通', '收入 · 奖金']) {
      const field = page.getByRole('button', { name: new RegExp(`分类：${label}`) });
      await field.click();
      await page.getByRole('menuitem', { name: label.startsWith('收入') ? '其他收入' : '日常消费', exact: true }).click();
      await page.waitForTimeout(250);
    }
    await page.getByRole('button', { name: '保存选择并继续', exact: true }).click();
    await page.getByRole('button', { name: '下一步：检查账单', exact: true }).waitFor({ timeout: 15000 });
    await page.getByRole('button', { name: '下一步：检查账单', exact: true }).click();
    const confirm = page.getByRole('button', { name: '确认导入 105 条账单', exact: true });
    await confirm.waitFor({ timeout: 15000 });
    await page.screenshot({ path: path.join(output, 'guide-preview-desktop.png') });
    receipt.phases.push('manual-category-choices', 'preview-without-financial-write');
    if (receipt.requests.some(request => request.endsWith('/apply'))) throw Error('Applied before confirmation');
    await page.setViewportSize({ width: 390, height: 844 });
    await page.screenshot({ path: path.join(output, 'guide-preview-mobile.png') });
    await confirm.click();
    await page.getByRole('button', { name: '确认导入整个批次', exact: true }).waitFor();
    if (receipt.requests.some(request => request.endsWith('/apply'))) throw Error('Applied before final dialog');
    await page.getByRole('button', { name: '取消', exact: true }).click();
    await page.reload({ waitUntil: 'load' });
    await page.getByRole('button', { name: '确认导入 105 条账单', exact: true }).waitFor({ timeout: 45000 });
    await page.goto(`http://127.0.0.1:18208/?run=${receipt.run}&theme=dark`, { waitUntil: 'load' });
    await page.getByRole('button', { name: '确认导入 105 条账单', exact: true }).waitFor({ timeout: 45000 });
    if (await hideShellHint.count()) await hideShellHint.click();
    await page.screenshot({ path: path.join(output, 'guide-preview-mobile-dark.png') });
    receipt.phases.push('mobile-layout', 'explicit-confirmation-can-cancel', 'source-survives-reload');
    if (receipt.errors.length) throw Error(receipt.errors.join('\n'));
    receipt.passed = true;
  } catch (error) {
    receipt.failure = String(error);
    await page.screenshot({ path: path.join(output, `${receipt.run}-failure.png`) }).catch(() => {});
    await fs.writeFile(path.join(output, `${receipt.run}-failure-aria.txt`), await page.locator('body').ariaSnapshot()).catch(() => {});
    process.exitCode = 1;
  } finally {
    await context.close();
    await browser.close();
    await fs.writeFile(path.join(output, `${receipt.run}-browser.json`), JSON.stringify(receipt, null, 2));
    await fs.writeFile(path.join(output, 'browser-receipt.json'), JSON.stringify(receipt, null, 2));
    console.log(JSON.stringify(receipt));
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
