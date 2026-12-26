/* 记一笔。手机和电脑是同一张表：金额、分类、备注、记到、谁付的、日期、账户、标签、图片、更多。
   每一格都写着名字，点哪格改哪格，没有要背的写法。
   选择板在手机上占键盘的位置，在电脑上挂在表下面。 */
(function () {
  'use strict';
  const { TODAY, books, folks, catsOf, accounts, tags: known, currencies, lens, bookOf, isFolk, nameOf, can, keeper, coinName, face } = window.FT;
  const MAX_IMAGES = 20;
  /** 键盘正在填哪个数，对应草稿里的哪段原文。 */
  const FIELD = { amount: 'expr', off: 'offExpr', fee: 'feeExpr', rate: 'rate' };
  const SWAP = '<svg viewBox="0 0 24 24"><path d="M4 9h15l-4-4M20 15H5l4 4"/></svg>';

  window.FT.entry = ({ book, money, esc, cat, account, dayOf, weekday, minus, digits, head, ICON, THIS }) => {
    const yuan = (c) => String(c / 100);
    const comma = (s) => s.replace(/^\d+/, (m) => m.replace(/\B(?=(\d{3})+$)/g, ','));
    const coin = (id) => currencies.find((c) => c.id === id).name;
    const clean = (s) => s.split('\n').map((l) => l.trimEnd()).join('\n').trim();
    const chip = (attr, v, text, on) => `<button data-${attr}="${esc(v)}" aria-pressed="${!!on}">${text}</button>`;
    const other = (id) => accounts.find((a) => a.id !== id).id;
    const names = (list) => list.map(esc).join('、');
    /** 能往里记账的账本。归档的不行。 */
    const open4 = () => books.filter((b) => !b.archived);
    let last = 'home'; // 上次记到哪本
    const landing = () => { const one = lens.one; return one && !one.archived ? one.id : open4().some((b) => b.id === last) ? last : 'home'; };
    /** 这本账里可以选谁付的：一起记的人，加上我建的人物。已经标成“这是阿宁”的，就不重复列。 */
    const payers = (id) => { const k = bookOf(id); return ['me', ...k.people.filter((p) => p !== 'me'), ...folks.filter((f) => !f.whose && !f.shut && !k.people.includes(f.is)).map((f) => f.id)]; };
    const debt = (id) => `欠${nameOf(id)}`;

    /** 只认加减的算式，返回分。 */
    function calc(expr) {
      const parts = String(expr).replace(/−/g, '-').match(/[+-]?\d*\.?\d+/g);
      return parts ? Math.max(0, Math.round(parts.reduce((s, p) => s + Number(p), 0) * 100)) : 0;
    }

    /** 新草稿，或者把一笔旧账摊开来改。 */
    function unfold(bill) {
      const d = {
        id: 0, book: landing(), payer: 'me', by: 'me', kind: 'expense', note: '', cat: null, sub: null, amount: 0, account: 'wechat', to: 'cash', date: TODAY, time: null,
        off: 0, fee: 0, cur: 'CNY', rate: '', noStats: false, noBudget: false, ...bill,
      };
      d.tags = [...(d.tags || [])]; d.images = [...(d.images || [])];
      d.expr = bill ? d.orig || yuan(d.amount) : '';
      d.offExpr = d.off ? yuan(d.off) : ''; d.feeExpr = d.fee ? yuan(d.fee) : '';
      if (!d.account) d.account = 'wechat';
      return Object.assign(d, { target: 'amount', panel: null, picked: { cat: !!bill }, editing: !!bill, lock: !!bill && can(bill) === 'note' });
    }

    /** 收拾成账本里的一笔：没填的格子不留。 */
    function fold(d, id) {
      const b = { id, book: d.book, payer: d.kind === 'transfer' ? 'me' : d.payer, by: d.by, date: d.date, kind: d.kind, cat: null, note: d.note, amount: d.amount, account: d.kind === 'transfer' || d.payer === 'me' ? d.account : null };
      if (d.taken || (d.payer === 'me' && d.by !== 'me')) b.taken = true; // 自己改过，就算接手了
      if (d.lock) b.account = null;
      if (d.kind === 'transfer') { b.to = d.to; if (d.fee) b.fee = d.fee; } else {
        b.cat = d.cat;
        if (d.sub) b.sub = d.sub;
        if (d.cur !== 'CNY') Object.assign(b, { cur: d.cur, orig: d.expr, rate: d.rate });
        if (d.noStats) b.noStats = true;
        if (d.kind === 'expense' && d.off) b.off = d.off;
        if (d.kind === 'expense' && d.noBudget) b.noBudget = true;
      }
      if (d.time) b.time = d.time;
      if (d.tags.length) b.tags = d.tags;
      if (d.images.length) b.images = d.images;
      return b;
    }

    const flags = (d) => [d.kind !== 'transfer' && d.noStats && '不计入收支', d.kind === 'expense' && d.noBudget && '不计入预算'].filter(Boolean);
    const dayWord = (iso) => {
      const near = ['今天', '昨天', '前天'].find((_, i) => iso === minus(TODAY, i));
      return near || (iso.startsWith(THIS) ? `${dayOf(iso)}日 ${weekday(iso)}` : `${+iso.slice(5, 7)}月${dayOf(iso)}日`);
    };
    const thumbs = (list, edit) => list.map((m, i) => `<figure><img src="${m.url}" alt="${esc(m.name)}">${edit ? `<button data-noimage="${i}" aria-label="去掉这张">×</button>` : ''}</figure>`).join('');

    /** 常用的标签排前面，刚加的新标签也算。 */
    function tagsFor(d) {
      const n = {};
      book.bills.forEach((b) => (b.tags || []).forEach((t) => { n[t] = (n[t] || 0) + 1; }));
      return [...new Set([...known, ...d.tags])].sort((a, b) => (n[b] || 0) - (n[a] || 0));
    }

    // ---------- 选择板 ----------
    const boards = {
      date(d) {
        const spent = {};
        book.of(d.book).forEach((b) => { if (b.kind === 'expense') spent[b.date] = (spent[b.date] || 0) + b.amount; });
        const first = book.all.reduce((x, b) => (b.date < x ? b.date : x), TODAY).slice(0, 8) + '01';
        const dow = (iso) => (new Date(iso + 'T00:00:00Z').getUTCDay() + 6) % 7;
        let cells = '<i></i>'.repeat(dow(first));
        for (let day = first; day <= minus(TODAY, dow(TODAY) - 6); day = minus(day, -1)) {
          const n = dayOf(day);
          cells += `<button data-date="${day}" aria-pressed="${day === d.date}"${day > TODAY ? ' disabled' : ''}${n === 1 ? ' class="first"' : ''} style="font-weight:${digits(spent[day] || 0)}" aria-label="${+day.slice(5, 7)}月${n}日">${n === 1 ? +day.slice(5, 7) + '月' : n}</button>`;
        }
        return {
          title: ['今天', '昨天', '前天'].map((w, i) => chip('date', minus(TODAY, i), w, d.date === minus(TODAY, i))).join(''),
          top: '<div class="week"><i>一</i><i>二</i><i>三</i><i>四</i><i>五</i><i>六</i><i>日</i></div>', body: `<div class="days">${cells}</div>`,
        };
      },
      book(d) {
        return { title: '记到哪本账', body: `<div class="purses">${open4().map((b) => `<button data-book="${b.id}" aria-pressed="${d.book === b.id}"><span>${esc(b.name)}</span><b>${b.people.length > 1 ? `和${b.people.slice(1).map(nameOf).join('、')}一起` : b.cur !== 'CNY' ? coinName(b.cur) : '只有我'}</b></button>`).join('')}</div>` };
      },
      payer(d) {
        const k = bookOf(d.book), what = (id) => (id === 'me' ? '用我的账户' : isFolk(id) ? '我建的人物' : k.yes[id] ? '一起记的人' : '还没同意替记');
        return { title: d.kind === 'income' ? '谁收的' : '谁付的', body: `<div class="purses with-face">${payers(d.book).map((id) => `<button data-payer="${id}" aria-pressed="${d.payer === id}">${face(id, 30)}<span>${esc(nameOf(id))}</span><b>${what(id)}</b></button>`).join('')}${k.people.length > 1 ? `<button data-payer="" aria-pressed="${!d.payer}"><i class="face blank" style="--s:30px"></i><span>先不写</span><b>想起来再补</b></button>` : ''}</div>
          <div class="newtag"><input data-input="folk" placeholder="没有这个人？写个名字，比如外婆" aria-label="新的人物" maxlength="12" autocomplete="off"><button data-do="addfolk">加上</button></div>` };
      },
      account(d, _, side = 'account') {
        const title = side === 'to' ? '转到哪个账户' : { expense: '从哪个账户付', income: '存到哪个账户', transfer: '从哪个账户转' }[d.kind];
        return { title, body: `<div class="purses">${accounts.map((a) => `<button data-${side}="${a.id}" aria-pressed="${d[side] === a.id}"><span>${a.name}</span><b>${book.left(a) < 0 ? '欠 ' : ''}${money(Math.abs(book.left(a)))}</b></button>`).join('')}</div>` };
      },
      to(d) { return boards.account(d, 0, 'to'); },
      tags(d) {
        return { title: '可以选几个', body: `<div class="line-up">${tagsFor(d).map((t) => chip('tag', t, esc(t), d.tags.includes(t))).join('')}</div>
          <div class="newtag"><input data-input="tag" placeholder="没有想要的？写个新标签" aria-label="新标签" maxlength="20" autocomplete="off"><button data-do="addtag">加上</button></div>` };
      },
      images(d) {
        return { title: d.images.length ? `已加 ${d.images.length} 张` : '小票、实物都可以', body: `<div class="shots">${thumbs(d.images, true)}${d.images.length < MAX_IMAGES ? `<button data-do="shoot">${ICON.add}<span>拍照或选图片</span></button>` : ''}</div>` };
      },
      more(d, phone) {
        const number = (k, name, hint) => (phone ? `<button data-num="${k}"><span>${name}</span><b>${esc(d[FIELD[k]]) || hint}</b></button>`
          : `<label><span>${name}</span><input data-input="${k}" inputmode="decimal" placeholder="${hint}" value="${esc(d[FIELD[k]])}" autocomplete="off"></label>`);
        const flip = (k, name) => `<button data-flag="${k}" role="switch" aria-checked="${d[k]}"><span>${name}</span><i class="flip"></i></button>`;
        const rows = [`<label><span>时间</span><input type="time" data-input="time" value="${d.time || ''}"></label>`];
        if (d.kind === 'expense') rows.unshift(number('off', '优惠', '没有'));
        if (d.kind === 'transfer') rows.unshift(number('fee', '手续费', '没有'));
        else {
          if (bookOf(d.book).cur === 'CNY') rows.push(`<div class="coins"><span>币种</span>${currencies.map((c) => chip('cur', c.id, c.name, c.id === d.cur)).join('')}</div>`);
          if (d.cur !== 'CNY') rows.push(number('rate', `1 ${coin(d.cur)}合多少元`, '填汇率'));
          rows.push(flip('noStats', '不计入收支'));
          if (d.kind === 'expense') rows.push(flip('noBudget', '不计入预算'));
        }
        return { title: '不常用的都在这里', body: `<div class="rows">${rows.join('')}</div>` };
      },
    };

    // ---------- 记一笔的动作，并入 View ----------
    const methods = {
      /** bill：改一笔旧账；kept：接着写刚才放下的那笔。 */
      write(bill, kept) {
        const d = this.draft = kept || unfold(bill);
        this.filter = null; this.day = null; this.open = null; this.picking = false; this.page = '流水';
        this.trace.setMark(null);
        this.month = d.date.slice(0, 7);
        this.$('.note').value = d.note;
        this.root.classList.remove('small');
        this.list.scrollTop = 0;
        this.settle();
        this.$('.form').scrollTop = 0;
        if (!this.phone) setTimeout(() => { const a = this.$('.amount'); a.focus({ preventScroll: true }); a.select(); }, 30);
      },

      typed(value) {
        const d = this.draft;
        if (!d) return;
        d.note = clean(value);
        if (this.phone) d.panel = null;
        this.settle();
      },

      press(key) {
        const d = this.draft, f = FIELD[d.target];
        d.panel = null;
        if (d.lock) { this.settle(); return this.shake('.text'); }
        let e = d[f];
        const last = e.split(/[+−]/).pop(), after = last.split('.')[1];
        const places = d.target === 'rate' ? 4 : d.cur === 'JPY' || bookOf(d.book).cur === 'JPY' ? 0 : 2;
        if (key === 'back') e = e.slice(0, -1);
        else if (key === '+' || key === '−') { if (e && d.target !== 'rate') e = /[+−]$/.test(e) ? e.slice(0, -1) + key : e + key; }
        else if (key === '.') { if (places && after == null) e += last ? '.' : '0.'; }
        else if ((after == null || after.length < places) && last.replace('.', '').length < 9) e = last === '0' ? e.slice(0, -1) + key : e + key;
        d[f] = e;
        this.settle();
      },

      settle() {
        const d = this.draft, n = calc(d.expr);
        d.amount = d.cur === 'CNY' ? n : Math.round(n * (Number(d.rate) || 0));
        d.off = calc(d.offExpr); d.fee = d.kind === 'transfer' ? calc(d.feeExpr) : 0;
        if (d.kind !== 'transfer' && !d.picked.cat) {
          const like = book.like(head(d), d.amount, d.kind, d.book);
          d.cat = like ? like.cat : null; d.sub = (like && like.sub) || null;
        }
        this.render();
      },

      /** 还空着时是常记的账，点一下整笔填好；选了分类就是它的小类。 */
      hints() {
        const d = this.draft;
        if (d.kind === 'transfer') return '';
        if (d.cat) return cat(d.cat).subs.map((s) => chip('sub', s, s, s === d.sub)).join('');
        if (d.kind !== 'expense' || d.note || d.expr) return '';
        return '<span>常记</span>' + book.usual(book.of(d.book)).slice(0, 6).map((u) => `<button data-usual="${esc(u.note)}">${esc(u.note)} <b>${yuan(u.amount)}</b></button>`).join('');
      },

      /** 只更新变了的地方，正在打字的输入框不重建。 */
      sheet() {
        const d = this.draft, moving = d.kind === 'transfer', open = (name) => `data-panel="${name}" aria-expanded="${d.panel === name}"`;
        this.root.querySelectorAll('.kinds [data-kind]').forEach((b) => b.setAttribute('aria-pressed', b.dataset.kind === d.kind));
        this.amounts();

        const grid = this.$('.grid');
        const purse = (name, word) => `<button ${open(name)}><small>${word}</small><span>${account(d[name]).name}</span></button>`;
        grid.classList.toggle('wide', moving);
        grid.innerHTML = moving ? `${purse('account', '从')}<button data-do="swap" class="swap" aria-label="对调">${SWAP}</button>${purse('to', '到')}`
          : catsOf(d.book, d.kind).map((c) => chip('pick', c.id, c.name, c.id === d.cat)).join('');
        const strip = this.$('.strip'), row = this.hints();
        if (strip.innerHTML !== row) {
          strip.innerHTML = row;
          const on = strip.querySelector('[aria-pressed=true]');
          strip.scrollLeft = on ? on.offsetLeft + on.offsetWidth + 18 - strip.offsetLeft - strip.clientWidth : 0; // 选中的小类别藏在屏幕外
        }

        const cell = (name, label, value, empty) => `<button ${open(name)}><small>${label}</small><span${value ? '' : ' class="empty"'}>${value || empty}</span></button>`;
        const rest = [d.kind === 'expense' && d.off && `优惠 ${yuan(d.off)}`, d.fee && `手续费 ${yuan(d.fee)}`, d.cur !== 'CNY' && coin(d.cur), d.time, ...flags(d)].filter(Boolean);
        const cells = this.$('.cells');
        const many = open4().length > 1, k = bookOf(d.book), whose = !moving && payers(d.book).length > 1, self = d.payer === 'me', off = (html, no) => (no ? html.replace('<button ', '<button disabled ') : html);
        cells.classList.toggle('four', moving && !many);
        cells.classList.toggle('many', many);
        cells.innerHTML = (many ? off(cell('book', '记到', esc(k.name)), d.editing) : '') + off(cell('date', '日期', dayWord(d.date)), d.lock)
          + (moving ? '' : isFolk(d.payer) && d.kind === 'expense' && !d.lock ? '<button data-do="owe"><small>账户</small><span class="ask-owe">以后要还？</span></button>'
            : off(cell('account', '账户', self ? account(d.account).name : '', !d.payer || isFolk(d.payer) ? '不用填' : `${nameOf(d.payer)}自己补`), !self || d.lock))
          + (whose ? this.whose(k) : '')
          + cell('tags', '标签', names(d.tags), '选标签') + cell('images', '图片', d.images.length && `${d.images.length} 张`, '加图片')
          + off(cell('more', '更多', rest.length > 1 ? `已填 ${rest.length} 项` : rest[0], { expense: '优惠、币种', income: '时间、币种', transfer: '手续费' }[d.kind]), d.lock);

        const done = this.$(this.phone ? '.keys .done' : '.compose .go');
        done.textContent = this.phone ? (d.target === 'amount' ? '完成' : '好了') : d.editing ? '改好了' : '记下';
        this.$('.pad, .compose').classList.toggle('picking', !!d.panel);
        this.board();
        const note = this.$('.note'), line = parseFloat(getComputedStyle(note).lineHeight);
        note.style.height = line + 'px';
        note.style.height = Math.min(note.scrollHeight, line * 3) + 'px';
        this.wet();
      },

      /** 谁付的：最近常用的几个直接点，其余在“更多”里。 */
      whose(k) {
        const d = this.draft, all = payers(d.book), room = 3, few = all.slice(0, room);
        if (d.payer && !few.includes(d.payer)) few.splice(room - 1, 1, d.payer);
        const chips = few.map((id) => `<button data-payer="${id}" aria-pressed="${d.payer === id}"${d.lock ? ' disabled' : ''}>${esc(nameOf(id))}</button>`).join('');
        const more = `<button class="else" data-panel="payer" aria-expanded="${d.panel === 'payer'}"${d.lock ? ' disabled' : ''}>${d.payer ? '更多' : '先不写'}</button>`;
        return `<div class="payer"><small>${d.kind === 'income' ? '谁收的' : '谁付的'}</small><div class="who-chips">${chips}${more}</div></div>`;
      },

      /** 不是我付的，顶上那句话就说清会算到谁头上。 */
      toWhom() {
        const d = this.draft, k = bookOf(d.book), n = nameOf(d.payer), verb = d.kind === 'income' ? '收' : '付';
        if (d.lock) return `这笔归${nameOf(keeper(d))}管，你能改备注、分类和标签`;
        if (d.kind === 'transfer' || d.payer === 'me') return '';
        if (!d.payer) return `没写谁${verb}的，只算进大家一起花的`;
        if (isFolk(d.payer)) return k.people.length > 1 ? `${n}${verb}的，只算进大家一起花的` : d.noStats ? `${n}替你付的，不算你花的` : `${n}${verb}的，也算进你的花销`;
        return k.yes[d.payer] ? `${n}${verb}的，算到${n}名下` : `${n}${verb}的，${n}同意后才算到${n}名下`;
      },

      /** 换谁付的：不是我付的，就不动我的账户；自己的账本里别人替付，默认不算我花的。 */
      paidBy(id) {
        const d = this.draft, was = isFolk(d.payer) && bookOf(d.book).people.length < 2;
        d.payer = id || null;
        const gift = isFolk(d.payer) && bookOf(d.book).people.length < 2 && d.kind === 'expense';
        if (gift && !was) d.noStats = d.noBudget = true; else if (was && !gift) d.noStats = d.noBudget = false;
      },

      /** 要还的钱：付款人还是我，从“欠妈妈”这个账户出。 */
      owe() {
        const d = this.draft, id = d.payer, name = debt(id);
        let a = accounts.find((x) => x.name === name);
        if (!a) { a = { id: 'owe' + Date.now(), name, words: [name], left: 0, owe: true, due: '' }; accounts.push(a); }
        this.paidBy('me'); d.account = a.id; d.panel = null;
        this.settle();
        this.toast(`从“${esc(name)}”里出，还钱时再记一笔转账`);
      },

      addFolk() {
        const el = this.$('[data-input=folk]'), name = el.value.trim();
        if (!name) return el.focus();
        const had = folks.find((f) => !f.whose && f.name === name), p = had || { id: 'p:' + Date.now(), name };
        if (!had) folks.push(p);
        el.blur();
        this.paidBy(p.id); this.draft.panel = null;
        this.settle();
      },

      /** 换一本账：同名的分类留着，那本没有的清掉；那本里没有这个人，就回到我。 */
      moveTo(id) {
        const d = this.draft, lost = d.cat && !catsOf(id, d.kind).some((c) => c.id === d.cat) && cat(d.cat).name;
        d.book = id; last = id; d.panel = null; d.cur = 'CNY'; d.rate = '';
        if (lost) { d.cat = null; d.sub = null; d.picked.cat = false; this.toast(`${esc(bookOf(id).name)}里没有“${esc(lost)}”，要重新选分类`); }
        const who = payers(id).includes(d.payer) ? d.payer : 'me';
        d.noStats = d.noBudget = false; d.payer = 'me'; this.paidBy(who);
      },

      /** 大数字永远是键盘正在填的那个数，左边写着它是什么。 */
      amounts() {
        const d = this.draft, t = this.phone ? d.target : 'amount', raw = d[FIELD[t]], sums = /[+−-]/.test(raw), a = this.$('.amount'), what = this.$('.what');
        const chosen = d.kind === 'transfer' ? '转账' : d.cat ? cat(d.cat).name + (d.sub ? ` · ${d.sub}` : '') : '选个分类';
        what.textContent = t !== 'amount' ? { off: '优惠了多少', fee: '手续费多少', rate: `1 ${coin(d.cur)}合多少元` }[t] : this.phone ? chosen : '金额';
        what.classList.toggle('todo', t !== 'amount' || (this.phone && chosen === '选个分类'));
        if (this.phone) {
          a.textContent = raw ? (sums ? money(calc(raw)) : comma(raw)) : '0';
          a.style.fontWeight = d.kind === 'transfer' ? 500 : Math.max(500, digits(calc(raw)));
          a.classList.toggle('empty', !raw);
        } else if (a.value !== raw) a.value = raw;
        a.classList.toggle('locked', !!d.lock);
        if (!this.phone) a.readOnly = !!d.lock;
        const base = bookOf(d.book).cur;
        this.$('.aside').textContent = t !== 'amount' ? '' : base !== 'CNY' ? coinName(base) : d.cur !== 'CNY' ? `${coin(d.cur)}，${d.amount ? `合 ${money(d.amount)} 元` : d.rate ? '' : '还没填汇率'}`.replace(/，$/, '')
          : sums ? (this.phone ? raw : `= ${money(calc(raw))}`) : '';
      },

      board() {
        const d = this.draft, box = this.$('.panel'), made = d.panel && boards[d.panel](d, this.phone);
        box.hidden = !made;
        if (!made) { box.dataset.name = ''; box.innerHTML = ''; return; }
        const same = box.dataset.name === d.panel;
        if (same && box.contains(document.activeElement) && document.activeElement.matches('input')) return; // 正在里面打字，别重建
        const at = same ? box.querySelector('.body').scrollTop : 0;
        box.dataset.name = d.panel;
        box.innerHTML = `<header><div>${made.title}</div><button data-panel="${d.panel}">好了</button></header>${made.top || ''}<div class="body">${made.body}</div>`;
        const body = box.querySelector('.body'), on = d.panel === 'date' && body.querySelector('[aria-pressed=true]');
        body.scrollTop = same || !on ? at : on.offsetTop + on.offsetHeight * 1.5 - body.clientHeight / 2;
      },

      choose(s) {
        const d = this.draft;
        if (d.lock && (s.kind || s.date || s.account || s.flag || s.cur || s.num)) return this.shake('.text');
        if (s.book) this.moveTo(s.book);
        else if ('payer' in s) { this.paidBy(s.payer); d.panel = null; }
        else if (s.kind) { Object.assign(d, { kind: s.kind, cat: null, sub: null, picked: {}, target: 'amount', panel: null }); if (s.kind === 'transfer') d.cur = 'CNY'; this.paidBy(d.payer); }
        else if ('panel' in s) { d.panel = d.panel === s.panel ? null : s.panel; d.target = 'amount'; }
        else if (s.num) { d.target = s.num; d.panel = null; }
        else if (s.date) { d.date = s.date; this.month = s.date.slice(0, 7); d.panel = null; }
        else if (s.account || s.to) {
          const side = s.account ? 'account' : 'to', far = side === 'to' ? 'account' : 'to', id = s[side];
          if (d[far] === id) d[far] = d.kind === 'transfer' ? d[side] : other(id); // 选到对面那个，就两边对调
          d[side] = id; d.panel = null;
        } else if (s.tag) d.tags = d.tags.includes(s.tag) ? d.tags.filter((t) => t !== s.tag) : [...d.tags, s.tag];
        else if (s.cur) {
          d.cur = s.cur; d.rate = '';
          if (s.cur === 'JPY') d.expr = d.expr.replace(/\.\d*/g, '');
        } else if (s.flag) d[s.flag] = !d[s.flag];
        else if (s.noimage) d.images.splice(+s.noimage, 1);
        else if (s.sub) { d.sub = d.sub === s.sub ? null : s.sub; d.picked.cat = true; }
        else if (s.pick) { Object.assign(d, { cat: s.pick, sub: null }); d.picked.cat = true; }
        else if (s.usual) {
          const u = book.usual(book.of(d.book)).find((x) => x.note === s.usual);
          Object.assign(d, { note: u.note, expr: yuan(u.amount), cat: u.cat, sub: u.sub || null, account: u.account || d.account });
          d.picked.cat = true;
          this.$('.note').value = u.note;
        }
        this.settle();
      },

      fill(el) {
        const d = this.draft, k = el.dataset.input;
        if (!d || k === 'tag' || k === 'folk') return;
        if (k === 'time') d.time = el.value || null;
        else d[FIELD[k]] = el.value.replace(/[^\d.+−-]/g, '');
        this.settle();
      },

      /** 在输入框里按回车：金额直接记下，新标签加上，其余收起选择板。 */
      enter(el) {
        const k = el.dataset.input;
        if (k === 'tag') return this.addTag();
        if (k === 'folk') return this.addFolk();
        if (k === 'amount') return this.save(false);
        el.blur();
        this.back();
      },

      addTag() {
        const d = this.draft, el = this.$('[data-input=tag]'), name = el.value.replace(/^#/, '').trim();
        if (!name) return el.focus();
        if (!d.tags.includes(name)) d.tags = [...d.tags, name];
        el.blur();
        this.settle();
      },

      addImages(files) {
        const d = this.draft;
        if (!d) return;
        [...files].filter((f) => f.type.startsWith('image/')).slice(0, MAX_IMAGES - d.images.length)
          .forEach((f) => d.images.push({ name: f.name, url: URL.createObjectURL(f) }));
        this.settle();
      },

      swap() { const d = this.draft; [d.account, d.to] = [d.to, d.account]; d.panel = null; this.settle(); },

      shake(sel) { const el = this.$(sel); el.classList.remove('shake'); void el.offsetWidth; el.classList.add('shake'); },

      save(again) {
        const d = this.draft;
        if (!d) return;
        if (this.phone && d.target !== 'amount') { d.target = 'amount'; return this.settle(); }
        if (!(d.amount > 0)) {
          if (d.cur === 'CNY' || !calc(d.expr)) { if (!this.phone) this.$('.amount').focus(); return this.shake('.money'); }
          if (this.phone) { d.target = 'rate'; d.panel = null; } else d.panel = 'more'; // 外币没有汇率就算不出花了多少
          this.settle();
          return this.shake(this.phone ? '.money' : '.panel');
        }
        const old = d.editing ? book.all.find((b) => b.id === d.id) : null;
        const bill = fold(d, old ? d.id : book.next++);
        if (!old) last = d.book;
        lens.on.add(d.book); // 记到没勾上的账本，就把它也勾上，不然像是没记
        d.tags.forEach((t) => { if (!known.includes(t)) known.push(t); });
        book.put(bill);
        this.fresh = bill.id;
        this.draft = null;
        if (again) { this.write(); this.draft.book = d.book; this.draft.date = d.date; this.draft.tags = [...d.tags]; } else this.close();
        this.month = bill.date.slice(0, 7);
        book.changed();
        this.reveal(bill.id);
        if (!again) setTimeout(() => { if (!this.draft) this.reveal(bill.id, true); }, 300); // 顶部展开完，列表才是最终高度
        setTimeout(() => { this.fresh = null; }, 1300);
        this.toast(old ? '改好了' : '记下了', () => { if (old) book.put(old); else book.drop(bill.id); book.changed(); });
      },

      /** 退一步：先收选择板，再回到金额，最后才离开。 */
      back() {
        const d = this.draft;
        if (!d.panel && d.target === 'amount') return this.close();
        d.panel = null; d.target = 'amount';
        this.settle();
      },

      close() {
        const d = this.draft;
        this.draft = null;
        if (this.root.contains(document.activeElement)) document.activeElement.blur();
        this.render();
        if (d && !d.editing && (d.note || d.expr || d.tags.length || d.images.length)) {
          d.panel = null; d.target = 'amount';
          this.toast('这笔没记', () => this.write(null, d), '接着写');
        }
      },
    };

    /** 谁付的、谁记的。都是我、又是自己一个人的账本，就不写。 */
    const who = (b) => {
      const alone = bookOf(b.book).people.length < 2, verb = b.kind === 'income' ? '收' : '付';
      if (b.kind === 'transfer' || (alone && b.payer === 'me')) return '';
      const wait = b.payer && b.payer !== 'me' && !isFolk(b.payer) && b.by !== b.payer && !b.taken && !bookOf(b.book).yes[b.payer];
      return `${b.payer ? `${esc(nameOf(b.payer))}${verb}` : `没写谁${verb}的`}${b.by === b.payer ? '' : `，${esc(nameOf(b.by))}记`}${wait ? `，等${esc(nameOf(b.payer))}同意` : ''}`;
    };
    /** 点开一笔账，记过的都在这里。 */
    function detail(b) {
      const [, ...memo] = b.note.split('\n');
      const bits = [
        b.time, b.kind === 'transfer' ? `${account(b.account).name} → ${account(b.to).name}` : [b.cat && cat(b.cat).name, b.sub].filter(Boolean).join(' · '),
        b.kind !== 'transfer' && b.account && account(b.account).name, who(b), b.cur && `${b.cur} ${comma(b.orig)}，汇率 ${b.rate}`,
        b.off && `优惠 ${money(b.off)}`, b.fee && `手续费 ${money(b.fee)}`, b.tags && `标签 ${names(b.tags)}`, ...flags(b),
      ].filter(Boolean);
      return `${memo.length ? `<p class="memo">${memo.map(esc).join('<br>')}</p>` : ''}<p class="bits">${bits.map((x) => `<span>${x}</span>`).join('')}</p>${b.images ? `<div class="shots">${thumbs(b.images)}</div>` : ''}`;
    }

    const files = '<input class="files" type="file" accept="image/*" multiple hidden>';
    const sum = (amount) => `<div class="money"><span class="what"></span><small class="aside"></small>${amount}</div>`;
    const memo = '<label class="memo-cell"><small>备注</small><textarea class="note" rows="1" placeholder="买了什么、和谁一起，都可以写" maxlength="500" autocomplete="off"></textarea></label>';
    const pick = '<div class="grid" role="group" aria-label="分类"></div><div class="strip"></div>', cells = '<div class="cells"></div>';
    const pad = (keys) => `<section class="pad" aria-label="记一笔">${sum('<output class="amount" aria-label="金额"></output>')}<div class="form">${pick}${memo}${cells}</div>
        <div class="hand"><div class="keys">${keys}</div><div class="panel" hidden></div></div>${files}</section>`;
    const compose = (kinds) => `<section class="compose" aria-label="记一笔"><div class="lead-in"><div class="kinds">${kinds}</div><button data-do="cancel">取消</button><button data-do="again" title="记下这笔，接着记下一笔">再记</button><button class="go" data-do="save" title="Ctrl+回车也可以">记下</button></div>
          <div class="form">${sum('<input class="amount" data-input="amount" inputmode="decimal" placeholder="0" aria-label="金额" autocomplete="off" maxlength="24">')}${memo}${pick}${cells}</div></section><div class="panel" hidden></div>${files}`;

    return { methods, detail, pad, compose };
  };
})();
