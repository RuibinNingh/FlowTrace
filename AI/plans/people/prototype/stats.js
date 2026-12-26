/* 统计。五页问五个问题，每页的图各画各的，不再都是一条横带：
     去向  一股水分成几股，谁分走得多；点一股，它再往下分
     节奏  一类一行，花一次落一个点，看得出哪些天天花、哪些只有一次
     变化  从上个月的总数出发，一级一级走到这个月，哪一级高就是哪一类多花了
     日历  花得多的日子，数字又大又重（和 v3 一样）
     预算  一排杯子，杯口是上限，一条线横过去是今天该到的地方
   图上的大小都按真实金额算；点的大小和字的粗细用同一把尺（FT.heft）。 */
(function () {
  'use strict';
  const { TODAY, prefs, heft, lens, bookOf, planOf, nameOf, counts, isFolk } = window.FT;

  window.FT.stats = (kit) => {
    const { book, money, short, esc, catName, dayOf, isoDay, daysIn, shift, weekday, minus, sum, head, digits, words, THIS, ICON,
      options, figure, line, block, hero, cnDay, pct, spending, months, byCat, monthBar, wide, flows, which, withLens } = kit;
    const f = (n) => n.toFixed(1);
    const SPANS = ['where', 'beat', 'cal']; // 能按年看的几页
    const gapDays = (a, b) => Math.round((Date.parse(b) - Date.parse(a)) / 864e5);
    const monthName = (m) => +m.slice(5) + '月';

    /** 现在看的这段时间，和里面的花销。 */
    function period(v) {
      const year = v.s.span === 'year';
      const from = year ? flows.since() : isoDay(v.month, 1), end = year ? TODAY : isoDay(v.month, daysIn(v.month));
      const to = year || v.month === THIS ? TODAY : end;
      const list = book.bills.filter((b) => spending(b) && b.date >= from && b.date <= end).sort((a, b) => (a.date === b.date ? a.id - b.id : a.date < b.date ? -1 : 1));
      return { year, from, to, end, list, name: year ? '今年' : monthName(v.month), days: gapDays(from, end) + 1, passed: gapDays(from, to) + 1 };
    }

    /** 同名的账合成一样东西：午饭八次就是一个“午饭”。 */
    function things(list) {
      const all = new Map();
      list.forEach((b) => {
        const name = head(b) || catName(b.cat), t = all.get(name) || { name, n: 0, v: 0, cat: b.cat || 'none', days: [] };
        t.n++; t.v += b.amount; t.days.push(b.date);
        all.set(name, t);
      });
      return [...all.values()];
    }
    const bySize = (a, b) => b.v - a.v;

    // ---------- 去向：一股水分成几股 ----------
    const SLOTS = 12; // 固定这么多股，换一层时每一股能顺着变过去
    function river(v, items, hot) {
      const W = wide(v), H = v.phone ? 240 : 256, X = W - (v.phone ? (v.s.cat ? 134 : 116) : 196), bleed = v.phone ? 24 : 44;
      const total = items.reduce((n, it) => n + it.v, 0) || 1, gap = 3;
      // 每一股至少留出一行字的高度，字大的多留一点；太多股时一起收紧，总要给水流留出三成
      const most = Math.max(...items.map((it) => it.v)), size = (it) => (v.phone ? 12.5 : 14) + (prefs.hide ? 0.4 : Math.sqrt(it.v / most)) * 5;
      const tight = Math.min(1, (H * 0.72) / items.reduce((n, it) => n + size(it) + 5, 0)), least = (it) => (size(it) + 5) * tight;
      const need = (k) => items.reduce((n, it) => n + Math.max(it.v * k + gap, least(it)), 0);
      let lo = 0, hi = (H * 0.46) / total;
      for (let i = 0; i < 40; i++) { const k = (lo + hi) / 2; if (need(k) <= H) lo = k; else hi = k; }
      const k = lo, trunk = total * k + (items.length - 1) * 1.5;
      const loose = Math.min(34, (H - need(k)) / Math.max(1, items.length - 1)); // 只有几股时往两边散开
      let a = (H - trunk) / 2, b = (H - need(k) - loose * (items.length - 1)) / 2;
      const ribs = [], mouths = [];
      for (let i = 0; i < SLOTS; i++) {
        const it = items[i], h = it ? Math.max(it.v * k, 1.2) : 0, room = it ? Math.max(it.v * k + gap, least(it)) : 0, y = b + (room - h) / 2;
        const l = X * 0.12, m1 = X * 0.5, m2 = X * 0.52;
        const d = `M${-bleed} ${f(a)}L${f(l)} ${f(a)}C${f(m1)} ${f(a)} ${f(m2)} ${f(y)} ${f(X)} ${f(y)}L${f(X)} ${f(y + h)}C${f(m2)} ${f(y + h)} ${f(m1)} ${f(a + h)} ${f(l)} ${f(a + h)}L${-bleed} ${f(a + h)}Z`;
        const state = !it ? 'off' : hot && hot !== it.key ? 'dim' : '';
        ribs.push(`<path ${it ? `data-tap data-put="${esc(it.put)}"` : ''} class="${state}" d="${d}" style="d:path('${d}')"/>`);
        if (it) mouths.push(`<button data-put="${esc(it.put)}" class="${state}" style="top:${f(b)}px;height:${f(room)}px;left:${f(X + 8)}px;font-size:${f(size(it))}px" aria-label="${esc(it.name)} ${money(it.v)}，${pct(it.v, total)}"><span style="font-weight:${words(it.v)}">${esc(it.name)}</span><b style="font-weight:${digits(it.v)}">${short(it.v)}</b></button>`);
        if (it) { a += h + 1.5; b += room + loose; }
      }
      return `<div class="river" style="height:${H}px"><svg viewBox="0 0 ${W} ${H}" aria-hidden="true">${ribs.join('')}</svg>${mouths.join('')}${v.s.cat ? `<button class="up" data-put="cat:">${ICON.prev}全部</button>` : ''}</div>`;
    }

    function where(v) {
      const s = v.s, p = period(v), all = byCat(p.list), total = all.reduce((n, [, x]) => n + x, 0);
      // 几本账合在一起，分类会多得挤不下：小的收成一股，点它再往下分
      const tail = all.length > 11 ? all.slice(9) : [], group = tail.length ? ['…', tail.reduce((n, [, x]) => n + x, 0)] : null, inTail = (id) => tail.some(([t]) => t === id);
      if (s.cat && !all.some(([id]) => id === s.cat) && !(group && s.cat === '…')) s.cat = null;
      const rest = s.cat === '…', nameIt = (id) => (id === '…' ? `别的 ${tail.length} 类` : catName(id));
      const mine = rest ? group : all.find(([id]) => id === s.cat), list = rest ? p.list.filter((b) => inTail(b.cat || 'none')) : mine ? p.list.filter((b) => (b.cat || 'none') === s.cat) : p.list;
      const what = things(list), one = what.find((t) => t.name === s.thing);
      if (!one) s.thing = null;
      const flowOf = (l) => l.map(([id, x]) => ({ key: id, name: nameIt(id), v: x, put: 'cat:' + id }));
      let items = flowOf(rest ? tail : group ? [...all.slice(0, 9), group] : all), hot = one ? (!rest && inTail(one.cat) ? '…' : one.cat) : null;
      if (mine && !rest) {
        const sorted = what.slice().sort(bySize), rest = sorted.slice(8);
        items = (rest.length > 1 ? sorted.slice(0, 8) : sorted).map((t) => ({ key: t.name, name: t.name, v: t.v, put: 'thing:' + t.name }));
        if (rest.length > 1) items.push({ key: '…', name: `别的 ${rest.length} 样`, v: rest.reduce((n, t) => n + t.v, 0), put: 'cat:' + s.cat });
        hot = one && (items.some((it) => it.key === one.name) ? one.name : '…');
      }
      const often = one && `${one.n > 1 ? `${one.n} 次，每次 ${short(Math.round(one.v / one.n))} 左右，最近一次${cnDay(one.days.at(-1))}` : `${cnDay(one.days[0])}，就这一次`}`;
      const summary = one ? figure(esc(one.name), money(one.v), often)
        : mine ? figure(nameIt(s.cat), money(mine[1]), `占${p.name}的 ${pct(mine[1], total)}，记了 ${list.length} 笔`)
        : figure('花了', money(total), all.length ? `${catName(all[0][0])}占了 ${pct(all[0][1], total)}，平均每天 ${money(Math.round(total / p.passed))}` : '还没有账单');
      const big = v.phone ? 34 : 44;
      const wall = what.map((t) => `<button data-put="thing:${esc(t.name)}" class="${t.name === s.thing ? 'at' : s.thing ? 'dim' : ''}" aria-pressed="${t.name === s.thing}" aria-label="${esc(t.name)} ${money(t.v)}" style="font-size:${f(14 + (prefs.hide ? 0.3 : heft(t.v)) * big)}px;font-weight:${words(t.v)}">${esc(t.name)}${t.n > 1 ? `<sup>${t.n}</sup>` : ''}</button>`).join(' ');
      const told = one ? `<p class="told"><span>${esc(one.name)}　${one.n} 次，共 ${money(one.v)}</span><button data-look="${esc(one.name)}">看这几笔</button></p>`
        : mine ? `<p class="told"><span>一共 ${list.length} 笔</span>${rest ? '' : '<button data-act="bills">在流水里看</button>'}</p>` : '';

      // 选了几本账时，同名的分类合在一起；点开一类，说清各本账里有多少
      const each = mine && lens.list().map((k) => [k, sum(list.filter((b) => b.book === k.id))]).filter(([, x]) => x), parts = each && each.length > 1 ? block('在哪几本账里', '', each.sort((a, b) => b[1] - a[1]).map(([k, x]) => line({ title: k.name, amount: money(x), heavy: x, attrs: `data-only="${k.id}"` })).join('')) : '';
      const gifts = mine ? [] : book.bills.filter((b) => b.kind === 'expense' && b.noStats && isFolk(b.payer) && b.date >= p.from && b.date <= p.end);
      const given = gifts.length ? block('别人替你付的', '不算你花的', gifts.map((b) => line({ title: head(b), note: nameOf(b.payer) + '付', amount: money(b.amount), attrs: `data-look="${esc(head(b))}"` })).join(''), 'given') : '';
      const income = sum(book.bills.filter((b) => b.kind === 'income' && counts(b) && b.date >= p.from && b.date <= p.end)), left = income - total, whole = Math.max(income, total) || 1;
      const flow = income ? `<div class="flow"><span class="mini"><i style="width:${(Math.min(total, whole) / whole) * 100}%"></i><i class="kept" style="width:${(Math.max(0, left) / whole) * 100}%"></i></span><p><span>花掉 ${pct(total, income)}</span><span class="${left >= 0 ? 'good' : 'bad'}">${left >= 0 ? '留下' : '多花了'} ${money(Math.abs(left))}</span></p></div>` : '<p class="none">还没有收入</p>';
      return {
        summary, pic: items.length ? river(v, items, hot) : '',
        body: `<div class="split lean"><div>${block(mine ? `${nameIt(s.cat)}，买了什么` : '买了什么', what.length ? '字越大，花得越多' : '', what.length ? `<div class="wall">${wall}</div>${told}` : '<p class="none">这段时间没有支出</p>')}</div><div>${parts}${block('收入', money(income), flow)}${given}</div></div>`,
      };
    }

    // ---------- 节奏：花一次，落一个点 ----------
    function beat(v) {
      const s = v.s, p = period(v), W = wide(v), G = v.phone ? 42 : 60, P = W - G, step = v.phone ? 22 : 24, at = (iso) => gapDays(p.from, iso);
      const x = (i) => ((i + 0.5) / p.days) * P, unit = Math.min(1, (P / p.days) / (v.phone ? 10 : 22) + 0.35);
      const rows = byCat(p.list).map(([id, total]) => {
        const by = new Map(), mine = p.list.filter((b) => (b.cat || 'none') === id);
        mine.forEach((b) => by.set(at(b.date), (by.get(at(b.date)) || 0) + b.amount));
        return { id, total, by, n: mine.length };
      }).sort((a, b) => b.by.size - a.by.size || b.total - a.total);
      if (s.cat && !rows.some((r) => r.id === s.cat)) s.cat = null;
      if (s.beat && (s.beat < p.from || s.beat > p.to)) s.beat = null;
      const H = Math.max(rows.length, 4) * step, now = at(s.beat || p.to), total = sum(p.list), lit = rows.find((r) => r.id === s.cat);
      const y = (r) => (r + 0.5) * step;
      const staff = rows.map((_, r) => `<path d="M0 ${y(r)}H${f(x(at(p.to)))}"/>`).join('');
      const notes = rows.map((r, i) => [...r.by].map(([d, c]) => `<circle cx="${f(x(d))}" cy="${y(i)}" r="${f((1.8 + (prefs.hide ? 0.25 : heft(c)) * (v.phone ? 10.5 : 13)) * unit)}" class="${(s.beat && d !== now) || (s.cat && r.id !== s.cat) ? 'dim' : ''}" style="animation-delay:${Math.round((d / p.days) * 420)}ms"/>`).join('')).join('');
      const marks = (p.year ? months().reverse().map((m) => [m + '-01' < p.from ? p.from : m + '-01', monthName(m)]) : [1, 10, 20].map((d) => [isoDay(v.month, d), d + '日'])).filter(([d]) => at(d) < p.days)
        .map(([d, w]) => `<span style="left:${f(x(at(d)))}px">${w}</span>`).join('');
      const pic = `<div class="beat" style="--g:${G}px"><div class="who">${rows.map((r) => `<button data-put="cat:${r.id}" class="${s.cat && s.cat !== r.id ? 'dim' : ''}" style="height:${step}px" aria-pressed="${s.cat === r.id}">${catName(r.id)}</button>`).join('')}</div>
        <div class="staff" style="height:${H}px" data-grab="beat" data-n="${p.days}" data-last="${at(p.to)}" data-from="${p.from}" data-drop="beat" data-style="lens" role="slider" tabindex="0" aria-label="看哪一天，左右键按天看" aria-valuemin="1" aria-valuemax="${p.passed}" aria-valuenow="${now + 1}" aria-valuetext="${s.beat ? cnDay(s.beat) : '整段时间'}">
        <svg viewBox="0 0 ${f(P)} ${H}" aria-hidden="true"><g class="lines">${staff}</g>${notes}</svg><b class="at" style="left:${f(x(now))}px"></b></div>
        <div class="axis" aria-hidden="true">${marks}</div></div>`;

      const today = s.beat ? book.bills.filter((b) => b.date === s.beat) : [], spent = sum(today.filter(spending));
      const lone = rows.filter((r) => r.n === 1).sort((a, b) => b.total - a.total)[0];
      const summary = s.beat ? figure(s.beat === TODAY ? '今天' : p.year ? cnDay(s.beat) : `${dayOf(s.beat)}日`, money(spent), [weekday(s.beat), ...(today.length ? today.filter(spending).sort((a, b) => b.amount - a.amount).slice(0, 3).map((b) => esc(head(b))) : ['没有记录'])].join('，').replace('，', '　'))
        : lit ? figure(catName(lit.id), `${lit.n}<small>笔</small>`, `${p.passed} 天里有 ${lit.by.size} 天，每次 ${short(Math.round(lit.total / lit.n))} 左右`)
        : figure('记了', `${p.list.length}<small>笔</small>`, rows.length ? `${catName(rows[0].id)}最勤，${p.passed} 天里有 ${rows[0].by.size} 天${lone && lone.total / total > 0.2 ? `；${catName(lone.id)}只有 1 笔，占了 ${pct(lone.total, total)}` : ''}` : '还没有账单');

      const few = things(s.cat ? p.list.filter((b) => (b.cat || 'none') === s.cat) : p.list), w = v.phone ? 128 : 240;
      const strip = (t) => `<svg class="strip-dots" viewBox="0 0 ${w} 12" width="${w}" height="12" aria-hidden="true"><path d="M2 6H${f(2 + (at(p.to) / p.days) * (w - 4))}"/>${[...new Set(t.days)].map((d) => `<circle cx="${f(2 + (at(d) / p.days) * (w - 4))}" cy="6" r="${p.year ? 2 : 2.8}"/>`).join('')}</svg>`;
      const usual = few.filter((t) => t.n >= 3).sort((a, b) => b.n - a.n || b.v - a.v).slice(0, 7)
        .map((t) => `<button class="line often" data-look="${esc(t.name)}"><span class="t">${esc(t.name)}</span>${strip(t)}<span class="c">${t.n} 次</span><span class="a" style="font-weight:${digits(t.v)}">${money(t.v)}</span></button>`).join('');
      const once = few.filter((t) => t.n === 1 && t.v >= 10000).sort(bySize).slice(0, 6)
        .map((t) => line({ title: t.name, note: cnDay(t.days[0]), amount: money(t.v), heavy: t.v, attrs: `data-look="${esc(t.name)}"` })).join('');

      // 房租这种每月同一笔的，落在周几只是凑巧
      const fixed = new Map();
      book.bills.filter(spending).forEach((b) => { const key = head(b) + b.amount; fixed.set(key, [...(fixed.get(key) || []), b.date.slice(0, 7)]); });
      const steady = (b) => { const l = fixed.get(head(b) + b.amount); return l.length > 1 && new Set(l).size === l.length && b.amount >= 5000; };
      const per = Array.from({ length: 7 }, () => ({ v: 0, n: 0 }));
      for (let i = 0; i < p.passed; i++) per[new Date(Date.parse(p.from) + i * 864e5).getUTCDay()].n++;
      p.list.filter((b) => !steady(b) && (!s.cat || (b.cat || 'none') === s.cat)).forEach((b) => { per[new Date(b.date).getUTCDay()].v += b.amount; });
      const order = Array.from({ length: 7 }, (_, i) => (i + prefs.week) % 7), mean = (i) => (per[i].n ? per[i].v / per[i].n : 0), peak = Math.max(...order.map(mean), 1);
      const week = `<div class="weekly">${order.map((i) => `<p class="${mean(i) === peak ? 'most' : ''}"><b>${mean(i) ? short(Math.round(mean(i))) : ''}</b><i style="height:${f((prefs.hide ? 0.4 : mean(i) / peak) * 72)}px"></i><span>${'日一二三四五六'[i]}</span></p>`).join('')}</div>`;
      const day = s.beat ? block(`${cnDay(s.beat)}　${weekday(s.beat)}`, '<button data-put="beat:">看整段时间</button>', today.map((b) => v.row(b)).join('') || '<p class="none">这天没有记录</p>') : '';
      const who = lit ? catName(lit.id) + '，' : '';
      return {
        summary, pic,
        body: `${day}<div class="split"><div>${block(who + '反复花的', usual ? '哪天花了，点就落在哪天' : '', usual || '<p class="none">没有花过三次以上的</p>')}</div><div>${block(who + '周几花得多', '平均一天，没算每月固定的', week)}${once ? block(who + '只花了一次', '一百块以上的', once) : ''}</div></div>`,
      };
    }

    // ---------- 变化：从上个月走到这个月 ----------
    function change(v) {
      const s = v.s, before = shift(v.month, -1), has = months().includes(before), upto = v.month === THIS ? dayOf(TODAY) : 31;
      const pick = (m) => book.bills.filter((b) => spending(b) && b.date.startsWith(m) && dayOf(b.date) <= upto);
      const mine = pick(v.month), then = pick(before), a = new Map(byCat(then)), b = new Map(byCat(mine)), was = sum(then), now = sum(mine);
      const than = monthName(before) + (v.month === THIS ? '同期' : '');
      const gaps = [...new Set([...b.keys(), ...a.keys()])].map((id) => ({ id, now: b.get(id) || 0, was: a.get(id) || 0, gap: (b.get(id) || 0) - (a.get(id) || 0) }));
      const moved = gaps.filter((g) => g.gap).sort((p, q) => q.gap - p.gap), ups = moved.filter((g) => g.gap > 0), downs = moved.filter((g) => g.gap < 0).reverse();
      if (s.cat && !gaps.some((g) => g.id === s.cat)) s.cat = null;
      const one = gaps.find((g) => g.id === s.cat), sign = (x) => (x > 0 ? '+' : x < 0 ? '−' : '') + short(Math.abs(x));

      let pic = '', summary;
      if (!has) summary = figure(monthName(v.month), money(now), '再往前没有账单，没法比');
      else {
        const W = wide(v), H = v.phone ? 176 : 196, E = v.phone ? 52 : 130, w = (W - E * 2) / Math.max(1, moved.length), top = 26, foot = 46;
        let run = was; const steps = moved.map((g) => (run += g.gap)), lo = Math.min(was, ...steps), hi = Math.max(was, ...steps);
        const y = (c) => top + (1 - (c - lo) / (hi - lo || 1)) * (H - top - foot), left = (i) => E + i * w;
        let d = `M0 ${f(y(was))}H${E}`;
        moved.forEach((g, i) => { d += `V${f(y(steps[i]))}H${f(left(i + 1))}`; });
        d += `H${W}`;
        const cols = moved.map((g, i) => {
          const up = g.gap > 0, ly = up ? y(steps[i]) - 24 : y(steps[i]) + 6;
          return `<button data-put="cat:${g.id}" class="${g.id === s.cat ? 'at' : s.cat ? 'dim' : ''}" style="left:${f(left(i))}px;width:${f(w)}px" aria-pressed="${g.id === s.cat}" aria-label="${catName(g.id)}${up ? '多花' : '少花'} ${money(Math.abs(g.gap))}"><b style="top:${f(ly)}px">${v.phone && w < 28 && g.id !== s.cat ? '' : sign(g.gap)}</b><span>${catName(g.id)}</span></button>`;
        }).join('');
        const k = moved.findIndex((g) => g.id === s.cat), from = k > 0 ? steps[k - 1] : was;
        pic = `<div class="stairs" style="height:${H}px" data-drop="change" data-style="lens" data-live><svg viewBox="0 0 ${W} ${H}" aria-hidden="true"><path class="level" d="M0 ${f(y(was))}H${W}"/><path class="walk${one ? ' dim' : ''}" pathLength="1" d="${d}"/>${k >= 0 ? `<path class="hit" d="M${f(left(k))} ${f(y(from))}V${f(y(steps[k]))}H${f(left(k + 1))}"/>` : ''}</svg>
          <p class="tip" style="top:${f(y(was) - 24)}px"><b>${short(was)}</b></p><p class="tip last" style="top:${f(y(now) + (now >= was && (!moved.length || moved.at(-1).gap > 0) ? -24 : 6))}px"><b>${short(now)}</b></p>
          <p class="tip base">${than}</p><p class="tip last base">${monthName(v.month)}</p>${cols}</div>`;
        const gap = now - was, much = (gap < 0 ? downs : ups).slice(0, 2).map((g) => catName(g.id)).join('和');
        summary = one ? figure(catName(one.id) + (one.gap ? (one.gap > 0 ? '多花' : '少花') : '没变'), money(one.gap ? Math.abs(one.gap) : one.now), one.gap ? `${than} ${money(one.was)}，现在 ${money(one.now)}` : `和${than}一样`)
          : figure(gap ? (gap > 0 ? '多花' : '少花') : '没变', money(gap ? Math.abs(gap) : now), gap ? `${than}花了 ${money(was)}，主要${gap > 0 ? '多' : '少'}在${much}` : `和${than}一样`);
      }
      // 说得出是哪几样造成的，才算讲清楚了变化
      const why = (g) => {
        const of = (l) => things(l.filter((x) => (x.cat || 'none') === g.id)), here = of(g.gap > 0 ? mine : then), there = new Map(of(g.gap > 0 ? then : mine).map((t) => [t.name, t.v]));
        return here.map((t) => [t.name, t.v - (there.get(t.name) || 0)]).filter(([, x]) => x > 0).sort((p, q) => q[1] - p[1]).slice(0, 2).map(([n]) => esc(n)).join('、');
      };
      const rows = (l) => l.map((g) => line({ title: catName(g.id), note: why(g), amount: sign(g.gap), heavy: Math.abs(g.gap), attrs: `data-put="cat:${g.id}" aria-pressed="${g.id === s.cat}"` })).join('');
      const same = gaps.filter((g) => !g.gap).map((g) => catName(g.id)).join('、');
      const recent = months().slice(0, v.phone ? 3 : 6).reverse(), sums = recent.map((m) => new Map(byCat(book.bills.filter((x) => spending(x) && x.date.startsWith(m)))));
      const ids = [...new Set(sums.flatMap((m) => [...m.keys()]))].map((id) => [id, sums.reduce((n, m) => n + (m.get(id) || 0), 0)]).sort((p, q) => q[1] - p[1]);
      const cell = (x) => `<b style="font-weight:${digits(x)};font-size:${f(13 + (prefs.hide ? 0.4 : heft(x)) * 6)}px">${x ? short(x) : ''}</b>`;
      const table = `<div class="sheet" style="--n:${recent.length}"><p><span></span>${recent.map((m) => `<button data-month="${m}" class="${m === v.month ? 'at' : ''}">${monthName(m)}</button>`).join('')}</p>${
        ids.map(([id]) => `<button class="${s.cat && s.cat !== id ? 'dim' : ''}" data-put="cat:${id}" aria-pressed="${s.cat === id}"><span>${catName(id)}</span>${sums.map((m) => cell(m.get(id) || 0)).join('')}</button>`).join('')}<p class="total"><span>一共</span>${sums.map((m) => cell([...m.values()].reduce((n, x) => n + x, 0))).join('')}</p></div>`;
      const total = (l) => `${l[0].gap > 0 ? '+' : '−'}${short(Math.abs(l.reduce((n, g) => n + g.gap, 0)))}`;
      return {
        summary, pic,
        body: `<div class="split"><div>${has ? `${ups.length ? block('多在哪儿', total(ups), rows(ups)) : ''}${downs.length ? block('少在哪儿', total(downs), rows(downs)) : ''}${same ? `<p class="same">${same}和${than}一样</p>` : ''}` : block('比不了', '', '<p class="none">从下个月起就能看出多了还是少了</p>')}</div><div>${block('几个月放在一起', recent.includes(THIS) ? `${monthName(THIS)}算到今天` : '', table)}</div></div>`,
      };
    }

    // ---------- 日历：沿用 v3 ----------
    function calendar(v) {
      const s = v.s;
      if (s.span === 'year') {
        const by = {};
        book.bills.filter(spending).forEach((b) => { by[b.date.slice(0, 7)] = (by[b.date.slice(0, 7)] || 0) + b.amount; });
        const most = Object.entries(by).sort((a, b) => b[1] - a[1])[0] || [v.month, 0], cap = lens.one && (lens.mode === 'all' || !lens.mixed) ? planOf(lens.one.id) : null;
        const cells = Array.from({ length: 12 }, (_, i) => { const m = `2026-${String(i + 1).padStart(2, '0')}`; return `<button data-month="${m}" ${by[m] ? '' : 'disabled'} class="${m === v.month ? 'at' : ''}" style="font-size:${by[m] ? 30 : 18}px;font-weight:${by[m] ? 700 : 400}" aria-label="${i + 1}月 ${money(by[m] || 0)}">${i + 1}<small>${by[m] ? short(by[m]) : ''}</small></button>`; }).join('');
        return { summary: figure(monthName(most[0]), money(most[1]), '今年花得最多的一个月'), pic: `<div class="cal year" data-drop="cal-year" data-style="lens" data-still>${cells}</div>`, body: block('每个月', '', months().map((m) => line({ title: monthName(m), note: cap && by[m] > cap.limit ? '超出预算' : '', bad: true, amount: money(by[m] || 0), heavy: by[m] || 0, attrs: `data-month="${m}"` })).join('')) };
      }
      const n = daysIn(v.month), mine = book.bills.filter((b) => b.date.startsWith(v.month)), spend = new Array(n + 1).fill(0), plus = new Set();
      mine.forEach((b) => { if (spending(b)) spend[dayOf(b.date)] += b.amount; if (b.kind === 'income' && counts(b)) plus.add(dayOf(b.date)); });
      const end = v.month === THIS ? dayOf(TODAY) : n;
      if (!s.day || s.day > end) s.day = v.month === THIS ? end : spend.indexOf(Math.max(...spend)) || 1;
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
        body: `<div class="split"><div>${block(`${monthName(v.month)}${s.day}日`, '<button data-act="addday">补记一笔</button>', list.map((b) => v.row(b)).join('') || '<p class="none">这天没有记录</p>')}</div><div>${
          block('花得多的几天', '', top.map(([d, x]) => line({ title: `${d}日`, note: why(d), amount: money(x), heavy: x, attrs: `data-put="day:${d}"` })).join(''))}</div></div>`,
      };
    }

    // ---------- 预算：一排杯子 ----------
    let plan = null; // 正在看哪本账的预算
    const cap = (id) => (id === 'all' ? plan.limit : plan.by[id]);
    /** 预算一本账一份。只看一本就是它；看几本时先列出每本，点进去再看那一本。 */
    const capBook = (v) => { const few = lens.list().filter((k) => planOf(k.id)); return few.length === 1 ? few[0].id : few.some((k) => k.id === v.s.cap) ? v.s.cap : null; };
    const glassOf = (H, rest, due) => (c, on, attr, w) => {
      const k = c.used / c.cap, full = Math.min(1, k), over = Math.min(26, Math.max(k > 1 ? 7 : 0, (k - 1) * H));
      return `<button ${attr} class="${on ? 'at' : ''}" style="--w:${w ? 1.9 : 1}" data-w="${w ? 2 : 1}" aria-pressed="${on}" aria-label="${esc(c.name)}，用了 ${pct(c.used, c.cap)}">${k > 1 ? `<i class="spill" style="height:${f(over)}px"></i>` : ''}<i class="fill" style="height:${f(full * 100)}%"></i>${rest && k >= due ? `<u style="bottom:${f(due * 100)}%"></u>` : ''}<em class="${k < 0.16 ? 'dry' : ''}">${prefs.hide ? '' : pct(c.used, c.cap)}</em></button>`;
    };
    /** 选了几本账：一本一个杯子，不加在一起。 */
    function shelfCaps(v, few) {
      const n = daysIn(v.month), upto = v.month === THIS ? dayOf(TODAY) : n, rest = n - upto, due = upto / n, H = v.phone ? 158 : 184, tube = glassOf(H, rest, due);
      const cups = few.map((k) => ({ id: k.id, name: k.name, cap: planOf(k.id).limit, used: sum(book.of(k.id).filter((b) => b.kind === 'expense' && !b.noBudget && b.date.startsWith(v.month))) }));
      const tight = cups.filter((c) => c.used > c.cap), near = cups.slice().sort((a, b) => b.used / b.cap - a.used / a.cap)[0], none = lens.list().filter((k) => !planOf(k.id));
      return {
        summary: figure(`${cups.length} 本账`, null, tight.length ? `${tight.map((c) => esc(c.name)).join('、')}超出了预算` : `都在预算里，${esc(near.name)}用得最多，${pct(near.used, near.cap)}`),
        pic: `${rest ? `<p class="pace"><s></s>今天该到 ${pct(upto, n)}</p>` : '<p class="pace"></p>'}<div class="tubes few" style="height:${H}px">${rest ? `<s style="bottom:${f(due * 100)}%"></s>` : ''}${cups.map((c) => tube(c, false, `data-put="cap:${c.id}"`)).join('')}</div><div class="under few" aria-hidden="true">${cups.map((c) => `<span style="--w:1" data-w="1">${esc(c.name)}</span>`).join('')}</div>`,
        body: `<div class="split"><div>${block('一本账一份预算', '点开看那一本', cups.map((c) => line({ title: c.name, note: c.used > c.cap ? `超出 ${money(c.used - c.cap, 'CNY')}` : `还剩 ${money(c.cap - c.used, 'CNY')}`, bad: c.used > c.cap, amount: money(c.used, 'CNY'), heavy: c.used, attrs: `data-put="cap:${c.id}"` })).join(''))}</div><div>${none.length ? block('没设预算的', '', none.map((k) => line({ title: k.name, amount: '', attrs: 'disabled' })).join('')) : ''}</div></div>`,
      };
    }
    function budget(v) {
      const id = capBook(v), few = lens.list().filter((k) => planOf(k.id));
      if (!few.length) return { summary: figure('没设预算', null, `${esc(lens.name())}还没有每月上限`), pic: '', body: '<p class="none">在“我的”里给这本账设一个，这里就会出现</p>' };
      if (!id) return shelfCaps(v, few);
      plan = planOf(id);
      const s = v.s, many = few.length > 1, n = daysIn(v.month), upto = v.month === THIS ? dayOf(TODAY) : n, rest = n - upto, due = upto / n;
      const mine = book.of(id).filter((b) => b.kind === 'expense' && !b.noBudget && b.date.startsWith(v.month)), spent = new Map(byCat(mine));
      const cups = [{ id: 'all', name: '全部', cap: plan.limit, used: sum(mine) }, ...Object.keys(plan.by).sort((a, b) => plan.by[b] - plan.by[a]).map((id) => ({ id, name: catName(id), cap: plan.by[id], used: spent.get(id) || 0 }))];
      if (!cups.some((c) => c.id === s.tube)) s.tube = 'all';
      const at = cups.find((c) => c.id === s.tube), left = at.cap - at.used, H = v.phone ? 158 : 184;
      const cup = glassOf(H, rest, due), tube = (c) => cup(c, c.id === s.tube, `data-put="tube:${c.id}"`, c.id === 'all');
      const pic = `<p class="pace">${many ? `<button class="up" data-put="cap:">${ICON.prev}每本账</button>` : ''}${rest ? `<s></s>今天该到 ${pct(upto, n)}` : ''}</p><div class="tubes" style="height:${H}px" data-drop="tube" data-style="lens" data-live>${rest ? `<s style="bottom:${f(due * 100)}%"></s>` : ''}${cups.map(tube).join('')}</div><div class="under" aria-hidden="true">${cups.map((c) => `<span class="${c.id === s.tube ? 'at' : ''}" style="--w:${c.id === 'all' ? 1.9 : 1}" data-w="${c.id === 'all' ? 2 : 1}">${c.name}</span>`).join('')}</div>`;
      const days = left < 0 ? (rest ? `上限 ${short(at.cap)}，这个月还有 ${rest} 天` : '这个月已经过完') : rest ? `还有 ${rest} 天，每天 ${short(Math.floor(left / rest))} 左右` : '这个月已经过完';
      const who = at.id === 'all' ? '' : at.name;

      // 拖动时刻度不能跟着变，松手才重新算
      const key = v.month + id + at.id;
      if (s.scaleFor !== key) { s.scaleFor = key; s.scale = Math.ceil((Math.max(at.cap, at.used) * 1.36) / 10000) * 10000; }
      const scale = s.scale, x = (c) => ((Math.min(c, scale) / scale) * 100).toFixed(2) + '%', step = at.id === 'all' ? 10000 : 5000;
      const rule = `<div class="rule" data-grab="limit" data-id="${at.id}" data-scale="${scale}" data-step="${step}" data-drop="limit" data-style="lens" role="slider" tabindex="0" aria-label="${at.name}每月最多，左右键调整" aria-valuemin="${step}" aria-valuemax="${scale}" aria-valuenow="${at.cap}" aria-valuetext="${money(at.cap)}">
          <i class="line0"></i><i class="used${left < 0 ? ' over' : ''}" style="width:${x(at.used)}"></i><b class="at" style="left:${x(at.cap)}"></b></div>
        <div class="marks"><span style="left:0">已经花了 ${short(at.used)}</span></div>`;
      const rows = cups.slice(1).map((c) => line({ title: c.name, note: c.used > c.cap ? `超出 ${money(c.used - c.cap)}` : c.used === c.cap ? '刚好用完' : `还剩 ${money(c.cap - c.used)}`, bad: c.used > c.cap, amount: money(c.used), heavy: c.used, attrs: `data-put="tube:${c.id}" aria-pressed="${c.id === s.tube}"` })).join('');
      const free = [...spent].filter(([id]) => !plan.by[id]).map(([id, y]) => line({ title: catName(id), note: '设个上限', amount: money(y), heavy: y, attrs: `data-cap="${id}:new"` })).join('');
      return {
        summary: figure((many ? bookOf(id).name : '') + who + (left < 0 ? '超出' : '还剩'), money(Math.abs(left)), days), pic,
        body: `<div class="split"><div>${block(`<span>${who || '全部'}，每月最多 <strong>${short(at.cap)}</strong></span>`, at.id === 'all' ? '左右拖着改' : `<button data-cap="${at.id}:0">不限</button>`, rule)}${block('设了上限的', '', rows)}</div><div>${free ? block('没设上限的', '', free) : ''}</div></div>`,
      };
    }

    // ---------- 拼起来 ----------
    const make = { where, beat, change, cal: calendar, budget };
    function page(v) {
      const s = v.s, made = make[s.stat](v), spans = SPANS.includes(s.stat);
      const span = spans ? options('span', 'span', [['month', '月'], ['year', '年']], s.span) : '';
      const tabs = options('stat', 'stat', [['where', '去向'], ['beat', '节奏'], ['change', '变化'], ['cal', '日历'], ['budget', '预算']], s.stat);
      return hero((v.phone ? which(v) : '') + monthBar(v, spans && s.span === 'year') + (v.phone && span ? `<div class="spans">${span}</div>` : ''), s.stat === 'budget' ? made.summary : withLens(made.summary), made.pic, s.stat + (s.stat === 'cal' ? s.span : ''), tabs + (v.phone ? '' : span)) + `<div class="body">${made.body}</div>`;
    }

    // ---------- 图上的拖动 ----------
    const caps = (v) => ((plan = planOf(capBook(v))) ? { limit: plan.limit, by: { ...plan.by } } : null);
    const setCap = (id, x) => { if (id === 'all') plan.limit = x; else plan.by[id] = x; };
    function drag(v, kind, k, el) {
      const d = el.dataset;
      plan = planOf(capBook(v));
      if (kind === 'beat') v.s.beat = minus(d.from, -Math.min(+d.last, Math.floor(k * +d.n)));
      else setCap(d.id, Math.max(+d.step, Math.round((k * +d.scale) / +d.step) * +d.step));
    }
    function settle(v, was) {
      plan = planOf(capBook(v));
      const mine = plan;
      const id = v.s.tube, old = id === 'all' ? was.limit : was.by[id];
      v.s.scaleFor = null;
      if (old === cap(id)) return v.render();
      book.changed();
      v.toast(`${id === 'all' ? '预算' : catName(id) + '上限'}改成 ${short(cap(id))}`, () => { plan = mine; setCap(id, old); v.s.scaleFor = null; book.changed(); });
    }
    function key(v, el, step) {
      const d = el.dataset;
      plan = planOf(capBook(v));
      if (d.grab === 'beat') { const n = Math.max(0, Math.min(+d.last, gapDays(d.from, v.s.beat || minus(d.from, -d.last - (step < 0 ? 0 : 1))) + step)); v.s.beat = minus(d.from, -n); v.render(); return true; }
      if (d.grab === 'limit') { setCap(d.id, Math.max(+d.step, Math.min(+d.scale, cap(d.id) + step * +d.step))); book.changed(); return true; }
      return false;
    }
    return { page, caps, drag, settle, key, capBook };
  };
})();
