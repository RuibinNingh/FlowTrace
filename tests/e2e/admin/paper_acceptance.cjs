// Only for prepare_management_fixture.py's isolated accounts. No invitation is logged.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const {randomUUID} = require('node:crypto');
const {chromium} = require('playwright');
const {openRecord, signOut} = require('./paper_navigation.cjs');

const root = path.resolve(__dirname, '../../..');
const input = path.resolve(process.argv[2] || '.');
const check = (v, msg) => { if (!v) throw Error(msg); };
const json = async file => JSON.parse((await fs.readFile(file, 'utf8')).replace(/^\uFEFF/, ''));
const report = {checks: [], widths: [320,390,880,1280], pageErrors: [], outsideRequests: 0};
async function main() {
  check(input.startsWith(path.join(root, 'outputs/validation/P5/admin') + path.sep), 'fixture path');
  const fixture = await json(input);
  check(fixture.purpose === 'flowtrace-p5-admin-synthetic' && fixture.state === 'seeded', 'fixture');
  check(/^http:\/\/127\.0\.0\.1:[0-9]{4,5}$/.test(fixture.origin), 'only the local test host');
  const privatePath = path.resolve(fixture.credentials_path);
  check(privatePath.startsWith(path.join(root, 'work/flowtrace-dev') + path.sep) &&
    /^admin-qa-[0-9a-f-]{36}\.json$/.test(path.basename(privatePath)), 'fixture account path');
  const creds = await json(privatePath);
  const out = path.join(path.dirname(input), 'paper-' + randomUUID());
  await fs.mkdir(out);
  const browser = await chromium.launch({executablePath: process.env.CHROME_PATH ||
    'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true});
  report.browser = browser.version();
  const origin = fixture.origin;
  const go = (page,name) => page.goto(origin + '/admin/' + name);
  const shot = async (page, name) => {
    assert.equal(await page.locator('[data-testid=invite-token]').count(),0);
    await page.screenshot({path:path.join(out,name+'.png'),animations:'disabled',
      mask:[page.locator('input[type=password]')]});
  };
  const pass = name => {report.checks.push(name); console.log('PASS',name)};
  const fit = async page => {
    await page.evaluate(() => document.fonts.ready);
    const ok = await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth &&
      Array.from(document.querySelectorAll('dialog[open]')).every(d => d.scrollWidth <= d.clientWidth + 1));
    check(ok, 'horizontal overflow on '+new URL(page.url()).pathname+' '+page.viewportSize().width);
  };
  async function login(role, js=true) {
    const context = await browser.newContext({locale:'zh-CN',javaScriptEnabled:js,
      viewport:{width:1280,height:860},reducedMotion:'reduce'});
    await context.route('**/*', r => {
      if (new URL(r.request().url()).origin===origin) return r.continue();
      report.outsideRequests++; return r.abort();
    });
    const page = await context.newPage();
    page.setDefaultTimeout(5500);
    page.on('pageerror', e=>report.pageErrors.push(e.name));
    await go(page,'login');
    await page.fill('[name=username]',creds[role].username);
    await page.keyboard.press('Tab');
    await page.keyboard.type(creds[role].password);
    await page.click('[type=submit]');
    await page.waitForURL(origin+'/admin/overview');
    return page;
  }
  try {
    const p=await login('owner'), sheet=p.locator('#sheet[open]');
    await shot(p,'desktop');
    await p.click('#desktop [data-create]');
    await sheet.locator('[data-days="30"]').click();
    assert.equal(await sheet.locator('[name=days]').inputValue(),'30');
    await p.keyboard.press('Escape');
    await p.setViewportSize({width:390,height:844});
    await p.click('#mobile .plus');
    await sheet.locator('[data-days="1"]').click();
    await fit(p); await shot(p,'new-invitation');
    await sheet.locator('button.primary').click();
    const token = await p.locator('[data-testid=invite-token]').textContent();
    check(token.length>10,'missing token');
    await p.click('[data-copy]');
    await p.locator('[data-copy-status]:not(:empty)').waitFor();
    await p.locator('#issued a').click();
    check(!(await p.content()).includes(token),'token leaked in history');
    await p.click('[data-invite-filter="可使用"]');
    const invite = p.locator('main details[data-state="可使用"]:visible').first();
    const revoke = await openRecord(p,invite);
    await revoke.locator('input[type=checkbox]').check();
    await revoke.locator('button.red').click();
    await p.click('[data-invite-filter="已撤销"]');
    await p.locator('main details[data-state="已撤销"]:visible').first().waitFor();
    pass('create, copy or select, leave, revoke and filter invitation');
    await p.click('#mobile a[href="/admin/users"]');
    await p.fill('#search',creds.reset_target.username);
    await p.press('#search','Enter');
    await p.waitForURL(/users\?q=/);
    const target=p.locator('main details.record');
    assert.equal(await target.count(),1);
    const detail=await openRecord(p,target);
    await fit(p); await shot(p,'account');
    await detail.locator('a[href$="/sessions"]').click();
    const exit=p.locator('main form[action$="/revoke"] button').first();
    if (await exit.count()) {
      await exit.click(); await p.locator('main [name=confirm_target]').waitFor({state:'attached'});
      await p.click('main button.primary');
      await p.getByText('已撤销',{exact:true}).first().waitFor();
      pass('revoke a synthetic device after target confirmation');
    }
    await go(p,'overview');
    await p.click('main [data-theme]'); await p.reload();
    await p.locator('html[data-dark]').waitFor();
    await shot(p,'dark-phone');
    await p.click('main [data-theme]');
    pass('account search, keyboard and theme persistence');
    for(const name of ['overview','users','invites','jobs','workers','backups','backups/retention',
      'audit','configuration','configuration/history','configuration/providers','password','recovery','restores']) {
      const result=await go(p,name);
      check(result.status()===200,'failed view '+name);
      for(const width of report.widths){await p.setViewportSize({width,height:844});await fit(p)}
    }
    pass('14 pages at 4 widths');
    await go(p,'configuration');
    await p.fill('[name=invitation_default_days]','9');
    await p.click('button[formaction$="/preview"]');
    await p.getByText('公开设置预览',{exact:true}).waitFor();
    assert.equal(await p.inputValue('[name=invitation_default_days]'),'9');
    await go(p,'audit');
    await p.click('#audit-filters summary');
    await p.fill('#audit-filters [name=action]','invite.create');
    await p.click('#audit-filters button');
    await p.locator('main details.record summary').first().click();
    check((await sheet.innerText()).includes('invite.create'),'audit detail');
    await p.keyboard.press('Escape');
    pass('configuration preview and real audit filter');
    await go(p,'backups');
    const backup=p.locator('main details.record').first();
    if (await backup.count()) {
      const body=await openRecord(p,backup);
      const id=await body.locator('[name=backup_id]').inputValue();
      await body.locator('button.primary').click();
      assert.equal(await p.inputValue('main [name=backup_id]'),id);
      assert.equal(await p.inputValue('main [name=current_password]'),'');
      assert.equal(await p.isChecked('main [name=confirm_target]'),false);
      pass('selected backup opens a fixed target with empty confirmation');
    }
    await go(p,'jobs');
    await p.click('a[href$="status=failed"]');
    check(p.url().endsWith('status=failed'),'filter failed jobs');
    await signOut(p); await p.waitForURL(origin+'/admin/login');
    pass('filter jobs and desktop sign out');
    const service=await login('service');
    check((await service.locator('a[href$="/roles"]').count())===0,'owner links');
    await go(service,'backups');
    check((await service.locator('a[href$="/download"]').count())===0,'download links');
    await signOut(service);
    const recovery=await login('recovery');
    await recovery.setViewportSize({width:320,height:844});
    check((await recovery.locator('a[href*="/users"],[data-create],a[href*="/invites"]').count())===0,'recovery links');
    await fit(recovery); await shot(recovery,'recovery');
    await signOut(recovery);
    pass('separate service and recovery permissions, mobile sign out');
    const nojs=await login('owner',false);
    await go(nojs,'invites');
    await nojs.click('#new summary');await nojs.locator('#new form input[name=days]').waitFor();
    await go(nojs,'users');
    await nojs.locator('main .record summary').first().click();
    await nojs.locator('main a[href$="/sessions"]:visible').first().waitFor();
    pass('native forms and details without JavaScript');
    assert.deepEqual(report.pageErrors,[]);
    assert.equal(report.outsideRequests,0);
    report.success=true;
  } finally {
    await browser.close();
    await fs.writeFile(path.join(out,'receipt.json'),JSON.stringify(report,null,2));
    console.log('RECEIPT',path.relative(root,out));
  }
}
main().catch(e=>{console.error(e.name, e.message.split('\n')[0]);process.exitCode=1});
