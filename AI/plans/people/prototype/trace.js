/* 走势图：横轴是这个月的每一天。同一份数据有四种画法（<html data-line>）：
   even  匀线：累计金额，粗细一致。
   heavy 粗细：累计金额，当天花得多线就粗，与账单文字用同一把尺（FT.heft）。
   step  阶梯：累计金额，没花钱的日子是平的，花了钱才上一级。
   bars  每日：每天花了多少，各画一根柱子。 */
(function () {
  'use strict';
  const NS = 'http://www.w3.org/2000/svg';
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const ease = (t) => 1 - Math.pow(1 - t, 3);

  /** 0..1：8 元以下为 0，1600 元以上为 1，中间按对数走。 */
  function heft(cents) {
    if (cents <= 0) return 0;
    return Math.min(1, Math.max(0, (Math.log10(cents / 100) - 0.9) / 2.3));
  }

  /** 单调三次插值：曲线顺滑，但不会凭空冲高或回落。 */
  function monotone(ys) {
    const n = ys.length;
    const d = [], m = [];
    for (let i = 0; i < n - 1; i++) d.push(ys[i + 1] - ys[i]);
    for (let i = 0; i < n; i++) {
      if (i === 0) m.push(d[0] || 0);
      else if (i === n - 1) m.push(d[n - 2] || 0);
      else m.push(d[i - 1] * d[i] <= 0 ? 0 : (2 * d[i - 1] * d[i]) / (d[i - 1] + d[i]));
    }
    return (t) => {
      const i = Math.max(0, Math.min(n - 2, Math.floor(t)));
      if (n < 2) return ys[0] || 0;
      const u = t - i, u2 = u * u, u3 = u2 * u;
      return (2 * u3 - 3 * u2 + 1) * ys[i] + (u3 - 2 * u2 + u) * m[i]
        + (-2 * u3 + 3 * u2) * ys[i + 1] + (u3 - u2) * m[i + 1];
    };
  }

  /** 阶梯：第 n 天整天停在当天的累计上，只在换天的地方很快地上一级。 */
  function stairs(ys) {
    const n = ys.length - 1;
    return (t) => {
      const i = Math.min(n, Math.floor(t + 0.5)), u = Math.min(1, (t + 0.5 - i) / 0.16);
      return i < 1 ? ys[0] || 0 : ys[i - 1] + (ys[i] - ys[i - 1]) * u;
    };
  }

  const mk = (tag, cls, parent) => {
    const el = document.createElementNS(NS, tag);
    if (cls) el.setAttribute('class', cls);
    parent.appendChild(el);
    return el;
  };

  class Trace {
    /** onDay(day|null, done)：在线上移动时回报是哪一天。 */
    constructor(root, { onDay, hover }) {
      this.root = root;
      this.svg = mk('svg', '', root);
      this.svg.setAttribute('aria-hidden', 'true');
      this.limit = mk('path', 'limit', this.svg);
      this.prev = mk('path', 'prev', this.svg);
      this.pace = mk('path', 'pace', this.svg);
      this.line = mk('path', 'now', this.svg);
      this.hair = mk('path', 'hair', this.svg);
      this.dot = mk('circle', 'dot', this.svg);
      this.dot.setAttribute('r', 6);
      this.labels = {};
      ['limit', 'prev', 'first'].forEach((k) => {
        const el = document.createElement('span');
        el.className = 'tag tag-' + k;
        root.appendChild(el);
        this.labels[k] = el;
      });
      this.mark = null;
      this.shown = null; // 正在屏幕上的数值，补间用
      this.onDay = onDay;

      const dayAt = (e) => {
        const r = this.svg.getBoundingClientRect();
        const d = Math.ceil(((e.clientX - r.left) / r.width) * this.model.days);
        return Math.max(1, Math.min(this.model.upto, d));
      };
      let dragging = false;
      root.addEventListener('pointerdown', (e) => {
        if (!this.model || !this.model.upto) return;
        dragging = true;
        if (this.held) this.held(true);
        root.setPointerCapture(e.pointerId);
        onDay(dayAt(e), false);
      });
      root.addEventListener('pointermove', (e) => {
        if (!this.model || !this.model.upto) return;
        const over = hover && e.pointerType === 'mouse';
        if (over && !dragging && this.held) this.held(true);
        if (dragging || over) onDay(dayAt(e), false);
      });
      const end = () => { if (dragging) { dragging = false; if (this.held) this.held(false); onDay(this.mark, true); } };
      root.addEventListener('pointerup', end);
      root.addEventListener('pointercancel', end);
      if (hover) root.addEventListener('pointerleave', () => { if (this.held) this.held(false); onDay(null, true); });
      root.addEventListener('keydown', (e) => {
        const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
        if (e.key === 'Escape') { onDay(null, true); return; }
        if (!step || !this.model.upto) return;
        e.preventDefault();
        const from = this.mark ?? this.model.upto;
        onDay(Math.max(1, Math.min(this.model.upto, from + step)), true);
      });
      new ResizeObserver(() => this.draw()).observe(root);
    }

    /** model：{days, upto, spend[], cum[], prev[], limit, limitText, prevText, pace, key}
        key 变了表示换了月份或分类，线会重新走一遍；否则只把差额补上去。 */
    set(model) {
      const fresh = !this.model || this.model.key !== model.key;
      this.model = model;
      const target = this.pack(model);
      cancelAnimationFrame(this.raf);
      if (reduced.matches || !this.root.clientWidth) { this.shown = target; this.draw(); return; }
      const from = fresh ? { ...target, reach: 0 } : this.shown || target;
      const start = performance.now(), span = fresh ? 720 : 340;
      const tick = (now) => {
        const p = Math.min(1, (now - start) / span), k = ease(p);
        const mix = (a, b) => a + (b - a) * k;
        this.shown = {
          cum: target.cum.map((v, i) => mix(from.cum[i] ?? v, v)),
          w: target.w.map((v, i) => mix(from.w[i] ?? v, v)),
          spend: target.spend.map((v, i) => mix(from.spend[i] ?? v, v)),
          cap: mix(from.cap, target.cap),
          top: mix(from.top, target.top),
          base: mix(from.base, target.base),
          reach: mix(from.reach, target.reach),
        };
        this.draw();
        if (p < 1) this.raf = requestAnimationFrame(tick);
      };
      this.sweep = fresh ? start + span : 0; // 换月份时线重新走一遍，珠子贴着线头
      this.raf = requestAnimationFrame(tick);
    }

    pack(m) {
      const peak = Math.max(m.limit || 0, m.cum[m.cum.length - 1] || 0, m.prev ? m.prev[m.prev.length - 1] : 0, 1);
      // 月初一笔房租会把后面全压扁：这时从第一天的金额附近起画，并把起点金额标出来
      const first = Math.min(m.cum[1] || 0, m.prev ? m.prev[1] || 0 : Infinity);
      const base = first > peak * 0.3 ? first * 0.86 : 0;
      // 每日柱：有一天远超其他日子时截断它，不然别的柱子都看不见
      const [most = 0, next = 0] = m.spend.slice().sort((a, b) => b - a), daily = (m.limit || 0) / m.days;
      const cap = next && most > next * 2.2 ? Math.max(next, daily) * 1.3 : Math.max(most, daily, 1) * 1.06;
      return { cum: m.cum.slice(), w: m.spend.map((v) => heft(v)), spend: m.spend.slice(), cap, base, top: base + (peak - base) * 1.06, reach: m.upto };
    }

    setMark(day) { this.mark = day; this.draw(); }

    draw() {
      const m = this.model, s = this.shown;
      const W = this.root.clientWidth, H = this.root.clientHeight;
      if (!m || !s || !W || !H) return;
      this.svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
      const form = document.documentElement.dataset.line || 'even';
      this.root.dataset.form = form;
      if (form === 'bars') return this.bars(m, s, W, H);
      const smooth = form === 'step' ? stairs : monotone;
      const slot = W / m.days, head = 6;
      const foot = s.base > 0 && H >= 80 ? 24 : 8; // 起点金额写在线下面，留出一行
      const t0 = s.base > 0 ? 1 : 0; // 从哪一天起笔
      const thick = H < 80 ? 0.6 : 1;
      const x = (t) => (t < 1 ? t * 0.5 : t - 0.5) * slot;
      const y = (v) => H - foot - ((v - s.base) / (s.top - s.base)) * (H - foot - head);
      const f = (n) => n.toFixed(1);

      // 这个月：带粗细的线，画成一条封闭的带子
      let d = '';
      if (form !== 'heavy' && s.reach > t0 + 0.02 && s.cum.length > 1) {
        const at = smooth(s.cum), n = Math.ceil((s.reach - t0) * 25), seg = [];
        for (let i = 0; i <= n; i++) { const t = t0 + ((s.reach - t0) * i) / n; seg.push(f(x(t)) + ' ' + f(y(at(t)))); }
        d = 'M' + seg.join('L');
      } else if (s.reach > t0 + 0.02 && s.cum.length > 1) {
        const at = monotone(s.cum);
        // 第 n 天的钱花在 n-1 到 n 这一段，所以粗的地方正好是往上走的地方
        const wAt = (t) => {
          const c = Math.min(s.w.length - 1, Math.max(t0, t + 0.5));
          const i = Math.floor(c), j = Math.min(s.w.length - 1, i + 1), u = c - i;
          const e = u * u * (3 - 2 * u);
          return (2.4 + 8 * (s.w[i] * (1 - e) + s.w[j] * e)) * thick;
        };
        const pts = [];
        const steps = Math.max(8, Math.ceil((s.reach - t0) * 10));
        for (let i = 0; i <= steps; i++) { const t = t0 + ((s.reach - t0) * i) / steps; pts.push([x(t), y(at(t)), wAt(t) / 2]); }
        const up = [], down = [];
        pts.forEach((p, i) => {
          const a = pts[Math.max(0, i - 1)], b = pts[Math.min(pts.length - 1, i + 1)];
          const dx = b[0] - a[0], dy = b[1] - a[1], l = Math.hypot(dx, dy) || 1;
          up.push([p[0] + (dy / l) * p[2], p[1] - (dx / l) * p[2]]);
          down.push([p[0] - (dy / l) * p[2], p[1] + (dx / l) * p[2]]);
        });
        const r = pts[pts.length - 1][2], r0 = pts[0][2];
        down.reverse();
        d = 'M' + up.map((p) => f(p[0]) + ' ' + f(p[1])).join('L')
          + `A${f(r)} ${f(r)} 0 0 1 ${f(down[0][0])} ${f(down[0][1])}L`
          + down.map((p) => f(p[0]) + ' ' + f(p[1])).join('L')
          + `A${f(r0)} ${f(r0)} 0 0 1 ${f(up[0][0])} ${f(up[0][1])}Z`;
      }
      this.line.setAttribute('d', d);

      // 上个月：细线，只作参照
      let pd = '';
      if (m.prev && m.prev.length > 1) {
        const at = smooth(m.prev), n = m.prev.length - 1, seg = [];
        for (let i = t0 * 25; i <= n * 25; i++) seg.push(f(x(i / 25)) + ' ' + f(y(at(i / 25))));
        pd = 'M' + seg.join('L');
      }
      this.prev.setAttribute('d', pd);
      this.place('prev', m.prevText && pd ? m.prevText : '', () => {
        const day = Math.min(m.prev.length - 1, m.days) - 0.5;
        return { right: 0, top: y(m.prev[Math.floor(day)]) + 7 };
      });

      // 预算线，以及从今天走到预算线的虚线
      const ly = m.limit ? y(m.limit) : 0;
      this.limit.setAttribute('d', m.limit ? `M0 ${f(ly)}H${W}` : '');
      this.place('limit', m.limit ? m.limitText : '', () => ({ left: 0, top: ly + 6 }));
      this.place('first', s.base > 0 && H >= 80 && !window.FT.prefs.hide ? `1日 ${Math.round(m.cum[1] / 100).toLocaleString('en-US')}` : '', () => ({ left: 0, top: H - 13 }));
      const tip = [x(s.reach), y(s.cum[s.cum.length - 1] || 0)];
      const pace = m.pace && s.reach >= m.upto - 0.01;
      this.pace.setAttribute('d', pace ? `M${f(tip[0] + 8)} ${f(tip[1] - (8 * (tip[1] - ly)) / Math.max(1, W - tip[0]))}L${W} ${f(ly)}` : '');

      // 当前位置
      const on = this.mark != null && this.mark <= m.upto;
      const cx = on ? x(this.mark) : tip[0], cy = on ? y(s.cum[this.mark] || 0) : tip[1];
      this.dot.style.display = on || pace ? '' : 'none';
      this.dot.setAttribute('cx', f(cx)); this.dot.setAttribute('cy', f(cy));
      this.hair.setAttribute('d', on ? `M${f(cx)} ${f(cy)}V${H}` : '');

      // 玻璃珠要用：现在停在哪儿，以及线在任意横坐标上的高度
      const along = smooth(s.cum.length > 1 ? s.cum : [0, 0]);
      this.here = { x: cx, y: cy };
      this.rideY = (px) => y(along(Math.max(t0, Math.min(Math.max(t0, s.reach), px / slot + 0.5))));
      if (this.moved) this.moved();
    }

    /** 每天一根柱子。预算换成“平均每天能花多少”，剩下的日子画实际还能花的水平。 */
    bars(m, s, W, H) {
      const slot = W / m.days, head = 6, foot = 2, wide = Math.min(24, slot - Math.max(2, slot * 0.26)), f = (n) => n.toFixed(1);
      const y = (v) => H - foot - (Math.min(v, s.cap) / s.cap) * (H - foot - head);
      let d = '', cut = 0;
      for (let n = 1; n < s.spend.length && n - 1 < s.reach; n++) {
        const grow = Math.min(1, s.reach - n + 1), x0 = (n - 0.5) * slot - wide / 2, x1 = x0 + wide;
        const top = H - foot - Math.max(2, (H - foot - y(s.spend[n])) * grow), r = Math.min(3, wide / 2, (H - foot - top) / 2);
        const cap = `V${f(top + r)}Q${f(x0)} ${f(top)} ${f(x0 + r)} ${f(top)}H${f(x1 - r)}Q${f(x1)} ${f(top)} ${f(x1)} ${f(top + r)}`;
        if (s.spend[n] > s.cap * 1.02 && grow === 1) {
          cut = n; // 断口：斜着空开一道
          d += `M${f(x0)} ${f(top + 14)}${cap}V${f(top + 10)}ZM${f(x0)} ${H - foot}V${f(top + 18)}L${f(x1)} ${f(top + 14)}V${H - foot}Z`;
        } else d += `M${f(x0)} ${H - foot}${cap}V${H - foot}Z`;
      }
      this.line.setAttribute('d', d);
      this.prev.setAttribute('d', '');
      this.place('prev', '');
      const daily = (m.limit || 0) / m.days, ly = y(daily);
      this.limit.setAttribute('d', daily ? `M0 ${f(ly)}H${W}` : '');
      this.place('limit', daily && !window.FT.prefs.hide ? `预算每天 ${Math.round(daily / 100)}` : '', () => ({ right: 0, top: ly - 17 }));
      this.place('first', cut && H >= 80 && !window.FT.prefs.hide ? `${cut}日 ${Math.round(m.spend[cut] / 100).toLocaleString('en-US')}` : '', () => ({ left: cut * slot + 3, top: head }));
      const still = m.pace && s.reach >= m.upto - 0.01 && m.each > 0;
      this.pace.setAttribute('d', still ? `M${f(m.upto * slot + 3)} ${f(y(m.each))}H${W}` : '');

      const on = this.mark != null && this.mark <= m.upto, day = on ? this.mark : Math.max(1, Math.round(s.reach));
      const top = (n) => y(s.spend[Math.max(1, Math.min(s.spend.length - 1, n))] || 0);
      const cx = (day - 0.5) * slot, cy = top(day);
      this.dot.style.display = on || m.pace ? '' : 'none';
      this.dot.setAttribute('cx', f(cx)); this.dot.setAttribute('cy', f(cy));
      this.hair.setAttribute('d', '');
      this.here = { x: cx, y: cy };
      this.rideY = (px) => { const t = px / slot + 0.5, i = Math.floor(t), u = t - i; return top(i) * (1 - u) + top(i + 1) * u; };
      if (this.moved) this.moved();
    }

    place(key, text, where) {
      const el = this.labels[key];
      el.textContent = text;
      el.hidden = !text;
      if (!text) return;
      const p = where();
      el.style.top = p.top.toFixed(1) + 'px';
      el.style.left = p.right === 0 ? 'auto' : p.left.toFixed(1) + 'px';
      el.style.right = p.right === 0 ? '0' : 'auto';
    }
  }

  window.FT.heft = heft;
  window.FT.monotone = monotone;
  window.FT.Trace = Trace;
})();
