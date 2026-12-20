'use strict';
// 仅示范页面层级与决策点。后台动作只改变本页的演示状态。
const visibleJobs=()=>data.jobs.filter(job=>(service()||job.recovery)&&(scene!=='empty'||job.new));
let jobKind='全部';
const jobFilters=()=>openSheet('筛选任务',
  section('任务类型')+choices('jobKind',['全部',...new Set(visibleJobs().map(j=>j.name))],jobKind,'filters')+
  section('任务状态')+choices('jobState',['全部','待执行','执行中','等待重试','失败','已完成','已取消'],jobFilter,'filters')+
  '<div class="actions">'+button('clearJobs','重置')+button('close','查看结果','btn primary')+'</div>');
function jobs(){
  const list=visibleJobs().filter(j=>(jobFilter==='全部'||j.status===jobFilter)&&(jobKind==='全部'||j.name===jobKind));
  return `<section class="content">
    <div class="toolbar"><div class="filters">${choices('jobState',['全部','执行中','失败'],jobFilter,'filters')}${button('jobFilters',icon('tune')+'筛选','chip','aria-pressed="'+(jobKind!=='全部'||!['全部','执行中','失败'].includes(jobFilter))+'"')}</div>
    ${button('#workers','执行器'+icon('right'),'link')}</div>
    ${jobKind!=='全部'||!['全部','执行中','失败'].includes(jobFilter)?'<div class="between small">'+jobKind+' · '+jobFilter+button('clearJobs','清除筛选','link')+'</div>':''}
    ${scene==='error'?'<p class="alert">执行器已超过 60 秒没有联系。请检查执行器是否还在运行。</p>':''}
    ${section('任务记录','','<small>状态</small>')}
    ${list.map(j=>row('job:'+j.id,j.name,when(j.age)+' 创建',
      `<span class="${j.status==='失败'?'red':j.status==='已完成'?'green':''}">${j.status}</span>`,
      j.name.includes('备份')?'备':j.name.includes('导入')?'导':'恢',j.status==='失败'?'red':'')).join('')||empty('暂时没有任务','当前筛选下没有可查看的任务。')}
    ${note('点开一项查看编号与处理记录。排队后，执行器会依次处理。')}</section>`;
}
function workers(){
  const bad=scene==='error';
  return `<div class="readable">${button('#jobs',icon('left')+'任务记录','link')}
    ${scene==='empty'?empty('还没有执行器记录','启动执行器后，才能处理排队中的任务。'):
    section('执行器 01','','<small class="'+(bad?'red':'green')+'">'+(bad?'联系中断':'60 秒内有联系')+'</small>')+
    info([['最近联系',bad?'12/20 07:51 UTC':'12/20 08:29:52 UTC'],['当前任务',bad?'状态待核对':service()?'导入预览':'任务处理中'],['可处理','备份创建、备份校验、隔离恢复演练、备份隔离、导入预览和执行']])+
    note('最近联系只说明收到过执行器的消息。任务是否完成，请查看对应的处理记录。')}
    ${button('refresh','刷新状态','btn')}</div>`;
}
function backups(){
  const list=scene==='empty'?[]:data.backups;
  return `<div class="readable">
    <div class="between"><div><span class="eyebrow">上次校验通过</span><h2 class="lead">${list.length?'12 月 20 日 08:00':'暂无记录'}</h2></div>
    ${recovery()?button('backupNew','创建备份',service()?'btn':'btn primary'):''}</div>
    ${note('校验记录只代表当时的结果。下载时还会重新检查文件。')}
    ${section('备份清单','','<small>最近一次校验</small>')}
    ${list.map(b=>row('backup:'+b.id,'备份 · '+b.id.slice(-4),b.size+' MiB · '+b.files+' 个文件',
      `<span class="${b.status==='校验失败'?'red':'green'}">${b.status}</span><small class="sub">${when(b.age)}</small>`,'备')).join('')||empty('还没有备份','创建完成后，备份会显示在这里。')}
    ${recovery()?section('保护与演练')+row('retention','保留与保护','查看哪些备份需要保留')+row('restore','隔离恢复演练','只使用预先登记的空测试环境'):
    note('只有恢复管理员可以创建、校验、下载备份或进行隔离恢复演练。')}
    ${row('#jobs','查看任务记录')}</div>`;
}
function audit(){
  const events=scene==='empty'?[]:data.events.filter(e=>auditFilter==='全部'||e[1]===auditFilter);
  return `<section class="content"><div class="toolbar">${choices('auditState',['全部','成功','失败'],auditFilter)}
    ${button('export','导出当前筛选','link')}</div>
    ${section('管理操作','','<small>结果</small>')}
    ${events.map(e=>row('event:'+data.events.indexOf(e),e[0],when(e[2])+' · '+(e[3]?'操作者 …'+ids(e[3]).slice(-4):'本机或匿名'),
    `<span class="${e[1]==='失败'?'red':''}">${e[1]}</span>`,e[0].slice(0,1))).join('')||empty('没有符合条件的记录','换个筛选条件试试。')}
    ${note('这里只记录管理操作。脱敏诊断与操作记录分开导出。')}
    ${button('diagnostics','导出脱敏诊断','link')}</section>`;
}
function config(){
  return `<div class="readable">${section('邀请注册','history','版本 '+data.version)}
    ${row('register','允许邀请注册','','已开启')}
    ${row('defaults','邀请码默认有效期','只影响之后生成的邀请',data.defaults+' 天')}
    ${section('资料与维护')}
    ${row('attachments','附件与配额','单个附件上限、用户配额、保留时间')}
    ${row('maintenance','后台运行','任务检查间隔、备份保留天数、诊断记录')}
    ${section('外部服务')}
    ${row('providers','文字识别与 AI','连接状态与凭据')}
    ${note('此稿可试改邀请有效期，其他设置展示分组和核对方式。')}</div>`;
}
function me(){
  return `<section class="readable">${section('管理账号')+row('',actor().name,roleName(actor()),'',actor().glyph,'blue')+
    row('password','修改管理密码')+row('local','本机恢复说明','仅限在服务器上操作')+
    section('外观')+row('theme','深色模式','',root.hasAttribute('data-dark')?'开启':'关闭')+
    row('tweaks','示例设置','切换角色、数据和列表间距')+
    note('这是离线示例。所有账号与记录都是虚构的。管理角色不提供私人账单访问权。')+
    button('logout','退出示例','btn full')}</section>`;
}
function more(){
  return `<div class="readable">${section('服务管理')}
    ${service()?row('#invites','邀请码','生成与撤销',validInvites().length+' 份可用','邀'):''}
    ${row('#workers','执行器','查看最近联系时间','','执')}
    ${service()?row('#backups','备份与恢复','核对备份与校验记录','','备')+row('#audit','操作记录','查询和导出管理操作','','记')+row('#config','服务设置','邀请、附件与运行设置','','设'):''}
    ${section('我的')+row('#me',actor().name,roleName(actor()),'',actor().glyph,'blue')}</div>`;
}
function showLogin(){
  $('#shell').className='signed-out';
  document.title='登录 · 流迹管理示例';
  $('#main').innerHTML=`<section class="login">
    <div class="brand"><img src="../../../../apps/flowtrace/web/icons/Icon-192.png" width="28" height="28" alt="">流迹<span>管理</span></div>
    <h1 class="lead">登录管理后台</h1><p class="small">离线示例 · 无需输入真实账号和密码</p>
    <label class="field">管理账号<input readonly value="${actor().name}"></label>
    <label class="field">管理密码<input readonly value="••••••••••••"></label>
    ${button('login','进入示例','btn primary full')}</section>`;
}
function detail(title,description,pairs=[],actions='',back=''){
  openSheet(title,`${description?note(description):''}${pairs.length?info(pairs):''}${actions}`,back);
}
function verify(title,description,pairs,cmd,confirm,back='',danger=false,reauth=true){
  detail(title,description,pairs,`<form id="review" data-submit="${cmd}">
    ${reauth?'<label class="check"><input type="checkbox" required>模拟通过当前管理密码验证</label>':''}
    <label class="check"><input type="checkbox" required>我已核对对象和影响</label>
    <div class="actions">${button(back||'close','取消','btn')}<button type="submit" class="btn ${danger?'danger':'primary'}">${confirm}</button></div>
    ${note('仅演示操作，不会向服务器发送请求。')}</form>`,back);
}
function jobInfo(id){
  const j=visibleJobs().find(j=>j.id===id);
  if(!j)return;
  const canAct=j.name!=='备份隔离' && (j.recovery?recovery():service());
  let controls='';
  if(canAct&&j.status==='失败') controls+=row('reviewRetry:'+id,'重新排队','保留原任务和历史记录');
  if(canAct&&!['已完成','已取消'].includes(j.status)) controls+=row('reviewCancel:'+id,'<span class="red">取消任务</span>');
  detail(j.name,j.status==='失败'?'处理未完成。请先核对来源和执行器状态，再决定是否重试。':'',
    [['状态',j.status],['创建时间',when(j.age)+' UTC'],['任务编号',j.id]],controls);
}
function backupInfo(id){
  const b=data.backups.find(b=>b.id===id);
  if(!b) return;
  detail('备份 · '+b.id.slice(-4),'下载原始包会包含所有用户的私人资料和凭据摘要。请妥善保管。',
    [['备份编号',b.id],['声明大小',b.size+' MiB'],['文件数',b.files+' 个'],['历史校验',b.status+' · '+when(b.age)+' UTC']],
    recovery()?row('reviewCheck:'+id,'重新校验')+row('reviewDownload:'+id,'下载原始包'):note('创建、下载或重新校验需要恢复管理员权限。'));
}
const explain={
 database:['数据库','本次查询成功。此状态仅反映页面加载时的结果。'],
 storage:['附件与目录','附件按元数据申报大小汇总。目录是否可访问不代表每份文件都完好。'],
 retention:['保留与保护','最近恢复点、保留标记和任务引用会继续保护备份。预览最多可选 20 份，预览本身不移动或删除文件。','本例没有可以隔离的备份。'],
 restore:['隔离恢复演练','需要预先登记的空测试环境。先预览，核对备份、目标和影响后才能提交。','本例没有可用的测试目标。'],
 diagnostics:['导出脱敏诊断','诊断仅含允许导出的排障信息。本例不提供真实文件。'],
 register:['邀请注册','开启后，持有效邀请码的用户可注册。关闭不影响现有账号登录。'],
 attachments:['附件与配额','限制单个附件、每位用户的总额度，以及孤立附件的保留时间。','每位用户的额度不能小于单个附件上限。'],
 maintenance:['后台运行','管理任务检查间隔、备份保留时间和诊断记录。修改保留时间不会立即清理备份。'],
 providers:['文字识别与 AI','服务地址由部署时登记。密钥只显示配置状态，允许保留、替换或移除当前引用。','文字识别与 AI 均未启用。'],
 password:['修改管理密码','正式页面需输入当前密码与两次新密码。修改后，其他登录将失效。','离线示例不接收密码。'],
 local:['本机恢复说明','管理入口丢失时，需要有权限的运维人员在服务器上恢复已有账号。网页只展示步骤。'],
 reset:['重置账号密码','需要核对目标账号、本人管理密码和新密码。成功后，该账号在所有设备上都要重新登录。','离线示例不接收密码。'],
 roles:['修改角色','只有服务器所有者能授予管理角色。修改后，该账号的后台登录会失效，需保留有效的服务器所有者和可恢复管理身份。','示例只展示影响说明。'],
};
function handleOperations(cmd,id){
  if(Object.hasOwn(explain,cmd)){
    const [title,body,extra]=explain[cmd];
    return detail(title,body,[],extra?note(extra):'');
  }
  switch(cmd){
    case 'job':return jobInfo(id);
    case 'backup':return backupInfo(id);
    case 'reviewRetry':
    case 'reviewCancel':{
      const j=visibleJobs().find(j=>j.id===id);
      if(!j||j.name==='备份隔离'||(j.recovery?!recovery():!service()))return;
      const stop=cmd==='reviewCancel';
      return verify(stop?'取消任务？':'重新排队？',stop?'已在进行的文件检查可能会继续，但任务不能再提交结果。':'执行器领取后才会开始，原任务记录会保留。',[['任务',j.name],['完整编号',id]],
        (stop?'stop:':'retry:')+id,stop?'取消任务':'重新排队','job:'+id,stop);
    }
    case 'backupNew':if(recovery())return verify('创建备份？','包含所有用户资料。备份期间，其他请求可能需要稍等。系统私有密钥需另外保管。',[['服务','演示服务器'],['服务编号',ids(901)]],'queueNew','排队创建');return;
    case 'reviewCheck':
    case 'reviewDownload':{
      if(!recovery()||!data.backups.some(b=>b.id===id))return;
      const download=cmd==='reviewDownload';
      return verify(download?'下载原始包？':'重新校验备份？',download?'包内含所有用户私人资料和凭据摘要。正式下载前会重新校验，示例不生成文件。':'只检查文件和清单，不恢复也不修改数据。',[['备份编号',id]],
        download?'noFile':'queueCheck',download?'模拟下载':'排队校验','backup:'+id);
    }
    case 'refresh':return toast('已刷新示例状态');
    case 'event':{
      const [name,res,age,actorId]=data.events[id];
      return detail(name,'',[['操作时间',when(age)+' UTC'],['操作者',actorId?ids(actorId):'本机或匿名'],['结果',res]]);
    }
    case 'export':return verify('导出操作记录？','只包含当前筛选的管理记录，最多 5,000 条。示例不生成文件。',[['结果',auditFilter],['格式','JSONL']],'noFile','模拟导出');
    case 'defaults':return openSheet('邀请码默认有效期',`<form id="days" data-submit="preview">
      <label class="field">有效天数（1 至 30 天）<input name="days" type="number" required min="1" max="30" value="${data.defaults}"></label>
      ${note('只影响之后生成的邀请。')}<button type="submit" class="btn primary full">预览变更</button></form>`);
    case 'history':return detail('设置版本','正式后台可以核对旧版本，并以新版本恢复设置。',
      [['当前版本','第 '+data.version+' 版'],['邀请有效期',data.defaults+' 天']]);
  }
}
