'use strict';
const { chromium } = require('playwright');
const fs = require('node:fs/promises');
const path = require('node:path');
const { randomUUID, createHash } = require('node:crypto');

async function main() {
  const root = path.resolve(__dirname, '../../..');
  const output = path.join(root, 'outputs/validation/qianji-auto-import');
  const source = path.join(output, 'QianJi_synthetic_105.xlsx');
  const bytes = await fs.readFile(source);
  const receipt = { run: randomUUID(), synthetic: true, phases: [], requests: [], errors: [],
    source_sha256: createHash('sha256').update(bytes).digest('hex') };
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true });
  receipt.browser = browser.version();
  const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  await context.route('**/*', route => {
    if (new URL(route.request().url()).origin === 'http://127.0.0.1:18208') return route.continue();
    receipt.errors.push('Non-loopback request blocked');
    return route.abort();
  });
  const page = await context.newPage();
  page.on('pageerror', error => receipt.errors.push(String(error)));
  page.on('request', request => { if (request.method() === 'POST') receipt.requests.push(new URL(request.url()).pathname); });
  try {
    await page.goto(`http://127.0.0.1:18208/?run=${receipt.run}`, { waitUntil: 'load' });
    const choose = page.getByRole('button', { name: '选择数据文件', exact: true });
    await choose.waitFor({ timeout: 45000 });
    const fileChooser = page.waitForEvent('filechooser');
    await choose.click();
    await (await fileChooser).setFiles(source);
    await page.getByText(/已自动切换到完整导入/).waitFor();
    await page.getByRole('button', { name: '继续上传与解析', exact: true }).waitFor();
    await page.mouse.move(0, 0);
    await page.screenshot({ path: path.join(output, 'auto-handoff-desktop.png') });
    receipt.phases.push('real-picker-single-selection', 'real-server-small-parse-limit', 'automatic-durable-handoff');
    await page.setViewportSize({ width: 390, height: 844 });
    await page.waitForTimeout(200);
    await page.screenshot({ path: path.join(output, 'auto-handoff-mobile.png') });
    receipt.phases.push('mobile-layout');
    await page.reload({ waitUntil: 'load' });
    await page.getByRole('tab', { name: '导入', exact: true }).click();
    await page.getByRole('button', { name: '打开完整导入', exact: true }).click();
    await page.getByRole('button', { name: /^QianJi_synthetic_105\.xlsx/ }).waitFor();
    receipt.phases.push('source-survives-real-reload');
    if (receipt.requests.length !== 1 || receipt.requests[0] !== '/preview-parse') throw new Error('Unexpected upload or financial request');
    if (receipt.errors.length) throw new Error('Browser errors');
    receipt.no_upload_or_financial_requests = true;
    await fs.writeFile(path.join(output, 'browser-aria.txt'), await page.locator('body').ariaSnapshot());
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
