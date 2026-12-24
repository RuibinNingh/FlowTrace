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

  function filterFor(w, h, r) {
    const key = [w, h, r].join('x');
    if (cache.has(key)) return cache.get(key);
    // 最大位移是边缘带的一半：再大取样方向会倒转，背后的字会重复出现
    const band = Math.min(30, h / 2.1), c = document.createElement('canvas');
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
        img.data[i] = 127.5 - nx * k * 127; img.data[i + 1] = 127.5 - ny * k * 127;
        img.data[i + 2] = 128; img.data[i + 3] = 255;
      }
    }
    g.putImageData(img, 0, 0);
    const id = 'lg' + cache.size, f = document.createElementNS(NS, 'filter');
    const set = (el, a) => { for (const k in a) el.setAttribute(k, a[k]); return el; };
    set(f, { id, x: 0, y: 0, width: w, height: h, filterUnits: 'userSpaceOnUse', 'color-interpolation-filters': 'sRGB' });
    const map = set(document.createElementNS(NS, 'feImage'), { href: c.toDataURL(), x: 0, y: 0, width: w, height: h, result: 'map', preserveAspectRatio: 'none' });
    const blur = set(document.createElementNS(NS, 'feGaussianBlur'), { in: 'SourceGraphic', stdDeviation: 2.2, result: 'soft' });
    const bend = set(document.createElementNS(NS, 'feDisplacementMap'), { in: 'soft', in2: 'map', scale: band, xChannelSelector: 'R', yChannelSelector: 'G' });
    f.append(map, blur, bend); svg.append(f);
    cache.set(key, id);
    return id;
  }

  window.FT_GLASS = {
    refract,
    paint(root, mode) {
      // 电脑端只有悬浮工具条和菜单是玻璃；弹窗、记一笔和提示仍是纸面
      const wide = root.clientWidth >= 880, used = wide ? '.ft-month, .up-tools, .ft-menu' : '.ft-tabbar, .ft-sheet, .ft-menu, .ft-dialog, .ft-toast';
      root.querySelectorAll('.ft-month, .up-tools, .ft-tabbar, .ft-sheet, .ft-menu, .ft-dialog, .ft-toast').forEach((el) => {
        const w = el.offsetWidth, h = el.offsetHeight;
        if (mode !== 'on' || !w || !h || !el.matches(used)) { el.style.backdropFilter = ''; return; }
        const big = el.matches('.ft-sheet, .ft-dialog');
        const r = Math.min(parseFloat(getComputedStyle(el).borderTopLeftRadius) || 0, w / 2, h / 2);
        el.style.backdropFilter = refract ? `url(#${filterFor(w, h, r)}) blur(${big ? 12 : !wide ? 1 : el.matches('.ft-menu') ? 5 : 2.5}px) saturate(1.5)` : 'blur(18px) saturate(1.5)';
      });
    },
  };
})();
