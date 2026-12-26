/* 流迹示例 v4 · 外壳、流水与记一笔。统计在 stats.js，其他页面在 pages.js */
(function () {
  'use strict';
  const { TODAY, plan, prefs, categories, accounts, heft, Trace, Glass, Drop } = window.FT;

  // ---------- 小工具 ----------
  const WEEK = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const money = (c) => {
    if (prefs.hide) return '••••';
    const [i, d] = (Math.abs(c) / 100).toFixed(2).split('.');
    return (c < 0 ? '−' : '') + i.replace(/\B(?=(\d{3})+$)/g, ',') + '.' + d;
  };
  const short = (c) => prefs.hide ? '••' : Math.round(c / 100).toString().replace(/\B(?=(\d{3})+$)/g, ',');
  const daysIn = (m) => new Date(+m.slice(0, 4), +m.slice(5), 0).getDate();
  const shift = (m, n) => { const d = new Date(Date.UTC(+m.slice(0, 4), +m.slice(5) - 1 + n, 1)); return d.toISOString().slice(0, 7); };
  const dayOf = (iso) => +iso.slice(8);
  const isoDay = (m, d) => `${m}-${String(d).padStart(2, '0')}`;
  const weekday = (iso) => WEEK[new Date(iso + 'T00:00:00Z').getUTCDay()];
  const minus = (iso, n) => new Date(Date.parse(iso + 'T00:00:00Z') - n * 864e5).toISOString().slice(0, 10);
  const cat = (id) => categories.find((c) => c.id === id);
  const catName = (id) => (cat(id) || { name: '未分类' }).name;
  const account = (id) => accounts.find((a) => a.id === id);
  const sum = (list) => list.reduce((s, b) => s + b.amount, 0);
  const THIS = TODAY.slice(0, 7);
  /** 备注的第一行当标题，后面几行点开才看。 */
  const head = (b) => (b.note || '').split('\n')[0].trim();

  // 花得多，字就重
  const digits = (c) => (prefs.hide ? 500 : 400 + Math.round(heft(c) * 3) * 100);
  const words = (c) => (prefs.hide ? 500 : Math.round(400 + heft(c) * 280));

  const ICON = {
    prev: '<svg viewBox="0 0 20 20"><path d="M12.5 4.5 7 10l5.5 5.5"/></svg>',
    next: '<svg viewBox="0 0 20 20"><path d="M7.5 4.5 13 10l-5.5 5.5"/></svg>',
    add: '<svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg>',
    find: '<svg viewBox="0 0 24 24"><circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 5 5"/></svg>',
    back: '<svg viewBox="0 0 28 20"><path d="M9.5 3h14a1.5 1.5 0 0 1 1.5 1.5v11a1.5 1.5 0 0 1-1.5 1.5h-14L3 10z"/><path d="m13.5 7.2 5.6 5.6m0-5.6-5.6 5.6"/></svg>',
  };

  /** 选项下面的水滴：停着也看得出是玻璃，动起来才鼓出来。 */
  const TAB = { rest: 0.4, grow: [14, 8] };

  // ---------- 账本（两个画面共用） ----------
  const book = {
    bills: window.FT.bills, adjust: [], next: window.FT.bills.length + 1, views: [],
    changed() { this.views.forEach((v) => v.render()); },
    put(bill) {
      const i = this.bills.findIndex((b) => b.id === bill.id);
      if (i < 0) this.bills.push(bill); else this.bills[i] = bill;
    },
    drop(id) { this.bills = this.bills.filter((b) => b.id !== id); },
    /** 近三个月里反复出现的账：同一个备注记过三次以上，取最近一次的金额。 */
    usual() {
      const seen = new Map();
      this.bills.forEach((b) => {
        const note = head(b);
        if (b.kind !== 'expense' || !note) return;
        const u = seen.get(note) || { note, n: 0, date: '' };
        u.n++;
        if (b.date >= u.date) Object.assign(u, { date: b.date, amount: b.amount, cat: b.cat, sub: b.sub, account: b.account });
        seen.set(note, u);
      });
      return [...seen.values()].filter((u) => u.n >= 3).sort((a, b) => b.n - a.n);
    },
    /** 按记过的账猜分类：先看备注，再看分类名，最后看金额。 */
    like(note, amount, kind) {
      const pool = this.bills.filter((b) => b.kind === kind).reverse();
      const mine = categories.filter((c) => c.kind === kind);
      if (!note) return (amount && pool.find((b) => b.amount === amount)) || null;
      const same = pool.find((b) => head(b) === note) || pool.find((b) => head(b) && (note.includes(head(b)) || head(b).includes(note)));
      if (same) return { cat: same.cat, sub: same.sub || (same.cat && cat(same.cat).subs.find((x) => note.includes(x))) };
      const bySub = mine.find((c) => c.subs.some((x) => note.includes(x)));
      if (bySub) return { cat: bySub.id, sub: bySub.subs.find((x) => note.includes(x)) };
      const byName = mine.find((c) => note.includes(c.name));
      return byName ? { cat: byName.id } : null;
    },
  };

  const entry = window.FT.entry({ book, money, esc, cat, account, dayOf, isoDay, weekday, minus, digits, head, ICON, THIS });

  const pages = window.FT.pages({ book, money, short, esc, cat, catName, account, dayOf, isoDay, daysIn, shift, weekday, minus, sum, head, digits, words, ICON, THIS });

  // ---------- 一个画面（手机或电脑） ----------
  class View {
    constructor(root, kind) {
      this.root = root;
      this.phone = kind === 'phone';
      this.month = THIS;
      this.filter = null;
      this.day = null;
      this.open = null;
      this.draft = null;
      this.page = '流水';
      root.className = 'app ' + kind;
      root.innerHTML = this.phone ? phoneShell() : deskShell();
      this.$ = (s) => root.querySelector(s);
      this.trace = new Trace(this.$('.trace'), { hover: !this.phone, onDay: (d, done) => this.look(d, 'trace', done) });
      this.list = this.$('.list');
      // 水滴：标出你在哪儿。线上的珠子沿着线走，其余的在选项之间滑
      const bead = new Drop('bead', { ball: true, rest: 0.45, grow: this.phone ? [48, 40] : [64, 50], ride: (x) => (this.trace.rideY ? this.trace.rideY(x) : 0) });
      this.$('.trace').append(bead.el);
      this.trace.moved = () => {
        if (!Glass.on) return bead.hide();
        bead.to(this.trace.here.x, 0, 16, 16, performance.now() < this.trace.sweep);
      };
      this.trace.held = (on) => { this.$('.trace').classList.toggle('held', on); bead.hold(on); };
      this.drops = { cats: new Drop('on-top', TAB), page: new Drop('on-dock', { rest: 0.4, grow: [10, 6] }), kinds: new Drop(this.phone ? 'on-top' : 'on-pad', { ...TAB, clear: !this.phone }), grid: new Drop('on-pad', { grow: [14, 12] }) };
      const bar = this.$('.dock');
      bar.after(this.drops.page.el);
      this.slide(bar);
      // 曲线收放时顶部在变高变矮，键盘跟着走，停下来再重画玻璃
      new ResizeObserver(() => this.lean()).observe(this.$('.top'));
      this.$('.trace').addEventListener('transitionend', (e) => { if (e.propertyName === 'height') this.wet(); });
      this.list.addEventListener('scroll', () => this.scrolled(), { passive: true });
      root.addEventListener('click', (e) => this.click(e));
      root.addEventListener('pointerdown', () => { View.active = this; }, true);
      if (!this.phone) {
        this.list.addEventListener('mouseover', (e) => {
          const block = e.target.closest('[data-day]');
          this.look(block ? +block.dataset.day : null, 'list', true);
        });
        this.list.addEventListener('mouseleave', () => this.look(null, 'list', true));
      }
      const note = this.$('.note'), files = this.$('.files');
      note.addEventListener('input', () => this.typed(note.value));
      // 备注里回车就是换行，Ctrl+回车直接记下
      note.addEventListener('keydown', (e) => { if (e.key === 'Enter' && !e.isComposing && (e.ctrlKey || e.metaKey)) { e.preventDefault(); this.save(false); } });
      note.addEventListener('paste', (e) => { if (e.clipboardData.files.length) { e.preventDefault(); this.addImages(e.clipboardData.files); } });
      files.addEventListener('change', () => { this.addImages(files.files); files.value = ''; });
      root.addEventListener('input', (e) => { if (e.target.dataset.input) this.fill(e.target); });
      root.addEventListener('keydown', (e) => { if (e.key === 'Enter' && !e.isComposing && e.target.dataset.input) { e.preventDefault(); this.enter(e.target); } });
      pages.bind(this);
      book.views.push(this);
    }

    // ----- 数字 -----
    fits(b) {
      if (this.filter === 'income') return b.kind === 'income';
      return b.kind === 'expense' && (!this.filter || (b.cat || 'none') === this.filter);
    }

    /** 标了“不计入收支”的账照样列出来，只是不进合计。 */
    match(b) { return !b.noStats && this.fits(b); }

    series(month, upto, list) {
      const spend = new Array(upto + 1).fill(0);
      list.forEach((b) => { if (b.date.startsWith(month) && this.match(b) && dayOf(b.date) <= upto) spend[dayOf(b.date)] += b.amount; });
      let run = 0;
      return { spend, cum: spend.map((v) => (run += v)) };
    }

    /** 正在写的这一笔也算进去，这样金额一按下去线就会动。 */
    withDraft() {
      const d = this.draft;
      if (!d) return book.bills;
      const rest = book.bills.filter((b) => b.id !== d.id);
      return d.amount > 0 ? [...rest, d] : rest;
    }

    compute() {
      const days = daysIn(this.month);
      const upto = this.month === THIS ? dayOf(TODAY) : days;
      const now = this.series(this.month, upto, this.withDraft());
      const before = shift(this.month, -1);
      const hasPrev = book.bills.some((b) => b.date.startsWith(before));
      const prev = hasPrev ? this.series(before, Math.min(days, daysIn(before)), book.bills).cum : null;
      const used = sum(this.withDraft().filter((b) => b.kind === 'expense' && !b.noBudget && b.date.startsWith(this.month)));
      this.data = { days, upto, ...now, prev, before, total: now.cum[upto], left: plan.limit - used };
      return this.data;
    }

    // ----- 渲染 -----
    render() {
      const c = this.compute();
      const budget = !this.filter, away = this.page !== '流水';
      this.root.classList.toggle('away', away);
      this.root.classList.toggle('solo', pages.solo(this.page));
      this.root.classList.toggle('shut', pages.shut(this.page));
      this.root.querySelectorAll('.where').forEach((el) => { el.textContent = pages.where(); });
      this.root.dataset.hide = prefs.hide ? 'on' : 'off';
      this.root.classList.toggle('writing', !!this.draft);
      this.$('.month strong').textContent = `${+this.month.slice(5)}月`;
      this.$('.month small').textContent = this.month.slice(0, 4) === THIS.slice(0, 4) ? '' : this.month.slice(0, 4);
      this.$('[data-do=next]').disabled = this.month === THIS;
      this.$('[data-do=prev]').disabled = !c.prev;
      this.trace.set({
        key: this.month + (this.filter || ''), days: c.days, upto: c.upto, spend: c.spend, cum: c.cum, prev: c.prev,
        prevText: c.prev ? `${+c.before.slice(5)}月` : '',
        limit: budget ? plan.limit : 0, limitText: `预算 ${short(plan.limit)}`,
        pace: budget && this.month === THIS && c.upto < c.days && c.left > 0,
        each: c.upto < c.days ? c.left / (c.days - c.upto) : 0,
      });
      const t = this.$('.trace');
      t.setAttribute('aria-valuemax', c.upto);
      this.cats();
      this.root.querySelectorAll('[data-page]').forEach((b) => (b.dataset.page === pages.home(this.page) ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current')));
      if (away) pages.render(this);
      else if (this.phone) this.days(); else this.thirds();
      if (this.draft) this.sheet();
      this.say();
      this.wet();
      if (window.FT.fit) window.FT.fit();
    }

    /** 玻璃底板和各处水滴对上现在的位置。 */
    wet() {
      const on = Glass.on;
      const put = (key, el, dy = 0) => {
        const drop = this.drops[key];
        if (!on || !el || !el.offsetWidth) return drop.hide();
        const bar = key === 'page' ? this.$('.dock') : null;
        drop.to((bar ? bar.offsetLeft : 0) + el.offsetLeft + el.offsetWidth / 2, (bar ? bar.offsetTop : 0) + el.offsetTop + el.offsetHeight / 2 + dy, el.offsetWidth, Math.min(el.offsetHeight, bar ? (this.phone ? 48 : 36) : 34));
      };
      if (this.page !== '流水') pages.place(this);
      this.$('.cats').append(this.drops.cats.el);
      put('cats', this.draft ? null : this.$('.cats [aria-pressed=true]'));
      // 导航的玻璃底板单独一层，水滴才能从底板上面、按钮下面滑过去
      const bar = this.$('.dock'), plate = this.$('.plate');
      plate.hidden = !on || !bar.offsetWidth;
      Object.assign(plate.style, { left: bar.offsetLeft + 'px', top: bar.offsetTop + 'px', width: bar.offsetWidth + 'px', height: bar.offsetHeight + 'px' });
      if (!this.drops.page.held) put('page', this.phone && this.draft ? null : this.$('[data-page][aria-current]'));
      this.$('.kinds').append(this.drops.kinds.el);
      this.$('.grid').append(this.drops.grid.el);
      put('kinds', this.draft && this.$('.kinds [aria-pressed=true]'));
      const pick = this.draft && this.$('.grid [aria-pressed=true]');
      put('grid', pick);
      if (on && pick && this.phone) this.drops.grid.h.to = 40;
      this.lean();
      [['.plate', 5], ['.pad', 14], ['.compose', 7], ['.toast', 6], ...(this.phone ? [] : [['.panel', 14]])].forEach(([s, soft]) => { const el = this.$(s); if (el) Glass.paint(el, soft); });
    }

    /** 改了“按钮不变形”，水滴自己从所有按钮上滑一遍，不用解释就看得到差别。 */
    pass() {
      const drop = this.drops.page, few = [...this.root.querySelectorAll('.dock [data-page]')], now = few.findIndex((b) => b.hasAttribute('aria-current'));
      if (!Glass.on || drop.held || now < 0 || !few[0].offsetWidth || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const far = few[now > 1 ? 0 : 3], base = this.$('.dock').offsetLeft;
      clearTimeout(this.passing);
      drop.hold(true); drop.x.to = base + far.offsetLeft + far.offsetWidth / 2; drop.run();
      this.passing = setTimeout(() => { drop.hold(false); this.wet(); }, 720);
    }

    /** 手机：键盘的玻璃压住一点蓝，边上能看到颜色透进来。电脑：选择板挂在表下面。 */
    lean() {
      if (!this.phone) {
        const c = this.$('.compose');
        const p = this.$('.panel'), on = c.querySelector('[aria-expanded=true]');
        if (!this.draft || !on) return;
        const x = on.offsetLeft + (on.offsetParent === c ? 0 : on.offsetParent.offsetLeft), room = c.offsetWidth - p.offsetWidth;
        p.style.top = c.offsetTop + c.offsetHeight + 8 + 'px';
        p.style.left = c.offsetLeft + Math.max(0, Math.min(room, x - 18)) + 'px';
      } else this.$('.pad').style.top = Glass.on && this.draft ? this.$('.top').offsetHeight - 20 + 'px' : '';
    }

    /** 导航可以按住水滴拖，松手落到最近的一页；经过“记一笔”时只从上面滑过去。 */
    slide(bar) {
      const drop = this.drops.page;
      const at = (e) => { const r = bar.getBoundingClientRect(); return ((e.clientX - r.left) / r.width) * bar.offsetWidth; };
      const mid = (b) => b.offsetLeft + b.offsetWidth / 2;
      const all = () => [...bar.querySelectorAll('[data-page]')];
      const base = () => bar.offsetLeft;
      let from = null;
      bar.addEventListener('pointerdown', (e) => { if (Glass.on && !e.button && !e.target.closest('.add')) from = at(e); });
      bar.addEventListener('pointermove', (e) => {
        if (from != null && !e.buttons) from = null;
        if (from == null) return;
        const x = at(e);
        if (!drop.held && Math.abs(x - from) > 5) { bar.setPointerCapture(e.pointerId); drop.hold(true); }
        const few = all();
        if (drop.held) { drop.x.to = base() + Math.max(mid(few[0]) - 6, Math.min(mid(few.at(-1)) + 6, x)); drop.run(); }
      });
      const end = (e) => {
        if (from == null) return;
        from = null;
        if (!drop.held) return;
        const x = at(e);
        drop.hold(false);
        this.swallow = performance.now();
        this.goto(all().reduce((a, b) => (Math.abs(mid(b) - x) < Math.abs(mid(a) - x) ? b : a)).dataset.page);
      };
      bar.addEventListener('pointerup', end);
      bar.addEventListener('pointercancel', end);
    }

    /** 顶部永远是一个数字加一句话，说的都是线上当前那个位置。 */
    say() {
      const c = this.data, d = this.draft;
      const name = this.filter && this.filter !== 'income' ? catName(this.filter) : '';
      let lead = this.filter === 'income' ? '收入' : name ? name + '花了' : '花了';
      let value = c.total, text = '';
      const at = this.day != null && this.day <= c.upto ? this.day : null;
      if (d) {
        const left = c.left;
        text = d.kind === 'income' ? '收入不算在花销里'
          : d.kind === 'transfer' ? '转账不算在花销里'
          : d.amount > 0 ? (left >= 0 ? `记完这笔，预算还剩 ${money(left)}` : `记完这笔，超出预算 ${money(-left)}`)
          : left >= 0 ? `预算还剩 ${money(left)}` : `已经超出预算 ${money(-left)}`;
      } else if (at) {
        lead = `到${at}日`;
        value = c.cum[at];
        const one = c.spend[at];
        text = `${weekday(isoDay(this.month, at))}，当天${one ? (this.filter === 'income' ? '收入 ' : '花了 ') + money(one) : '没有记录'}`;
      } else {
        const bits = [];
        if (c.prev) {
          const ref = c.prev[Math.min(c.upto, c.prev.length - 1)], gap = c.total - ref;
          const than = `比${+c.before.slice(5)}月${this.month === THIS ? '同期' : ''}`;
          bits.push(gap === 0 ? than.replace('比', '和') + '一样' : `${than}${gap > 0 ? '多' : '少'} ${money(Math.abs(gap))}`);
        }
        const left = c.left;
        // 还有剩余日子时，“还能花多少”写在账本下一行，这里不再说一遍
        if (!this.filter && (this.month !== THIS || c.upto === c.days || left < 0)) {
          bits.push(left >= 0 ? `预算还剩 ${money(left)}` : `超出预算 ${money(-left)}`);
        }
        text = bits.join('，');
      }
      this.$('.lead').textContent = lead;
      this.$('.text').textContent = text;
      this.count(value);
      const t = this.$('.trace');
      t.setAttribute('aria-valuenow', at || c.upto);
      t.setAttribute('aria-valuetext', `${lead} ${money(value)}。${text}`);
    }

    count(to) {
      const el = this.$('.num');
      cancelAnimationFrame(this.counting);
      const from = this.value ?? to;
      this.value = to;
      if (from === to || matchMedia('(prefers-reduced-motion: reduce)').matches) { el.textContent = money(to); return; }
      const t0 = performance.now();
      const step = (now) => {
        const p = Math.min(1, (now - t0) / 260);
        el.textContent = money(Math.round(from + (to - from) * (1 - Math.pow(1 - p, 3))));
        if (p < 1) this.counting = requestAnimationFrame(step);
      };
      this.counting = requestAnimationFrame(step);
    }

    cats() {
      const mine = book.bills.filter((b) => b.date.startsWith(this.month) && !b.noStats);
      const by = new Map();
      mine.forEach((b) => { if (b.kind === 'expense') by.set(b.cat || 'none', (by.get(b.cat || 'none') || 0) + b.amount); });
      const income = sum(mine.filter((b) => b.kind === 'income'));
      const item = (id, name, v) => `<button data-cat="${id}" aria-pressed="${(this.filter || '') === id}">${name}${v ? `<b>${v}</b>` : ''}</button>`;
      this.$('.cats').innerHTML = item('', '全部', '')
        + [...by].sort((a, b) => b[1] - a[1]).map(([id, v]) => item(id, catName(id), short(v))).join('')
        + (income ? item('income', '收入', short(income)) : '');
    }

    rows(list, desc) {
      const days = new Map();
      list.forEach((b) => { const k = dayOf(b.date); if (!days.has(k)) days.set(k, []); days.get(k).push(b); });
      return [...days].sort((a, b) => (desc ? b[0] - a[0] : a[0] - b[0])).map(([d, bills]) => {
        if (desc) bills.reverse();
        const iso = isoDay(this.month, d);
        const word = iso === TODAY ? '今天' : weekday(iso);
        return `<section class="day" data-day="${d}"><h3><b>${d}</b><span>${word}</span></h3><div>${bills.map((b) => this.row(b)).join('')}</div></section>`;
      }).join('');
    }

    row(b) {
      const name = b.kind === 'transfer' ? '' : b.cat ? cat(b.cat).name : '未分类';
      const named = b.kind !== 'transfer' && prefs.title === 'cat';
      const title = (named && (b.sub || name)) || head(b) || (b.kind === 'transfer' ? `转到${account(b.to).name}` : b.sub || name);
      const heavy = b.kind === 'transfer' ? 0 : b.amount;
      const open = this.open === b.id;
      const ghost = b === this.draft;
      return `<div class="row ${b.kind}${open ? ' open' : ''}${ghost ? ' ghost' : ''}${this.fresh === b.id ? ' fresh' : ''}">
        <button class="line" ${ghost ? 'tabindex="-1"' : `data-bill="${b.id}" aria-expanded="${open}"`}>
          <span class="t" style="font-weight:${words(heavy)}">${esc(title)}</span>
          <span class="c">${named ? esc(head(b)) : title === name ? '' : name}</span>
          <span class="a" style="font-weight:${digits(heavy)}">${b.kind === 'income' ? '+' : ''}${money(b.amount)}</span>
        </button>
        ${open ? `<div class="more">${entry.detail(b)}<div class="acts"><button data-edit="${b.id}">修改</button><button class="bad" data-del="${b.id}">删除</button></div></div>` : ''}
      </div>`;
    }

    shownBills() {
      const list = (this.phone ? book.bills : this.withDraft()).filter((b) => b.date.startsWith(this.month));
      return this.filter ? list.filter((b) => this.fits(b)) : list;
    }

    /** 月底之前剩下的日子，占的正是账本上还空着的那几行。 */
    ahead() {
      const c = this.data, left = c.left, n = c.days - c.upto;
      if (this.month !== THIS || !n || this.filter) return '';
      const range = n === 1 ? `${c.days}` : `${c.upto + 1}–${c.days}`;
      return `<section class="day ahead"><h3><b>${range}</b></h3><p>${left > 0 ? `还能花 ${money(left)}，每天 ${short(Math.floor(left / n))} 左右` : '预算已经用完了'}</p></section>`;
    }

    days() {
      const list = this.shownBills();
      this.list.innerHTML = this.ahead() + (this.rows(list, true) || '<p class="none">这个月还没有账单</p>');
    }

    thirds() {
      const list = this.shownBills(), c = this.data;
      const part = (name, from, to) => {
        const mine = list.filter((b) => dayOf(b.date) >= from && dayOf(b.date) <= to);
        const total = sum(mine.filter((b) => this.match(b)));
        const reached = c.upto >= from;
        return `<div class="third"><h2>${name}<b>${total ? money(total) : ''}</b></h2>${this.rows(mine, false)}${
          reached && to >= c.upto ? this.ahead() : ''}${reached && !mine.length ? '<p class="none">没有记录</p>' : ''}</div>`;
      };
      this.list.innerHTML = `<div class="cols">${part('上旬', 1, 10)}${part('中旬', 11, 20)}${part('下旬', 21, c.days)}</div>`;
    }

    // ----- 线和账单互相带着走 -----
    look(day, from, done) {
      if (day === this.day && from !== 'trace') return;
      this.day = day;
      this.trace.setMark(day);
      this.say();
      if (!this.phone) {
        this.list.classList.toggle('dim', day != null && from === 'trace');
        this.list.querySelectorAll('.day').forEach((el) => el.classList.toggle('here', +el.dataset.day === day));
        return;
      }
      if (from !== 'trace' || day == null) return;
      this.held = true;
      clearTimeout(this.letGo);
      const block = [...this.list.querySelectorAll('[data-day]')].find((el) => +el.dataset.day <= day);
      const max = this.list.scrollHeight - this.list.clientHeight;
      if (block && max > 0) {
        const mid = block.offsetTop + block.offsetHeight / 2;
        this.list.scrollTop = Math.max(0, Math.min(max, mid / (1 + this.list.clientHeight / max)));
      }
      if (done) this.letGo = setTimeout(() => { this.held = false; }, 120);
    }

    scrolled() {
      const el = this.list, top = el.scrollTop, max = el.scrollHeight - el.clientHeight;
      if (!this.held) {
        const small = this.root.classList.contains('small');
        // 收起后列表会变高，账单太少时不收，避免来回跳
        if (!small && top > 24 && max > 230) this.root.classList.add('small');
        if (small && top < 4) this.root.classList.remove('small');
      }
      if (!this.phone || this.held) return;
      if (top < 4 || max <= 0) { this.look(null, 'scroll'); return; }
      // 读数的位置从屏幕顶滑到屏幕底，首尾两天都够得着
      const probe = top + (top / max) * el.clientHeight;
      let hit = null;
      el.querySelectorAll('[data-day]').forEach((b) => { if (b.offsetTop <= probe) hit = +b.dataset.day; });
      this.look(hit, 'scroll');
    }

    // ----- 记一笔的动作在 entry.js -----
    /** settled：顶部已经展开完，只在这笔还看不见时才再动一次。 */
    reveal(id, settled) {
      const row = this.root.querySelector(`[data-bill="${id}"]`);
      if (!row) return;
      const block = row.closest('.day'), h = this.list.clientHeight - parseFloat(getComputedStyle(this.list).paddingBottom);
      const top = block.offsetTop, fits = top + block.offsetHeight < h, now = this.list.scrollTop;
      if (settled && row.offsetTop >= now && row.offsetTop + row.offsetHeight <= now + h) return;
      this.list.scrollTop = fits ? 0 : top - 60;
    }

    remove(id) {
      const bill = book.bills.find((b) => b.id === id);
      this.open = null;
      book.drop(id);
      book.changed();
      this.toast('删掉了', () => { book.put(bill); book.changed(); });
    }

    toast(text, undo, word = '撤销') {
      const el = this.$('.toast');
      clearTimeout(this.toasting);
      el.innerHTML = `<span>${text}</span>${undo ? `<button data-do="undo">${word}</button>` : ''}`;
      el.classList.add('on');
      Glass.paint(el, 6);
      this.undo = undo;
      this.toasting = setTimeout(() => el.classList.remove('on'), 3600);
    }

    click(e) {
      const b = e.target.closest('button, [data-tap]');
      if (!b || !this.root.contains(b)) return;
      if (this.swallow && performance.now() - this.swallow < 60) return; // 拖完水滴那一下不算点击
      const d = this.draft, s = b.dataset;
      if (s.page || s.open) return this.goto(s.page || s.open);
      if (pages.click(this, s)) return;
      if (s.do) return this.act(s.do);
      if (s.key) return this.press(s.key);
      if ('cat' in s) {
        this.filter = s.cat || null; this.day = null; this.open = null; this.trace.setMark(null);
        const x = this.$('.cats').scrollLeft;
        this.render(); this.$('.cats').scrollLeft = x; this.list.scrollTop = 0;
        return;
      }
      if (s.bill) { this.open = this.open === +s.bill ? null : +s.bill; return this.render(); }
      if (s.edit) return this.write(book.bills.find((x) => x.id === +s.edit));
      if (s.del) return this.remove(+s.del);
      if (d) this.choose(s);
    }

    goto(name) {
      const order = ['流水', '统计', '资产', '我的', ...pages.more], way = Math.sign(order.indexOf(name) - order.indexOf(this.page));
      const moved = name !== this.page;
      this.page = name; this.open = null; this.day = null;
      this.trace.setMark(null); this.root.classList.remove('small'); this.list.scrollTop = 0;
      if (moved) pages.enter(this);
      this.render();
      if (!moved || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const from = { transform: `translateX(${way * 26}px)`, opacity: 0 };
      this.root.querySelectorAll(name === '流水' ? '.list' : '.sub .sum, .sub .pic, .sub .body').forEach((el) => el.animate([from, {}], { duration: 280, easing: 'cubic-bezier(.2,.8,.2,1)' }));
    }

    act(what) {
      if (what === 'prev' || what === 'next') {
        this.month = shift(this.month, what === 'prev' ? -1 : 1);
        if (this.filter && !book.bills.some((b) => b.date.startsWith(this.month) && this.match(b))) this.filter = null;
        this.day = null; this.open = null; this.trace.setMark(null);
        this.list.scrollTop = 0; this.root.classList.remove('small');
        pages.enter(this, true);
        this.render();
      } else if (what === 'write') this.write();
      else if (what === 'cancel') this.close();
      else if (what === 'addtag') this.addTag();
      else if (what === 'swap') this.swap();
      else if (what === 'shoot') this.$('.files').click();
      else if (what === 'save') this.save(false);
      else if (what === 'again') this.save(true);
      else if (what === 'undo') { this.$('.toast').classList.remove('on'); if (this.undo) this.undo(); this.undo = null; }
    }

    key(e) {
      if (e.key === 'Escape' && this.draft) { this.back(); return; }
      const typing = /INPUT|TEXTAREA/.test(document.activeElement.tagName);
      if (typing || e.ctrlKey || e.metaKey || e.altKey) return;
      if (!this.draft) { if ((e.key === 'n' || e.key === 'N') && !pages.shut(this.page)) { e.preventDefault(); this.write(); } return; }
      if (!this.phone) return;
      const k = { Backspace: 'back', '-': '−', '+': '+', '.': '.' }[e.key] || (/^\d$/.test(e.key) ? e.key : null);
      if (k) { e.preventDefault(); this.press(k); }
      if (e.key === 'Enter' && document.activeElement === document.body) this.save(false);
    }
  }

  Object.assign(View.prototype, entry.methods);

  // ---------- 外壳 ----------
  const monthBar = `<div class="month"><button data-do="prev" aria-label="上个月">${ICON.prev}</button><strong></strong><small></small><button data-do="next" aria-label="下个月">${ICON.next}</button></div>`;
  const summary = '<div class="sum"><p class="big"><span class="lead"></span><span class="num"></span></p><p class="text"></p></div>';
  const traceBox = '<div class="trace" role="slider" tabindex="0" aria-label="这个月的花销走势，左右键按天看" aria-valuemin="1"></div>';
  const kinds = [['expense', '支出'], ['income', '收入'], ['transfer', '转账']].map(([k, n]) => `<button data-kind="${k}">${n}</button>`).join('');

  const tabs = ['流水', '统计', '资产', '我的'].map((p) => `<button data-page="${p}">${p}</button>`).join('');
  const find = `<button class="find" data-open="搜索" aria-label="搜索">${ICON.find}</button>`;

  function phoneShell() {
    const keys = [['1'], ['2'], ['3'], ['back', ICON.back, '退格'], ['4'], ['5'], ['6'], ['+'], ['7'], ['8'], ['9'], ['−']]
      .map(([k, face, label]) => `<button data-key="${k}"${label ? ` aria-label="${label}"` : ''}${/\d/.test(k) ? '' : ' class="op"'}>${face || k}</button>`).join('');
    return `<header class="top"><div class="clock">16:20</div>
      <div class="bar">${monthBar}${find}</div>
      <div class="bar entry"><button data-do="cancel">取消</button><div class="kinds">${kinds}</div></div>
      ${summary}${traceBox}<div class="cats" role="group" aria-label="按分类看"></div></header>
      <main class="list" tabindex="-1"></main><main class="sub" tabindex="-1"></main>
      ${entry.pad(`${keys}<button class="op" data-do="again">再记</button><button data-key="0">0</button><button data-key=".">.</button><button class="done" data-do="save">完成</button>`)}
      <i class="plate" aria-hidden="true"></i><nav class="dock">${tabs}<button class="add" data-do="write" aria-label="记一笔"><span>记一笔</span>${ICON.add}</button></nav>
      <div class="toast" role="status"></div>`;
  }

  function deskShell() {
    return `<header class="top"><div class="bar"><span class="where">日常生活，已同步</span>${find}</div>
      <div class="head">${monthBar}${summary}
        <div class="cats" role="group" aria-label="按分类看"></div>
        ${entry.compose(kinds)}</div>
      ${traceBox}</header>
      <main class="list" tabindex="-1"></main><main class="sub" tabindex="-1"></main>
      <i class="plate" aria-hidden="true"></i><nav class="dock"><img src="logo.png" alt="流迹">${tabs}<button class="add" data-do="write" title="按 N 也可以">记一笔</button></nav>
      <div class="toast" role="status"></div>`;
  }

  // ---------- 舞台 ----------
  const stage = document.querySelector('.stage');
  const phone = new View(document.querySelector('#phone'), 'phone');
  const desk = new View(document.querySelector('#desk'), 'desk');
  View.active = phone;
  document.addEventListener('keydown', (e) => View.active.key(e));

  const GAP = 36;
  function fit() {
    const small = innerWidth < 640;
    document.body.classList.toggle('bare', small);
    const w = innerWidth - 48, h = innerHeight - 52 - 40;
    if (!stage.dataset.show) stage.dataset.show = Math.min(w / (390 + 1280 + GAP), h / 844) >= 0.76 ? 'both' : 'phone';
    const show = small ? 'phone' : stage.dataset.show;
    stage.dataset.view = show;
    if (show === 'desk') View.active = desk; else if (show === 'phone') View.active = phone;
    const width = { phone: 390, desk: 1280, both: 390 + 1280 + GAP }[show];
    const scale = small ? 1 : Math.min(1, w / width, h / (show === 'desk' ? 800 : 844));
    stage.style.setProperty('--scale', scale);
    document.querySelectorAll('[data-set]').forEach((b) => {
      const [k, v] = b.dataset.set.split(':');
      b.setAttribute('aria-pressed', (k === 'show' ? show : document.documentElement.dataset[k]) === v);
    });
    document.querySelectorAll('[data-go]').forEach((b) => b.setAttribute('aria-pressed', View.active.page === b.dataset.go));
  }
  document.querySelector('.tweaks').addEventListener('click', (e) => {
    const to = e.target.closest('[data-go]');
    if (to) { book.views.forEach((v) => { if (v.draft) v.close(); v.goto(to.dataset.go); }); return fit(); }
    const b = e.target.closest('[data-set]');
    if (!b) return;
    const [k, v] = b.dataset.set.split(':');
    if (k === 'show') stage.dataset.show = v; else document.documentElement.dataset[k] = v;
    fit();
    if (k !== 'theme') book.views.forEach((v2) => { v2.trace.draw(); v2.render(); if (k === 'firm') v2.pass(); });
  });
  document.querySelector('.tweaks select').addEventListener('change', (e) => {
    const to = e.target.value;
    if (to) book.views.forEach((v) => { if (v.draft) v.close(); v.goto(to); });
    e.target.value = '';
  });
  addEventListener('resize', () => { fit(); book.views.forEach((v) => v.wet()); });
  document.fonts.ready.then(() => book.views.forEach((v) => v.wet())); // 字体到位后选项宽度会变
  const first = decodeURIComponent(location.hash.slice(1));
  const known = ['流水', '统计', '资产', '我的', '搜索', ...pages.more];
  book.views.forEach((v) => { v.page = known.includes(first) ? first : '统计'; }); // 这一版主要看统计
  window.FT.fit = fit;
  book.changed();
  fit();
  window.FT.book = book;
})();
