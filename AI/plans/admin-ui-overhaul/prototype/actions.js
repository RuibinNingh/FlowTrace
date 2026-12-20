'use strict';
function showUser(id,devices=false){
  const u=accounts().find(u=>u.id===id);
  if(!u||!service())return;
  const canChange=owner()||!u.role;
  if(devices){
    const rows=u.devices.map((d,i)=>row(d.revoked||!canChange?'':'signoff:'+id+':'+i,d.label,'',d.revoked?'已退出':canChange?'让设备退出':'仅查看')).join('');
    return openSheet(u.name+' 的登录记录',rows||empty('还没有登录记录','该账号登录后，这里会出现设备。'),'user:'+id);
  }
  const self=actor()===u;
  return detail(u.name,roleName(u)+' · '+(u.enabled?'已启用':'已停用'),
    [['账号编号',u.id],['注册时间',date(u.created)+' UTC'],['最近登录',when(u.login)],['最近同步',when(u.sync)],['就绪附件',u.bytes+' MiB']],
    row('devices:'+id,'登录设备','',active(u)+' 个有效登录')+
    (owner()?row('roles','管理角色'):'')+
    (canChange?row('reset','重置账号密码'):'')+
    (canChange&&!self?(row('toggle:'+id,u.enabled?'<span class="red">停用账号</span>':'启用账号')):'')+
    (self?note('这是当前使用的示例账号。'):!canChange?note('管理其他管理员需要服务器所有者权限。'):''));
}
function createInvite(){
  if(!service())return;
  openSheet('生成邀请码',`<form id="days" data-submit="generate">
    <p class="small">一份邀请可注册一个账号，邀请码只在生成后显示一次。</p>
    <label class="field">有效天数（1 至 30 天）<input name="days" type="number" min="1" max="30" required value="${data.defaults}"></label>
    ${choices('days',[['1','1 天'],['7','7 天'],['30','30 天']],String(data.defaults))}
    <p class="note" id="expiry">${date(snapshot+data.defaults*DAY)} UTC 到期</p>
    <button type="submit" class="btn primary full">生成邀请码</button></form>`);
}
function invitePreview(){
  const days=$('#days input').valueAsNumber;
  $('#days .choices').querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',b.dataset.do==='days:'+days));
  $('#expiry').textContent=Number.isInteger(days)&&days>=1&&days<=30?date(snapshot+days*DAY)+' UTC 到期':'请输入 1 至 30 之间的整数。';
}
function generate(days){
  const id=ids(++sequence);
  data.invites.unshift({id,days,created:snapshot,status:'',new:true});
  data.events.unshift(['生成邀请码','成功',0,data.users.indexOf(actor())+1]);
  inviteFilter='全部';
  render();
  detail('邀请码已生成','仅这次显示，关闭后无法再次查看。',[],
    `<div id="code" class="code">示例-仅演示-${sequence}</div>
    <p class="small">${date(snapshot+days*DAY)} UTC 到期 · 仅可使用一次</p>
    <p class="note" id="copy-status" role="status">此示例码无法注册真实账号。</p>
    <div class="actions">${button('close','完成')+button('copy',icon('copy')+'复制示例码','btn primary')}</div>`);
}
async function copyDemo(){
  const code=$('#code');
  if(!code)return;
  try{
    await navigator.clipboard.writeText(code.textContent);
    if(code.isConnected)$('#copy-status').textContent='已复制示例码，无法用于真实注册。';
  }catch{
    if(!code.isConnected)return;
    const range=document.createRange();
    range.selectNodeContents(code);
    window.getSelection().removeAllRanges();
    window.getSelection().addRange(range);
    $('#copy-status').textContent='已选中示例码，请长按或使用复制快捷键。';
  }
}
function tweaks(){
  openSheet('示例设置',`<p class="small">Tweaks · 全部为虚构数据，刷新后重置。</p>
    ${section('当前角色')}
    ${choices('role',[['owner','所有者'],['service','服务管理'],['recovery','恢复管理'],['both','所有者 + 恢复']],identity,'filters')}
    ${section('数据状态')}
    ${choices('scene',[['normal','日常'],['empty','初次使用'],['error','服务异常']],scene)}
    ${section('列表间距')}
    ${choices('density',[['regular','舒适'],['dense','紧凑']],root.hasAttribute('data-dense')?'dense':'regular')}
    ${row('appearance','深色模式','',root.hasAttribute('data-dark')?'已开启':'已关闭')}
    ${row('logout','预览登录页')+row('resetDemo','重置示例')}
    ${button('close','完成','btn primary full')}`);
}
function resetFilters(){
  query='';accountFilter='all';jobKind=jobFilter=inviteFilter=auditFilter='全部';
}
function goto(key){
  if(sheet.open)sheet.close();
  if(location.hash==='#'+key){render();window.scrollTo(0,0)}
  else location.hash=key;
}
function onAction(command){
  const [cmd,id,n]=command.split(':');
  const u=service()?accounts().find(u=>u.id===id):null;
  const inv=service()?available().find(x=>x.id===id):null;
  switch(cmd){
    case 'theme':root.toggleAttribute('data-dark'); render();return;
    case 'appearance':root.toggleAttribute('data-dark'); render();return tweaks();
    case 'density':root.toggleAttribute('data-dense',id==='dense');return tweaks();
    case 'scene':scene=id;resetFilters();render();return tweaks();
    case 'role':
      identity=id;data=sample();resetFilters();
      if(!service()&&['users','invites','audit','config'].includes(location.hash.slice(1))){
        sheet.close();goto('overview');return;
      }
      render();return tweaks();
    case 'resetDemo':
      data=sample();identity='owner';scene='normal';resetFilters();root.removeAttribute('data-dense');root.removeAttribute('data-dark');
      goto('overview');return toast('已重置示例');
    case 'logout':sheet.close();signedOut=true;render();window.scrollTo(0,0);return;
    case 'login':signedOut=false;return goto('overview');
    case 'close':return sheet.close();
    case 'tweaks':return tweaks();
    case 'search':query='';accountFilter='all'; goto('users');return;
    case 'user':return showUser(id);
    case 'devices':return showUser(id,true);
    case 'state':accountFilter=id;break;
    case 'clear':query='';accountFilter='all';break;
    case 'inviteState':inviteFilter=id;break;
    case 'jobFilters':return jobFilters();
    case 'jobKind':jobKind=id;render();return jobFilters();
    case 'jobState':
      jobFilter=id;
      if(sheet.open){render();return jobFilters()}
      break;
    case 'clearJobs':
      jobKind=jobFilter='全部';
      if(sheet.open){render();return jobFilters()}
      break;
    case 'auditState':auditFilter=id;break;
    case 'toggle':
      if(!u||u===actor()||(!owner()&&u.role))return;
      return verify(u.enabled?'停用账号？':'启用账号？',u.enabled?'该账号将退出所有设备，且无法再次登录。':'可以重新登录，之前退出的设备不会自动登录。',
        [['目标账号',u.name],['账号编号',u.id]],'toggle:'+id,u.enabled?'停用账号':'启用账号','user:'+id,u.enabled,false);
    case 'signoff':
      if(!u||(!owner()&&u.role)||!u.devices[n]) return;
      return verify('让这台设备退出？','下次使用需要重新登录。',[['账号',u.name],['设备',u.devices[n].label]],command,'确认退出','devices:'+id,true,false);
    case 'create':return createInvite();
    case 'days':$('#days input').value=id;return invitePreview();
    case 'copy':return copyDemo();
    case 'invite':
      if(!inv)return;
      return detail(inv.status||'可使用的邀请','邀请码只在生成时显示一次。',[['创建',date(inv.created)+' UTC'],['到期',date(inv.created+inv.days*DAY)+' UTC'],['有效期',inv.days+' 天']],
        inv.status?'':button('revoke:'+id,'撤销邀请','btn full red'));
    case 'revoke':
      if(!inv||inv.status)return;
      return verify('撤销这份邀请？','原邀请码将立即失效。需要邀请时，可以重新生成。',[['创建',date(inv.created)+' UTC'],['到期',date(inv.created+inv.days*DAY)+' UTC']],command,'撤销邀请','invite:'+id,true,false);
    default:return handleOperations(cmd,id);
  }
  render();
  const target=[...document.querySelectorAll('[data-do]')].find(b=>b.dataset.do===command);
  target?.focus({preventScroll:true});
}
function submitDemo(form){
  const [cmd,id,index]=form.dataset.submit.split(':');
  const days=form.elements.namedItem('days')?.valueAsNumber;
  const u=accounts().find(u=>u.id===id);
  const j=visibleJobs().find(j=>j.id===id);
  switch(cmd){
    case 'generate':if(service())generate(days);return;
    case 'revoke':{
      const inv=available().find(it=>it.id===id);
      if(!service()||!inv||inv.status)return;
      inv.status='已撤销';
      data.events.unshift(['撤销邀请码','成功',0,data.users.indexOf(actor())+1]);
      return finish('示例邀请已撤销');
    }
    case 'toggle':
      if(!u||!service()||u===actor()||(!owner()&&u.role))return;
      u.enabled=!u.enabled;
      if(!u.enabled)u.devices.forEach(d=>d.revoked=true);
      return finish(u.enabled?'已启用示例账号':'示例账号已停用，登录已失效');
    case 'signoff':
      if(!u||!service()||(!owner()&&u.role))return;
      u.devices[index].revoked=true;
      return finish('已退出示例设备');
    case 'retry':case 'stop':
      if(!j||j.name==='备份隔离'||(j.recovery?!recovery():!service()))return;
      j.status=cmd==='retry'?'待执行':'已取消';jobFilter='全部';
      return finish(cmd==='retry'?'示例任务已重新排队':'示例任务已取消');
    case 'queueNew':case 'queueCheck':
      if(!recovery())return;
      data.jobs.unshift({id:ids(++sequence),name:cmd==='queueNew'?'创建备份':'校验备份',age:0,status:'待执行',recovery:true,new:true});
      jobKind=jobFilter='全部';goto('jobs');return toast('示例任务已排队，等待执行器处理');
    case 'preview':return verify('核对设置变更','保存后会产生一个新版本，已有邀请不受影响。',
      [['当前版本','第 '+data.version+' 版'],['默认有效期',data.defaults+' 天 → '+days+' 天']],'save:'+days,'保存设置','defaults');
    case 'save':if(!service())return;data.version++;data.defaults=Number(id);return finish('示例设置已保存');
    case 'noFile':return finish('已演示确认步骤，没有生成或下载文件');
  }
}
function discardCode(){if($('#code'))$('#code').remove()}
document.addEventListener('click',e=>{
  const target=e.target.closest('[data-do]');
  if(target){onAction(target.dataset.do);return}
  if(e.target===sheet){
    const r=sheet.getBoundingClientRect();
    if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom) sheet.close();
  }
});
document.addEventListener('input',e=>{
  if(e.target.id==='q'){query=e.target.value;$('#people').innerHTML=peopleList()}
  if(e.target.name==='days'&&$('#expiry'))invitePreview();
});
document.addEventListener('submit',e=>{e.preventDefault();if(e.target.dataset.submit)submitDemo(e.target)});
sheet.addEventListener('close',()=>{if(!sheet.open)sheet.replaceChildren()});
window.addEventListener('hashchange',()=>{
  if(sheet.open)sheet.close();
  render();window.scrollTo(0,0);
  (page==='users'?$('#q'):null)?.focus({preventScroll:true});
});
window.addEventListener('pagehide',()=>{discardCode();sheet.close()});
if(window.matchMedia('(prefers-color-scheme: dark)').matches)root.setAttribute('data-dark','');
render();
