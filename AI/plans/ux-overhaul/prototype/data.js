/* 流迹 UI 示例 · 示例数据（全部为虚构，仅用于展示版式与交互） */
(function () {
  'use strict';

  const TODAY = '2026-12-20';

  // 分类：glyph 为“字标”，默认取名称首字，可单独指定（如 工资 → 薪）。
  const categories = [
    { id: 'food', name: '餐饮', glyph: '餐', kind: 'expense' },
    { id: 'transport', name: '交通', glyph: '交', kind: 'expense' },
    { id: 'shopping', name: '购物', glyph: '购', kind: 'expense' },
    { id: 'daily', name: '日用', glyph: '日', kind: 'expense' },
    { id: 'housing', name: '居住', glyph: '住', kind: 'expense' },
    { id: 'fun', name: '娱乐', glyph: '娱', kind: 'expense' },
    { id: 'phone', name: '通讯', glyph: '讯', kind: 'expense' },
    { id: 'health', name: '医疗', glyph: '医', kind: 'expense' },
    { id: 'gift', name: '人情', glyph: '人', kind: 'expense' },
    { id: 'study', name: '学习', glyph: '学', kind: 'expense' },
    { id: 'salary', name: '工资', glyph: '薪', kind: 'income' },
    { id: 'bonus', name: '奖金', glyph: '奖', kind: 'income' },
    { id: 'redpacket', name: '红包', glyph: '红', kind: 'income' },
    { id: 'interest', name: '理财', glyph: '息', kind: 'income' },
  ];

  const accounts = [
    { id: 'cmb', name: '招行储蓄卡', group: '银行卡', balance: 4826530 },
    { id: 'wechat', name: '微信零钱', group: '电子钱包', balance: 128640 },
    { id: 'alipay', name: '支付宝', group: '电子钱包', balance: 356210 },
    { id: 'cash', name: '现金', group: '现金', balance: 42000 },
    { id: 'credit', name: '招行信用卡', group: '信用卡', balance: -112300 },
  ];

  // [日期, 分类, 备注, 金额(元), 账户]；收入为正，支出写正数由分类决定方向。
  const rawDecember = [
    ['2026-12-01', 'food', '早餐', 8.5, 'wechat'],
    ['2026-12-01', 'transport', '地铁', 4, 'alipay'],
    ['2026-12-01', 'housing', '12月房租', 2800, 'cmb'],
    ['2026-12-02', 'food', '午饭', 26, 'wechat'],
    ['2026-12-02', 'daily', '超市', 64.3, 'alipay'],
    ['2026-12-03', 'food', '晚饭', 38, 'wechat'],
    ['2026-12-03', 'phone', '话费充值', 50, 'alipay'],
    ['2026-12-04', 'transport', '打车', 23.6, 'alipay'],
    ['2026-12-04', 'food', '咖啡', 18, 'wechat'],
    ['2026-12-05', 'shopping', '冬季外套', 459, 'credit'],
    ['2026-12-06', 'fun', '电影 · 两张', 76, 'wechat'],
    ['2026-12-06', 'food', '朋友聚餐', 168, 'credit'],
    ['2026-12-07', 'food', '早餐', 9, 'wechat'],
    ['2026-12-08', 'transport', '地铁', 4, 'alipay'],
    ['2026-12-08', 'food', '午饭', 24, 'wechat'],
    ['2026-12-09', 'study', '技术书', 89, 'alipay'],
    ['2026-12-10', 'salary', '12月工资', 12000, 'cmb'],
    ['2026-12-10', 'food', '午饭', 27, 'wechat'],
    ['2026-12-11', 'health', '感冒药', 36.8, 'alipay'],
    ['2026-12-12', 'shopping', '耳机', 299, 'credit'],
    ['2026-12-12', 'food', '外卖', 32, 'wechat'],
    ['2026-12-13', 'fun', '游戏', 68, 'alipay'],
    ['2026-12-14', 'food', '火锅', 186, 'credit'],
    ['2026-12-14', 'transport', '打车', 31, 'alipay'],
    ['2026-12-15', 'daily', '洗衣液、纸巾', 45.9, 'alipay'],
    ['2026-12-16', 'food', '午饭', 25, 'wechat'],
    ['2026-12-16', 'transport', '地铁', 4, 'alipay'],
    ['2026-12-17', 'gift', '同事生日礼物', 120, 'wechat'],
    ['2026-12-17', 'food', '晚饭', 42, 'wechat'],
    ['2026-12-18', 'food', '咖啡', 22, 'wechat'],
    ['2026-12-18', 'transport', '地铁', 4, 'alipay'],
    ['2026-12-19', 'shopping', '书架', 159, 'alipay'],
    ['2026-12-19', 'food', '午饭', 28, 'wechat'],
    ['2026-12-20', 'redpacket', '收到红包', 200, 'wechat'],
    ['2026-12-20', 'food', '早午餐', 48, 'wechat'],
  ];

  const kindOf = (id) => categories.find((c) => c.id === id).kind;
  const transactions = rawDecember.map(([date, category, note, yuan, account], i) => ({
    id: 'd' + i,
    date,
    category,
    note,
    amount: Math.round(yuan * 100),
    kind: kindOf(category) === 'income' ? 'income' : 'expense',
    account,
    source: 'manual',
  }));

  // ---- 钱迹导出示例文件：2026-08-01 至 2026-11-30，共 105 条 ----
  function rng(seed) {
    return function () {
      seed |= 0;
      seed = (seed + 0x6d2b79f5) | 0;
      let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  const rand = rng(20261130);
  const pick = (arr) => arr[Math.floor(rand() * arr.length)];
  const between = (lo, hi) => Math.round((lo + rand() * (hi - lo)) * 10) / 10;

  // 钱迹分类 → 条数、金额范围、备注
  const qianjiPlan = [
    { key: '支出 · 餐饮', name: '餐饮', kind: 'expense', n: 38, lo: 12, hi: 68, notes: ['午饭', '晚饭', '早餐', '咖啡', '食堂', '外卖'] },
    { key: '支出 · 交通', name: '交通', kind: 'expense', n: 18, lo: 3, hi: 45, notes: ['地铁', '公交', '打车'] },
    { key: '支出 · 购物', name: '购物', kind: 'expense', n: 12, lo: 39, hi: 420, notes: ['衣服', '耳机', '书', '鞋', '网购'] },
    { key: '支出 · 日用', name: '日用', kind: 'expense', n: 6, lo: 9, hi: 89, notes: ['纸巾', '洗衣液', '超市', '牙膏'] },
    { key: '支出 · 房租', name: '房租', kind: 'expense', n: 4, fixed: 2800, notes: ['房租'] },
    { key: '支出 · 话费', name: '话费', kind: 'expense', n: 4, fixed: 50, notes: ['话费充值'] },
    { key: '支出 · 宵夜', name: '宵夜', kind: 'expense', n: 9, lo: 18, hi: 60, notes: ['烧烤', '夜宵', '炒粉'] },
    { key: '支出 · 水果', name: '水果', kind: 'expense', n: 6, lo: 15, hi: 48, notes: ['苹果', '橙子', '水果店'] },
    { key: '收入 · 工资', name: '工资', kind: 'income', n: 4, fixed: 12000, notes: ['工资'] },
    { key: '收入 · 奖金', name: '奖金', kind: 'income', n: 1, fixed: 3000, notes: ['季度奖金'] },
  ];

  const start = Date.UTC(2026, 7, 1);
  const days = 122; // 8/1 – 11/30
  const iso = (ms) => new Date(ms).toISOString().slice(0, 10);
  const qianjiRows = [];
  let line = 2;
  qianjiPlan.forEach((plan) => {
    for (let k = 0; k < plan.n; k++) {
      let date;
      if (plan.name === '房租') date = iso(Date.UTC(2026, 7 + k, 1));
      else if (plan.name === '工资') date = iso(Date.UTC(2026, 7 + k, 10));
      else if (plan.name === '话费') date = iso(Date.UTC(2026, 7 + k, 3));
      else if (plan.name === '奖金') date = '2026-10-25';
      else date = iso(start + Math.floor(rand() * days) * 86400000);
      const yuan = plan.fixed ?? between(plan.lo, plan.hi);
      qianjiRows.push({
        key: plan.key,
        date,
        note: pick(plan.notes),
        amount: Math.round(yuan * 100),
        kind: plan.kind,
      });
    }
  });
  // 3 笔退款：关联同批次的购物支出
  const shoppingRows = qianjiRows.filter((r) => r.key === '支出 · 购物').sort((a, b) => b.amount - a.amount);
  [0, 2, 4].forEach((idx) => {
    const src = shoppingRows[idx];
    const back = Math.round(src.amount * (idx === 0 ? 1 : 0.5));
    const d = new Date(src.date + 'T00:00:00Z');
    d.setUTCDate(Math.min(d.getUTCDate() + 4, 28));
    qianjiRows.push({ key: '支出 · 购物', date: d.toISOString().slice(0, 10), note: '退款 · ' + src.note, amount: back, kind: 'refund', refundOf: src });
  });
  qianjiRows.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));
  qianjiRows.forEach((r) => (r.line = line++));

  // 默认对应建议：同名 / 相近 / 将新建
  const qianjiMapping = [
    { key: '支出 · 餐饮', status: 'same', target: 'food' },
    { key: '支出 · 交通', status: 'same', target: 'transport' },
    { key: '支出 · 购物', status: 'same', target: 'shopping' },
    { key: '支出 · 日用', status: 'same', target: 'daily' },
    { key: '支出 · 房租', status: 'similar', target: 'housing' },
    { key: '支出 · 话费', status: 'similar', target: 'phone' },
    { key: '支出 · 宵夜', status: 'create', target: null, similar: ['food'] },
    { key: '支出 · 水果', status: 'create', target: null, similar: ['food', 'daily'] },
    { key: '收入 · 工资', status: 'same', target: 'salary' },
    { key: '收入 · 奖金', status: 'same', target: 'bonus' },
  ];

  const qianjiProblems = [
    { line: 52, field: '金额', value: '12,5O', reason: '金额里有字母 O，读不成数字' },
    { line: 87, field: '时间', value: '2026-13-02', reason: '月份是 13，不是有效日期' },
  ];

  window.FT_DATA = {
    TODAY,
    books: [
      { id: 'daily', name: '日常生活' },
      { id: 'travel', name: '旅行账本' },
    ],
    categories,
    accounts,
    transactions,
    budget: 600000,
    qianji: {
      fileName: '钱迹导出_20261130.xlsx',
      fileSize: '16 KB',
      rows: qianjiRows,
      plan: qianjiPlan,
      mapping: qianjiMapping,
      problems: qianjiProblems,
    },
  };
})();
