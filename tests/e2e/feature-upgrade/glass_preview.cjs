/* 液态玻璃在真实 Flutter 网页构建里的截图和帧耗时。只用合成账本，不联网。
   先构建并封装 tool/ui_preview.dart（见 tests/e2e/ui-redesign/README.md），再运行：
   node tests/e2e/feature-upgrade/glass_preview.cjs <预览目录名> */
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../../..');
const out = path.join(root, 'outputs/validation/feature-upgrade/glass');
const site = 'http://127.0.0.1:18207';
const nap = (ms) => new Promise((r) => setTimeout(r, ms));
const errors = [];

async function open(browser, { phone, dark, glass, steps }) {
  const context = await browser.newContext({
    viewport: phone ? { width: 390, height: 844 } : { width: 1280, height: 860 },
    deviceScaleFactor: phone ? 2 : 1, hasTouch: phone, locale: 'zh-CN',
  });
  await context.route('**/*', (r) => (new URL(r.request().url()).origin === site ? r.continue() : r.abort()));
  const page = await context.newPage();
  page.lines = [];
  page.on('console', (m) => {
    page.lines.push(m.text());
    if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) errors.push(m.text().slice(0, 300));
  });
  page.on('pageerror', (e) => errors.push(String(e).slice(0, 300)));
  const q = new URLSearchParams({ run: randomUUID(), theme: dark ? 'dark' : 'light', glass: glass ? 'on' : 'off' });
  if (steps) q.set('steps', steps);
  await page.goto(`${site}/?${q}`);
  await page.getByText('流水', { exact: true }).or(page.getByRole('button', { name: '流水' })).first().waitFor({ timeout: 60000 });
  await nap(1500);
  page.shot = (name) => page.screenshot({ path: path.join(out, `web-${phone ? 'phone' : 'desk'}-${dark ? 'dark' : 'light'}-${name}.png`) });
  page.done = () => context.close();
  return page;
}

async function phone(browser, dark) {
  const page = await open(browser, { phone: true, dark, glass: true });
  await page.mouse.move(200, 500);
  await page.mouse.wheel(0, 330);
  await nap(600);
  await page.shot('home');
  const y = 844 - 24 - 30, x = (i) => 14 + 5 + ((390 - 38) / 5) * (i + 0.5);
  await page.mouse.move(x(0), y);
  await page.mouse.down();
  await page.mouse.move(x(1.5), y, { steps: 12 });
  await nap(250);
  await page.shot('drag');
  await page.mouse.move(x(2), y, { steps: 6 });
  await nap(250);
  await page.shot('over-add');
  await page.mouse.move(x(1), y, { steps: 6 });
  await page.mouse.up();
  await nap(1200);
  await page.shot('stats');
  await page.mouse.click(x(4), y);
  await nap(1200);
  await page.shot('me');
  await page.mouse.click(x(3), y);
  await nap(1200);
  await page.shot('assets');
  await page.done();
}

async function desk(browser, dark) {
  const page = await open(browser, { phone: false, dark, glass: true });
  await page.mouse.move(560, 500);
  await page.mouse.wheel(0, 210);
  await nap(600);
  await page.shot('home');
  await page.mouse.click(460, 455, { button: 'right' });
  await nap(700);
  await page.shot('menu');
  await page.keyboard.press('Escape');
  await nap(400);
  await page.getByRole('button', { name: '统计', exact: true }).first().click();
  await nap(1500);
  await page.mouse.move(700, 600);
  await page.mouse.wheel(0, 180);
  await nap(600);
  await page.shot('stats');
  await page.done();
}

async function bench(browser, phone, glass) {
  const page = await open(browser, { phone, glass, steps: phone ? 'bench:200:500' : 'bench:560:500' });
  for (let i = 0; i < 150 && !page.lines.some((l) => l.includes('steps done')); i++) await nap(200);
  console.log(phone ? 'phone' : 'desk', glass ? 'glass' : 'paper', page.lines.find((l) => l.startsWith('bench')) || 'no result');
  await page.done();
}

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const python = path.join(root, 'server/.venv/Scripts/python.exe');
  const host = spawn(python, [path.join(root, 'tests/e2e/ui-redesign/serve_preview.py'), '--build', process.argv[2]], { stdio: 'ignore' });
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true, args: ['--enable-gpu'] });
  try {
    await nap(1200);
    if (host.exitCode !== null) throw new Error('preview host did not start');
    await Promise.all([phone(browser, false), phone(browser, true), desk(browser, false), desk(browser, true)]);
    // Measured one after another, so that they do not slow each other down.
    if (process.argv[3] !== 'shots') for (const p of [true, false]) for (const g of [false, true]) await bench(browser, p, g);
  } finally {
    await browser.close();
    host.kill();
  }
  console.log('errors', JSON.stringify([...new Set(errors)]));
  if (errors.length) process.exitCode = 1;
})().catch((e) => { console.error(e); process.exit(1); });
