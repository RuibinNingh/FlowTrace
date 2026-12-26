/* 统计、资产、我的、搜索。
   和流水同一套结构：顶部的蓝回答一个问题，中间那张图就是控制器，
   水滴停在哪儿，下面就讲哪儿。每一页的图不同，因为问的问题不同：
     去向  一条带子切成几段，谁占得多
     日历  花得多的日子，数字又大又重
     预算  带子的尽头就是预算，可以直接拖
     资产  钱的多少随日子走，拖到哪天，各账户就回到哪天
     我的  账本立在书架上，记得越多书越厚
     搜索  找到的账落在时间上的哪些地方 */
(function () {
  'use strict';
  const { TODAY, plan, prefs, categories, accounts, tags, heft, monotone, Glass, Drop } = window.FT;

  window.FT.pages = (kit) => {
    const { book, money, short, esc, cat, catName, account, dayOf, isoDay, daysIn, shift, weekday, minus, sum, head, digits, words, ICON, THIS } = kit;
    const DROPS = {
      'on-top': { rest: 0.4, grow: [14, 8] }, 'on-pad': { rest: 0.4, grow: [14, 8] },
      lens: { rest: 0.55, grow: [10, 12], clear: true }, bead: { ball: true, rest: 0.45, grow: [48, 40] },
    };
    const START = '2026-10-01'; // 资产从这天开始有余额
    const shelf = [
      { id: 'home', name: '日常生活' },
      { id: 'deco', name: '装修', n: 61, days: 34, from: '3月8日' },
      { id: 'trip', name: '旅行', n: 38, days: 12, from: '5月1日' },
      { id: 'folks', name: '爸妈家', n: 19, days: 17, from: '8月20日' },
    ];
    const cnDay = (iso) => (iso === TODAY ? '今天' : iso === minus(TODAY, 1) ? '昨天' : `${+iso.slice(5, 7)}月${dayOf(iso)}日`);
    const pct = (v, all) => { const p = all ? (v / all) * 100 : 0; return p > 0 && p < 1 ? '不到 1%' : Math.round(p) + '%'; };
    const spending = (b) => b.kind === 'expense' && !b.noStats;
    const months = () => [...new Set(book.bills.map((b) => b.date.slice(0, 7)))].sort().reverse();
    const byCat = (list) => {
      const m = new Map();
      list.forEach((b) => m.set(b.cat || 'none', (m.get(b.cat || 'none') || 0) + b.amount));
      return [...m].sort((a, b) => b[1] - a[1]);
    };

    // ---------- 拼页面的几块 ----------
    /** 一排选项，水滴垫在当前那个下面；按住水滴可以拖。 */
    const options = (name, key, items, now, style = 'on-top', scroll) => `<div class="tabs${scroll ? ' scroll' : ''}" role="group" data-drop="${name}" data-style="${style}"${scroll ? ' data-still' : ''}>${items.map(([v, word, off]) => `<button data-put="${key}:${esc(v)}"${off === true || off > 0 ? ' disabled' : ''} class="${v === now ? 'at' : ''}" aria-pressed="${v === now}">${esc(word)}</button>`).join('')}</div>`;
    const figure = (lead, num, text) => `<div class="sum"><p class="big"><span class="lead">${lead}</span>${num == null ? '' : `<span class="num">${num}</span>`}</p><p class="text">${text}</p></div>`;
    const hero = (bar, summary, pic, key, tabs) => `<header class="hero"><p class="where">${where2()}</p><div class="bar">${bar}</div>${summary}<div class="pic" data-k="${key}">${pic}</div><div class="switch">${tabs}</div></header>`;
    const monthBar = (v) => (v.s.span === 'year' && v.s.stat !== 'budget' ? '<strong class="title">2026年</strong>'
      : `<div class="month"><button data-do="prev" aria-label="上个月"${v.month === months().at(-1) ? ' disabled' : ''}>${ICON.prev}</button><strong>${+v.month.slice(5)}月</strong><button data-do="next" aria-label="下个月"${v.month === THIS ? ' disabled' : ''}>${ICON.next}</button></div>`);
    const line = ({ title, note = '', amount, heavy = 0, attrs = '', bad }) => `<button class="line" ${attrs}><span class="t" style="font-weight:${words(heavy)}">${esc(title)}</span><span class="c${bad ? ' bad' : ''}">${note}</span><span class="a" style="font-weight:${digits(heavy)}">${amount}</span></button>`;
    const block = (title, side, inner, cls = '') => `<section class="block ${cls}"><h2>${title}<b>${side || ''}</b></h2>${inner}</section>`;
    /** 按天排的账单，跨月也能用。 */
    const daily = (v, list, most = 60) => {
      const days = new Map();
      list.slice().sort((a, b) => (a.date === b.date ? b.id - a.id : a.date < b.date ? 1 : -1)).slice(0, most).forEach((b) => { if (!days.has(b.date)) days.set(b.date, []); days.get(b.date).push(b); });
      return [...days].map(([iso, bills]) => `<section class="day"><h3><b>${dayOf(iso)}</b><span>${iso === TODAY ? '今天' : `${+iso.slice(5, 7)}月`}</span></h3><div>${bills.map((b) => v.row(b)).join('')}</div></section>`).join('');
    };
    const where2 = () => `日常生活，${flows.word()}`;
    const wide = (v) => (v.phone ? v.root.clientWidth - 40 : 1200);

    // ---------- 统计 ----------
    const inSpan = (v) => book.bills.filter((b) => spending(b) && b.date.startsWith(v.s.span === 'year' ? '2026' : v.month));

    function where(v) {
      const s = v.s, all = byCat(inSpan(v)), total = all.reduce((n, [, x]) => n + x, 0);
      if (s.cat && !all.some(([id]) => id === s.cat)) s.cat = null;
      const span = s.span === 'year' ? '今年' : +v.month.slice(5) + '月', before = shift(v.month, -1);
      const old = s.span === 'month' && before >= flows.first().slice(0, 7) ? new Map(byCat(book.bills.filter((b) => spending(b) && b.date.startsWith(before)))) : null;
      const than = (id, now) => {
        if (!old) return '';
        const gap = now - (old.get(id) || 0), m = +before.slice(5) + '月';
        return !old.has(id) ? `${m}没有` : gap === 0 ? `和${m}一样` : `比${m}${gap > 0 ? '多' : '少'} ${money(Math.abs(gap))}`;
      };
      const mine = all.find(([id]) => id === s.cat), W = wide(v);
      const text = mine ? `占${span}的 ${pct(mine[1], total)}${old ? '，' + than(...mine) : ''}`
        : all.length ? `${catName(all[0][0])}占了 ${pct(all[0][1], total)}${all[2] ? `，其次是${catName(all[1][0])}和${catName(all[2][0])}` : ''}` : '还没有账单';
      const seg = ([id, x]) => `<button data-put="cat:${id}" class="${id === s.cat ? 'at' : s.cat ? 'dim' : ''}" style="flex-grow:${x}" aria-label="${catName(id)} ${money(x)}，${pct(x, total)}" aria-pressed="${id === s.cat}"></button>`;
      const pic = `<div class="band" data-drop="where" data-style="lens" data-live data-whole>${all.map(seg).join('')}</div>
        <div class="names" aria-hidden="true">${all.map(([id, x]) => `<span style="flex-grow:${x}" class="${id === s.cat ? 'at' : ''}">${(x / total) * W > catName(id).length * 14 + 6 ? catName(id) : ''}</span>`).join('')}</div>`;

      const rank = all.map(([id, x]) => {
        const open = id === s.cat, bills = inSpan(v).filter((b) => (b.cat || 'none') === id);
        const top = bills.slice().sort((a, b) => b.amount - a.amount).slice(0, 4);
        return `<div class="row${open ? ' open' : ''}">${line({ title: catName(id), note: than(id, x) || pct(x, total), amount: money(x), heavy: x, attrs: `data-put="cat:${id}" aria-expanded="${open}"` })}${open
          ? `<div class="more">${top.map((b) => `<p class="item"><span>${cnDay(b.date)}　${esc(head(b))}</span><b style="font-weight:${digits(b.amount)}">${money(b.amount)}</b></p>`).join('')}<div class="acts"><button data-act="bills">在流水里看这 ${bills.length} 笔</button></div></div>` : ''}</div>`;
      }).join('');

      // 每个月一条同样的带子，长短可以直接比
      const each = months().map((m) => [m, byCat(book.bills.filter((b) => spending(b) && b.date.startsWith(m)))]);
      const scale = Math.max(plan.limit, ...each.map(([, l]) => l.reduce((n, [, x]) => n + x, 0))) * 1.02;
      const rows = each.map(([m, l]) => {
        const t = l.reduce((n, [, x]) => n + x, 0), shown = s.cat ? (l.find(([id]) => id === s.cat) || [0, 0])[1] : t;
        const cells = l.map(([id, x]) => `<i class="${s.cat && id !== s.cat ? 'dim' : ''}" style="width:${(x / scale) * 100}%"></i>`).join('');
        return `<button class="mon" data-month="${m}" aria-pressed="${s.span === 'month' && m === v.month}"><span>${+m.slice(5)}月</span><span class="mini">${cells}<u style="left:${(plan.limit / scale) * 100}%"></u></span><b style="font-weight:${digits(shown)}">${money(shown)}</b></button>`;
      }).join('');

      const income = sum(book.bills.filter((b) => b.kind === 'income' && !b.noStats && b.date.startsWith(s.span === 'year' ? '2026' : v.month)));
      const left = income - total, whole = Math.max(income, total) || 1;
      const flow = income ? `<div class="flow"><span class="mini"><i style="width:${(Math.min(total, whole) / whole) * 100}%"></i><i class="kept" style="width:${(Math.max(0, left) / whole) * 100}%"></i></span><p><span>花掉 ${pct(total, income)}</span><span class="${left >= 0 ? 'good' : 'bad'}">${left >= 0 ? '留下' : '多花了'} ${money(Math.abs(left))}</span></p></div>` : '<p class="none">还没有收入</p>';
      const days = s.span === 'year' ? Math.round((Date.parse(TODAY) - Date.parse(flows.first())) / 864e5) + 1 : v.month === THIS ? dayOf(TODAY) : daysIn(v.month);

      return {
        summary: figure(mine ? catName(s.cat) : '花了', money(mine ? mine[1] : total), text), pic,
        body: `<div class="split"><div>${block('每一类', `平均每天 ${money(Math.round(total / days))}`, rank)}</div><div>${
          block(s.cat ? `${catName(s.cat)}，每个月` : '每个月', `竖线是预算 ${short(plan.limit)}`, rows)}${block('收入', money(income), flow)}</div></div>`,
      };
    }

    function calendar(v) {
      const s = v.s;
      if (s.span === 'year') {
        const by = {};
        book.bills.filter(spending).forEach((b) => { by[b.date.slice(0, 7)] = (by[b.date.slice(0, 7)] || 0) + b.amount; });
        const most = Object.entries(by).sort((a, b) => b[1] - a[1])[0];
        const cells = Array.from({ length: 12 }, (_, i) => { const m = `2026-${String(i + 1).padStart(2, '0')}`; return `<button data-month="${m}" ${by[m] ? '' : 'disabled'} class="${m === v.month ? 'at' : ''}" style="font-size:${by[m] ? 30 : 18}px;font-weight:${by[m] ? 700 : 400}" aria-label="${i + 1}月 ${money(by[m] || 0)}">${i + 1}<small>${by[m] ? short(by[m]) : ''}</small></button>`; }).join('');
        return { summary: figure(`${+most[0].slice(5)}月`, money(most[1]), '今年花得最多的一个月'), pic: `<div class="cal year" data-drop="cal-year" data-style="lens" data-still>${cells}</div>`, body: block('每个月', '', months().map((m) => line({ title: +m.slice(5) + '月', note: by[m] > plan.limit ? '超出预算' : '', bad: true, amount: money(by[m]), heavy: by[m], attrs: `data-month="${m}"` })).join('')) };
      }
      const n = daysIn(v.month), mine = book.bills.filter((b) => b.date.startsWith(v.month)), spend = new Array(n + 1).fill(0), plus = new Set();
      mine.forEach((b) => { if (spending(b)) spend[dayOf(b.date)] += b.amount; if (b.kind === 'income') plus.add(dayOf(b.date)); });
      const end = v.month === THIS ? dayOf(TODAY) : n;
      if (!s.day || s.day > end) s.day = v.month === THIS ? end : spend.indexOf(Math.max(...spend));
      const first = (new Date(isoDay(v.month, 1) + 'T00:00:00Z').getUTCDay() - prefs.week + 7) % 7;
      const names = ['日', '一', '二', '三', '四', '五', '六'];
      const big = v.phone ? [15, 13] : [17, 17];
      const cells = '<i></i>'.repeat(first) + Array.from({ length: n }, (_, i) => {
        const d = i + 1, k = prefs.hide ? 0.4 : heft(spend[d]);
        return `<button data-put="day:${d}" ${d > end ? 'disabled' : ''} class="${d === s.day ? 'at' : ''}${spend[d] || plus.has(d) ? '' : ' quiet'}${plus.has(d) ? ' plus' : ''}" style="font-size:${(big[0] + k * big[1]).toFixed(1)}px;font-weight:${spend[d] ? digits(spend[d]) : 400}" aria-pressed="${d === s.day}" aria-label="${d}日，${spend[d] ? '花了 ' + money(spend[d]) : '没有花钱'}">${d}${!v.phone && spend[d] ? `<small>${short(spend[d])}</small>` : ''}</button>`;
      }).join('');
      const iso = isoDay(v.month, s.day), list = mine.filter((b) => b.date === iso);
      const top = spend.map((x, d) => [d, x]).filter(([, x]) => x).sort((a, b) => b[1] - a[1]).slice(0, 5);
      const why = (d) => esc(head(mine.filter((b) => spending(b) && dayOf(b.date) === d).sort((a, b) => b.amount - a.amount)[0]));
      return {
        summary: figure(iso === TODAY ? '今天' : `${s.day}日`, money(spend[s.day]), `${weekday(iso)}，${list.length ? list.length + ' 笔' : '没有记录'}`),
        pic: `<div class="week" aria-hidden="true">${names.map((_, i) => `<i>${names[(i + prefs.week) % 7]}</i>`).join('')}</div><div class="cal" data-drop="cal" data-style="lens" data-live>${cells}</div>`,
        body: `<div class="split"><div>${block(`${+v.month.slice(5)}月${s.day}日`, `<button data-act="addday">补记一笔</button>`, list.map((b) => v.row(b)).join('') || '<p class="none">这天没有记录</p>')}</div><div>${
          block('花得多的几天', '', top.map(([d, x]) => line({ title: `${d}日`, note: why(d), amount: money(x), heavy: x, attrs: `data-put="day:${d}"` })).join(''))}</div></div>`,
      };
    }

    function budget(v) {
      const n = daysIn(v.month), upto = v.month === THIS ? dayOf(TODAY) : n, mine = book.bills.filter((b) => b.kind === 'expense' && !b.noBudget && b.date.startsWith(v.month));
      const used = sum(mine), left = plan.limit - used, scale = Math.max(800000, Math.ceil(used * 1.2)), at = (x) => ((x / scale) * 100).toFixed(2) + '%';
      const due = Math.round((plan.limit * upto) / n), rest = n - upto;
      const text = left < 0 ? (rest ? `还有 ${rest} 天` : '这个月已经过完') : rest ? `还有 ${rest} 天，每天 ${short(Math.floor(left / rest))} 左右` : '这个月已经过完';
      const pic = `<div class="band plan" data-grab="limit" data-scale="${scale}" data-drop="limit" data-style="lens" role="slider" tabindex="0" aria-label="每月预算，左右键调整" aria-valuemin="50000" aria-valuemax="${scale}" aria-valuenow="${plan.limit}" aria-valuetext="${money(plan.limit)}">
          <i class="used" style="width:${at(Math.min(used, plan.limit))}"></i><i class="room" style="width:${at(Math.max(0, left))}"></i>${left < 0 ? `<i class="over" style="width:${at(-left)}"></i>` : ''}<u style="left:${at(due)}"></u><b class="at" style="left:${at(plan.limit)}"></b></div>
        <div class="marks"><span ${rest && due / scale > 0.3 ? `class="till" style="left:${at(due)}"` : 'style="left:0"'}>${rest ? `今天该到 ${short(due)}` : `花了 ${short(used)}`}</span><span class="end" style="left:${at(plan.limit)}">预算 ${short(plan.limit)}</span></div>`;
      const spent = new Map(byCat(mine)), capped = Object.keys(plan.by).sort((a, b) => plan.by[b] - plan.by[a]);
      const rows = capped.map((id) => {
        const cap = plan.by[id], x = spent.get(id) || 0, over = x > cap, open = v.s.board === 'cap-' + id;
        return `<div class="row cap${open ? ' open' : ''}">${line({ title: catName(id), note: over ? `超出 ${money(x - cap)}` : `还剩 ${money(cap - x)}`, bad: over, amount: money(x), heavy: x, attrs: `data-put="board:cap-${id}" aria-expanded="${open}"` })}
          <span class="mini"><i class="${over ? 'over' : ''}" style="width:${Math.min(100, (x / cap) * 100)}%"></i></span>${open
          ? `<div class="more step"><span>每月最多 ${short(cap)}</span><button data-cap="${id}:-5000" aria-label="减 50">− 50</button><button data-cap="${id}:5000" aria-label="加 50">+ 50</button><button data-cap="${id}:0">不限</button></div>` : ''}</div>`;
      }).join('');
      const free = [...spent].filter(([id]) => !plan.by[id]).map(([id, x]) => line({ title: catName(id), note: '设个上限', amount: money(x), heavy: x, attrs: `data-cap="${id}:new"` })).join('');
      return {
        summary: figure(left < 0 ? '超出' : '还剩', money(Math.abs(left)), text), pic,
        body: `<div class="split"><div>${block('设了上限的', '点开可以调', rows)}</div><div>${free ? block('没设上限的', '', free) : ''}</div></div>`,
      };
    }

    // ---------- 资产 ----------
    /** 从现在的余额一笔一笔往回倒，得到每个账户每天结束时的钱。 */
    function history() {
      const days = [];
      for (let d = START; d <= TODAY; d = minus(d, -1)) days.push(d);
      const at = new Map(days.map((d, i) => [d, i])), move = Object.fromEntries(accounts.map((a) => [a.id, new Array(days.length + 1).fill(0)]));
      book.bills.forEach((b) => {
        const i = at.get(b.date);
        if (i == null) return;
        move[b.account][i] += b.kind === 'income' ? b.amount : -b.amount - (b.fee || 0);
        if (b.kind === 'transfer') move[b.to][i] += b.amount;
      });
      book.adjust.forEach((j) => { move[j.account][at.get(j.date)] += j.amount; });
      const out = {};
      accounts.forEach((a) => {
        const v = new Array(days.length);
        v[days.length - 1] = a.left + (book.start ? sum0(move[a.id]) - (book.start[a.id] || 0) : 0);
        for (let i = days.length - 2; i >= 0; i--) v[i] = v[i + 1] - move[a.id][i + 1];
        out[a.id] = v;
      });
      book.start = book.start || Object.fromEntries(accounts.map((a) => [a.id, sum0(move[a.id])])); // 打开示例时的进出，之后记的账在它上面加减
      out.all = days.map((_, i) => accounts.reduce((n, a) => n + out[a.id][i], 0));
      return { days, ...out };
    }
    const left = (a) => history()[a.id].at(-1);
    book.left = left;
    const sum0 = (l) => l.reduce((a, b) => a + b, 0);
    const touches = (b, id) => b.account === id || b.to === id;

    function wave(v, days, ys, i) {
      const W = wide(v), H = v.phone ? 128 : 170, foot = 24, lo = Math.min(...ys), hi = Math.max(...ys), room = hi - lo || 1;
      const x = (n) => (n / (ys.length - 1)) * W, y = (c) => 10 + (1 - (c - lo) / room) * (H - foot - 22), f = (n) => n.toFixed(1), at = monotone(ys);
      let d = '';
      for (let k = 0, N = (ys.length - 1) * 5; k <= N; k++) d += (k ? 'L' : 'M') + f(x(k / 5)) + ' ' + f(y(at(k / 5)));
      const marks = days.map((day, n) => (dayOf(day) === 1 ? `<span style="left:${f(x(n))}px">${+day.slice(5, 7)}月</span>` : '')).join('');
      return `<div class="wave" style="height:${H}px" data-grab="time" data-n="${ys.length}" data-drop="time" data-style="bead" role="slider" tabindex="0" aria-label="回到哪一天，左右键按天看" aria-valuemin="0" aria-valuemax="${ys.length - 1}" aria-valuenow="${i}" aria-valuetext="${cnDay(days[i])} ${money(ys[i])}">
        <svg viewBox="0 0 ${W} ${H}" aria-hidden="true"><path class="then" d="${d}"/><path class="now2" style="clip-path:inset(0 ${f(W - x(i))}px 0 -4px)" d="${d}"/></svg>
        <b class="at" style="left:${f(x(i))}px;top:${f(y(ys[i]))}px"></b><div class="months" aria-hidden="true">${marks}</div></div>`;
    }

    function assets(v) {
      const s = v.s, h = history(), last = h.days.length - 1, i = s.at == null ? last : Math.min(s.at, last), ys = h[s.acct], now = ys[i], day = h.days[i], one = s.acct !== 'all' && account(s.acct);
      const moved = i ? now - ys[i - 1] : 0, since = now - ys[0];
      const reason = book.bills.filter((b) => b.date === day && b.kind !== 'transfer' && (!one || touches(b, one.id))).sort((a, b) => b.amount - a.amount)[0];
      const lead = i === last ? (one ? (now < 0 ? '欠' : '有') : '一共有') : cnDay(day);
      const text = i === last ? (one && one.owe ? (now ? `${one.due}前还` : '已经还清') : since ? `比10月1日${since > 0 ? '多' : '少'} ${money(Math.abs(since))}` : '和10月1日一样')
        : moved ? `那天${moved > 0 ? '多了' : '少了'} ${money(Math.abs(moved))}${reason ? '，' + esc(head(reason)) : ''}` : '那天没有动';
      const bar = `<strong class="title">资产</strong><button class="word" data-act="hide">${prefs.hide ? '显示金额' : '隐藏金额'}</button>`;
      const tabs = options('acct', 'acct', [['all', '全部'], ...accounts.map((a) => [a.id, a.name])], s.acct, 'on-top', true);
      const pic = wave(v, h.days, ys, i);
      const top = hero(bar, figure(lead, money(now < 0 && one ? -now : now), text), pic, 'wave', tabs);
      if (one) {
        const list = book.bills.filter((b) => touches(b, one.id) && b.date <= day);
        return `${top}<div class="body"><div class="doing">${one.owe ? (now ? '<button data-act="repay">还款</button>' : '') : '<button data-act="move">转到别的账户</button>'}<button data-act="spend">记一笔</button><button data-put="board:fix" aria-expanded="${s.board === 'fix'}">改余额</button></div>${s.board === 'fix' ? flows.fixLeft(one) : ''}${daily(v, list) || '<p class="none">还没有动过</p>'}</div>`;
      }
      const row = (a) => {
        const x = h[a.id][i], b = book.bills.filter((q) => touches(q, a.id) && q.date <= day).sort((p, q) => (p.date === q.date ? p.id - q.id : p.date < q.date ? -1 : 1)).at(-1);
        return line({ title: a.name, note: a.owe && i === last ? (x ? `${a.due}前还` : '已经还清') : b ? `${cnDay(b.date)} ${esc(head(b) || catName(b.cat))}` : '', amount: money(Math.abs(x)), heavy: Math.abs(x) / 6, attrs: `data-put="acct:${a.id}"` });
      };
      const hold = accounts.filter((a) => !a.owe).sort((a, b) => h[b.id][i] - h[a.id][i]), owe = accounts.filter((a) => a.owe);
      const total = (l) => money(Math.abs(l.reduce((n, a) => n + h[a.id][i], 0)));
      return `${top}<div class="body"><div class="split"><div>${block('手里的', total(hold), hold.map(row).join('') + (i === last ? s.board === 'acct' ? flows.newAccount(v) : '<div class="doing"><button data-put="board:acct">加个账户</button></div>' : ''))}${block('要还的', total(owe), owe.map(row).join('') + (i === last && owe.some((a) => h[a.id][i]) ? '<div class="doing"><button data-act="repay">还信用卡</button></div>' : ''))}</div><div class="recent">${
        block(i === last ? '最近动过' : `${cnDay(day)}之前`, '', daily(v, book.bills.filter((b) => b.date <= day), 9), 'tight')}</div></div></div>`;
    }

    // ---------- 我的 ----------
    const cell = (label, value, attrs, open) => `<button ${attrs} ${open == null ? '' : `aria-expanded="${open}"`}><small>${label}</small><span>${value}</span></button>`;
    const flip = (name, key, on) => `<button class="set" data-flip="${key}" role="switch" aria-checked="${on}"><span>${name}</span><i class="flip"></i></button>`;
    const to = (page) => `data-open="${page}"`;

    function mine(v) {
      const s = v.s, all = book.bills, n = all.length, days = new Set(all.map((b) => b.date)).size, now = shelf.find((b) => b.id === s.book), home = now.id === 'home';
      const count = home ? n : now.n, most = Math.max(n, ...shelf.map((b) => b.n || 0));
      const spine = (b) => { const c = b.id === 'home' ? n : b.n; return `<button data-put="book:${b.id}" class="${b.id === s.book ? 'at' : ''}" style="width:${Math.round(34 + (c / most) * (v.phone ? 46 : 60))}px;height:${b.id === s.book ? 100 : 90}%" aria-pressed="${b.id === s.book}"><span>${b.name}</span></button>`; };
      const pic = `<div class="shelf" data-drop="shelf" data-style="lens">${shelf.map(spine).join('')}<button class="new" data-put="board:fresh" aria-label="新账本">${ICON.add}</button></div>`;
      const open = (k) => s.board === k;
      const facts = flows.facts();
      const board = (...few) => (few.includes(s.board) ? `<div class="board">${flows.boards[s.board](v)}</div>` : '');
      const part = {
        book: () => block('这本账', '', `<div class="tiles">${cell('分类', `${categories.length} 个`, 'data-put="board:cats"', open('cats'))}${cell('标签', `${tags.length} 个`, 'data-put="board:tags"', open('tags'))}${cell('预算', `每月 ${short(plan.limit)}`, 'data-act="budget"')}${cell('每月从', `${plan.from || 1} 日算起`, 'data-put="board:from"', open('from'))}${cell('一起记的人', flows.withWho(s.book), to('成员'))}${cell('没记完的', facts.drafts ? `${facts.drafts} 笔` : '没有', 'data-put="board:drafts"', open('drafts'))}</div>${board('cats', 'tags', 'from', 'drafts', 'fresh')}`),
        data: () => block('搬进来，带出去', '', `<div class="tiles"><button class="lead-tile" ${to('导入')}><small>从钱迹导入</small><span>把以前的账搬过来，约一分钟</span></button>${cell('导出', 'Excel、JSON', to('导出'))}${cell('同步', flows.word(), to('同步'))}${cell('连接 AI', facts.keys ? `连着 ${facts.keys} 个` : '还没连接', to('连接AI'))}${cell('恢复', '从服务器拿回来', to('同步'))}</div>`),
        show: () => {
          const pick = (note) => all.filter((b) => head(b) === note).at(-1), dark = document.documentElement.dataset.theme === 'dark';
          return block('显示', '', `<div class="sample" aria-hidden="true"><p><span>花了</span><b>${money(sum(all.filter((b) => spending(b) && b.date.startsWith(THIS))))}</b></p>${[pick('冬季外套'), pick('午饭'), pick('地铁')].map((b) => v.row(b).replace('<button', '<div').replace('</button>', '</div>').replace(/data-bill="\d+"/, '')).join('')}</div>
            <div class="set"><span>外观</span>${options('theme', 'theme', [['light', '浅色'], ['dark', '深色']], dark ? 'dark' : 'light', 'on-pad')}</div>
            <div class="set"><span>标题写</span>${options('title', 'title', [['note', '备注'], ['cat', '分类']], prefs.title, 'on-pad')}</div>
            <div class="set"><span>一周从</span>${options('week', 'week', [['1', '周一'], ['0', '周日']], String(prefs.week), 'on-pad')}</div>
            ${flip('隐藏金额', 'hide', prefs.hide)}${flip('液态玻璃', 'glass', Glass.on)}`);
        },
        safe: () => block('账号', '', `<div class="tiles">${cell('账号', `${facts.me}，${esc(flows.serverName())}`, to('账号'))}${cell('登录的设备', `${facts.devices} 台`, to('账号'))}${cell('打开时要密码', facts.pin ? '开着' : '没开', 'data-put="board:pin"', open('pin'))}${cell('关于流迹', '0.3.0，已是最新', 'data-put="board:about"', open('about'))}</div>${board('pin', 'about')}`),
      };
      const tabs = v.phone ? options('me', 'me', [['book', '账本'], ['data', '数据'], ['show', '显示'], ['safe', '账号']], s.me) : '';
      const body = v.phone ? part[s.me]() : `<div class="three"><div>${part.book()}</div><div>${part.show()}</div><div>${part.data()}${part.safe()}</div></div>`;
      return hero('<strong class="title">我的</strong>', figure(now.name, `${count}<small>笔</small>`, home ? `从${cnDay(flows.first())}记到今天，有 ${days} 天记了账` : !now.n ? '还没开始记' : `从${now.from}开始，有 ${now.days} 天记了账`), pic, 'shelf', tabs) + `<div class="body">${body}</div>`;
    }

    // ---------- 搜索 ----------
    function look(q) {
      const tests = q.trim().split(/\s+/).filter(Boolean).map((w) => {
        const m = w.match(/^(大于|小于|超过)(\d+(?:\.\d+)?)$/);
        if (m) return (b) => (m[1] === '小于' ? b.amount < m[2] * 100 : b.amount > m[2] * 100);
        if (/^\d{1,2}月$/.test(w)) return (b) => +b.date.slice(5, 7) === parseInt(w, 10);
        if (w[0] === '#') return (b) => (b.tags || []).some((t) => t.includes(w.slice(1)));
        return (b) => [b.note, b.cat && catName(b.cat), b.sub, account(b.account).name, ...(b.tags || [])].some((t) => t && t.includes(w));
      });
      return tests.length ? book.bills.filter((b) => tests.every((t) => t(b))) : [];
    }

    function search(v) {
      const q = v.s.q, hits = look(q), out = hits.filter((b) => b.kind === 'expense'), all = q.trim() ? hits : book.bills, W = wide(v), H = v.phone ? 92 : 130;
      const from = flows.first(), span = (Date.parse(TODAY) - Date.parse(from)) / 864e5 + 1, x = (iso) => ((Date.parse(iso) - Date.parse(from)) / 864e5 + 0.5) / span * W;
      const w = v.phone ? 3 : 7;
      const stems = all.map((b) => { const h = 6 + (prefs.hide ? 0.4 : heft(b.amount)) * (H - 34); return `<rect x="${(x(b.date) - w / 2).toFixed(1)}" y="${(H - 22 - h).toFixed(1)}" width="${w}" height="${h.toFixed(1)}" rx="${w / 2}"/>`; }).join('');
      const marks = months().reverse().map((m) => m + '-01').map((d) => (d < from ? from : d)).map((d) => `<span style="left:${(x(d) - 2).toFixed(1)}px">${+d.slice(5, 7)}月</span>`).join('');
      const top = out.slice().sort((a, b) => b.amount - a.amount)[0];
      const summary = !q.trim() ? figure('想找哪笔', null, '名字、标签、账户、月份都能搜')
        : !hits.length ? figure('没有找到', null, '换个写法，或者少写一个词')
        : figure(`${hits.length} 笔`, money(sum(out.length ? out : hits)), top ? `最多的一笔是${cnDay(top.date)}的${esc(head(top))}` : '都不是花销');
      const bar = `<label class="search">${ICON.find}<input data-find placeholder="搜账单" aria-label="搜账单" autocomplete="off" enterkeyhint="search"></label><button class="word" data-open="流水">取消</button>`;
      const tips = [['咖啡', '咖啡'], ['打车', '打车'], ['大于200', '大于200'], ['#网购', '#网购'], ['餐饮 11月', '餐饮 11月'], ['信用卡', '信用卡']];
      const total = months().map((m) => [m, hits.filter((b) => b.date.startsWith(m))]).filter(([, l]) => l.length);
      const list = total.map(([m, l]) => block(+m.slice(5) + '月', `${l.length} 笔`, daily(v, l), 'tight')).join('');
      const often = q.trim() ? '' : block('常记的', '', book.usual().slice(0, 8).map((u) => { const all2 = sum(look(u.note)); return line({ title: u.note, note: `${u.n} 次`, amount: money(all2), heavy: all2, attrs: `data-put="q:${esc(u.note)}"` }); }).join(''));
      return hero(bar, summary, `<div class="wave stems${q.trim() ? '' : ' faint'}" style="height:${H}px"><svg viewBox="0 0 ${W} ${H}" aria-hidden="true">${stems}</svg><div class="months" aria-hidden="true">${marks}</div></div>`, 'stems', options('tips', 'q', tips, q, 'on-top', true))
        + `<div class="body">${often ? often : v.phone ? list : `<div class="three">${total.map(([m, l]) => `<div>${block(+m.slice(5) + '月', `${l.length} 笔`, daily(v, l), 'tight')}</div>`).join('')}</div>`}</div>`;
    }

    const stats = (v) => {
      const s = v.s, made = { where, cal: calendar, budget }[s.stat](v);
      const tabs = options('stat', 'stat', [['where', '去向'], ['cal', '日历'], ['budget', '预算']], s.stat) + (s.stat === 'budget' ? '' : options('span', 'span', [['month', '月'], ['year', '年']], s.span));
      return hero(monthBar(v), made.summary, made.pic, s.stat + (s.stat === 'cal' ? s.span : ''), tabs) + `<div class="body">${made.body}</div>`;
    };
    const start = (v, kind, over) => { v.write(); Object.assign(v.draft, { kind }, over); v.settle(); };
    const flows = window.FT.flows({ ...kit, options, figure, line, block, cell, flip, hero, start, shelf, wide, cnDay, left });
    const make = { 统计: stats, 资产: assets, 我的: mine, 搜索: search, ...flows.make };

    // ---------- 只改变了的地方，拖动时不断手，长短变化能连起来 ----------
    function morph(from, to) {
      const a = [...from.childNodes].filter((n) => !(n.classList && n.classList.contains('drop'))), b = [...to.childNodes];
      b.forEach((n, i) => {
        const o = a[i];
        if (!o) return from.append(n);
        if (o.nodeName !== n.nodeName || (o.dataset && o.dataset.k) !== (n.dataset && n.dataset.k) || (o.dataset && o.dataset.drop) !== (n.dataset && n.dataset.drop)) return o.replaceWith(n);
        if (n.nodeType !== 1) { if (o.nodeValue !== n.nodeValue) o.nodeValue = n.nodeValue; return; }
        [...o.attributes].forEach((t) => { if (!n.hasAttribute(t.name)) o.removeAttribute(t.name); });
        [...n.attributes].forEach((t) => { if (o.getAttribute(t.name) !== t.value) o.setAttribute(t.name, t.value); });
        morph(o, n);
      });
      a.slice(b.length).forEach((n) => n.remove());
    }

    function render(v) {
      const sub = v.$('.sub'), t = document.createElement('template');
      t.innerHTML = make[v.page](v);
      sub.dataset.on = v.page;
      sub.dataset.tab = v.page === '统计' ? v.s.stat : '';
      morph(sub, t.content);
      const input = sub.querySelector('[data-find]');
      if (input && input.value !== v.s.q) input.value = v.s.q;
      sub.querySelectorAll('[data-f]').forEach((el) => { const x = v.f[el.dataset.f] || ''; if (el.value !== x) el.value = x; });
      sub.querySelectorAll('.tabs.scroll').forEach((t2) => {
        const at = t2.querySelector('.at');
        if (!at) return;
        const l = at.offsetLeft - 24, r = at.offsetLeft + at.offsetWidth + 40 - t2.clientWidth;
        if (t2.scrollLeft > l) t2.scrollLeft = l; else if (t2.scrollLeft < r) t2.scrollLeft = r;
      });
      place(v);
    }

    /** 刚展开的东西如果被底下挡住，就往上让一让。 */
    function show(v, what) {
      const sub = v.$('.sub'), el = sub.querySelector(what);
      if (!el) return;
      const a = sub.getBoundingClientRect(), b = el.getBoundingClientRect(), k = a.height / sub.offsetHeight, low = (b.bottom - a.bottom) / k + (v.phone ? 104 : 24), top = (b.top - a.top) / k - 120;
      if (low > 0) sub.scrollBy({ top: Math.min(low, top), behavior: 'smooth' });
    }

    /** 每个 data-drop 里有一颗水滴，贴到标着 .at 的那个上。 */
    function place(v, rigid) {
      const top = v.$('.sub .hero');
      if (top && top.offsetHeight) v.$('.sub').style.setProperty('--stick', (v.$('.sub .switch').childElementCount ? 48 : 0) - top.offsetHeight + 'px'); // 往下滚时只留最下面那排选项
      const foot = v.$('.sub .foot');
      if (foot) Glass.paint(foot, 6);
      v.$('.sub').querySelectorAll('[data-drop]').forEach((host) => {
        const name = host.dataset.drop, style = host.dataset.style, d = v.sd[name] = v.sd[name] || new Drop(style, DROPS[style]);
        if (d.el.parentNode !== host) { d.hide(); host.append(d.el); }
        const at = host.querySelector('.at'), all = !at && 'whole' in host.dataset;
        if (!Glass.on || (!at && !all) || !host.offsetWidth || (prefs.hide && name === 'where')) return d.hide();
        if (d.held && d.free) return;
        const el = all ? host : at, x = all ? host.offsetWidth / 2 : el.offsetLeft + el.offsetWidth / 2, y = all ? host.offsetHeight / 2 : el.offsetTop + el.offsetHeight / 2;
        let w = el.offsetWidth, h = Math.min(34, el.offsetHeight);
        if (style === 'bead') { w = h = 16; } else if (name.startsWith('cal')) { w = Math.min(w, 64); h = el.offsetHeight; if (name === 'cal') w = h = Math.min(w, h); } else if (name.startsWith('end-')) { w = 18; h = host.offsetHeight; } else if (name === 'limit') { w = 24; h = host.offsetHeight + 4; } else if (style === 'lens') { w = Math.max(18, w) + 2; h = el.offsetHeight + 2; }
        d.to(x, y, w, h, rigid);
      });
    }

    // ---------- 动作 ----------
    function put(v, pair, toggle) {
      const i = pair.indexOf(':'), k = pair.slice(0, i), x = pair.slice(i + 1), s = v.s;
      v.tapped = toggle;
      if (flows.put(v, k, x)) return;
      if (k === 'theme') { document.documentElement.dataset.theme = x; return book.changed(); }
      if (k === 'title') { prefs.title = x; return book.changed(); }
      if (k === 'week') { prefs.week = +x; return book.changed(); }
      if (k === 'day') s.day = +x;
      else if (k === 'cat' || k === 'board' || k === 'q') s[k] = toggle && s[k] === x ? (k === 'q' ? '' : null) : x;
      else s[k] = x;
      if (k === 'acct') { v.open = null; v.$('.sub').scrollTop = 0; }
      if (k === 'stat' || k === 'me') { s.board = null; v.open = null; v.$('.sub').scrollTop = 0; }
      if (k === 'day') v.open = null;
      v.render();
      if (k === 'board' && s.board) show(v, '.board, .cap.open');
    }

    function click(v, s) {
      if (v.page === '流水') return false;
      if (s.put) { put(v, s.put, true); return true; }
      if (s.x) { flows.act(v, s.x); return true; }
      if (s.flip && flows.toggle(v, s.flip)) return true;
      if (s.month) { v.month = s.month; v.s.span = 'month'; v.s.day = null; v.render(); return true; }
      if (s.look) { v.s.q = s.look; v.goto('搜索'); return true; }
      if (s.flip) {
        if (s.flip === 'hide') prefs.hide = !prefs.hide; else document.documentElement.dataset.glass = Glass.on ? 'off' : 'on';
        book.changed(); return true;
      }
      if (s.cap) {
        const [id, by] = s.cap.split(':'), was = plan.by[id];
        if (by === '0') { delete plan.by[id]; v.s.board = null; } else if (by === 'new') {
          plan.by[id] = Math.ceil(sum(book.bills.filter((b) => b.cat === id && b.date.startsWith(v.month))) / 5000) * 5000 || 10000; v.s.board = 'cap-' + id;
        } else plan.by[id] = Math.max(5000, was + +by);
        v.render(); return true;
      }
      if (!s.act) return false;
      const act = {
        hide() { prefs.hide = !prefs.hide; book.changed(); },
        bills() { const c = v.s.cat; v.filter = c; if (v.s.span === 'year') v.month = THIS; v.goto('流水'); },
        budget() { v.s.stat = 'budget'; v.goto('统计'); },
        addday() { start(v, 'expense', { date: isoDay(v.month, v.s.day) }); },
        repay() { start(v, 'transfer', { account: 'cmb', to: 'credit', expr: String(-history().credit.at(-1) / 100), note: '还信用卡' }); v.$('.note').value = '还信用卡'; },
        move() { start(v, 'transfer', { account: v.s.acct, to: v.s.acct === 'cmb' ? 'wechat' : 'cmb' }); },
        spend() { start(v, 'expense', { account: v.s.acct }); },
      };
      act[s.act]();
      return true;
    }

    /** 换页时收起展开的东西；换月份时日期重新挑。 */
    function enter(v, month) {
      v.s.board = null; v.s.day = null; v.s.at = null;
      if (month) return;
      v.s.cat = null; v.s.acct = 'all';
      flows.enter(v);
      v.$('.sub').scrollTop = 0;
      if (v.page === '搜索' && !v.phone) setTimeout(() => { const i = v.$('[data-find]'); if (i) i.focus({ preventScroll: true }); }, 30);
    }

    function bind(v) {
      v.s = { stat: 'where', span: 'month', cat: null, day: null, acct: 'all', at: null, book: 'home', me: 'book', board: null, q: '' };
      flows.init(v);
      v.sd = {};
      const sub = v.$('.sub');
      let g = null;
      const near = (host, e) => [...host.querySelectorAll(':scope > button:not(:disabled)')].map((b) => {
        const r = b.getBoundingClientRect(), dx = Math.max(r.left - e.clientX, 0, e.clientX - r.right), dy = Math.max(r.top - e.clientY, 0, e.clientY - r.bottom);
        return [Math.hypot(dx, dy), b];
      }).filter(([, b]) => b.dataset.put).sort((a, b) => a[0] - b[0])[0]?.[1];
      const drag = (e) => {
        const r = g.el.getBoundingClientRect(), k = Math.min(1, Math.max(0, (e.clientX - r.left) / r.width));
        if (g.kind === 'time') { const n = +g.el.dataset.n - 1, i = Math.round(k * n); v.s.at = i === n ? null : i; } else if (g.kind === 'range') flows.range(v, k, g.end); else plan.limit = Math.max(50000, Math.round((k * +g.el.dataset.scale) / 10000) * 10000);
        v.render();
        place(v, true);
      };
      sub.addEventListener('pointerdown', (e) => {
        if (e.button) return;
        const grab = e.target.closest('[data-grab]'), host = e.target.closest('[data-drop]');
        if (grab) { g = { el: grab, kind: grab.dataset.grab, was: plan.limit }; const d = v.sd[grab.dataset.drop]; if (d) d.hold(true); sub.setPointerCapture(e.pointerId); if (g.kind === 'range') { const m = (el) => { const r = el.getBoundingClientRect(); return Math.abs(r.left - e.clientX); }, [a, b] = grab.querySelectorAll('.end .at'); g.end = Math.abs(m(a) - m(b)) < 1 ? (a.getBoundingClientRect().left < e.clientX ? 'b' : 'a') : m(a) < m(b) ? 'a' : 'b'; const q = v.sd['end-' + g.end]; if (q) q.hold(true); } if (g.kind !== 'limit') drag(e); } else if (host && !('still' in host.dataset)) g = { host, live: 'live' in host.dataset, x: e.clientX, y: e.clientY };
      });
      sub.addEventListener('pointermove', (e) => {
        if (!g) return;
        if (!e.buttons) return finish(e);
        if (g.el) return drag(e);
        const d = v.sd[g.host.dataset.drop];
        if (!g.on) {
          if (Math.hypot(e.clientX - g.x, e.clientY - g.y) < 5) return;
          g.on = true; sub.setPointerCapture(e.pointerId);
          if (d) { d.free = !g.live; if (Glass.on) d.hold(true); }
        }
        if (g.live) { const b = near(g.host, e); if (b && !b.classList.contains('at')) put(v, b.dataset.put); } else if (d && Glass.on) {
          const r = g.host.getBoundingClientRect(), half = d.w.to / 2;
          d.x.to = Math.max(half, Math.min(g.host.offsetWidth - half, ((e.clientX - r.left) / r.width) * g.host.offsetWidth)); d.run();
        }
      });
      const finish = (e) => {
        if (!g) return;
        const was = g; g = null;
        const d = v.sd[was.end ? 'end-' + was.end : (was.el || was.host).dataset.drop];
        if (d) { d.free = false; d.hold(false); }
        if (was.el) {
          v.swallow = performance.now();
          if (was.kind === 'limit' && plan.limit !== was.was) { book.changed(); v.toast(`预算改成 ${short(plan.limit)}`, () => { plan.limit = was.was; book.changed(); }); }
        } else if (was.on) {
          v.swallow = performance.now();
          if (!was.live) { const b = near(was.host, e); if (b && !b.classList.contains('at')) put(v, b.dataset.put); else place(v); }
        }
      };
      sub.addEventListener('pointerup', finish);
      sub.addEventListener('pointercancel', finish);
      sub.addEventListener('keydown', (e) => {
        const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key], el = e.target.closest('[data-grab]');
        if (!step || !el) return;
        e.preventDefault();
        if (el.dataset.grab === 'range') {
          const t = e.target, n = +t.ariaValueMax;
          flows.range(v, Math.max(0, Math.min(n, +t.ariaValueNow + step)) / n, t.dataset.end); return v.render();
        }
        if (el.dataset.grab === 'limit') { plan.limit = Math.max(50000, Math.min(+el.dataset.scale, plan.limit + step * 10000)); return book.changed(); }
        const n = +el.dataset.n - 1, i = Math.max(0, Math.min(n, (v.s.at ?? n) + step));
        v.s.at = i === n ? null : i; v.render();
      });
      sub.addEventListener('input', (e) => { if ('find' in e.target.dataset) { v.s.q = e.target.value; v.render(); } else if (e.target.dataset.f) { v.f[e.target.dataset.f] = e.target.value; v.render(); } });
      // 在格子里按回车，等于点它旁边或页面底下的按钮
      sub.addEventListener('keydown', (e) => {
        if (e.key !== 'Enter' || e.isComposing || !e.target.dataset.f) return;
        const row = e.target.closest('.adder'), next = row ? row.querySelector('button') : e.target.closest('.board') ? null : sub.querySelector('.foot .go-on');
        if (next && !next.disabled) next.click();
      });
    }

    const more = Object.keys(flows.make);
    return { render, place, click, enter, bind, more, where: where2, solo: flows.solo, shut: flows.shut, home: (p) => (p === '搜索' ? '流水' : more.includes(p) ? '我的' : p) };
  };
})();
