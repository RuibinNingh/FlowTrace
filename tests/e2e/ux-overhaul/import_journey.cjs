'use strict';
// New guided Qianji import on the isolated harness (tool/import_preview.dart +
// tests/e2e/qianji-auto-import/serve_guided_preview.py on 127.0.0.1:18208).
// Real Python parser, simulated stage/jobs, no database. Counts main clicks.
const { chromium } = require('playwright');
const fs = require('node:fs/promises');
const path = require('node:path');
const { randomUUID } = require('node:crypto');

const BANNED = ['暂存', '解析', '资源', '授权', '释放', '原件', '错误码', '任务ID', '请求ID', 'stage'];

async function main() {
  const root = path.resolve(__dirname, '../../..');
  const fixture = path.join(root, 'outputs/validation/humanized-import-20261115/QianJi_synthetic_105.xlsx');
  const output = path.join(root, 'outputs/validation/ux-overhaul-import');
  await fs.mkdir(output, { recursive: true });
  const receipt = { run: randomUUID(), clicks: 0, requests: [], errors: [], phases: [], bannedSeen: [] };
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true });
  const context = await browser.newContext({ viewport: { width: 1280, height: 860 } });
  await context.route('**/*', (r) => (new URL(r.request().url()).origin === 'http://127.0.0.1:18208' ? r.continue() : r.abort()));
  const page = await context.newPage();
  page.on('pageerror', (e) => receipt.errors.push(String(e)));
  page.on('request', (r) => {
    if (['POST', 'PUT'].includes(r.method())) receipt.requests.push(`${r.method()} ${new URL(r.url()).pathname}`);
  });
  const applied = () => receipt.requests.some((r) => r.endsWith('/apply'));
  const checkWords = async (phase) => {
    const text = await page.locator('body').ariaSnapshot();
    for (const word of BANNED) if (text.includes(word)) receipt.bannedSeen.push(`${phase}: ${word}`);
  };
  const shot = async (name) => {
    await page.mouse.move(1, 1);
    await page.waitForTimeout(400);
    await page.screenshot({ path: path.join(output, `${name}.png`) });
  };
  const button = (name) => page.getByRole('button', { name: new RegExp(name) }).first();
  try {
    await page.goto(`http://127.0.0.1:18208/?run=${receipt.run}`, { waitUntil: 'load' });
    const choose = button('^选择');
    await choose.waitFor({ timeout: 60000 });
    const hint = page.getByRole('button', { name: '收起提示', exact: true });
    if (await hint.count()) await hint.click();
    await shot('1-choose-desktop');
    await checkWords('choose');

    const chooser = page.waitForEvent('filechooser');
    await choose.click();
    receipt.clicks++;
    await (await chooser).setFiles(fixture);
    receipt.phases.push('picker');

    const confirmMap = button('确认分类');
    await confirmMap.waitFor({ timeout: 45000 });
    await shot('2-map-desktop');
    await checkWords('map');
    if (applied()) throw Error('Applied before confirmation');
    receipt.phases.push('auto-upload-parse', 'mapping-visible');

    await confirmMap.click();
    receipt.clicks++;
    const apply = button('^导入 \\d+ 笔');
    await apply.waitFor({ timeout: 60000 });
    await shot('3-preview-desktop');
    await checkWords('preview');
    if (applied()) throw Error('Applied before the import button');
    receipt.phases.push('auto-preview');
    await page.setViewportSize({ width: 390, height: 844 });
    await shot('3-preview-mobile');
    await page.setViewportSize({ width: 1280, height: 860 });

    await apply.click();
    receipt.clicks++;
    await page.getByText(/已导入 \d+ 笔/).first().or(button('撤销这次导入')).first().waitFor({ timeout: 60000 });
    if (!applied()) throw Error('Import button did not send apply');
    await shot('4-done-desktop');
    await checkWords('done');
    receipt.phases.push('single-tap-apply');

    await button('撤销这次导入').click();
    await page.getByRole('button', { name: '取消', exact: true }).click({ timeout: 8000 });
    receipt.phases.push('undo-asks-first');
    if (receipt.errors.length) throw Error(receipt.errors.join('\n'));
    receipt.passed = true;
  } catch (error) {
    receipt.failure = String(error).split('\n')[0];
    await page.screenshot({ path: path.join(output, `FAILED-${receipt.run}.png`) }).catch(() => {});
    await fs.writeFile(path.join(output, `FAILED-${receipt.run}-aria.txt`), await page.locator('body').ariaSnapshot()).catch(() => {});
    process.exitCode = 1;
  } finally {
    await context.close();
    await browser.close();
    await fs.writeFile(path.join(output, 'receipt.json'), JSON.stringify(receipt, null, 2));
    console.log(JSON.stringify({ passed: !!receipt.passed, clicks: receipt.clicks, phases: receipt.phases, failure: receipt.failure, bannedSeen: receipt.bannedSeen, requests: receipt.requests, errors: receipt.errors.length }, null, 1));
  }
}
main().catch((e) => { console.error(e); process.exitCode = 1; });
