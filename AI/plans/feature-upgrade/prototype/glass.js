/* 液态玻璃的网页演示：按元素尺寸生成折射图，再用 SVG 滤镜弯折背后的画面。
   只有 Chromium 支持这种写法，其他浏览器自动用磨砂。正式版在 Flutter 里用着色器实现。 */
(function () {
  'use strict';
  const NS = 'http://www.w3.org/2000/svg';
  const refract = !!window.chrome && CSS.supports('backdrop-filter', 'url(#x)');
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('style', 'position:absolute;width:0;height:0');
  svg.setAttribute('aria-hidden', 'true');
  document.body.append(svg);
  const cache = new Map();
  const make = (name, a) => { const el = document.createElementNS(NS, name); for (const k in a) el.setAttribute(k, a[k]); return el; };

  /* 按圆角矩形算每个点的弯折方向；rim 为真时画边缘遮罩，只让边缘保持清晰 */
  function mapFor(w, h, r, band, rim) {
    const c = document.createElement('canvas');
    c.width = w; c.height = h;
    const g = c.getContext('2d'), img = g.createImageData(w, h);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const px = x + 0.5 - w / 2, py = y + 0.5 - h / 2;
        const qx = Math.abs(px) - (w / 2 - r), qy = Math.abs(py) - (h / 2 - r);
        const ox = Math.max(qx, 0), oy = Math.max(qy, 0), len = Math.hypot(ox, oy);
        const depth = r - len - Math.min(Math.max(qx, qy), 0); // 离边缘的距离
        let nx = 0, ny = 0;
        if (len > 0) { nx = (ox / len) * Math.sign(px); ny = (oy / len) * Math.sign(py); }
        else if (qx > qy) nx = Math.sign(px); else ny = Math.sign(py);
        const k = depth >= band || depth < 0 ? 0 : Math.pow(1 - depth / band, 2);
        const i = (y * w + x) * 4;
        if (rim) { img.data[i + 3] = 255 * Math.min(1, Math.max(0, 1.5 - depth / (band * 0.42))); continue; }
        img.data[i] = 127.5 - nx * k * 127; img.data[i + 1] = 127.5 - ny * k * 127;
        img.data[i + 2] = 128; img.data[i + 3] = 255;
      }
    }
    g.putImageData(img, 0, 0);
    return c.toDataURL();
  }
  const picture = (href, w, h, result) => make('feImage', { href, x: 0, y: 0, width: w, height: h, result, preserveAspectRatio: 'none' });
  const shell = (id, w, h) => make('filter', { id, x: 0, y: 0, width: w, height: h, filterUnits: 'userSpaceOnUse', 'color-interpolation-filters': 'sRGB' });
  /* 红绿蓝弯折的程度略有不同，边缘会带一点彩色 */
  function bend(f, source, scale, spread, result) {
    const parts = ['1 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 1 0', '0 0 0 0 0  0 1 0 0 0  0 0 0 0 0  0 0 0 1 0', '0 0 0 0 0  0 0 0 0 0  0 0 1 0 0  0 0 0 1 0'];
    const moves = parts.map((values, i) => {
      const d = make('feDisplacementMap', { in: source, in2: 'map', scale: scale * (1 + (i - 1) * spread), xChannelSelector: 'R', yChannelSelector: 'G', result: result + 'd' + i });
      f.append(d, make('feColorMatrix', { in: result + 'd' + i, type: 'matrix', values, result: result + i }));
      return d;
    });
    f.append(make('feComposite', { in: result + 0, in2: result + 1, operator: 'arithmetic', k1: 0, k2: 1, k3: 1, k4: 0, result: result + 'rg' }));
    f.append(make('feComposite', { in: result + 'rg', in2: result + 2, operator: 'arithmetic', k1: 0, k2: 1, k3: 1, k4: 0, result }));
    return moves;
  }

  function filterFor(w, h, r, clear) {
    const key = [w, h, r, clear].join('x');
    if (cache.has(key)) return cache.get(key);
    // 最大位移是边缘带的一半：再大取样方向会倒转，背后的字会重复出现
    const band = Math.min(30, h / 2.1), id = 'lg' + cache.size, f = shell(id, w, h);
    f.append(picture(mapFor(w, h, r, band), w, h, 'map'));
    if (clear) {
      // 导航：中间磨开，字才看得清；边缘清晰，能看出弯折
      f.append(picture(mapFor(w, h, r, band, true), w, h, 'rim'));
      f.append(make('feGaussianBlur', { in: 'SourceGraphic', stdDeviation: 5, result: 'soft' }));
      f.append(make('feGaussianBlur', { in: 'SourceGraphic', stdDeviation: 0.5, result: 'crisp' }));
      bend(f, 'crisp', band * 0.8, 0.03, 'bent');
      f.append(make('feGaussianBlur', { in: 'bent', stdDeviation: 0.6, result: 'edge' }));
      f.append(make('feComposite', { in: 'edge', in2: 'rim', operator: 'in', result: 'ring' }));
      const merge = make('feMerge', {});
      merge.append(make('feMergeNode', { in: 'soft' }), make('feMergeNode', { in: 'ring' }));
      f.append(merge);
    } else {
      f.append(make('feGaussianBlur', { in: 'SourceGraphic', stdDeviation: 2.2, result: 'soft' }));
      f.append(make('feDisplacementMap', { in: 'soft', in2: 'map', scale: band, xChannelSelector: 'R', yChannelSelector: 'G' }));
    }
    svg.append(f);
    cache.set(key, id);
    return id;
  }

  /* 水滴每帧都在变形：折射图只画一次，之后只拉伸图和改弯折程度 */
  let drop = null;
  function lens(w, h, up) {
    if (!drop) {
      const f = shell('lg-drop', w, h), map = picture(mapFor(184, 152, 76, 58), w, h, 'map');
      f.append(map);
      drop = { f, map, moves: bend(f, 'SourceGraphic', 24, 0.045, 'bent') };
      f.append(make('feGaussianBlur', { in: 'bent', stdDeviation: 0.35 })); // 抹掉弯折处的锯齿
      svg.append(f);
    }
    for (const el of [drop.f, drop.map]) { el.setAttribute('width', w.toFixed(1)); el.setAttribute('height', h.toFixed(1)); }
    drop.moves.forEach((d, i) => d.setAttribute('scale', (24 * up * (1 + (i - 1) * 0.045)).toFixed(2)));
    return `url(#lg-drop) saturate(${(1 + 0.3 * up).toFixed(2)})`;
  }

  window.FT_GLASS = {
    refract,
    lens,
    paint(root, mode) {
      // 电脑端只有悬浮工具条和菜单是玻璃；弹窗、记一笔和提示仍是纸面
      const wide = root.clientWidth >= 880, used = wide ? '.ft-month, .up-tools, .ft-menu' : '.ft-tabbar, .ft-sheet, .ft-menu, .ft-dialog, .ft-toast';
      root.querySelectorAll('.ft-month, .up-tools, .ft-tabbar, .ft-sheet, .ft-menu, .ft-dialog, .ft-toast').forEach((el) => {
        const w = el.offsetWidth, h = el.offsetHeight;
        if (mode !== 'on' || !w || !h || !el.matches(used)) { el.style.backdropFilter = ''; return; }
        const big = el.matches('.ft-sheet, .ft-dialog');
        const r = Math.min(parseFloat(getComputedStyle(el).borderTopLeftRadius) || 0, w / 2, h / 2);
        const nav = el.matches('.ft-tabbar');
        if (nav && refract) { el.style.backdropFilter = `url(#${filterFor(w, h, r, true)}) saturate(1.6)`; return; }
        el.style.backdropFilter = refract ? `url(#${filterFor(w, h, r)}) blur(${big ? 12 : !wide ? 1 : el.matches('.ft-menu') ? 5 : 2.5}px) saturate(1.5)` : 'blur(18px) saturate(1.5)';
      });
    },
  };
})();
