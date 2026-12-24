/* 玻璃关闭时，主要页面必须和改动前一模一样。只用合成账本。
   node tests/e2e/feature-upgrade/glass_off_compare.cjs <改动前的预览目录名> <现在的预览目录名> */
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../../..');
const out = path.join(root, 'outputs/validation/feature-upgrade/glass-off');
const nap = (ms) => new Promise((r) => setTimeout(r, ms));

async function shots(browser, port, phone, dark) {
  const site = `http://127.0.0.1:${port}`;
  const context = await browser.newContext({ viewport: phone ? { width: 390, height: 844 } : { width: 1280, height: 860 }, locale: 'zh-CN' });
  await context.route('**/*', (r) => (new URL(r.request().url()).origin === site ? r.continue() : r.abort()));
  const page = await context.newPage();
  await page.goto(`${site}/?run=${randomUUID()}&theme=${dark ? 'dark' : 'light'}`);
  const tab = (name) => page.getByRole('button', { name, exact: true }).first();
  await tab('流水').waitFor({ timeout: 60000 });
  await nap(1500);
  const images = {};
  for (const name of ['流水', '统计', '资产', '我的']) {
    await tab(name).click();
    await page.mouse.move(1, 1);
    await nap(1500);
    images[name] = await page.screenshot();
  }
  await context.close();
  return images;
}

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const python = path.join(root, 'server/.venv/Scripts/python.exe');
  const host = (build, port) => spawn(python, [path.join(root, 'tests/e2e/ui-redesign/serve_preview.py'), '--build', build, '--port', String(port)], { stdio: 'ignore' });
  const hosts = [host(process.argv[2], 18217), host(process.argv[3], 18218)];
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true });
  let different = 0;
  try {
    await nap(1200);
    for (const phone of [true, false]) for (const dark of [false, true]) {
      const [before, after] = await Promise.all([shots(browser, 18217, phone, dark), shots(browser, 18218, phone, dark)]);
      for (const name of Object.keys(before)) {
        const label = `${phone ? 'phone' : 'desk'}-${dark ? 'dark' : 'light'}-${name}`;
        const same = before[name].equals(after[name]);
        console.log(label, same ? 'identical' : 'DIFFERENT');
        if (same) continue;
        different++;
        fs.writeFileSync(path.join(out, `${label}-before.png`), before[name]);
        fs.writeFileSync(path.join(out, `${label}-after.png`), after[name]);
      }
    }
  } finally {
    await browser.close();
    hosts.forEach((h) => h.kill());
  }
  if (different) process.exitCode = 1;
})().catch((e) => { console.error(e); process.exit(1); });
