'use strict';
// 原型只有内存状态，不向服务器提交任何表单。
const $ = sel => document.querySelector(sel);
const root = document.documentElement;
const sheet = $('#sheet');
let data = sample(), identity = 'owner', scene = 'normal', page, toastHandle;
let accountFilter = 'all', query = '', inviteFilter = '全部', jobFilter = '全部', auditFilter = '全部';
let signedOut = false, sequence = 500;
const safe = text => String(text).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;').replaceAll("'",'&#39;');
const service = () => identity !== 'recovery';
const recovery = () => identity === 'recovery' || identity === 'both';
const owner = () => identity === 'owner' || identity === 'both';
const actor = () => owner() ? data.users[0] : data.users.find(u=>u.role===identity);
const roleName = u => u.role === 'owner' && identity === 'both' ? '所有者 · 恢复管理员' : roles[u.role] || '普通用户';
const active = user => user.enabled ? user.devices.filter(d=>!d.revoked).length : 0;
const date = t => new Date(t).toISOString().slice(0,16).replace('T',' ');
const shortTime = t => date(t).slice(5).replace('-', '/');
const when = min => min === null ? '无记录' : shortTime(snapshot - min*60000);
const label = {overview:'概况',users:'账号',invites:'邀请码',jobs:'任务',workers:'执行器',backups:'备份与恢复',audit:'操作记录',config:'服务设置',me:'我的',more:'更多'};
const paths = {
  plus:'M12 5v14M5 12h14',right:'m9 6 6 6-6 6',left:'m15 6-6 6 6 6',close:'m6 6 12 12M6 18 18 6',
  moon:'M20.4 14.2a9 9 0 0 1-10.6-10.6 9 9 0 1 0 10.6 10.6Z',
  sun:'M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5',
  search:'M17.5 10.5a7 7 0 1 1-14 0 7 7 0 0 1 14 0Zm-2 5 5 5',
  tune:'M3 7h3m6 0h9M3 17h9m6 0h3M12 7a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM18 17a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z',
  copy:'M8 7h11a2 2 0 0 1 2 2v11H8ZM15 7V3H3v13h5',
  check:'m4 12 5 5L20 6',clock:'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM12 7v5l3 2'
};
function icon(which, cls=''){
  return `<svg class="${cls}" viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[which]}"/></svg>`;
}
const action = cmd => cmd.startsWith('#') ? `href="${cmd}"` : `type="button" data-do="${cmd}"`;
function button(cmd, body, cls='btn', attrs=''){
  const tag = cmd.startsWith('#')?'a':'button';
  return `<${tag} class="${cls}" ${action(cmd)} ${attrs}>${body}</${tag}>`;
}
const tool = (cmd, name, pic, cls='icon') => button(cmd, icon(pic), cls, `aria-label="${name}" title="${name}"`);
const tag = s => `<span class="tag">${s}</span>`;
const section = (name, link='', caption='') => `<div class="section"><h2>${name}</h2>${link ? button(link, caption+icon('right'),'link') : caption}</div>`;
const note = msg => `<p class="note">${msg}</p>`;
const empty = (name, msg) => `<div class="empty"><strong>${name}</strong>${note(msg)}</div>`;
function row(cmd,name,sub='',value='',glyph='',tone=''){
  const mark = glyph ? `<span class="glyph ${tone}" aria-hidden="true">${glyph}</span>` : '';
  const content = `${mark}<span class="copy"><span><span class="name">${name}</span>${sub?`<span class="sub">${sub}</span>`:''}</span>${value?`<span class="value">${value}</span>`:''}${cmd?icon('right','chev'):''}</span>`;
  return cmd?button(cmd,content,'row'):`<div class="row">${content}</div>`;
}
const info = pairs => `<dl class="info">${pairs.map(([key,val])=>`<div><dt>${key}</dt><dd>${val}</dd></div>`).join('')}</dl>`;
function choices(cmd,options,current,cls='choices'){
  return `<div class="${cls}">${options.map(o=>{
    const [key,name]=Array.isArray(o)?o:[o,o];
    return button(cmd+':'+key,name,cls==='filters'?'chip':'',`aria-pressed="${current===key}"`);
  }).join('')}</div>`;
}
function openSheet(title,body,back=''){
  sheet.innerHTML=`<div class="dialog-head">${back?tool(back,'返回','left','icon back'):''}<h2 id="sheet-title" tabindex="-1">${title}</h2>${tool('close','关闭','close')}</div>${body}`;
  if(!sheet.open) sheet.showModal();
  sheet.scrollTop=0;
  $('#sheet-title').focus({preventScroll:true});
}
function toast(msg){
  clearTimeout(toastHandle);
  $('#toast').textContent=msg;
  toastHandle=setTimeout(()=>$('#toast').textContent='',3200);
}
function finish(msg){
  sheet.close();
  render();
  toast(msg);
}
function nav(key, text=label[key], selected=page===key){
  return button('#'+key,text,'nav-link',selected?'aria-current="page"':'');
}
function navigation(){
  const main = service()?['overview','users','invites']:['overview'];
  const ops = ['jobs','backups',...(service()?['audit','config']:[])];
  const more = !['overview','users','jobs',...(service()?[]:['backups'])].includes(page);
  $('#desktop').innerHTML=`${service()&&page!=='invites'?button('create',icon('plus')+'生成邀请码','btn primary'):''}
    <nav aria-label="管理导航">${main.map(k=>nav(k)).join('')}<div class="nav-cap">服务</div>
    ${ops.map(k=>nav(k,label[k],page===k||k==='jobs'&&page==='workers')).join('')}</nav>
    <div class="rail-foot">${row('#me',actor().name,roleName(actor()))}</div>`;
  $('#mobile').innerHTML=nav('overview')+(service()?nav('users')+button('create','<span>'+icon('plus')+'</span>','plus','aria-label="生成邀请码"'):'')+
    nav('jobs')+(service()?'':nav('backups','备份'))+nav('more','更多',more);
}
function header(){
  const dark=root.hasAttribute('data-dark');
  return `<header class="top"><div class="headline"><h1>${label[page]}</h1><span class="small">${page==='overview'?'12 月 20 日':'UTC'}</span></div>
    <div class="actions">${button('tweaks',icon('tune')+'示例','link','aria-label="示例设置" title="切换示例数据和角色"')}
      ${tool('theme',dark?'切换到浅色':'切换到深色',dark?'sun':'moon')}
      ${service()&&page==='overview'?tool('search','查找账号','search'):''}
    </div></header>`;
}
const accounts = () => scene==='empty'? [actor()]:data.users;
const peopleRow = user => row('user:'+user.id, safe(user.name)+(user===actor()?tag('我'):''),
  roleName(user),user.enabled? (user.sync===null?'尚未同步':when(user.sync)):'<span class="red">已停用</span>',user.glyph,user===actor()?'blue':'');
const available = () => scene==='empty'?data.invites.filter(it=>it.new):data.invites;
const validInvites = () => available().filter(it=>!it.status);
function inviteRow(it){
  const until=it.created+it.days*DAY;
  return row('invite:'+it.id, shortTime(until)+(it.status==='已过期'?' 已过期':' 到期'),
    shortTime(it.created)+' 创建 · '+it.days+' 天',it.status||'<span class="green">可使用</span>','邀',it.status?'':'green');
}
function overview(){
  const people=accounts(), enabled=people.filter(u=>u.enabled);
  const synced=enabled.filter(u=>u.sync!==null&&u.sync<10080).length;
  const logins=enabled.reduce((n,u)=>n+active(u),0);
  const activeCodes=validInvites();
  const bad=scene==='error', blank=scene==='empty';
  const hero=`<section class="hero"><div class="eyebrow">已注册账号</div><div class="number">${people.length}<small>个</small></div>
    <dl class="stats"><div><dt>已启用</dt><dd>${enabled.length}</dd></div><div><dt>有效登录</dt><dd>${logins}</dd></div><div><dt>可用邀请</dt><dd>${activeCodes.length}</dd></div></dl>
    <progress class="meter" aria-label="近七天同步账号占已启用账号的比例" value="${synced}" max="${enabled.length||1}"></progress>
    <div class="between"><span>近 7 天有同步</span><span>${synced} / ${enabled.length} 个启用账号</span></div></section>`;
  const health=`<div>${section('运行情况')}
    ${row('database','数据库','','<span class="green status">查询成功</span>')}
    ${row('storage','数据目录','',bad?'<span class="red status">无法访问</span>':'<span class="green status">可访问</span>')}
    ${row('#workers','执行器','',blank?'尚无记录':bad?'<span class="red">联系中断</span>':'1 个刚联系过')}
    ${row('#backups','上次校验通过','',blank?'暂无记录':'12/20 08:00')}
    ${section('附件') }
    ${row('storage','已就绪','',people.reduce((n,u)=>n+u.bytes,0)+' MiB')}
    ${row('storage','上传预留','','0 B')}
    ${note('按附件申报大小统计，实际磁盘占用可能不同。')}</div>`;
  const primary=service()?`<section>${section('账号 <small>最近同步 · UTC</small>','#users','全部 '+people.length+' 个')}
    <div>${people.slice(0,5).map(peopleRow).join('')}</div>
    ${section('可用邀请','#invites','邀请记录')}
    <div>${activeCodes.slice(0,3).map(inviteRow).join('')||empty('还没有可用邀请','生成邀请码后，可以邀请一人注册。')}</div>
    </section>`:
    `<section>${section('恢复管理')}${row('#backups','备份与恢复','查看校验记录与隔离演练','','备')}
    ${row('#jobs','恢复任务','查看创建、校验、演练和隔离进度','','任')}
    ${row('#workers','执行器','核对最近联系时间','','执')}
    ${note('当前角色仅管理恢复工作。账号名单与邀请记录只对服务管理人员开放。')}</section>`;
  return (bad?`<div class="alert">数据目录暂时无法访问。请检查目录权限，再核对执行器状态。${button('#workers','查看执行器','link red')}</div>`:'')+
    `<div class="split">${primary}<aside class="stick">${hero}${health}</aside></div>`;
}
function peopleList(){
  const list=accounts().filter(u=>(u.name.includes(query.trim().toLowerCase())||u.id===query.trim()) &&
    (accountFilter==='all'||u.enabled===(accountFilter==='enabled')));
  return section('账号 '+list.length,'','<small>最近同步</small>')+
    (list.map(peopleRow).join('')||empty('找不到这个账号','试试输入部分账号名，或清除筛选。')+button('clear','清除筛选','btn full'));
}
function users(){
  return `<div class="content"><div class="toolbar">
    <label class="search">${icon('search')}<input type="search" id="q" maxlength="64" aria-label="搜索账号名或完整编号" placeholder="搜索账号名或完整编号" value="${safe(query)}"></label>
    ${choices('state',[['all','全部'],['enabled','已启用'],['disabled','已停用']],accountFilter)}</div>
    <div id="people">${peopleList()}</div></div>`;
}
function invites(){
  const list=available().filter(it=>inviteFilter==='全部'||inviteFilter===(it.status||'可使用'));
  return `<section class="readable"><div class="between"><div><span class="eyebrow">还可使用</span><div class="number">${validInvites().length}<small>份</small></div></div>
    ${button('create',icon('plus')+'生成邀请码','btn primary desk')}
    <span class="phone small">点下方 ＋ 生成邀请</span></div>
    ${choices('inviteState',['全部','可使用','已使用','已过期','已撤销'],inviteFilter,'filters')}
    ${section('邀请记录','','<small>单次使用</small>')}
    ${list.map(inviteRow).join('')||empty('这里还没有记录','换个筛选条件，或生成新的邀请码。')}
    ${note('邀请码只在生成时显示一次，历史记录不会保留可复制的原文。')}</section>`;
}
function render(){
  if(signedOut){showLogin();return}
  const wanted=location.hash.slice(1);
  page=Object.hasOwn(label,wanted)&& (service()||!['users','invites','audit','config'].includes(wanted)) ? wanted:'overview';
  $('#shell').className='';
  navigation();
  const views={overview,users,invites,jobs,workers,backups,audit,config,me,more};
  $('#main').innerHTML=header()+`<div class="screen">${views[page]()}</div>`;
  document.title=label[page]+' · 流迹管理示例';
}
