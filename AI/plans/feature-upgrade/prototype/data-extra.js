/* 功能升级示例的补充数据（全部虚构）。在旧版 data.js 之后、app.js 之前载入。 */
(function () {
  'use strict';
  const D = window.FT_DATA;
  D.tags = [
    { id: 'trip', name: '出差', color: '#2a66e8' },
    { id: 'weekend', name: '周末', color: '#217555' },
    { id: 'claim', name: '待报销', color: '#b3701a' },
    { id: 'gift', name: '送礼', color: '#a3456f' },
    { id: 'home', name: '搬家', color: '#6a5acd', archived: true },
  ];
  const add = (id, date, category, note, yuan, account, tags = [], book = 'daily') =>
    ({ id, date, category, note, amount: Math.round(yuan * 100), kind: D.categories.find((c) => c.id === category).kind === 'income' ? 'income' : 'expense', account, tags, book, source: 'manual' });
  D.transactions.push(
    add('x1', '2026-11-03', 'transport', '上海往返高铁\n去程 G1234，回程改签\n发票已开', 1106, 'credit', ['trip', 'claim']),
    add('x2', '2026-11-03', 'food', '星巴克\n和客户见面', 76, 'credit', ['trip', 'claim']),
    add('x3', '2026-11-04', 'food', '客户晚餐\n4 个人\n记得要发票', 468, 'credit', ['trip', 'claim']),
    add('x4', '2026-11-05', 'food', '机场早餐', 58, 'wechat', ['trip']),
    add('x5', '2026-11-05', 'housing', '酒店两晚\n前台报公司名有协议价', 836, 'cmb', ['trip', 'claim']),
    add('x6', '2026-11-08', 'food', '周末火锅', 214, 'wechat', ['weekend']),
    add('x7', '2026-11-10', 'salary', '11月工资', 12000, 'cmb'),
    add('x8', '2026-11-15', 'fun', '话剧票\n第 3 排', 380, 'alipay', ['weekend']),
    add('x9', '2026-11-21', 'gift', '妈妈生日蛋糕', 268, 'wechat', ['gift']),
    add('x10', '2026-11-26', 'food', '星巴克', 36, 'wechat'),
  );
  D.transactions.forEach((t) => { t.tags ||= []; t.book ||= 'daily'; });
  const note = (n, text, tags) => { const t = D.transactions.find((x) => x.note === n); t.note = text; t.tags = tags; };
  note('朋友聚餐', '朋友聚餐\n小林先垫的，已经转给他\n下次轮到我请', ['weekend']);
  note('同事生日礼物', '同事生日礼物\n四个人一起凑的', ['gift']);
  D.otherBook = [
    add('t1', '2026-10-02', 'food', '青岛海鲜大排档', 326, 'wechat', [], 'travel'),
    add('t2', '2026-10-03', 'fun', '崂山门票\n提前一天网上买便宜', 180, 'alipay', [], 'travel'),
    add('t3', '2026-10-04', 'food', '海鲜面', 45, 'wechat', [], 'travel'),
  ];
  D.perms = [
    { id: 'bills.read', name: '查看账单', desc: '账本、分类、标签、账单、统计和预算', locked: true },
    { id: 'assets.read', name: '查看资产', desc: '账户、余额和净资产', risk: '账户名称和余额也会发给 AI。' },
    { id: 'bills.write', name: '记账和修改', desc: '新增账单，修改已有账单', risk: '改错会影响余额和统计。' },
    { id: 'catalog.write', name: '分类、标签、预算', desc: '新建、修改和归档' },
    { id: 'delete', name: '删除', desc: '删除它本来就能修改的内容', risk: '可能一次删掉很多账单。' },
    { id: 'assets.write', name: '管理资产', desc: '新建和修改账户，调整余额', risk: '改动账户或余额会直接改变净资产。' },
    { id: 'books.manage', name: '管理账本', desc: '新建账本、改设置、跨账本移动账单', risk: '可以改变账本设置，或把账单移到别的账本。' },
    { id: 'members.manage', name: '管理成员', desc: '邀请、改角色、移出', risk: '可以让别人看到账本，或把人移出。' },
    { id: 'data.transfer', name: '导入导出', desc: '批量导入，导出账单', risk: '可以一次写入大量账单，或取走整本账。' },
  ];
  D.aiKeys = [{ id: 'k1', name: '书房电脑', preset: '日常记账', books: '日常生活', until: '2027-03-12', used: '今天 09:12', active: true }];
  D.aiLog = [
    { id: 'l1', key: '书房电脑', when: '今天 09:12', title: '记了 3 笔账单', lines: ['餐饮 · 早午餐 −48.00', '交通 · 地铁 −4.00', '日用 · 垃圾袋 −12.90'], state: 'ok' },
    { id: 'l2', key: '书房电脑', when: '昨天 21:40', title: '修改 1 笔账单', lines: ['购物 · 书架　分类：日用 → 购物'], state: 'ok' },
    { id: 'l3', key: '书房电脑', when: '12月18日 20:05', title: '删除 2 笔账单', lines: ['餐饮 · 咖啡 −22.00', '餐饮 · 咖啡 −22.00（重复）'], state: 'ok' },
    { id: 'l4', key: '书房电脑', when: '12月16日 08:30', title: '新建标签「待报销」', lines: [], state: 'changed' },
    { id: 'l5', key: '书房电脑', when: '12月10日 19:22', title: '修改 5 笔账单', lines: ['给出差期间的账单加上标签「出差」'], state: 'expired' },
  ];
})();
