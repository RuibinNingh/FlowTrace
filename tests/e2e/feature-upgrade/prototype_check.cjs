/* 走一遍功能升级示例的主要交互并截图。
   用法：NODE_PATH=<含 playwright 的 node_modules> node tests/e2e/feature-upgrade/prototype_check.cjs [输出目录] */
const path = require('path');
const { pathToFileURL } = require('url');
const assert = require('assert/strict');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '../../..');
const out = path.resolve(process.argv[2] || path.join(root, 'outputs/validation/feature-upgrade/prototype'));
const url = pathToFileURL(path.join(root, 'AI/plans/feature-upgrade/prototype/index.html')).href;

(async () => {
  const browser = await chromium.launch({ channel: 'chrome' });
  const errors = [];
  async function open(tweaks, viewport) {
    const context = await browser.newContext({ viewport, deviceScaleFactor: 1.5 });
    await context.addInitScript((t) => localStorage.setItem('flowtrace-upgrade-proto-v1', JSON.stringify(t)), { theme: 'light', view: 'phone', glass: 'off', ...tweaks });
    const page = await context.newPage();
    page.on('pageerror', (e) => errors.push(e.message));
    page.on('console', (m) => m.type() === 'error' && errors.push(m.text()));
    await page.goto(url);
    const app = page.locator(tweaks.view === 'desk' ? '#vp-desk' : '#vp-phone');
    return {
      page, app, close: () => context.close(),
      act: (act, arg) => app.locator(`[data-act="${act}"]${arg === undefined ? '' : `[data-arg="${arg}"]`}`).locator('visible=true').first().click(),
      shot: async (name) => { await page.waitForTimeout(450); await page.screenshot({ path: path.join(out, name + '.png') }); },
    };
  }
  const phone = { width: 480, height: 940 }, desk = { width: 1360, height: 900 };

  async function notes(tweaks, viewport, tag) {
    const p = await open(tweaks, viewport);
    await p.act('entry');
    for (const k of ['4', '8']) await p.act('key', k);
    const area = p.app.locator('textarea');
    await area.click();
    await area.pressSequentially('和客户吃饭');
    await area.press('Enter');
    await area.pressSequentially('发票已开 #出');
    await p.shot(tag + '-entry-suggest');
    await p.act('entry-pick', 'trip');
    assert.equal(await area.inputValue(), '和客户吃饭\n发票已开');
    await area.press('End');
    await area.pressSequentially(' #新客户');
    await p.act('entry-create', '新客户');
    assert.equal(await area.inputValue(), '和客户吃饭\n发票已开');
    await p.shot(tag + '-entry-tags');
    await area.press('Control+Enter');
    await p.page.waitForTimeout(300);
    await p.app.locator('.ft-row', { hasText: '和客户吃饭 …' }).locator('visible=true').first().click();
    assert.equal(await p.app.locator('.up-note').innerText(), '和客户吃饭\n发票已开');
    await p.shot(tag + '-detail');
    await p.act('tag-search', 'trip');
    assert.match(await p.app.locator('.up-sum').innerText(), /^6\s*笔/);
    await p.close();
  }
  async function search(tweaks, viewport, tag) {
    const p = await open(tweaks, viewport);
    await p.act('tool', '搜索账单');
    await p.shot(tag + '-search-empty');
    const q = p.app.locator('[data-role="q"]');
    await q.click();
    await q.pressSequentially('上个月 餐饮 大于100 ');
    assert.equal(await p.app.locator('.up-cond').count(), 3);
    assert.equal(await p.app.locator('[data-role="found"] .ft-row').count(), 2);
    await q.pressSequentially('发票');
    assert.equal(await p.app.locator('[data-role="found"] .ft-row').count(), 1);
    assert.equal(await p.app.locator('mark').first().innerText(), '发票');
    await p.shot(tag + '-search-hit');
    for (let i = 0; i < 3; i++) await p.act('chip-del', '0');
    await q.fill('海鲜');
    assert.match(await p.app.locator('.up-other').innerText(), /旅行账本有 2 笔/);
    await p.shot(tag + '-search-other');
    await p.act('book-switch');
    assert.equal(await p.app.locator('[data-role="found"] .ft-row').count(), 2);
    await p.close();
  }
  async function ai(tweaks, viewport, tag) {
    const p = await open(tweaks, viewport);
    await p.act('tab', 'me');
    await p.shot(tag + '-me');
    await p.act('tool', '连接 AI');
    await p.shot(tag + '-ai');
    await p.act('tool', '创建密钥');
    await p.act('draft', '日常记账');
    await p.shot(tag + '-key-form');
    await p.act('key-create');
    assert.equal(await p.app.locator('.up-risks li').count(), 2);
    await p.shot(tag + '-key-risk');
    await p.act('close');
    await p.page.waitForTimeout(250);
    await p.act('draft', '完全访问');
    await p.act('key-create');
    await p.shot(tag + '-key-full');
    await p.act('key-full');
    assert.match(await p.app.locator('.up-error').innerText(), /登录密码/);
    await p.app.locator('[data-role="pass"]').fill('demo');
    await p.act('key-full');
    await p.shot(tag + '-key-made');
    await p.act('tool', '连接 AI');
    await p.act('tool', '操作记录');
    await p.act('log-undo', 'l1');
    await p.shot(tag + '-log');
    await p.close();
    const r = await open(tweaks, viewport);
    await r.act('tab', 'me'); await r.act('tool', '连接 AI'); await r.act('tool', '创建密钥'); await r.act('key-create');
    assert.equal(await r.app.locator('.ft-dialog').count(), 0, '只读密钥不弹窗');
    assert.equal(await r.app.locator('.up-secret').count(), 2);
    await r.close();
  }
  async function glass(tweaks, viewport, tag) {
    const p = await open({ ...tweaks, glass: 'on' }, viewport);
    await p.app.locator('.ft-main').evaluate((el) => (el.scrollTop = 430));
    await p.shot(tag + '-home');
    if (viewport === desk) {
      const row = p.app.locator('.ft-row').locator('visible=true').nth(7), at = await row.boundingBox();
      await p.page.mouse.click(at.x + 260, at.y + 20, { button: 'right' });
      const menu = await p.app.locator('.ft-menu').boundingBox();
      assert.ok(Math.abs(menu.x - at.x - 260) < 6, '菜单出现在鼠标处');
      await p.shot(tag + '-menu');
      await p.act('row-day');
      assert.equal(await p.app.locator('.up-cond').count(), 1);
      assert.ok(await p.app.locator('[data-role="found"] .ft-row').count() > 0);
      await p.act('tab', 'stats');
      await p.app.locator('.ft-main').evaluate((el) => (el.scrollTop = 90));
      await p.shot(tag + '-stats');
      await p.act('tab', 'home');
      await p.app.locator('.ft-main').evaluate((el) => (el.scrollTop = 430));
    }
    await p.app.locator('.ft-row').locator('visible=true').nth(6).click();
    await p.shot(tag + '-sheet');
    if (viewport === desk) assert.equal(await p.app.locator('.ft-sheet').evaluate((el) => getComputedStyle(el).backdropFilter), 'none', '电脑端弹窗是纸面');
    await p.close();
  }
  /* 手机导航的玻璃水滴：点击、按住拖动、键盘、关闭动效、磨砂、关闭玻璃 */
  async function nav(tweaks, tag) {
    const p = await open({ glass: 'on', ...tweaks }, phone);
    const lens = p.app.locator('.up-lens'), bar = await p.app.locator('.ft-tabbar').boundingBox();
    const active = () => p.app.locator('.ft-tab.is-active').innerText();
    const state = () => p.page.evaluate(() => { const l = window.__apps[0].lens; return { x: l.x.at, to: l.x.to, up: l.lift.at, tab: l.mid(l.tabs.find((t) => t.classList.contains('is-active'))) }; });
    const at = (i) => bar.x + bar.width * (0.1 + 0.2 * i), y = bar.y + bar.height / 2;
    const landed = async (name) => {
      await p.page.waitForTimeout(900);
      const now = await state();
      assert.equal(await active(), name);
      assert.ok(Math.abs(now.x - now.tab) < 0.5 && now.up === 0, `水滴落在“${name}”上`);
      assert.equal(await lens.evaluate((el) => el.style.backdropFilter), 'none');
    };
    const fab = await p.app.locator('.ft-fab').boundingBox();
    assert.ok(Math.abs(fab.x + fab.width / 2 - bar.x - bar.width / 2) < 1, '“记一笔”在正中');
    await p.page.mouse.click(at(4), y);
    await landed('我的');
    await p.page.mouse.move(at(4), y);
    await p.page.mouse.down();
    await p.page.mouse.move(at(2) + 14, y, { steps: 6 });
    await p.shot(tag + '-over-add');
    await p.page.mouse.move(at(1) + 20, y, { steps: 8 });
    await p.page.waitForTimeout(500);
    assert.equal(await active(), '我的', '松手前不切换');
    if (!tweaks.motion && tweaks.glass !== 'frost') {
      assert.ok((await state()).up > 0.95, '按住时浮起');
      assert.match(await lens.evaluate((el) => el.style.backdropFilter), /lg-drop/);
    }
    await p.shot(tag + '-drag');
    await p.page.mouse.up();
    await landed('统计');
    await p.page.mouse.down();
    await p.page.mouse.move(at(2) + 6, y, { steps: 6 });
    await p.page.mouse.up();
    await landed('资产');
    assert.equal(await p.app.locator('.ft-overlay').count(), 0, '在“+”上松手只切换页面，不打开记一笔');
    await p.act('tab', 'stats');
    await landed('统计');
    await p.app.locator('.ft-tab', { hasText: '资产' }).focus();
    await p.page.keyboard.press('Enter');
    await landed('资产');
    await p.act('entry');
    assert.ok(await lens.isHidden(), '弹层打开时收起水滴');
    await p.act('close');
    await p.page.waitForTimeout(400);
    assert.ok(await lens.isVisible());
    await p.close();
  }
  async function navOff() {
    const p = await open({}, phone);
    assert.ok(await p.app.locator('.up-lens').isHidden());
    const fab = await p.app.locator('.ft-fab').boundingBox(), bar = await p.app.locator('.ft-tabbar').boundingBox();
    assert.ok(Math.abs(fab.x + fab.width / 2 - bar.x - bar.width / 2) < 1, '关闭玻璃时“记一笔”仍在中间');
    await p.act('tab', 'stats');
    assert.equal(await p.app.locator('.ft-tab.is-active').innerText(), '统计');
    await p.close();
  }
  const dark = { theme: 'dark' }, wide = { view: 'desk' };
  await Promise.all([notes({}, phone, 'phone-light'), search({}, phone, 'phone-light'), ai({}, phone, 'phone-light')]);
  await Promise.all([notes({ ...wide, ...dark }, desk, 'desk-dark'), search({ ...wide }, desk, 'desk-light'), ai({ ...wide, ...dark }, desk, 'desk-dark')]);
  await Promise.all([glass({}, phone, 'glass-phone-light'), glass(dark, phone, 'glass-phone-dark'), glass(wide, desk, 'glass-desk-light')]);
  await Promise.all([glass({ ...wide, ...dark, wall: 'dusk' }, desk, 'glass-desk-dark'), glass({ ...wide, shell: 'web' }, desk, 'glass-web-light')]);
  await Promise.all([nav({}, 'nav-light'), nav(dark, 'nav-dark')]);
  await Promise.all([nav({ motion: 'off' }, 'nav-still'), nav({ glass: 'frost' }, 'nav-frost'), navOff()]);
  await browser.close();
  assert.deepEqual(errors, []);
  console.log('prototype ok', out);
})().catch((e) => { console.error(e); process.exit(1); });
