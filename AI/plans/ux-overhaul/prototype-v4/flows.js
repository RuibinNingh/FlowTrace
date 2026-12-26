/* 导入、导出、同步、连接 AI、一起记的人、账号、登录、锁，以及「我的」里就地展开的几块。
   规则同 pages.js：上面的图就是控制器，水滴停在哪儿，下面就讲哪儿。
     导入    文件里的账先站在时间线上，确认后落进账本
     导出    拖两头选一段日子
     同步    没传上去的账是空心的
     AI      一格一件事，亮着的才许做
     成员    带子按谁记得多切开
     账号    登录过的设备立在架上
   要往下走的页面，底部是一颗浮着的玻璃按钮，手机上换掉导航。 */
(function () {
  'use strict';
  const { TODAY, categories, accounts, tags, plan, prefs, heft, monotone, Glass } = window.FT;

  window.FT.flows = (kit) => {
    const { book, money, short, esc, cat, catName, account, dayOf, minus, shift, sum, head, digits, words, cnDay, ICON, THIS, options, figure, line, block, cell, flip, hero, start, shelf, wide } = kit;
    const SOLO = ['导入', '导出', '连接AI', '成员', '登录', '锁'], SHUT = ['登录', '锁'];
    const lit = (n, word = '笔') => `${n}<small>${word}</small>`;
    const bar = (title, side = '') => `<button class="back" data-open="我的" aria-label="返回">${ICON.prev}</button><strong class="title">${title}</strong>${side}`;
    const foot = (...b) => `<div class="foot">${b.filter(Boolean).join('')}</div>`;
    const go = (x, word, off) => `<button class="go-on" data-x="${x}"${off ? ' disabled' : ''}>${word}</button>`;
    const aside = (x, word) => `<button data-x="${x}">${word}</button>`;
    const pill = (x, word, bad) => `<button data-x="${x}"${bad ? ' class="bad"' : ''}>${word}</button>`;
    const doing = (...b) => `<div class="doing">${b.filter(Boolean).join('')}</div>`;
    const field = (k, label, hint = '', type = 'text', more = '') => `<label class="field"><small>${label}</small><input data-f="${k}" type="${type}" placeholder="${esc(hint)}" autocomplete="off" ${more}></label>`;
    const adder = (k, label, hint, x, word = '加上') => `<div class="adder">${field(k, label, hint)}<button data-x="${x}">${word}</button></div>`;
    const setRow = (name, inner) => `<div class="set"><span>${name}</span>${inner}</div>`;
    const say = (text) => `<p class="say">${text}</p>`;
    const two = (a, b) => `<div class="split"><div>${a}</div><div>${b}</div></div>`;
    const span = (a, b) => (a === b ? cnDay(a) : `${cnDay(a)}到${cnDay(b)}`);
    const first = () => book.bills.reduce((d, b) => (b.date < d ? b.date : d), TODAY);
    const gap = (a, b) => Math.round((Date.parse(b) - Date.parse(a)) / 864e5);

    /** 每笔账一根，站在自己那天，花得多就高。 */
    function stems(v, list, from, to, mark = () => '', extra = '') {
      const W = wide(v), H = v.phone ? 104 : 140, n = gap(from, to) + 1, x = (iso) => ((gap(from, iso) + 0.5) / n) * W, w = Math.max(2.5, Math.min(12, (W / n) * 0.6));
      const bars = list.map((b) => { const tone = mark(b), h = tone === 'bad' ? H - 30 : 6 + (prefs.hide ? 0.4 : heft(b.amount)) * (H - 36); return `<rect class="${tone}" x="${(x(b.date) - w / 2).toFixed(1)}" y="${(H - 23 - h).toFixed(1)}" width="${w.toFixed(1)}" height="${h.toFixed(1)}" rx="${(w / 2).toFixed(1)}"/>`; }).join('');
      let ticks = '';
      if (n < 40) ticks = `<span style="left:0">${cnDay(from)}</span><span class="last">${cnDay(to)}</span>`;
      else for (let m = from.slice(0, 7); m <= to.slice(0, 7); m = shift(m, 1)) { const d = m + '-01' < from ? from : m + '-01'; if (x(d) < W - 24) ticks += `<span style="left:${(x(d) - 2).toFixed(1)}px">${+m.slice(5)}月</span>`; }
      return `<div class="wave stems" style="height:${H}px" ${extra.attrs || ''}><svg viewBox="0 0 ${W} ${H}" aria-hidden="true">${bars}</svg><div class="months" aria-hidden="true">${ticks}</div>${extra.over || ''}</div>`;
    }

    // ---------- 导入 ----------
    /** 编出来的钱迹文件：七月到九月，末尾两笔和账本里的重复。 */
    const file = (() => {
      let seed = 11;
      const r = () => (seed = (seed * 16807) % 2147483647) / 2147483647, out = [], pick = (l) => l[Math.floor(r() * l.length)];
      const put = (date, name, note, amount, kind = 'expense') => out.push({ line: out.length + 2, date, name, note, amount, kind });
      for (let d = '2026-07-01'; d <= '2026-09-30'; d = minus(d, -1)) {
        const day = dayOf(d), work = new Date(d + 'T00:00:00Z').getUTCDay() % 6;
        if (day === 1) put(d, '房租水电', '房租', 280000);
        if (day === 10) put(d, '工资', `${+d.slice(5, 7)}月工资`, 1200000, 'income');
        if (work && r() < 0.62) put(d, '三餐', '午饭', 2200 + Math.floor(r() * 14) * 100);
        if (work && r() < 0.3) put(d, '交通', '地铁', 400);
        if (r() < 0.2) put(d, '三餐', pick(['晚饭', '火锅', '外卖', '烧烤']), 3200 + Math.floor(r() * 150) * 100);
        if (r() < 0.12) put(d, '网购', pick(['衣服', '充电器', '书架', '凉鞋']), 5900 + Math.floor(r() * 300) * 100);
        if (r() < 0.12) put(d, '生活用品', pick(['超市', '洗衣液', '纸巾']), 1900 + Math.floor(r() * 70) * 100);
        if (r() < 0.07) put(d, '娱乐', pick(['电影', '游泳', '展览']), 4500 + Math.floor(r() * 90) * 100);
        if (['2026-08-15', '2026-09-19'].includes(d)) { put(d, '露营', '营地', 26000); put(d, '露营', '天幕', 45900); }
        if (['2026-07-08', '2026-08-21', '2026-09-03'].includes(d)) put(d, '其他', pick(['配钥匙', '证件照', '寄快递']), 1500 + Math.floor(r() * 20) * 100);
      }
      return out;
    })();
    const GUESS = { 三餐: 'food', 交通: 'transport', 网购: 'shopping', 生活用品: 'daily', 房租水电: 'housing', 娱乐: 'fun', 露营: 'new', 其他: null, 工资: 'salary' };
    const BAD = [[31, '日期是空的'], [86, '金额写成了“三十五”']];
    const imports = [];
    const same = () => book.bills.filter((b) => b.date === '2026-10-01').slice(0, 2).map((b, i) => ({ ...b, name: b.cat === 'housing' ? '房租水电' : '交通', line: file.length + 2 + i, dup: true }));
    const rows = () => [...file, ...same()];
    const target = (I, name) => { const t = I.map[name]; return t === 'new' ? name : t ? catName(t) : ''; };

    function tick(v, all, done) {
      clearInterval(v.tick);
      const t0 = performance.now(), I = v.s.imp;
      v.tick = setInterval(() => {
        const p = Math.min(1, (performance.now() - t0) / 1300);
        I.n = Math.round(all * p);
        if (p === 1) { clearInterval(v.tick); done(); }
        if (v.page === '导入') v.render();
      }, 60);
    }

    function importing(v) {
      const I = v.s.imp, all = rows(), fresh = all.filter((b) => !b.dup), from = '2026-07-01', to = '2026-10-01', asks = Object.keys(I.map).filter((n) => !I.map[n]);
      const at = { read: 'pick', run: 'check', done: 'check', bad: 'pick' }[I.step] || I.step, ready = ['match', 'check'].includes(I.step);
      const steps = options('istep', 'istep', [['pick', '选文件'], ['match', '分类', !ready], ['check', '确认', !ready || asks.length]], at);
      const page = (summary, pic, tabs, body, bottom) => hero(bar('导入'), summary, pic, 'imp', tabs) + `<div class="body">${body}</div>${bottom || ''}`;

      if (I.step === 'pick') {
        const past = imports.map((m) => `<div class="row${I.open === m.id ? ' open' : ''}">${line({ title: m.name, note: m.undone ? '已撤销' : '今天', amount: `${m.n} 笔`, attrs: m.undone ? 'disabled' : `data-x="iopen:${m.id}" aria-expanded="${I.open === m.id}"` })}${I.open === m.id ? undoBox(m) : ''}</div>`).join('');
        const sheet = I.files ? `<div class="board">${say('草稿里用这两个文件代替')}${line({ title: '钱迹_账单.xlsx', note: '能顺利导入', amount: '', attrs: 'data-x="ifile:good"' })}${line({ title: '钱迹_改过的.xlsx', note: '有两行读不出来', amount: '', attrs: 'data-x="ifile:bad"' })}</div>` : '';
        return page(figure('从钱迹搬过来', null, '先给你看一遍，点了导入才会改账本'), stems(v, book.bills, first(), TODAY, () => 'dim'), steps,
          sheet + two(block('导入到', '草稿里只能放进这本', options('ibook', 'ibook', shelf.map((b) => [b.id, b.name, b.id !== 'home']), I.book, 'on-pad', true)) + block('文件从哪来', 'Excel 或 CSV，最大 50 MB', '<ol class="how"><li>在钱迹里找到导出账单，存成 Excel 或 CSV</li><li>把文件传到这台设备</li><li>回到这里选它</li></ol>'),
            block('导入过的', '', past || '<p class="none">还没有导入过</p>')), foot(go('files', '选择文件')));
      }
      if (I.step === 'read') return page(figure('正在读', lit(I.n), '几秒钟就好，不用离开'), stems(v, all.slice(0, I.n), from, to), steps, '<p class="none">读完会自动对好分类</p>');
      if (I.step === 'bad') {
        const near = file.filter((b) => BAD.some(([n]) => n === b.line));
        return page(figure('读不出来', lit(BAD.length, '行'), '为了不让账缺一块，这个文件先不导入'), stems(v, file, from, to, (b) => (near.includes(b) ? 'bad' : 'dim')), '',
          block('在钱迹里改好这几行，再导出一次', '', BAD.map(([n, why]) => line({ title: `第 ${n} 行`, note: '', amount: why, attrs: 'disabled' })).join('') + doing(pill('copy:问题清单', '复制这份清单'))), foot(go('again', '换个文件')));
      }
      if (I.step === 'match') {
        const groups = Object.keys(I.map).map((name) => [name, all.filter((b) => b.name === name)]).sort((a, b) => !I.map[b[0]] - !I.map[a[0]] || b[1].length - a[1].length);
        const wideFirst = [...groups].sort((a, b) => b[1].length - a[1].length), W = wide(v);
        const band = `<div class="band" data-drop="icat" data-style="lens" data-live data-whole>${wideFirst.map(([n, l]) => `<button data-put="icat:${n}" class="${n === I.cat ? 'at' : I.cat ? 'dim' : ''}${I.map[n] ? '' : ' ask'}" style="flex-grow:${l.length}" aria-label="${n} ${l.length} 笔，${target(I, n) || '还没选'}"></button>`).join('')}</div>
          <div class="names" aria-hidden="true">${wideFirst.map(([n, l]) => `<span style="flex-grow:${l.length}" class="${n === I.cat ? 'at' : ''}">${(l.length / all.length) * W > n.length * 14 + 6 ? n : ''}</span>`).join('')}</div>`;
        const list = groups.map(([n, l]) => {
          const open = n === I.cat, t = I.map[n], kind = l[0].kind, how = I.user[n] ? '你选的' : t === 'new' ? '会新建' : t === GUESS[n] && target(I, n) === n ? '同名' : t ? '相近' : '';
          const choice = [...categories.filter((c) => c.kind === kind).map((c) => [c.id, c.name]), ['new', `新建“${n}”`]];
          return `<div class="row${open ? ' open' : ''}">${line({ title: n, note: `${l.length} 笔${how ? '，' + how : ''}`, amount: target(I, n) || '选一个', heavy: 0, attrs: `data-put="icat:${n}" aria-expanded="${open}"${t ? '' : ' data-ask'}` })}${open
            ? `<div class="chips pickers">${choice.map(([id, w]) => `<button data-x="imap:${n}:${id}" aria-pressed="${id === t}">${esc(w)}</button>`).join('')}</div>` : ''}</div>`;
        }).join('');
        const sel = I.cat && all.filter((b) => b.name === I.cat);
        return page(asks.length ? figure('要你选', lit(asks.length, '个'), `其他 ${groups.length - 1} 个分类都对好了`) : figure('分类对好了', lit(groups.length, '个'), '不合适的点一下就能改'), band, steps,
          two(block('钱迹里的分类', '流迹里的', list), sel ? block(I.cat, `${sel.length} 笔`, sel.slice(0, 7).map((b) => line({ title: b.note, note: cnDay(b.date), amount: money(b.amount), heavy: b.amount, attrs: 'disabled' })).join('')) : ''),
          foot(asks.length ? go(`iask:${asks[0]}`, `选“${asks[0]}”放哪里`) : go('icheck', '看看要导入的账')));
      }
      const out = fresh.filter((b) => b.kind === 'expense'), inc = fresh.filter((b) => b.kind === 'income');
      if (I.step === 'done') {
        const m = imports[0];
        return page(figure('搬过来了', lit(m.n), `${span('2026-07-01', '2026-09-30')}，跳过 2 笔重复的`), stems(v, book.bills, first(), TODAY, (b) => (m.ids.has(b.id) ? '' : 'dim')), '',
          two(block('每个月', '', ['2026-09', '2026-08', '2026-07'].map((q) => { const s = sum(out.filter((b) => b.date.startsWith(q))); return line({ title: `${+q.slice(5)}月`, note: `${fresh.filter((b) => b.date.startsWith(q)).length} 笔`, amount: money(s), heavy: s, attrs: `data-x="isee:${q}"` }); }).join('')),
            block('这次导入', '', (m.cats.length ? line({ title: '新建了分类', note: '', amount: esc(m.cats.map((c) => c.name).join('、')), attrs: 'disabled' }) : '') + (I.open === m.id ? undoBox(m) : doing(pill(`iopen:${m.id}`, '撤销这次导入'))))), foot(go('isee:2026-09', '看这些账')));
      }
      const run = I.step === 'run', show = { all, out, in: inc, dup: all.filter((b) => b.dup) }[I.show];
      const list = show.slice().reverse().slice(0, 40), days = [...new Set(list.map((b) => b.date))];
      const detail = days.map((d) => `<section class="day"><h3><b>${dayOf(d)}</b><span>${+d.slice(5, 7)}月</span></h3><div>${list.filter((b) => b.date === d).map((b) => `<div class="row ${b.kind}">${line({ title: b.note, note: b.dup ? '已经有了，跳过' : esc(target(I, b.name)), amount: (b.kind === 'income' ? '+' : '') + money(b.amount), heavy: b.amount, attrs: 'disabled' })}</div>`).join('')}</div></section>`).join('');
      return page(run ? figure('正在导入', lit(I.n), '马上就好') : figure('要导入', lit(fresh.length), `${span('2026-07-01', '2026-09-30')}，2 笔已经有了，会跳过`), stems(v, all, from, to, (b) => (b.dup || (run && all.indexOf(b) >= I.n) ? 'dim' : '')), steps,
        two(block('合计', '', line({ title: '支出', note: `${out.length} 笔`, amount: money(sum(out)), heavy: sum(out), attrs: 'disabled' }) + `<div class="income">${line({ title: '收入', note: `${inc.length} 笔`, amount: '+' + money(sum(inc)), heavy: sum(inc), attrs: 'disabled' })}</div>`),
          block(options('ishow', 'ishow', [['all', '全部'], ['out', '支出'], ['in', '收入'], ['dup', '重复']], I.show, 'on-pad'), `${show.length} 笔`, detail + (show.length > 40 ? say('先列最近的 40 笔，导入后都能在流水里看。') : ''), 'tight')), run ? '' : foot(go('irun', `导入 ${fresh.length} 笔`)));
    }
    const undoBox = (m) => `<div class="more">${say(`会删掉这次导入的 ${m.n} 笔账，其他的不动。`)}${doing(pill(`iundo:${m.id}`, '删掉这些账', true), pill('iopen:0', '不撤销'))}</div>`;

    function land(v) {
      const I = v.s.imp, made = [], ids = new Set();
      const bills = file.map((b) => {
        let id = I.map[b.name];
        if (id === 'new') {
          id = 'im-' + b.name;
          if (!cat(id)) { const c = { id, name: b.name, kind: b.kind, subs: [] }; categories.push(c); made.push(c); }
        }
        const bill = { id: book.next++, date: b.date, kind: b.kind, cat: id, note: b.note, amount: b.amount, account: b.kind === 'income' || id === 'housing' ? 'cmb' : 'wechat' };
        ids.add(bill.id);
        return bill;
      });
      book.bills = [...bills, ...book.bills];
      imports.unshift({ id: Date.now(), name: '钱迹_账单.xlsx', n: bills.length, ids, cats: made });
      I.step = 'done';
      book.changed();
    }

    // ---------- 导出 ----------
    function exporting(v) {
      const E = v.s.exp, lo = first(), a = E.a && E.a > lo ? E.a : lo, b = E.b || TODAY, n = gap(lo, TODAY) + 1;
      const list = book.bills.filter((x) => x.date >= a && x.date <= b), W = wide(v);
      const end = (k, iso, word) => { const x = ((gap(lo, iso) + (k === 'a' ? 0 : 1)) / n) * W; return `<div class="end" data-drop="end-${k}" data-style="lens"><b class="at" tabindex="0" role="slider" data-end="${k}" aria-label="${word}" aria-valuemin="0" aria-valuemax="${n - 1}" aria-valuenow="${gap(lo, iso)}" aria-valuetext="${cnDay(iso)}" style="left:${x.toFixed(1)}px"></b></div>`; };
      const pic = stems(v, book.bills, lo, TODAY, (x) => (x.date >= a && x.date <= b ? '' : 'dim'), { attrs: 'data-grab="range"', over: end('a', a, '从哪天') + end('b', b, '到哪天') });
      const before = shift(THIS, -1), quick = [['all', '全部', lo, TODAY], ['now', '这个月', THIS + '-01', TODAY], ['last', '上个月', before + '-01', minus(THIS + '-01', 1)]];
      const tabs = options('equick', 'equick', quick, (quick.find((q) => q[2] === a && q[3] === b) || [''])[0]);
      const some = (E.order === 'old' ? list : list.slice().reverse()).slice(0, v.phone ? 4 : 8), kind = { expense: '支出', income: '收入', transfer: '转账' };
      const peek = E.fmt === 'json' ? `<pre>${esc(JSON.stringify(some.slice(0, 2).map((x) => ({ 日期: x.date, 类型: kind[x.kind], 分类: x.cat ? catName(x.cat) : '', 金额: money(x.amount), 备注: head(x) })), null, 2))}</pre>`
        : `<div class="grid-peek"><p><i>日期</i><i>类型</i><i>分类</i><i>备注</i><i>金额</i></p>${some.map((x) => `<p><span>${x.date.slice(5)}</span><span>${kind[x.kind]}</span><span>${x.cat ? catName(x.cat) : ''}</span><span>${esc(head(x))}</span><span>${money(x.amount)}</span></p>`).join('')}</div>`;
      return hero(bar('导出'), figure('带走', lit(list.length), `${span(a, b)}，拖两头可以改`), pic, 'exp', tabs) + `<div class="body">${two(
        block('存成什么样', '', setRow('文件', options('efmt', 'efmt', [['xlsx', 'Excel'], ['json', 'JSON']], E.fmt, 'on-pad')) + setRow('顺序', options('eorder', 'eorder', [['old', '从早到晚'], ['new', '从晚到早']], E.order, 'on-pad'))
          + flip('带上账户和余额', 'e:wallet', E.wallet) + flip('带上分类和标签设置', 'e:conf', E.conf) + (E.fmt === 'xlsx' ? flip('图片放进表格里', 'e:img', E.img) : '')),
        block('打开会看到', `共 ${list.length} 行`, `<div class="peek">${peek}</div>`))}</div>${foot(go('esave', list.length ? `导出 ${list.length} 笔` : '这段日子没有账', !list.length))}`;
    }
    function range(v, k, end) {
      const E = v.s.exp, lo = first(), n = gap(lo, TODAY), day = minus(lo, -Math.round(k * n));
      if (end === 'a') E.a = day <= (E.b || TODAY) ? day : E.b || TODAY; else E.b = day >= (E.a || lo) ? day : E.a || lo;
    }

    // ---------- 同步 ----------
    const net = { mode: 'ok', base: null };
    const waiting = () => (net.base ? book.bills.filter((b) => net.base.get(b.id) !== JSON.stringify(b)) : []);
    const word = () => { const n = waiting().length; return net.mode === 'off' ? (n ? `离线，${n} 笔没同步` : '离线') : net.mode === 'send' ? '正在同步' : net.mode === 'both' ? '1 笔要你选' : '已同步'; };
    const clash = () => book.bills.find((b) => b.date === '2026-12-23' && head(b) === '午饭');
    function mode(x) {
      if (x === net.mode) return;
      const sending = net.mode === 'off' && waiting().length;
      if (x === 'off') net.base = new Map(book.bills.map((b) => [b.id, JSON.stringify(b)]));
      if (x === 'ok' && sending) { net.mode = 'send'; setTimeout(() => { net.mode = 'ok'; net.base = null; book.changed(); }, 1100); } else { net.mode = x; if (x !== 'off') net.base = null; }
      book.changed();
    }
    function syncing(v) {
      const from = minus(TODAY, 24), late = waiting(), c = clash(), both = net.mode === 'both' && c;
      const sum2 = both ? figure('要你选', lit(1), '两台设备都改过它，其他的都同步好了') : net.mode === 'off' ? figure('等着同步', lit(late.length), late.length ? '先存在这台设备上，联网后自动传' : '现在离线，照样可以记账')
        : net.mode === 'send' ? figure('正在传', lit(late.length), '几秒钟就好') : figure('都同步好了', null, '刚刚同步过，之后也会自动来');
      const pic = stems(v, book.bills.filter((b) => b.date >= from), from, TODAY, (b) => (late.includes(b) ? 'wait' : both && b === c ? 'bad' : ''));
      const side = (who, b, x) => `<button data-x="${x}"><small>${who}</small><span>${esc(head(b))}</span><b style="font-weight:${digits(b.amount)}">${money(b.amount)}</b></button>`;
      const left = both ? block('留哪一个', cnDay(c.date), `<div class="tiles versus">${side('这台设备上', c, 'keep:mine')}${side('手机上，昨天 21:40', { ...c, amount: 3200 }, 'keep:theirs')}</div>`)
        : block(net.mode === 'off' ? '还没传上去的' : '最近传上去的', '', (net.mode === 'ok' ? book.bills.filter((b) => b.date === TODAY).reverse() : late).map((b) => `<div class="row ${b.kind}">${line({ title: head(b) || catName(b.cat), note: cnDay(b.date), amount: money(b.amount), heavy: b.amount, attrs: 'disabled' })}</div>`).join('') || '<p class="none">没有</p>') + (net.mode === 'off' ? doing(pill('write', '记一笔试试')) : net.mode === 'ok' ? doing(pill('syncnow', '现在同步一次')) : '');
      return hero(bar('同步'), sum2, pic, 'sync', '') + `<div class="body">${two(left,
        block('万一账丢了', '', say('服务器上有一份完整的账，可以拿来换掉这台设备上的。换之前，这台设备的账会先留一份备份。') + doing(pill('restore', '从服务器恢复')))
        + block('草稿里试试', '正式版没有这一格', setRow('情况', options('net', 'net', [['ok', '正常'], ['off', '断网'], ['both', '两边都改了']], net.mode === 'send' ? 'ok' : net.mode, 'on-pad'))))}</div>`;
    }

    // ---------- 连接 AI ----------
    const PERMS = [
      ['bills', '账单', '查看账单', '账本、分类、标签、统计和预算'], ['assets', '资产', '查看资产', '账户名称和余额也会发给 AI'], ['write', '记账', '记账和修改', '改错会影响余额和统计'],
      ['catalog', '分类', '改分类、标签、预算', '新建、修改和收起'], ['delete', '删除', '删除', '可能一次删掉很多账单'], ['wallet', '账户', '管理账户', '改动会直接改变净资产'],
      ['books', '账本', '管理账本', '改设置，把账单移到别的账本'], ['people', '成员', '管理成员', '可以让别人看到账本，或把人移出'], ['move', '进出', '导入和导出', '可以取走整本账'],
    ];
    const SETS = { read: ['bills'], daily: ['bills', 'assets', 'write', 'catalog'], full: PERMS.map((p) => p[0]) }, EDITS = ['write', 'catalog', 'wallet', 'books', 'people'];
    const SAYS = { read: '只能看账单，什么都改不了', daily: '能看、能记、能改，不能删', full: '什么都能做，包括删除和导出整本账', own: '按你点亮的来' };
    const TERMS = [['30', '30 天'], ['90', '90 天'], ['365', '1 年']];
    const keys = [{ id: 1, name: '书房电脑', can: SETS.daily, until: '3月10日', used: '今天 09:12', end: 'x7Qd', on: true }];
    const log = [
      { id: 1, when: '今天 09:12', what: '记了 2 笔账', key: '书房电脑', pick: () => book.bills.filter((b) => b.date === TODAY && ['早餐', '地铁'].includes(head(b))) },
      { id: 2, when: '12月22日 20:05', what: '给 3 笔账加了标签', key: '书房电脑', items: ['超市', '咖啡', '午饭'] },
      { id: 3, when: '12月10日 12:30', what: '改了购物的预算', key: '书房电脑', items: ['从 800 改成 900'], late: true },
    ];
    const setOf = (can) => Object.keys(SETS).find((k) => SETS[k].length === can.length && SETS[k].every((p) => can.includes(p))) || 'own';
    const SETNAME = { read: '只能看', daily: '日常记账', full: '全部放开', own: '自己挑' };
    function turn(can, p) {
      let next = can.includes(p) ? can.filter((x) => x !== p) : [...can, p];
      if (p === 'wallet' && next.includes(p) && !next.includes('assets')) next.push('assets');
      if (p === 'assets' && !next.includes(p)) next = next.filter((x) => x !== 'wallet');
      if (!next.some((x) => EDITS.includes(x))) next = next.filter((x) => x !== 'delete');
      return next;
    }
    const lamps = (can, live) => `<div class="band lamps" data-drop="lamps" data-style="lens" data-still${live ? '' : ' data-idle'}>${PERMS.map(([id, , name]) => `<button ${live ? `data-put="perm:${id}"` : 'disabled'} class="${can.includes(id) ? '' : 'dim'}" style="flex-grow:1" aria-label="${name}，${can.includes(id) ? '可以' : '不可以'}" aria-pressed="${can.includes(id)}"></button>`).join('')}</div>
      <div class="names" aria-hidden="true">${PERMS.map(([id, tag]) => `<span style="flex-grow:1" class="${can.includes(id) ? 'at' : ''}">${tag}</span>`).join('')}</div>`;

    function ai(v) {
      const A = v.s.ai;
      if (A.step === 'made') {
        return hero(bar('连接 AI'), figure('密钥好了', null, '只显示这一次，离开后就看不到了'), lamps(A.can), 'ai', '') + `<div class="body">${block('填进你的 AI 客户端', '', `<div class="secret"><small>地址</small><code>https://flowtrace.example/mcp</code><button data-x="copy:地址">复制</button></div><div class="secret"><small>密钥</small><code>${A.secret}</code><button data-x="copy:密钥">复制</button></div>`)
          + say('客户端要填请求头时，名称写 Authorization，内容写 Bearer、一个空格，再加密钥。')}</div>${foot(go('aidone', '我存好了'))}`;
      }
      if (A.step === 'new') {
        const sure = () => block('全部放开要再确认一次', '', say('AI 能删账单、移出成员、取走整本账，而且做之前不会再问你。账单备注里如果有误导的话，它可能照着做。') + field('aipass', '登录密码', '填了才能创建', 'password'));
        const kind = setOf(A.can), full = kind === 'full', off = !A.can.length || (full && (v.f.aipass || '').length < 1);
        return hero(bar('连接 AI'), figure(SETNAME[kind], lit(A.can.length, '项'), A.can.length ? SAYS[kind] : '至少点亮一项'), lamps(A.can, true), 'ai', options('aiset', 'aiset', [['read', '只能看'], ['daily', '日常记账'], ['full', '全部放开']], kind)) + `<div class="body">${full && v.phone ? sure() : ''}${two(
          block('它能做什么', '', PERMS.map(([id, , name, note]) => `<button class="set tall" data-put="perm:${id}" role="switch" aria-checked="${A.can.includes(id)}"${id === 'delete' && !A.can.some((x) => EDITS.includes(x)) ? ' disabled' : ''}><span>${name}<small>${note}</small></span><i class="flip"></i></button>`).join('')),
          (full && !v.phone ? sure() : '')
          + block('这把密钥', '', field('ainame', '名字', '例如：书房电脑') + setRow('能用多久', options('aiterm', 'aiterm', TERMS, A.term, 'on-pad')) + shelf.map((b) => flip(b.name, `a:${b.id}`, A.books.includes(b.id))).join('') + say('AI 查到的账会发给你连接的 AI 服务商。')))}</div>${foot(aside('aiback', '取消'), go('aimake', '创建密钥', off || !A.books.length))}`;
      }
      const live = keys.filter((k) => k.on), now = live.find((k) => k.id === A.key) || live[0];
      const list = keys.map((k) => { const open = A.open === k.id; return `<div class="row${open ? ' open' : ''}">${line({ title: k.name, note: k.on ? SETNAME[setOf(k.can)] : '已停用', amount: k.on ? `到${k.until}` : '', attrs: k.on ? `data-x="aiopen:${k.id}" aria-expanded="${open}"` : 'disabled' })}${open
        ? `<div class="more"><p class="item"><span>上次用</span><b>${k.used || '还没用过'}</b></p><p class="item"><span>结尾是</span><b>${k.end}</b></p>${doing(pill(`aistop:${k.id}`, '停用这把密钥', true))}</div>` : ''}</div>`; }).join('');
      const acts = log.map((l) => { const items = l.items || (l.kept = l.kept || l.pick()).map((b) => `${head(b)} ${money(b.amount)}`); return `<div class="row act">${line({ title: l.what, note: l.key, amount: l.when, attrs: 'disabled' })}<div class="more"><span>${esc(items.join('、'))}</span>${l.undone ? '<em>已撤销</em>' : l.late ? '<em>超过 7 天，不能撤销</em>' : `<button data-x="aiundo:${l.id}">撤销</button>`}</div></div>`; }).join('');
      return hero(bar('连接 AI'), now ? figure(now.name, lit(now.can.length, '项'), `亮着的它才能做，${now.used ? now.used + ' 用过' : '还没用过'}`) : figure('还没连接', null, '让 AI 帮你查账和记账，它只能做你点亮的事'), lamps(now ? now.can : []), 'ai', '')
        + `<div class="body">${two(block('密钥', '随时可以停用', list), block('AI 改过什么', '7 天内能撤销', acts))}</div>${foot(go('ainew', '再连一个'))}`;
    }

    // ---------- 一起记的人 ----------
    const people = { home: [['me', '我', 'owner']], deco: [['me', '我', 'owner', 43], ['ning', '阿宁', 'edit', 18]], trip: [['me', '我', 'owner', 38]], folks: [['me', '我', 'owner', 7], ['mom', '妈妈', 'edit', 12], ['dad', '爸爸', 'view', 0]] };
    const ROLE = { owner: '管这本账', edit: '能记账', view: '只能看' };
    const countOf = (id, p) => (id === 'home' && p[0] === 'me' ? book.bills.length : p[3] || 0);
    const withWho = (id) => { const l = people[id] || people.home; return l.length < 2 ? '只有我' : l.slice(1).map((p) => p[1]).join('、'); };
    function members(v) {
      const M = v.s.mem, list = people[M.book] || (people[M.book] = [['me', '我', 'owner', 0]]), all = list.reduce((n, p) => n + countOf(M.book, p), 0), who = list.find((p) => p[0] === M.who), b = shelf.find((x) => x.id === M.book), W = wide(v), busy = list.filter((p) => countOf(M.book, p));
      const pic = busy.length ? `<div class="band" data-drop="who" data-style="lens" data-live data-whole>${busy.map((p) => `<button data-put="who:${p[0]}" class="${p[0] === M.who ? 'at' : M.who ? 'dim' : ''}" style="flex-grow:${countOf(M.book, p)}" aria-label="${p[1]} ${countOf(M.book, p)} 笔"></button>`).join('')}</div><div class="names" aria-hidden="true">${busy.map((p) => `<span style="flex-grow:${countOf(M.book, p)}" class="${p[0] === M.who ? 'at' : ''}">${(countOf(M.book, p) / all) * W > 34 ? p[1] : ''}</span>`).join('')}</div>` : '<div class="band"><i class="void"></i></div><div class="names"></div>';
      const rows2 = list.map((p) => { const open = p[0] === M.who, n = countOf(M.book, p); return `<div class="row${open ? ' open' : ''}">${line({ title: p[1], note: ROLE[p[2]], amount: `${n} 笔`, heavy: all ? (n / all) * 90000 : 0, attrs: `data-put="who:${p[0]}" aria-expanded="${open}"` })}${open && p[2] !== 'owner'
        ? `<div class="more">${setRow('可以', options('role', 'role', [['edit', '记账'], ['view', '只看']], p[2], 'on-pad'))}${doing(pill(`kick:${p[0]}`, `把${p[1]}移出`, true))}</div>` : ''}</div>`; }).join('');
      const invite = M.asking ? block('邀请一个人', '', setRow('对方可以', options('mrole', 'mrole', [['edit', '记账'], ['view', '只看']], M.role, 'on-pad')) + (M.code ? `<div class="secret"><small>邀请码，只能用一次</small><code>${M.code}</code><button data-x="copy:邀请码">复制</button></div>` : '') + say('对方注册或登录后填上邀请码，就能看到这本账。你的账户余额不会给对方看。')) : '';
      return hero(bar('一起记的人'), who ? figure(who[1], lit(countOf(M.book, who)), `${ROLE[who[2]]}${all ? `，记了这本账的 ${Math.round((countOf(M.book, who) / all) * 100)}%` : ''}`) : figure(b.name, lit(list.length, '人'), list.length < 2 ? '现在只有你在记' : `一共记了 ${all} 笔`), pic, 'mem', options('mbook', 'mbook', shelf.map((x) => [x.id, x.name]), M.book, 'on-top', true))
        + `<div class="body">${two(block('谁在记', '', rows2), invite)}</div>${foot(M.asking ? aside('mask:0', '收起') : '', M.asking ? go('mcode', M.code ? '换一个邀请码' : '生成邀请码') : go('mask:1', '邀请一个人'))}`;
    }

    // ---------- 账号、登录、锁 ----------
    const me = { name: '小满', server: 'home', url: '' };
    const serverName = () => (me.server === 'home' ? '官方' : me.url || '自建');
    const devices = [{ id: 'pc', name: '这台电脑', w: 1.9, h: 62, used: '正在用', until: '1月24日' }, { id: 'ph', name: '手机', w: 0.95, h: 92, used: '昨天 21:40', until: '1月23日' }, { id: 'pad', name: '平板', w: 1.5, h: 78, used: '10月6日', off: true }];
    function person(v) {
      const C = v.s.acc, d = devices.find((x) => x.id === C.dev), here = d.id === 'pc';
      const pic = `<div class="shelf gear" data-drop="gear" data-style="lens">${devices.map((x) => `<button data-put="dev:${x.id}" class="${x.id === C.dev ? 'at' : x.off ? 'out' : ''}${x.w > 1 ? ' flat' : ''}" style="width:${Math.round(x.w * 52)}px;height:${x.h}%" aria-pressed="${x.id === C.dev}"><span>${x.name}</span></button>`).join('')}</div>`;
      const ask = C.ask === d.id;
      return hero(bar('账号'), figure(d.name, null, d.off ? '已经退出，不再同步' : `${d.used}，登录到${d.until}`), pic, 'gear', '') + `<div class="body">${two(
        block(d.name, '', d.off ? '<p class="none">重新登录后才会继续同步</p>' : ask ? say(here ? '没记完的内容仍留在这台设备上。' : '它不能再同步了，但已经存在上面的账没法远程删掉。') + doing(pill(here ? 'logout' : `kickdev:${d.id}`, here ? '退出登录' : '让它退出', true), pill('askdev:', '不退出')) : doing(pill(`askdev:${d.id}`, here ? '退出登录' : '让它退出'))),
        block('账号', '', `<div class="tiles">${cell('用户名', me.name, 'data-x="none"')}${cell('服务器', esc(serverName()), 'data-put="board:server"', v.s.board === 'server')}</div>${v.s.board === 'server' ? `<div class="board">${server(v)}</div>` : ''}`))}</div>`;
    }
    const server = (v) => setRow('用哪个', options('server', 'server', [['home', '官方'], ['own', '自建']], me.server, 'on-pad')) + (me.server === 'own' ? adder('url', '服务器地址', 'https://', 'checkurl', '检查') : '') + say('不同服务器的账号和账分开存，互不影响。');
    /** 登录页的图：这个月的线自己画出来。 */
    function sweep(v) {
      const W = wide(v), H = v.phone ? 150 : 120, ys = [0]; let t = 0;
      for (let d = 1; d <= dayOf(TODAY); d++) { t += sum(book.bills.filter((b) => b.kind === 'expense' && b.date === `${THIS}-${String(d).padStart(2, '0')}`)); ys.push(t); }
      const at = monotone(ys), N = (ys.length - 1) * 5; let p = '';
      for (let k = 0; k <= N; k++) p += `${k ? 'L' : 'M'}${((k / N) * (W - 6) + 3).toFixed(1)} ${(H - 12 - (at(k / 5) / (t || 1)) * (H - 30)).toFixed(1)}`;
      return `<div class="wave draw" style="height:${H}px"><svg viewBox="0 0 ${W} ${H}" aria-hidden="true"><path pathLength="1" d="${p}"/></svg></div>`;
    }
    const brand = (title) => `<img src="logo.png" alt=""><strong class="title">${title}</strong>`;
    function login(v) {
      const L = v.s.log, join = L.tab === 'join', user = v.f.user || '', pass = v.f.pass || '';
      const why = !/^[\w.-]{3,64}$/.test(user) ? '用户名用 3 到 64 位英文、数字、下划线、点或短横线' : pass.length < 12 ? '密码至少 12 个字符' : join && !(v.f.code || '').trim() ? '还差邀请码' : '';
      return hero(brand('流迹'), figure(join ? '开始记账' : '欢迎回来', null, '登录后，记的账会自动出现在你的其他设备上'), sweep(v), 'draw', options('ltab', 'ltab', [['in', '登录'], ['join', '用邀请码注册']], L.tab))
        + `<div class="body narrow"><div class="form-col">${join ? field('code', '邀请码', '找邀请你的人要') : ''}${field('user', '用户名')}${field('pass', '密码', '', L.see ? 'text' : 'password')}<div class="under"><span>${why}</span><button data-x="see">${L.see ? '藏起密码' : '看看密码'}</button></div>
          <div class="tiles">${cell('服务器', esc(serverName()), 'data-put="board:server"', v.s.board === 'server')}${cell('先不登录', '只写条备注', 'data-x="offnote"')}</div>${v.s.board === 'server' ? `<div class="board">${server(v)}</div>` : ''}</div></div>${foot(go('login', join ? '注册并登录' : '登录', why))}`;
    }
    const pin = { word: '' };
    function locked(v) {
      return hero(brand('流迹'), figure('锁上了', null, '输入这台设备的密码，接着记账'), sweep(v), 'draw', '') + `<div class="body narrow"><div class="form-col">${field('unlock', '密码', '', 'password')}<div class="under"><span>${v.s.wrong ? '密码不对，再试一次' : '忘了密码，要请维护者帮忙'}</span></div></div></div>${foot(go('unlock', '打开', !v.f.unlock))}`;
    }

    // ---------- 「我的」里就地展开的几块 ----------
    const drafts = [{ id: 1, note: '周末聚餐，等阿宁算账', when: '昨天' }];
    const KINDS = ['日常', '旅行', '装修', '婚礼', '人情', '出差', '生意', '车辆'];
    const boards = {
      cats(v) {
        const uses = {};
        book.bills.forEach((b) => { if (b.cat) uses[b.cat] = (uses[b.cat] || 0) + 1; });
        return ['expense', 'income'].map((k) => `<div class="kind"><h3>${k === 'expense' ? '支出' : '收入'}</h3>${categories.filter((c) => c.kind === k).sort((a, b) => (uses[b.id] || 0) - (uses[a.id] || 0)).map((c) => {
          const open = v.s.kat === c.id;
          return `<button class="kat" data-put="kat:${c.id}" aria-expanded="${open}"><b style="font-weight:${400 + Math.min(300, (uses[c.id] || 0) * 8)}">${esc(c.name)}</b><span>${open ? '' : esc(c.subs.join('　'))}</span><em>${uses[c.id] || 0} 笔</em></button>${open ? `<div class="kat-edit">${c.subs.length ? `<div class="chips">${c.subs.map((x) => `<button data-x="offsub:${c.id}:${esc(x)}" aria-label="去掉${esc(x)}">${esc(x)}　×</button>`).join('')}</div>` : ''}${k === 'expense' ? adder('sub', '加个小类', '例如：水果', `addsub:${c.id}`) : ''}${adder('rename', '改名', c.name, `rename:${c.id}`, '改好')}</div>` : ''}`;
        }).join('')}${adder('new-' + k, k === 'expense' ? '加个支出分类' : '加个收入分类', '', `addcat:${k}`)}</div>`).join('');
      },
      tags() {
        const n = {};
        book.bills.forEach((b) => (b.tags || []).forEach((t) => { n[t] = (n[t] || 0) + 1; }));
        return `<div class="chips">${tags.slice().sort((a, b) => (n[b] || 0) - (n[a] || 0)).map((t) => `<button data-look="#${esc(t)}">${esc(t)} <b>${n[t] || 0}</b></button>`).join('')}</div>${adder('tag', '加个标签', '', 'addtag')}`;
      },
      from: () => `${say('发工资那天开始算，更容易看出这个月还剩多少。')}<div class="dates">${Array.from({ length: 31 }, (_, i) => `<button data-x="from:${i + 1}" aria-pressed="${(plan.from || 1) === i + 1}">${i + 1}</button>`).join('')}</div>`,
      drafts: () => (drafts.length ? drafts.map((d) => `<div class="note-row"><p>${esc(d.note)}<small>${d.when}写的</small></p><button data-x="goon:${d.id}">记成账</button><button class="bad" data-x="offdraft:${d.id}">删掉</button></div>`).join('') : say('都记完了')) + adder('memo', '先写一句，以后再记', '例如：午餐，晚点补金额', 'adddraft'),
      fresh: (v) => `<div class="chips pickers">${KINDS.map((k) => `<button data-x="bkind:${k}" aria-pressed="${(v.s.bkind || '日常') === k}">${k}</button>`).join('')}</div>${say('按用途备好分类，以后都能改。')}${adder('book', '给新账本起个名字', v.s.bkind || '日常', 'addbook', '建好')}`,
      pin: (v) => (pin.word ? doing(pill('lock', '现在就锁上')) + adder('pinoff', '不要密码了，先输一次', '', 'pinoff', '关掉').replace('type="text"', 'type="password"')
        : field('pin1', '密码', '至少 8 个字符', 'password') + field('pin2', '再输一次', '', 'password') + doing(pill('pinon', '打开保护')) + say(v.s.wrong || '每次打开或切回来都要输。只挡住屏幕，不会加密账单。')),
      about: () => say('每次同步后会自动看有没有新版本。更新前会先存好你没写完的内容。') + doing(pill('update', '检查更新')),
    };

    // ---------- 资产里的两块表单 ----------
    const newAccount = (v) => `<div class="board">${field('aname', '叫什么', '例如：余额宝')}${field('aleft', v.s.owe ? '现在欠多少' : '现在有多少', '0', 'text', 'inputmode="decimal"')}${flip('是要还的钱，比如信用卡', 'owe', !!v.s.owe)}${doing(pill('addacct', '加好'), pill('board:', '取消'))}</div>`;
    const fixLeft = (one) => `<div class="board">${adder('left', `${one.owe ? '实际欠' : '实际有'}多少`, '0', `fix:${one.id}`, '改好')}${say('从今天起按新的数算，以前的账不变，也不算成花销。')}</div>`;

    // ---------- 动作 ----------
    const val = (v, k) => (v.f[k] || '').trim();
    const clear = (v, ...k) => k.forEach((x) => { delete v.f[x]; });
    const cents = (t) => Math.round(parseFloat(String(t).replace(/,/g, '')) * 100);

    /** 选项和图上的格子。返回真表示已经处理。 */
    function put(v, k, x) {
      const s = v.s, I = s.imp, E = s.exp, A = s.ai, M = s.mem;
      const does = {
        istep() { I.step = x; I.cat = null; I.open = null; }, ibook() { I.book = x; }, icat() { I.cat = v.tapped && I.cat === x ? null : x; }, ishow() { I.show = x; },
        equick() { const m = shift(THIS, -1); [E.a, E.b] = { all: [null, null], now: [THIS + '-01', null], last: [m + '-01', minus(THIS + '-01', 1)] }[x]; }, efmt() { E.fmt = x; }, eorder() { E.order = x; },
        net() { mode(x); }, perm() { A.can = turn(A.can, x); }, aiset() { A.can = [...SETS[x]]; clear(v, 'aipass'); }, aiterm() { A.term = x; },
        mbook() { M.book = x; M.who = null; M.asking = false; M.code = ''; }, who() { M.who = v.tapped && M.who === x ? null : x; }, role() { people[M.book].find((p) => p[0] === M.who)[2] = x; }, mrole() { M.role = x; M.code = ''; },
        dev() { s.acc.dev = x; s.acc.ask = null; }, server() { me.server = x; }, ltab() { s.log.tab = x; }, kat() { s.kat = s.kat === x ? null : x; clear(v, 'sub', 'rename'); },
      };
      if (!does[k]) return false;
      does[k]();
      if (['istep', 'mbook'].includes(k)) v.$('.sub').scrollTop = 0;
      v.render();
      return true;
    }
    function toggle(v, key) {
      if (key === 'owe') { v.s.owe = !v.s.owe; v.render(); return true; }
      const [k, x] = key.split(':');
      if (k === 'e') v.s.exp[x] = !v.s.exp[x];
      else if (k === 'a') { const l = v.s.ai.books; v.s.ai.books = l.includes(x) ? l.filter((y) => y !== x) : [...l, x]; } else return false;
      v.render();
      return true;
    }

    function act(v, code) {
      const [k, a, b] = code.split(':'), s = v.s, I = s.imp, A = s.ai, M = s.mem, top = () => { v.$('.sub').scrollTop = 0; };
      const does = {
        none() { v.toast('用户名定了就不能改'); return true; },
        // 导入
        files() { I.files = !I.files; top(); }, again() { I.step = 'pick'; I.files = true; top(); },
        ifile() { I.files = false; I.step = 'read'; top(); tick(v, rows().length, () => { I.step = a === 'good' ? 'match' : 'bad'; }); },
        imap() { I.map[a] = b; I.user[a] = true; I.cat = null; }, iask() { I.cat = a; top(); }, icheck() { I.step = 'check'; I.cat = null; top(); },
        irun() { I.step = 'run'; top(); tick(v, file.length, () => land(v)); },
        iopen() { I.open = +a || null; }, isee() { v.month = a; v.filter = null; v.goto('流水'); return true; },
        iundo() {
          const m = imports.find((x) => x.id === +a);
          book.bills = book.bills.filter((x) => !m.ids.has(x.id));
          m.cats.forEach((c) => { if (!book.bills.some((x) => x.cat === c.id)) categories.splice(categories.indexOf(c), 1); });
          m.undone = true; I.open = null; I.step = 'pick';
          book.views.forEach((q) => { if (q.month < first().slice(0, 7)) q.month = THIS; if (q.filter && q.filter.startsWith('im-')) q.filter = null; q.s.cat = null; });
          v.toast('撤销了，账本回到导入之前'); book.changed(); return true;
        },
        // 导出、同步
        esave() { v.toast('草稿里不会真的存文件'); }, write() { v.write(); return true; }, syncnow() { v.toast('已经是最新的'); }, restore() { v.toast('这台设备和服务器一样，不用恢复'); },
        keep() {
          const c = clash(), old = { ...c };
          if (a === 'theirs') book.put({ ...c, amount: 3200 });
          net.mode = 'ok'; book.changed(); v.toast(a === 'mine' ? '留下了这台设备上的' : '换成了手机上的', () => { book.put(old); net.mode = 'both'; book.changed(); }); return true;
        },
        copy() { v.toast(`复制了${a}`); },
        // AI
        ainew() { A.step = 'new'; A.can = [...SETS.daily]; A.books = ['home']; A.term = '90'; v.f.ainame = 'AI 助手'; clear(v, 'aipass'); top(); }, aiback() { A.step = 'list'; top(); },
        aimake() { const end = Math.random().toString(36).slice(2, 6); A.secret = `ft_${Math.random().toString(36).slice(2, 14)}${end}`; const u = minus(TODAY, -A.term); keys.unshift({ id: Date.now(), name: val(v, 'ainame') || 'AI 助手', can: A.can, until: `${A.term === '365' ? '明年' : ''}${+u.slice(5, 7)}月${dayOf(u)}日`, used: '', end, on: true }); A.key = keys[0].id; A.step = 'made'; clear(v, 'aipass'); top(); },
        aidone() { A.step = 'list'; A.secret = ''; top(); }, aiopen() { A.open = A.open === +a ? null : +a; A.key = +a; },
        aistop() { const q = keys.find((x) => x.id === +a); q.on = false; A.open = null; v.toast('停用了，AI 不能再用它'); },
        aiundo() { const l = log.find((x) => x.id === +a); l.undone = true; if (l.kept) l.kept.forEach((x) => book.drop(x.id)); v.toast('撤销了 AI 的这次改动'); book.changed(); return true; },
        // 成员
        mask() { M.asking = a === '1'; M.code = ''; M.who = null; }, mcode() { M.code = Array.from({ length: 8 }, (_, i) => (i === 4 ? '-' : '') + 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'[Math.floor(Math.random() * 31)]).join(''); },
        kick() { const l = people[M.book], i = l.findIndex((p) => p[0] === a), [gone] = l.splice(i, 1); M.who = null; v.toast(`${gone[1]}看不到这本账了`, () => { l.splice(i, 0, gone); book.changed(); }); },
        // 账号
        askdev() { s.acc.ask = a || null; }, kickdev() { const d = devices.find((x) => x.id === a); d.off = true; s.acc.ask = null; v.toast(`${d.name}已经退出`); },
        logout() { s.acc.ask = null; v.goto('登录'); return true; }, see() { s.log.see = !s.log.see; }, login() { v.goto('流水'); v.toast('登录好了，账都在'); return true; },
        offnote() { s.me = 'book'; v.goto('我的'); s.board = 'drafts'; }, checkurl() { const u = val(v, 'url'); if (/^https:\/\/[^\s/]+\.[^\s]+$/.test(u)) { me.url = u.replace(/^https:\/\//, ''); v.toast('连得上，已经换过去'); } else v.toast('地址要以 https:// 开头'); },
        pinon() { const p = v.f.pin1 || ''; s.wrong = p.length < 8 ? '密码至少 8 个字符' : p !== v.f.pin2 ? '两次输的不一样' : ''; if (!s.wrong) { pin.word = p; clear(v, 'pin1', 'pin2'); v.toast('打开了，下次要输密码'); } },
        pinoff() { if (v.f.pinoff === pin.word) { pin.word = ''; v.toast('不再要密码'); } else v.toast('密码不对'); clear(v, 'pinoff'); },
        lock() { s.wrong = ''; clear(v, 'unlock'); v.goto('锁'); return true; }, unlock() { if (v.f.unlock === pin.word) { clear(v, 'unlock'); s.wrong = ''; v.goto('流水'); return true; } s.wrong = 1; clear(v, 'unlock'); },
        // 我的
        from() { const was = plan.from || 1; plan.from = +a; s.board = null; v.toast(`每月从 ${a} 日算起`, () => { plan.from = was; book.changed(); }); }, update() { v.toast('已经是最新版本'); },
        goon() { const d = drafts.find((x) => x.id === +a); start(v, 'expense', { note: d.note }); v.$('.note').value = d.note; drafts.splice(drafts.indexOf(d), 1); return true; },
        offdraft() { const i = drafts.findIndex((x) => x.id === +a), [d] = drafts.splice(i, 1); v.toast('删掉了', () => { drafts.splice(i, 0, d); book.changed(); }); },
        adddraft() { if (val(v, 'memo')) drafts.unshift({ id: Date.now(), note: val(v, 'memo'), when: '刚刚' }); clear(v, 'memo'); },
        bkind() { s.bkind = a; },
        addbook() { const name = val(v, 'book') || s.bkind || '日常', id = 'b' + Date.now(); shelf.push({ id, name, n: 0, days: 0, from: '今天' }); s.book = id; s.board = null; clear(v, 'book'); v.toast(`建好了“${esc(name)}”`); },
        addcat() { const name = val(v, 'new-' + a); if (name && !categories.some((c) => c.kind === a && c.name === name)) { categories.push({ id: 'c' + Date.now(), name, kind: a, subs: [] }); v.toast(`加好了“${esc(name)}”`); } else if (name) v.toast('已经有这个分类了'); clear(v, 'new-' + a); },
        addsub() { const c = cat(a), name = val(v, 'sub'); if (name && !c.subs.includes(name)) c.subs.push(name); clear(v, 'sub'); },
        offsub() { const c = cat(a), i = c.subs.indexOf(b); c.subs.splice(i, 1); v.toast(`去掉了“${esc(b)}”`, () => { c.subs.splice(i, 0, b); book.changed(); }); },
        rename() { const name = val(v, 'rename'); if (name) { cat(a).name = name; s.kat = null; v.toast('改好了'); } clear(v, 'rename'); },
        addtag() { const name = val(v, 'tag').replace(/^#/, ''); if (name && !tags.includes(name)) tags.push(name); clear(v, 'tag'); },
        // 资产
        board() { s.board = a || null; },
        addacct() {
          const name = val(v, 'aname'), n = cents(val(v, 'aleft') || 0);
          if (!name || !(n >= 0)) return v.toast(name ? '金额只写数字就好' : '先起个名字');
          const id = 'w' + Date.now(); accounts.push({ id, name, words: [name], left: 0, ...(s.owe ? { owe: true, due: '下个月' } : {}) });
          book.adjust.push({ date: TODAY, account: id, amount: s.owe ? -n : n }); s.board = null; s.owe = false; clear(v, 'aname', 'aleft'); v.toast(`加好了“${esc(name)}”`);
        },
        fix() {
          const one = account(a), n = cents(val(v, 'left')); if (!(n >= 0)) return v.toast('金额只写数字就好');
          const by = (one.owe ? -n : n) - kit.left(one), was = { date: TODAY, account: a, amount: by }; book.adjust.push(was); s.board = null; clear(v, 'left');
          v.toast('余额改好了', () => { book.adjust.splice(book.adjust.indexOf(was), 1); book.changed(); });
        },
      };
      if (!does[k]) return;
      if (does[k]() !== true) book.changed();
    }

    function init(v) {
      v.f = { user: 'xiaoman', pass: 'draft-password' };
      Object.assign(v.s, {
        imp: { step: 'pick', map: { ...GUESS }, user: {}, book: 'home', show: 'all', n: 0 }, exp: { fmt: 'xlsx', order: 'old', wallet: true, conf: true, img: false },
        ai: { step: 'list', can: [], books: ['home'], term: '90' }, mem: { book: 'home', role: 'edit' }, acc: { dev: 'pc' }, log: { tab: 'in' }, kat: null,
      });
    }
    function enter(v) {
      const s = v.s;
      if (['done', 'bad'].includes(s.imp.step)) Object.assign(s.imp, { step: 'pick', map: { ...GUESS }, user: {}, cat: null });
      s.imp.open = null; s.imp.files = false; s.ai.step = 'list'; s.ai.open = null; s.mem.asking = false; s.mem.code = ''; s.mem.who = null; s.acc.ask = null; s.kat = null;
      if (v.page === '成员') s.mem.book = s.book;
    }

    return {
      make: { 导入: importing, 导出: exporting, 同步: syncing, 连接AI: ai, 成员: members, 账号: person, 登录: login, 锁: locked },
      boards, newAccount, fixLeft, put, toggle, act, init, enter, range, first, word, stems, serverName, withWho,
      solo: (p) => SOLO.includes(p), shut: (p) => SHUT.includes(p),
      facts: () => ({ drafts: drafts.length, keys: keys.filter((k) => k.on).length, devices: devices.filter((d) => !d.off).length, pin: !!pin.word, me: me.name }),
    };
  };
})();
