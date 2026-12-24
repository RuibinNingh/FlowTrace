/* 由 live_service.py 启动。用普通网页版走完：登录、多行备注、# 建标签、搜索、连接 AI、撤销 AI 的操作、液态玻璃开关。 */
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const qa = JSON.parse(process.env.FT_QA);
const out = path.resolve(__dirname, '../../../outputs/validation/feature-upgrade/live');
fs.mkdirSync(out, { recursive: true });
const nap = (ms) => new Promise((r) => setTimeout(r, ms));
const failures = [];
let page, key = '';
const hide = (s) => (key ? s.replaceAll(key, '[密钥]') : s).replaceAll(qa.password, '[密码]');
const snap = async () => hide(await page.locator('body').ariaSnapshot());
const pic = (name) => page.screenshot({ path: path.join(out, name + '.png') });
const ok = (text) => console.log('ok', text);

async function until(check, what, ms = 30000) {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (await check()) return; await nap(150); }
  throw new Error('等不到：' + what);
}
const see = (re, ms) => until(async () => re.test(await snap()), String(re), ms);
const gone = (re, ms) => until(async () => !re.test(await snap()), '消失 ' + re, ms);
async function click(name, role = 'button') {
  await page.getByRole(role, { name, exact: typeof name === 'string' }).last().click({ timeout: 9000 });
  await nap(400);
}
async function type(name, text) {
  const box = page.getByRole('textbox', { name }).first();
  for (let i = 0; i < 3; i++) {
    await box.click();
    await nap(250);
    await page.keyboard.press('Control+a');
    await page.keyboard.insertText(text);
    await nap(300);
    if (await box.inputValue().catch(() => '') === text) return;
  }
  throw new Error('填不进去：' + name);
}
async function mcp(method, params) {
  const r = await fetch(qa.server + '/mcp', {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', authorization: 'Bearer ' + key },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
  });
  return { status: r.status, body: await r.json().catch(() => null) };
}
const tool = async (name, args) => (await mcp('tools/call', { name, arguments: args })).body.result.structuredContent;

async function home() {
  for (let i = 0; i < 5 && !(await page.getByRole('button', { name: '流水', exact: true }).count()); i++) await click('返回');
}

async function login() {
  await page.goto(qa.site);
  await page.getByRole('button', { name: '设置', exact: true }).first().waitFor({ timeout: 45000 });
  if (await page.getByRole('button', { name: '收起提示' }).count()) await click('收起提示');
  await click('登录');
  await see(/官方服务器/);
  await click('切换服务器');
  await click('自建服务器');
  await type(/服务器地址/, qa.server);
  await click('保存地址');
  await see(/自建服务器 · http:\/\/127.0.0.1:18080/);
  await type(/用户名/, qa.username);
  await type(/密码/, qa.password);
  await click('登录');
  await see(/退出登录/);
  await click('返回');
  await see(/已同步/, 60000);
  ok('登录并同步');
}

async function noteAndTag() {
  await click('记一笔');
  await see(/备注/);
  for (const digit of '58') await click(digit);
  const note = page.getByRole('textbox', { name: /备注/ }).first();
  await note.click();
  await nap(300);
  await page.keyboard.insertText('晚饭');
  await page.keyboard.press('Enter');
  await page.keyboard.insertText('和同事 #出差');
  await nap(500);
  await pic('1-note-suggest');
  await click(/新建「出差」/);
  await see(/出差/);
  assert.equal((await note.inputValue()).trim(), '晚饭\n和同事', '备注保留两行，# 文字已移除');
  await pic('2-note-tag');
  await note.click();
  await page.keyboard.press('Control+Enter');
  await see(/已记一笔/);
  await see(/晚饭/);
  assert.doesNotMatch(await snap(), /和同事/, '列表只显示第一行');
  await pic('3-home');
  ok('多行备注、# 建标签、Ctrl+回车保存');
}

async function search() {
  await click(/搜索账单/);
  const box = page.getByRole('textbox').first();
  const query = async (text) => {
    await box.click();
    await nap(200);
    await page.keyboard.press('Control+a');
    await page.keyboard.insertText(text);
    await page.keyboard.press('Enter');
    await nap(900);
  };
  await query('上个月 餐饮 大于100');
  await see(/火锅/);
  let now = await snap();
  assert.doesNotMatch(now, /早午餐|高铁|晚饭/);
  await pic('4-search-conditions');
  await page.reload();
  await page.getByRole('button', { name: /搜索账单/ }).first().waitFor({ timeout: 45000 });
  await nap(1200);
  await click(/搜索账单/);
  await query('同事 #出差');
  await see(/和同事/);
  now = await snap();
  assert.doesNotMatch(now, /火锅|高铁/);
  await pic('5-search-tag');
  await page.keyboard.press('Escape');
  await click('返回');
  ok('条件搜索、标签搜索、命中第二行备注');
}

async function ai() {
  await click('我的');
  await click(/^连接 AI/);
  await see(/还没有密钥/);
  await click('创建密钥');
  await see(/可以做什么/);
  await type(/例如|名称/, '书房电脑').catch(async () => {
    await page.getByRole('textbox').first().click();
    await page.keyboard.insertText('书房电脑');
  });
  await pic('6-key-form');
  const full = page.getByRole('radio', { name: '完全访问' }).or(page.getByRole('button', { name: '完全访问' })).or(page.getByRole('tab', { name: '完全访问' })).first();
  await full.click();
  await nap(400);
  await click('创建密钥');
  await see(/这把密钥可以操作你的全部账本/);
  await pic('7-full-warning');
  await click('取消');
  const daily = page.getByRole('radio', { name: '日常记账' }).or(page.getByRole('button', { name: '日常记账' })).or(page.getByRole('tab', { name: '日常记账' })).first();
  await daily.click();
  await nap(400);
  await click('创建密钥');
  await see(/这把密钥有这些风险/);
  await pic('8-risk');
  await click('我知道了，创建');
  await see(/密钥已创建/);
  for (const i of [0, 1]) { await page.getByRole('button', { name: '复制', exact: true }).nth(i).click(); await nap(400); }
  const copied = await page.evaluate(() => window.ftCopied);
  key = copied[1] || '';
  assert.equal(copied[0], qa.server + '/mcp');
  assert.ok(/^ftk_[A-Za-z0-9_-]{40,}$/.test(key), '复制按钮给出密钥');
  ok('创建密钥，两类风险提示');

  const list = await mcp('tools/list', {});
  const names = list.body.result.tools.map((t) => t.name);
  assert.ok(names.includes('search_bills') && !names.some((n) => /member|export/.test(n)), names.join());
  const found = await tool('search_bills', { text: '餐饮', min_amount: '100' });
  assert.deepEqual(found.bills.map((b) => b.note), ['火锅'], JSON.stringify(found).slice(0, 300));
  const [bill] = found.bills;
  const made = await tool('create_bills', {
    request_id: 'live-check-1',
    book_id: bill.book_id,
    bills: [{ type: 'expense', amount: '18.50', date: new Date().toLocaleDateString('sv-SE', { timeZone: 'Asia/Shanghai' }), note: 'AI 咖啡', category_id: bill.category.id, account_id: bill.accounts[0].id }],
  });
  assert.ok(!made.error, JSON.stringify(made).slice(0, 400));
  const after = await tool('search_bills', { text: 'AI 咖啡' });
  assert.equal(after.total_count, 1);
  ok('用这把密钥查账和记账');

  await click('我已保存');
  await see(/书房电脑/);
  await click(/^操作记录/);
  await see(/AI 咖啡/);
  await pic('9-log');
  await home();
  await click('流水');
  await see(/AI 咖啡/, 60000);
  await pic('10-ai-bill');
  await click('我的');
  await click(/^连接 AI/);
  await click(/^操作记录/);
  await click('撤销');
  await see(/已撤销/);
  await pic('11-undone');
  assert.equal((await tool('search_bills', { text: 'AI 咖啡' })).total_count, 0);
  await click('返回');
  await click(/^书房电脑/);
  await click('停用这把密钥');
  await click('停用');
  await see(/已停用/);
  assert.equal((await mcp('tools/list', {})).status, 401);
  await home();
  await click('流水');
  await gone(/AI 咖啡/, 60000);
  ok('撤销后账单消失，停用后密钥失效');
}

async function glass() {
  await click('我的');
  await click(/^设置/);
  const toggle = page.getByRole('switch', { name: /液态玻璃/ }).first();
  const reveal = async () => {
    await toggle.scrollIntoViewIfNeeded().catch(() => {});
    for (let i = 0; i < 12 && !(await toggle.isVisible().catch(() => false)); i++) { await page.mouse.move(600, 500); await page.mouse.wheel(0, 300); await nap(250); }
  };
  await reveal();
  assert.equal(await toggle.getAttribute('aria-checked'), 'false', '默认关闭');
  await toggle.click();
  await nap(900);
  assert.equal(await toggle.getAttribute('aria-checked'), 'true');
  await pic('12-labs');
  await page.reload();
  await see(/金额千分位/, 45000);
  await reveal();
  assert.equal(await toggle.getAttribute('aria-checked'), 'true', '重新载入后仍打开');
  await home();
  await click('流水');
  await nap(1500);
  await pic('13-glass-after-reload');
  ok('液态玻璃默认关闭，打开后重新载入仍保留');
}

(async () => {
  const browser = await chromium.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true });
  const context = await browser.newContext({ viewport: { width: 1280, height: 900 }, locale: 'zh-CN', timezoneId: 'Asia/Shanghai' });
  await context.route('**/*', (r) => ([qa.site, qa.server].includes(new URL(r.request().url()).origin) ? r.continue() : r.abort()));
  // 截下复制的内容，不动这台电脑的剪贴板。
  await context.addInitScript(() => {
    window.ftCopied = [];
    Object.defineProperty(navigator, 'clipboard', { value: { writeText: async (t) => { window.ftCopied.push(t); }, readText: async () => '' } });
  });
  page = await context.newPage();
  page.setDefaultTimeout(9000);
  page.on('pageerror', (e) => failures.push(hide(e.message).slice(0, 200)));
  page.on('console', (m) => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) failures.push(hide(m.text()).slice(0, 200)); });
  page.on('response', (r) => { if (r.status() >= 400 && r.url().startsWith(qa.server)) failures.push(`${r.status()} ${new URL(r.url()).pathname}`); });
  try {
    await login();
    for (const step of [noteAndTag, search, ai, glass]) await step();
    assert.deepEqual(failures, []);
    console.log('live ok');
  } catch (error) {
    console.error(hide(String(error.stack || error)).slice(0, 900));
    await pic('failed').catch(() => {});
    fs.writeFileSync(path.join(out, 'failed.txt'), await snap().catch(() => ''));
    console.error('failures', failures);
    process.exitCode = 1;
  } finally {
    await browser.close();
  }
})();
