/* 搜索条件识别。规则与 plan.md 的 1C 一致，供示例使用，不是正式实现。 */
(function () {
  'use strict';
  const pad = (n) => String(n).padStart(2, '0');
  const iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  const day = (s) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); };
  const md = (s) => { const d = day(s); return `${d.getMonth() + 1}月${d.getDate()}日`; };
  const plus = (d, n) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);

  /* 返回 [起, 止]（含两端），认不出返回 null */
  function dates(word, todayIso) {
    const now = day(todayIso), y = now.getFullYear(), m = now.getMonth();
    const month = (yy, mm) => [new Date(yy, mm, 1), new Date(yy, mm + 1, 0)];
    const monday = plus(now, -((now.getDay() + 6) % 7));
    const fixed = {
      今天: [now, now], 昨天: [plus(now, -1), plus(now, -1)], 前天: [plus(now, -2), plus(now, -2)],
      本周: [monday, plus(monday, 6)], 这周: [monday, plus(monday, 6)], 上周: [plus(monday, -7), plus(monday, -1)],
      本月: month(y, m), 这个月: month(y, m), 上月: month(y, m - 1), 上个月: month(y, m - 1),
      今年: [new Date(y, 0, 1), new Date(y, 11, 31)], 去年: [new Date(y - 1, 0, 1), new Date(y - 1, 11, 31)],
    }[word];
    if (fixed) return fixed.map(iso);
    const x = word.match(/^(?:(\d{4})年)?(?:(\d{1,2})月)?(?:(\d{1,2})[日号])?$/);
    if (!x || !(x[1] || x[2]) || (x[3] && !x[2])) return null;
    const mm = x[2] ? Number(x[2]) - 1 : null;
    if (mm === null) return [new Date(+x[1], 0, 1), new Date(+x[1], 11, 31)].map(iso);
    if (mm < 0 || mm > 11) return null;
    const dd = x[3] ? Number(x[3]) : null;
    let yy = x[1] ? Number(x[1]) : y;
    if (!x[1] && new Date(yy, mm, dd || 1) > now) yy--;
    if (dd === null) return month(yy, mm).map(iso);
    const exact = new Date(yy, mm, dd);
    return exact.getMonth() === mm ? [iso(exact), iso(exact)] : null;
  }

  function amount(word) {
    const n = '(\\d+(?:\\.\\d{1,2})?)(?:元|块)?';
    let x;
    if ((x = word.match(new RegExp(`^(?:大于|超过|>|＞)${n}$`)))) return { min: +x[1], open: true, label: `大于 ${x[1]}` };
    if ((x = word.match(new RegExp(`^${n}以上$`)))) return { min: +x[1], label: `${x[1]} 以上` };
    if ((x = word.match(new RegExp(`^(?:小于|低于|<|＜)${n}$`)))) return { max: +x[1], open: true, label: `小于 ${x[1]}` };
    if ((x = word.match(new RegExp(`^${n}(?:以下|以内)$`)))) return { max: +x[1], label: `${x[1]} 以内` };
    if ((x = word.match(new RegExp(`^${n}[-~到]${n}$`))) && +x[1] <= +x[2]) return { min: +x[1], max: +x[2], label: `${x[1]} 到 ${x[2]}` };
    return null;
  }

  function recognize(word, ctx) {
    const d = dates(word, ctx.today);
    if (d) return { type: 'date', word, from: d[0], to: d[1], label: d[0] === d[1] ? md(d[0]) : `${md(d[0])} – ${md(d[1])}`, hint: word };
    const a = amount(word);
    if (a) return { type: 'amount', word, ...a };
    if (/^[#＃]./.test(word)) {
      const tag = ctx.tags.find((t) => t.name.toLowerCase() === word.slice(1).toLowerCase());
      return tag ? { type: 'tag', word, id: tag.id, label: '#' + tag.name } : null;
    }
    const cat = ctx.cats.find((c) => c.name === word);
    if (cat) return { type: 'cat', word, id: cat.id, label: cat.name };
    const kind = { 支出: 'expense', 收入: 'income', 转账: 'transfer', 退款: 'refund', 报销: 'reimbursement' }[word];
    return kind ? { type: 'kind', word, id: kind, label: word } : null;
  }

  function fields(t, ctx) {
    return [
      ...(t.note || '').split('\n'),
      ctx.cats.find((c) => c.id === t.category)?.name,
      ctx.accounts.find((a) => a.id === t.account)?.name,
      ...(t.tags || []).map((id) => ctx.tags.find((x) => x.id === id)?.name),
      (t.amount / 100).toFixed(2),
      { expense: '支出', income: '收入', refund: '退款' }[t.kind],
    ].filter(Boolean).map((x) => x.toLowerCase());
  }

  function matches(t, chips, words, ctx) {
    const cats = chips.filter((c) => c.type === 'cat');
    if (cats.length && !cats.some((c) => c.id === t.category)) return false;
    for (const c of chips) {
      if (c.type === 'date' && (t.date < c.from || t.date > c.to)) return false;
      if (c.type === 'tag' && !(t.tags || []).includes(c.id)) return false;
      if (c.type === 'kind' && t.kind !== c.id) return false;
      if (c.type === 'amount') {
        const v = t.amount / 100;
        if (c.min !== undefined && (c.open ? v <= c.min : v < c.min)) return false;
        if (c.max !== undefined && (c.open ? v >= c.max : v > c.max)) return false;
      }
    }
    const text = fields(t, ctx);
    return words.every((w) => text.some((f) => f.includes(w.toLowerCase().replace(/^[#＃]/, ''))));
  }

  /* 日期、金额、类型后写的替换先写的；分类满足任一；标签全部满足。 */
  const combine = (chips, chip) =>
    [...chips.filter((c) => !(c.type === chip.type && (['date', 'amount', 'kind'].includes(c.type) || c.id === chip.id))), chip];

  window.FT_SEARCH = { recognize, matches, combine, split: (s) => s.trim().split(/[\s　]+/).filter(Boolean) };
})();
