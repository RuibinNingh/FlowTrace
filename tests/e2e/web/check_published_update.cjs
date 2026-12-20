// Read-only, anonymous check of the actual published build in a temporary profile.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const {randomUUID, createHash, createPublicKey, verify} = require('node:crypto');
const {chromium} = require('playwright');

const origin = 'https://home.ruibin-ningh.top:18473/';
const root = path.resolve(__dirname, '../../..');
const folder = process.argv[2];
if (!folder) throw new Error('Pass the frozen release folder to compare');
const output = path.join(root, 'outputs/validation/P6', randomUUID());
const receipt = {origin, checks: [], errors: []};
let browser;
let page;
async function main() {
  await fs.mkdir(output, {recursive: true});
  const expected = await fs.readFile(path.join(folder, 'latest.json'));
  const {payload, signature} = JSON.parse(expected);
  const rawKey = await fs.readFile(path.join(root, 'apps/flowtrace/assets/updates/ed25519.pub'), 'utf8');
  const publicKey = createPublicKey({key: Buffer.concat([
    Buffer.from('302a300506032b6570032100', 'hex'), Buffer.from(rawKey.trim(), 'base64'),
  ]), format: 'der', type: 'spki'});
  assert(verify(null, Buffer.from(payload), publicKey, Buffer.from(signature, 'base64')));
  const release = JSON.parse(payload);
  receipt.version = release.version;
  receipt.web_id = release.web_id;
  browser = await chromium.launch({executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless: true, args: ['--no-proxy-server']});
  receipt.chrome = browser.version();
  const context = await browser.newContext({locale: 'zh-CN', viewport: {width: 1280, height: 900}});
  context.setDefaultTimeout(20000);
  await context.route('**/*', async (route) => {
    const request = route.request();
    if (request.url().startsWith(origin) && request.method() === 'GET') await route.continue();
    else await route.abort('blockedbyclient');
  });
  page = await context.newPage();
  page.on('pageerror', error => receipt.errors.push(error.message));
  assert.equal((await page.goto(origin)).status(), 200);
  await page.getByRole('button', {name: /新建草稿|写一条/}).waitFor({timeout: 120000});
  const status = await page.evaluate(() => FlowTraceShell.status());
  assert.equal(status.complete, true);
  assert.equal(status.releaseId, release.web_id);
  receipt.resources = status.resources;
  await page.getByRole('button', {name: '设置', exact: true}).click();
  for (const viewport of [{width: 1280, height: 900}, {width: 390, height: 844}]) {
    await page.setViewportSize(viewport);
    await page.mouse.move(viewport.width / 2, viewport.height / 2);
    const check = page.getByRole('button', {name: /检查更新/});
    for (let i = 0; i < 10; i++) {
      await page.mouse.wheel(0, 1050);
      try {
        await check.waitFor({state: 'visible', timeout: 450});
        const box = await check.boundingBox();
        if (box && box.y > 56 && box.y + box.height < viewport.height - 80) break;
      } catch (_) { /* keep scrolling */ }
    }
    const item = await check.ariaSnapshot({timeout: 4000});
    assert(item.includes('当前版本 ' + release.version), item);
    // Let the list settle so the version label and toast share the screenshot.
    const box = await check.boundingBox();
    assert(box && box.y > 56 && box.y + box.height < viewport.height - 80);
    await check.click();
    await page.getByText('已是最新版本', {exact: true}).first().waitFor({timeout: 5000});
    await page.screenshot({path: path.join(output, 'updated-' + viewport.width + '.png')});
    receipt.checks.push({width: viewport.width, current: true, version: release.version});
    await page.getByText('已是最新版本', {exact: true}).first().waitFor({state: 'hidden'});
  }
  // Navigation must bypass the offline shell as well as plain fetch.
  const response = await page.goto(origin + 'downloads/latest.json');
  assert.equal(response.status(), 200);
  assert.equal(response.fromServiceWorker(), false);
  assert.deepEqual(await response.body(), expected);
  receipt.manifest = createHash('sha256').update(expected).digest('hex');
  assert.deepEqual(receipt.errors, []);
  receipt.passed = true;
}
main().catch(async error => {
  console.error(error.stack);
  process.exitCode = 1;
  if (page) {
    await fs.writeFile(path.join(output, 'aria.txt'), await page.locator('body').ariaSnapshot());
    await page.screenshot({path: path.join(output, 'failure.png')});
  }
}).finally(async () => {
  if (browser) await browser.close();
  await fs.writeFile(path.join(output, 'receipt.json'), JSON.stringify(receipt, null, 2));
  console.log(receipt, path.relative(root, output));
});
