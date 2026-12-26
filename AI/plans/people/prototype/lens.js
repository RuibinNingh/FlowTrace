/* 看哪些账本、谁付的、谁能改、没有头像时画什么。页面都从这里问，不各算各的。
   规则出自 ../decisions.md。 */
(function () {
  'use strict';
  const { books, plans, members, folks, currencies } = window.FT;
  const bookOf = (id) => books.find((b) => b.id === id);
  const planOf = (id) => plans[id] || null;
  const coinName = (id) => currencies.find((c) => c.id === id).name;
  const isFolk = (id) => !!id && id[1] === ':';

  /** 这个人在我这里叫什么。别人建的人物要写清是谁的。 */
  function nameOf(id) {
    if (!id) return '没写';
    if (id === 'me') return '我';
    if (!isFolk(id)) return members[id];
    const p = folks.find((x) => x.id === id);
    return p.whose ? `${p.name}（${members[p.whose]}的）` : p.name;
  }

  /** 算不算到我名下。 */
  function mine(b) {
    const k = bookOf(b.book);
    if (!b.payer || isFolk(b.payer)) return k.people.length < 2;
    return b.payer === 'me' && (k.people.length < 2 || b.by === 'me' || !!b.taken || !!k.yes.me);
  }

  /** 我能改到哪一步：all 都能，note 只有备注那些，no 不能。 */
  function can(b) {
    const k = bookOf(b.book);
    if (b.snap) return 'no';
    if (b.payer === 'me' || k.people.length < 2) return 'all';
    const owner = b.payer && !isFolk(b.payer) ? (b.taken || b.by === b.payer ? b.payer : null) : b.by;
    if (owner === 'me' || (!owner && b.by === 'me')) return 'all';
    if (owner && k.open[owner]) return 'all';
    return b.by === 'me' ? 'note' : 'no';
  }
  /** 改不了的时候，归谁管。 */
  const keeper = (b) => (b.payer && !isFolk(b.payer) ? b.payer : b.by);

  const lens = {
    on: new Set(books.map((b) => b.id)), who: null, cur: null, shown: 'CNY', source: () => [],
    list() { return books.filter((b) => this.on.has(b.id)); },
    get one() { const l = this.list(); return l.length === 1 ? l[0] : null; },
    get full() { return this.list().length === books.length; },
    /** 选中的账本里有哪几种钱，账本多的排前面。 */
    get coins() {
      const n = {};
      this.list().forEach((b) => { n[b.cur] = (n[b.cur] || 0) + 1; });
      return Object.keys(n).sort((a, b) => n[b] - n[a]);
    },
    get money() { const c = this.coins; return c.includes(this.cur) ? this.cur : c[0]; },
    get mode() { return this.who || (this.one && this.one.people.length > 1 ? 'all' : 'me'); },
    /** 有别人付的账，才需要“我付的、所有人”。 */
    get mixed() { return this.source().some((b) => !b.snap && b.kind !== 'transfer' && this.on.has(b.book) && !mine(b)); },
    name() {
      const l = this.list();
      if (this.full && l.length > 1) return '全部账本';
      return l.length > 2 ? `${l.length} 本账` : l.map((b) => b.name).join('、');
    },
    tick(id) {
      if (!this.on.has(id)) { this.on.add(id); return true; }
      if (this.list().length < 2) return false;
      this.on.delete(id);
      return true;
    },
    only(id) { this.on = new Set([id]); },
    every() { this.on = new Set(books.map((b) => b.id)); },
    put(k, x) {
      if (k === 'lwho') this.who = x; else if (k === 'lcur') this.cur = x; else return false;
      return true;
    },
  };

  /** 进不进现在这个合计。不进的，账单写淡。 */
  const counts = (b) => !b.snap && !b.noStats && bookOf(b.book).cur === lens.money && (lens.mode === 'all' || mine(b));

  // ---------- 没有头像时：由编号决定的一段笔迹 ----------
  function dice(id) {
    let h = 2166136261;
    for (const c of id) h = Math.imul(h ^ c.charCodeAt(0), 16777619);
    let s = (h >>> 0) || 1;
    return () => (s = (s * 48271) % 2147483647) / 2147483647;
  }
  /** 一笔：像随手签的一道，绕几圈、往哪边斜，都由编号定。 */
  function stroke(id) {
    const r = dice(id + '/pen'); for (let i = 0; i < 5; i++) r();
    const loops = 1.5 + Math.floor(r() * 4) * 0.5, wide = 0.16 + r() * 0.2, lean = (r() - 0.5) * 0.7, a = r() * 6.28, b = r() * 6.28, fade = 0.35 + r() * 0.6, pts = [];
    for (let i = 0; i <= 60; i++) {
      const t = i / 60, x = t + wide * Math.sin(loops * 6.283 * t + a) * (1 - t * 0.4), y = Math.sin(loops * 6.283 * t + b) * (1 - fade * t) + lean * (t - 0.5) * 2;
      pts.push([x, y]);
    }
    const xs = pts.map((p) => p[0]), ys = pts.map((p) => p[1]), x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys);
    const k = Math.min(21 / (x1 - x0), 16 / (y1 - y0)), sx = Math.min(k * 1.7, 21 / (x1 - x0)), at = ([x, y]) => `${(20 + (x - (x0 + x1) / 2) * sx).toFixed(1)} ${(20 + (y - (y0 + y1) / 2) * k).toFixed(1)}`;
    return `<path d="M${pts.map(at).join('L')}"/>`;
  }
  /** 几道：像账本上的三行，有长有短，有轻有重。 */
  function rules(id) {
    const r = dice(id + '/rule'); for (let i = 0; i < 5; i++) r();
    const heavy = Math.floor(r() * 3), order = [0, 1, 2].map((i) => (i === heavy ? 5.6 : [1.6, 2.6, 3.4][Math.floor(r() * 3)]));
    return order.map((w, i) => { const len = 8 + r() * 13, x = 9.5 + r() * (21 - len), y = 12.4 + i * 7.6; return `<path style="stroke-width:${w}" d="M${x.toFixed(1)} ${y}H${(x + len).toFixed(1)}"/>`; }).join('');
  }
  const photos = {};
  /** 圆里是照片，没有照片就是笔迹。人物只描个圈，和有账号的人分得开。 */
  const face = (id, size = 28) => `<i class="face${isFolk(id) ? ' folk' : ''}" style="--s:${size}px" aria-hidden="true">${photos[id] ? `<img src="${photos[id]}" alt="">` : `<svg viewBox="0 0 40 40"><g class="f-pen">${stroke(id)}</g><g class="f-rule">${rules(id)}</g></svg>`}</i>`;

  Object.assign(window.FT, { lens, bookOf, planOf, coinName, isFolk, nameOf, mine, can, keeper, counts, face, photos });
})();
