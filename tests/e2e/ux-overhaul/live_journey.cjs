// Run only against the dedicated loopback service from live_service.py.
// The UI performs every write. Two independent profiles share a synthetic user.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const root = path.resolve(__dirname, '../../..');
const work = path.join(root, 'work', 'ux-delivery');
const qa = JSON.parse(fs.readFileSync(path.join(work, 'qa-web.json')));
assert.match(qa.run, /^[a-f0-9]{12}$/);
assert.equal(qa.site, 'http://127.0.0.1:18250');
assert.equal(qa.server, 'http://127.0.0.1:18080');
const out = path.join(root, 'outputs', 'validation', 'ux-delivery', 'chrome-' + qa.run);
fs.mkdirSync(out, { recursive: true });
const mark = (key, data = true) => {
  results[key] = data;
  console.log(key, data);
  fs.writeFileSync(path.join(out, 'checks.json'), JSON.stringify(results, null, 2));
};
const results = { main_sha256: qa.sha256, failures: [], outside: 0, status: {} };
const history = [];
const stamp = () => Math.round(performance.now());
const nap = ms => new Promise(resolve => setTimeout(resolve, ms));
const safeText = value => String(value).replaceAll(qa.password, '[hidden]').replaceAll(qa.username, '[synthetic]').replaceAll(qa.run, '[run]');
const snap = async page => safeText(await page.locator('body').ariaSnapshot());
const button = (page, name) => page.getByRole('button', { name, exact: typeof name === 'string' }).last();
const click = async (page, name) => {
  await button(page, name).click({ timeout: 8000 });
  await nap(350);
};
const textbox = (page, name) => page.getByRole('textbox', { name }).first();
async function type(page, name, text) {
  const target = textbox(page, name);
  for (let attempt = 0; attempt < 3; attempt++) {
    await target.click();
    await nap(250);
    await page.keyboard.press('Control+a');
    await page.keyboard.insertText(text);
    await nap(240);
    if (await target.inputValue().catch(()=>'') === text) return;
  }
  throw Error('Could not fill ' + name);
}
async function until(check, desc, timeout=35000) {
  const start = stamp();
  while (stamp()-start < timeout) {
    if (await check()) return stamp();
    await nap(160);
  }
  throw Error('Timeout: ' + desc);
}
const see = (p, re, ms) => until(async () => re.test(await snap(p)), String(re), ms);
async function pic(page, name) {
  await nap(280);
  await page.screenshot({ path: path.join(out, name + '.png') });
}
async function start(browser, id) {
  const ctx = await browser.newContext({colorScheme:id==='A'?'light':'dark',viewport:{width:1280,height:900},locale:'zh-CN',timezoneId:'Asia/Shanghai'});
  const page = await ctx.newPage();
  page.setDefaultTimeout(9000);
  page.on('pageerror', e => results.failures.push(safeText(e.message).slice(0,120)));
  page.on('console', m => { if (m.type()==='error' && !m.text().includes('Failed to load resource')) results.failures.push(safeText(m.text()).slice(0,150)); });
  await ctx.route('**/*', route => {
    if ([qa.server,qa.site].includes(new URL(route.request().url()).origin)) return route.continue();
    results.outside++;
    return route.abort();
  });
  page.on('response', async res => {
    const url = new URL(res.url());
    if(url.origin!==qa.server) return;
    const op = url.pathname.replace(/[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}/g,'{id}').replace(/^\/api\/v1/,'');
    const status=res.status(), at=stamp(), method=res.request().method();
    const row = {id,op,status,at,method, network: Math.round(res.request().timing().responseStart)};
    history.push(row);
    results.status[status] = (results.status[status]||0)+1;
    if(op==='/sync/notify' && status===200) row.changed = (await res.json().catch(()=>({}))).changed;
    if(status>=400 && !(status===404 && method==='GET' && op==='/data-tools/import-stages/{id}')) results.failures.push(method+' '+op+' '+status);
  });
  const begin=stamp();
  await page.goto(qa.site);
  await button(page,'设置').waitFor({timeout:45000});
  mark(id+'_startup_ms',stamp()-begin);
  if (await button(page,'收起提示').count()) await click(page,'收起提示');
  await click(page,'登录');
  await see(page,/官方服务器/);
  if(id==='A') await pic(page,'01-default-home');
  await click(page,'切换服务器');
  await click(page,'自建服务器');
  await type(page,/服务器地址/,qa.server);
  if(id==='A') await pic(page,'02-custom-server');
  await click(page,'保存地址');
  await see(page,/自建服务器 · http:\/\/127.0.0.1:18080/);
  await type(page,/用户名/,qa.username);
  await type(page,/密码/,qa.password);
  await click(page,'登录');
  await see(page,/退出登录/);
  await click(page,'返回');
  await see(page,/已同步/,60000);
  mark(id+'_login');
  return page;
}
// 宽屏是一张写明名字的表单；手机上金额用自带的数字键盘。
async function enter(p,note,keys) {
  await click(p,/^记一笔/);
  if (p.viewportSize().width >= 880) {
    await see(p,/记下/);
    await type(p,/金额/,keys);
    await type(p,/备注/,note);
    if (note==='独立记账测试') await pic(p,'02-form');
    const at=stamp();
    await click(p,'记下');
    await see(p,/已记一笔/);
    return at;
  }
  await see(p,/保存并再记一笔/);
  for (const digit of keys) await click(p,digit);
  await type(p,/备注/,note);
  await pic(p,'17-phone-form');
  const at=stamp();
  await p.getByRole('button',{name:/^(记下|完成)$/}).last().click();
  await see(p,/已记一笔/);
  return at;
}
async function hide(p) {
  await click(p,'我的');
  await click(p,/^更多设置/);
  await see(p,/隐藏金额/);
  const f=p.getByRole('switch',{name:/隐藏金额/}).first();
  await f.click();
  await see(p,/隐藏金额.*checked/);
  await click(p,'返回');
  await click(p,'流水');
}
async function upload(p) {
  await click(p,'我的');
  await click(p,/从钱迹导入/);
  await see(p,/选择文件/);
  const [chooser]=await Promise.all([p.waitForEvent('filechooser'),click(p,'选择文件')]);
  const at=stamp();
  await chooser.setFiles(path.join(work,'QianJi_105.xlsx'));
  await see(p,/看看要导入的账/,60000);
  return at;
}
const noMoney = async p => {
  const text = await snap(p);
  assert.doesNotMatch(text,/12\.34|1\.20|1,?234\.00|5,?000\.00|3\.60|620\.60|617\.00|2,?500\.00|6,?237\.60/);
  assert.match(text,/••|金额已隐藏/);
};
async function journeys(a,b) {
  const time = await enter(a,'独立记账测试','57');
  await pic(a,'03-save-undo');
  const shown = await see(b,/独立记账测试/,45000);
  const push=history.find(r=>r.id==='A'&&r.at>=time&&r.op==='/sync/push'&&r.status===200);
  assert.ok(push);
  const hint=history.find(r=>r.id==='B'&&r.at>=time&&r.op==='/sync/notify'&&r.changed);
  assert.ok(hint, 'peer must receive an actual change notification');
  mark('peer_sync_ms',{save_to_visible:shown-time, push_to_notify:hint.at-push.at, push_to_visible:shown-push.at});
  await pic(b,'04-peer-synced');
  await enter(a,'临时账单撤销','8');
  await see(a,/临时账单撤销/);
  await nap(330);
  await pic(a,'before-save-undo');
  await click(a,'撤销');
  await nap(400);
  await pic(a,'after-save-undo');
  await see(a,/已撤销/,5000);
  assert.doesNotMatch(await snap(a),/临时账单撤销/);
  mark('create_undo');
  await click(a,/独立记账测试/);
  await pic(a,'05-detail');
  await click(a,/^删除/);
  await click(a,'删除账单');
  await see(a,/已删除/);
  await nap(400);
  await click(a,'撤销');
  await see(a,/独立记账测试/);
  mark('delete_undo');
  await hide(a);
  await pic(a,'06-masked-home');
  const began=await upload(a);
  let t=await snap(a);
  for (const name of ['午餐','地铁','工资']) assert.match(t,new RegExp(name));
  assert.match(t,/QianJi_105\.xlsx.*105 笔/);
  await noMoney(a);
  await pic(a,'07-map');
  mark('mapping_ms',stamp()-began);
  await click(a,'看看要导入的账');
  await see(a,/导入 105 笔/,60000);
  assert.match(await snap(a),/支出 100/);
  await noMoney(a);
  await pic(a,'08-preview');
  await click(a,'退款 3');
  await see(a,/联调退款104/);
  await a.setViewportSize({width:390,height:844});
  await nap(500);
  await noMoney(a);
  await pic(a,'09-preview-refund-phone');
  mark('masked_refund_second_page');
  await a.setViewportSize({width:1280,height:900});
  await nap(400);
  const confirm=stamp();
  await click(a,'导入 105 笔');
  await see(a,/看这些账/,90000);
  await noMoney(a);
  await pic(a,'10-done');
  mark('import_done_ms',stamp()-confirm);
  await click(a,'看这些账');
  await see(a,/105 笔/);
  assert.doesNotMatch(await snap(a),/独立记账测试/);
  await noMoney(a);
  await pic(a,'11-imported-only');
  mark('exact_import_jump');
  // 当天有一百多笔，列表只画出看得见的部分，所以核对合计：57 + 100×12.34 − 3×1.20。
  await see(b,/花了 1,287\.40/,90000);
  await see(b,/联调支出/);
  await pic(b,'12-peer-imported');
  await click(b,'我的');
  await click(b,/从钱迹导入/);
  await see(b,/QianJi_105.xlsx/);
  await pic(b,'13-peer-history');
  mark('peer_history');
  await click(a,'返回');
  await see(a,/撤销这次导入/);
  await click(a,'撤销这次导入');
  await pic(a,'14-undo-dialog');
  await click(a,'撤销导入');
  await see(a,/已撤销/,90000);
  await pic(a,'15-undone');
  await click(b,'返回');
  await click(b,'流水');
  await until(async () => {
    const s=await snap(b);return s.includes('独立记账测试')&&/花了 57\.00/.test(s)&&!/联调(支出|收入|退款)/.test(s);
  },'undo on peer',90000);
  mark('undo_on_peer');
  await b.setViewportSize({width:390,height:844});
  await nap(600);
  await pic(b,'16-phone-home');
  await enter(b,'手机上记的','36');
  await see(b,/花了 93\.00/);
  await pic(b,'18-phone-saved');
  mark('phone_entry');
}
(async () => {
  const browser=await chromium.launch({executablePath:process.env.FLOWTRACE_CHROME||'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true});
  let a,b;
  try {
    a=await start(browser,'A');
    b=await start(browser,'B');
    await journeys(a,b);
    assert.equal(results.outside,0);
    assert.deepEqual(results.failures,[]);
    mark('passed');
  } catch(e) {
    console.log(safeText(e.stack).slice(0,650));
    for (const [i,p] of browser.contexts().flatMap(c=>c.pages()).entries()) {
      const text=await snap(p).catch(()=>'');
      fs.writeFileSync(path.join(work,'failed-'+i+'.txt'),text);
      if(!/textbox \"密码/.test(text)) await p.screenshot({path:path.join(work,'failed-'+i+'.png')}).catch(()=>{});
    }
    mark('passed',false);
    process.exitCode=1;
  } finally {
    fs.writeFileSync(path.join(out,'operations.json'),JSON.stringify(history,null,2));
    await browser.close();
  }
})().catch(()=>{process.exitCode=1});
