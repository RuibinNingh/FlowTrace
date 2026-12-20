// 仅供离线原型。全部记录虚构，以 2026-12-20 08:30 UTC 为示例时间。
const snapshot = Date.UTC(2026, 11, 20, 8, 30);
const DAY = 86400000;
const roles = {owner: '服务器所有者', service: '服务管理员', recovery: '恢复管理员'};
const ids = (n) => '00000000-0000-4000-8000-' + String(n).padStart(12, '0');
function sample() {
  const users = [
    ['demo_owner', 'D', 'owner',  3, 2, 2, 68],
    ['linxia',     'L', '',      16, 9, 2, 42],
    ['qiu_ye',     'Q', '',      48, 45, 1, 32],
    ['yuchuan',    'Y', 'service', 92, 83, 1, 24],
    ['muyu',       'M', '',      940, 700, 2, 18],
    ['he_an',      'H', 'recovery', 3480, null, 1, 9],
    ['yiqing',     'Y', '',       null, null, 0, 6],
    ['summer',     'S', '',      5800, null, 0, 5],
  ].map(([name, glyph, role, login, sync, sessions, age], i) => ({
    name, glyph, role, login, sync, id: ids(i + 1), enabled: name !== 'summer',
    created: snapshot - age * DAY, bytes: [38, 27, 21, 18, 16, 8, 0, 0][i],
    devices: Array.from({length:sessions}, (_, j) => ({
      label: j === 0 && role ? 'Chrome · 网页后台' : j === 1 ? 'Android · 记账客户端' : 'Windows · 记账客户端',
      revoked: false,
    })),
  }));
  const invites = [
    [0.0625, 7, ''], [1.25, 3, ''], [2.5, 7, '已使用'], [3, 7, '已撤销'], [10, 1, '已过期'],
  ].map(([age, days, status], i) => ({
    id: ids(101 + i), created: snapshot - age * DAY, days, status,
  }));
  const jobs = [
    ['导入预览','执行中', 4, false], ['校验备份','已完成', 30, true],
    ['创建备份','已完成', 41, true], ['执行导入','失败', 65, false],
    ['校验备份','失败', 120, true], ['隔离恢复演练','已完成', 1500, true],
    ['备份隔离','已完成', 3000, true],
  ].map(([name,status,age,recovery],i) => ({id:ids(201+i),name,status,age,recovery}));
  const backups = [
    {id:ids(301),size:158,files:221,age:30,status:'校验通过'},
    {id:ids(302),size:143,files:203,age:120,status:'校验失败'},
    {id:ids(303),size:136,files:188,age:1500,status:'校验通过'},
  ];
  const events = [
    ['登录后台','成功',3,1], ['生成邀请码','成功',90,1], ['登录后台','成功',92,4],
    ['登录后台','失败',99,null], ['修改服务设置','成功',240,4],
    ['撤销邀请码','成功',2850,1],
  ];
  return {users, invites, jobs, backups, events, defaults:7, version:4};
}
