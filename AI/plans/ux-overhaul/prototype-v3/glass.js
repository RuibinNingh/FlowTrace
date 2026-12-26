/* 液态玻璃。两种用法：
   Glass.paint(el)  浮层底板（导航、键盘、提示）：中间磨开，边缘折射背后的账单。
   new Drop(...)    水滴：标出“你现在在哪儿”——线上的哪一天、哪个分类、哪一页。
   折射只有 Chromium 支持，其他浏览器退回磨砂。弹簧手感沿用 feature-upgrade 示例的导航水滴。 */
(function () {
  'use strict';
  const NS = 'http://www.w3.org/2000/svg';
  const refract = !!window.chrome && CSS.supports('backdrop-filter', 'url(#x)');
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('style', 'position:absolute;width:0;height:0');
  svg.setAttribute('aria-hidden', 'true');
  document.body.append(svg);
  const make = (name, a) => { const el = document.createElementNS(NS, name); for (const k in a) el.setAttribute(k, a[k]); return el; };

  function paintMap(w, h, at) {
    const c = document.createElement('canvas');
    c.width = w; c.height = h;
    const g = c.getContext('2d'), img = g.createImageData(w, h);
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
      const [r, gg, b, a] = at(x + 0.5 - w / 2, y + 0.5 - h / 2), i = (y * w + x) * 4;
      img.data[i] = r; img.data[i + 1] = gg; img.data[i + 2] = b; img.data[i + 3] = a;
    }
    g.putImageData(img, 0, 0);
    return c.toDataURL();
  }
  /** 圆角矩形上某点离边缘的距离和朝外的方向。 */
  function edge(px, py, w, h, r) {
    const qx = Math.abs(px) - (w / 2 - r), qy = Math.abs(py) - (h / 2 - r);
    const ox = Math.max(qx, 0), oy = Math.max(qy, 0), len = Math.hypot(ox, oy);
    const depth = r - len - Math.min(Math.max(qx, qy), 0);
    if (len > 0) return [depth, (ox / len) * Math.sign(px), (oy / len) * Math.sign(py)];
    return qx > qy ? [depth, Math.sign(px), 0] : [depth, 0, Math.sign(py)];
  }
  const code = (nx, ny, k) => [127.5 - nx * k * 127, 127.5 - ny * k * 127, 128, 255];
  const rimMap = (w, h, r, band) => paintMap(w, h, (x, y) => { const [d, nx, ny] = edge(x, y, w, h, r); return code(nx, ny, d >= band || d < 0 ? 0 : Math.pow(1 - d / band, 2)); });
  const rimMask = (w, h, r, band) => paintMap(w, h, (x, y) => { const [d] = edge(x, y, w, h, r); return [0, 0, 0, 255 * clamp(1.5 - d / (band * 0.42), 0, 1)]; });
  /** 玻璃珠：整块放大，靠边再猛地收一下。 */
  const ballMap = (n) => paintMap(n, n, (x, y) => {
    const d = Math.hypot(x, y) / (n / 2) || 1e-6, e = clamp((d - 0.7) / 0.3, 0, 1);
    return code((x / (n / 2)) / d, (y / (n / 2)) / d, Math.min(1, d * 0.42 + e * e * 0.55));
  });

  const picture = (href, w, h, result) => make('feImage', { href, x: 0, y: 0, width: w, height: h, result, preserveAspectRatio: 'none' });
  const shell = (id, w, h) => make('filter', { id, x: 0, y: 0, width: w, height: h, filterUnits: 'userSpaceOnUse', 'color-interpolation-filters': 'sRGB' });
  const only = ['1 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 1 0', '0 0 0 0 0  0 1 0 0 0  0 0 0 0 0  0 0 0 1 0', '0 0 0 0 0  0 0 0 0 0  0 0 1 0 0  0 0 0 1 0'];
  /** 红绿蓝弯折略有不同，边缘带一点点彩。 */
  function bend(f, source, scale, spread, result) {
    const moves = only.map((values, i) => {
      const d = make('feDisplacementMap', { in: source, in2: 'map', scale: scale * (1 + (i - 1) * spread), xChannelSelector: 'R', yChannelSelector: 'G', result: result + 'd' + i });
      f.append(d, make('feColorMatrix', { in: result + 'd' + i, type: 'matrix', values, result: result + i }));
      return d;
    });
    f.append(make('feComposite', { in: result + 0, in2: result + 1, operator: 'arithmetic', k1: 0, k2: 1, k3: 1, k4: 0, result: result + 'rg' }));
    f.append(make('feComposite', { in: result + 'rg', in2: result + 2, operator: 'arithmetic', k1: 0, k2: 1, k3: 1, k4: 0, result }));
    return moves;
  }

  const plates = new Map();
  function plate(w, h, r, soft) {
    const key = [w, h, r, soft].join('x');
    if (plates.has(key)) return plates.get(key);
    const band = Math.min(26, h / 2.1), id = 'plate' + plates.size, f = shell(id, w, h);
    f.append(picture(rimMap(w, h, r, band), w, h, 'map'), picture(rimMask(w, h, r, band), w, h, 'rim'));
    f.append(make('feGaussianBlur', { in: 'SourceGraphic', stdDeviation: soft, result: 'soft' }));
    // 大块底板的边也磨开，不然两侧会漏出一排断字
    f.append(make('feGaussianBlur', { in: 'SourceGraphic', stdDeviation: soft > 8 ? 5 : 0.9, result: 'crisp' }));
    bend(f, 'crisp', band * 0.8, 0.03, 'bent');
    f.append(make('feComposite', { in: 'bent', in2: 'rim', operator: 'in', result: 'ring' }));
    const merge = make('feMerge', {});
    merge.append(make('feMergeNode', { in: 'soft' }), make('feMergeNode', { in: 'ring' }));
    f.append(merge); svg.append(f);
    plates.set(key, id);
    return id;
  }

  const Glass = {
    refract,
    get on() { return document.documentElement.dataset.glass !== 'off'; },
    paint(el, soft) {
      const w = el.offsetWidth, h = el.offsetHeight;
      if (!Glass.on || !w || !h) { el.style.backdropFilter = ''; return; }
      const r = Math.min(parseFloat(getComputedStyle(el).borderTopLeftRadius) || 0, w / 2, h / 2);
      el.style.backdropFilter = refract ? `url(#${plate(w, h, r, soft)}) saturate(1.5)` : `blur(${soft * 3}px) saturate(1.4)`;
    },
  };

  /** 选项之间的水滴：中间几乎不变，字还能读，只弯边缘。 */
  const pillMap = () => rimMap(184, 152, 76, 58);
  const maps = {};
  let count = 0;
  const spring = (k, c) => ({ at: 0, v: 0, to: 0, step(dt) { this.v += (k * (this.to - this.at) - c * this.v) * dt; this.at += this.v * dt; }, stop() { this.at = this.to; this.v = 0; } });

  class Drop {
    /** rest：不动时浮起多少（0 只是一块浅底，线上的珠子始终是玻璃）。
        ride：给定横坐标返回纵坐标，珠子沿着线走时用。
        clear：停下来就不折射，只留玻璃边，压在图上时用，免得把实心块的边弄花。 */
    constructor(name, { rest = 0, grow = [22, 16], ride = null, ball = false, clear = false } = {}) {
      this.el = document.createElement('i');
      this.el.className = 'drop ' + name;
      this.el.setAttribute('aria-hidden', 'true');
      this.el.hidden = true;
      Object.assign(this, { rest, grow, ride, ball, clear, held: false, ready: false });
      this.x = spring(380, 30); this.y = spring(380, 30);
      this.w = spring(420, 34); this.h = spring(420, 34);
      this.lift = spring(520, 38); this.pull = spring(620, 22);
      this.all = [this.x, this.y, this.w, this.h, this.lift, this.pull];
    }
    hide() { this.el.hidden = true; this.ready = false; this.held = false; }
    /** 目标：中心点和大小。rigid 为真时直接贴过去。 */
    to(x, y, w, h, rigid) {
      this.x.to = x; this.y.to = y; this.w.to = w; this.h.to = h;
      this.el.hidden = false;
      if (!this.ready || still.matches) {
        this.lift.to = this.rest; this.pull.to = 0;
        this.all.forEach((s) => s.stop()); this.ready = true;
      } else if (rigid) { this.x.stop(); this.y.stop(); }
      this.draw(); this.run();
    }
    hold(on) { this.held = on; this.run(); }
    run() {
      if (this.frame || !this.ready || still.matches) return;
      let last = performance.now();
      const tick = (now) => {
        this.frame = 0;
        if (!this.ready) return;
        let left = clamp((now - last) / 1000, 0, 0.05);
        last = now;
        const gap = () => Math.hypot(this.x.to - this.x.at, this.ride ? 0 : this.y.to - this.y.at);
        while (left > 0) {
          const dt = Math.min(left, 1 / 240);
          left -= dt;
          this.lift.to = this.held ? 1 : gap() > this.w.at * 0.14 ? Math.max(this.rest, 0.9) : this.rest;
          this.pull.to = clamp(Math.abs(this.x.v) / 2400, 0, 0.32);
          this.all.forEach((s) => s.step(dt));
        }
        const busy = this.held || this.all.some((s) => Math.abs(s.to - s.at) > 0.02 || Math.abs(s.v) > 0.5);
        if (!busy) this.all.forEach((s) => s.stop());
        this.draw();
        if (busy) this.frame = requestAnimationFrame(tick);
      };
      this.frame = requestAnimationFrame(tick);
    }
    draw() {
      const up = clamp(this.lift.at, 0, 1.1), pull = clamp(this.pull.at, -0.12, 0.38), s = this.el.style;
      const w = (this.w.at + this.grow[0] * up) * (1 + pull), h = (this.h.at + this.grow[1] * up) * (1 - pull * 0.4);
      const y = this.ride ? this.ride(this.x.at) : this.y.at;
      s.width = w.toFixed(2) + 'px'; s.height = h.toFixed(2) + 'px';
      s.transform = `translate(${(this.x.at - w / 2).toFixed(2)}px, ${(y - h / 2).toFixed(2)}px)`;
      s.setProperty('--up', clamp(up, 0, 1).toFixed(3));
      s.backdropFilter = refract && up > 0.03 ? this.lens(w, h, up) : up > 0.03 ? 'blur(1.5px) saturate(1.3)' : 'none';
    }
    lens(w, h, up) {
      if (this.clear) up = Math.max(0, up - this.rest) / (1 - this.rest);
      if (up < 0.02) return 'none';
      if (!this.filter) {
        const kind = this.ball ? 'ball' : 'pill';
        maps[kind] = maps[kind] || (this.ball ? ballMap(160) : pillMap());
        const id = 'drop' + count++, f = shell(id, w, h), map = picture(maps[kind], w, h, 'map');
        f.append(map);
        const moves = bend(f, 'SourceGraphic', h, 0.035, 'bent');
        f.append(make('feGaussianBlur', { in: 'bent', stdDeviation: 0.3 }));
        svg.append(f);
        this.filter = { id, f, map, moves };
      }
      const { id, f, map, moves } = this.filter;
      for (const el of [f, map]) { el.setAttribute('width', w.toFixed(1)); el.setAttribute('height', h.toFixed(1)); }
      const power = this.ball ? h * 0.86 * Math.min(1, up * up) : Math.min(22, h * 0.34) * Math.min(1, up);
      moves.forEach((d, i) => d.setAttribute('scale', (power * (1 + (i - 1) * 0.035)).toFixed(2)));
      return `url(#${id})`;
    }
  }

  window.FT.Glass = Glass;
  window.FT.Drop = Drop;
})();
