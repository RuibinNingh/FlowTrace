/* 手机底部导航的玻璃水滴：停下时是一块浅色底，切换或按住拖动时浮起成透镜，滑过去再落下。
   位置、浮起和拉伸各用一个弹簧；透镜叠在导航上方，所以会折射导航里的字和后面的账单。 */
(function () {
  'use strict';
  const G = window.FT_GLASS;
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const spring = (at, k, c) => ({ at, v: 0, to: at, step(dt) { this.v += (k * (this.to - this.at) - c * this.v) * dt; this.at += this.v * dt; } });

  window.FT_LENS = class {
    constructor(app) {
      this.app = app;
      this.bar = app.tabbar;
      this.el = document.createElement('div');
      this.el.className = 'up-lens';
      this.el.setAttribute('aria-hidden', 'true');
      this.bar.after(this.el);
      this.x = spring(0, 380, 30);
      this.lift = spring(0, 520, 38);
      this.pull = spring(0, 620, 22); // 阻尼小，停下时会轻轻回弹
      this.bar.addEventListener('pointerdown', (e) => this.down(e));
      this.bar.addEventListener('pointermove', (e) => this.move(e));
      this.bar.addEventListener('pointerup', (e) => this.up(e));
      this.bar.addEventListener('pointercancel', () => { this.held = false; this.sync(); });
    }
    get on() { return this.app.tweaks.glass !== 'off' && !this.app.desktop && this.bar.offsetWidth > 0; }
    get still() { return this.app.tweaks.motion === 'off' || matchMedia('(prefers-reduced-motion: reduce)').matches; }
    get tabs() { return [...this.bar.querySelectorAll('.ft-tab')]; }
    mid(tab) { return tab.offsetLeft + tab.offsetWidth / 2; }

    /* 每次界面重画后调用：导航按钮是新的，位置要重新对上 */
    sync() {
      const show = this.on && !this.app.s.overlay;
      this.el.hidden = !show;
      if (!show) { this.held = false; this.ready = false; return; }
      const tabs = this.tabs, tab = tabs.find((t) => t.classList.contains('is-active'));
      this.w = tabs[0].offsetWidth; this.h = tabs[0].offsetHeight;
      if (!this.held) this.x.to = this.mid(tab);
      if (!this.ready || this.still) {
        this.x.at = this.x.to; this.x.v = 0;
        this.lift.at = this.lift.v = this.pull.at = this.pull.v = 0;
        this.ready = true;
      }
      this.draw();
      this.run();
    }
    run() {
      if (this.frame || this.still) return;
      let last = performance.now();
      const tick = (now) => {
        this.frame = 0;
        if (!this.ready) return;
        let left = clamp((now - last) / 1000, 0, 0.05);
        last = now;
        while (left > 0) {
          const dt = Math.min(left, 1 / 240);
          left -= dt;
          this.x.step(dt);
          this.lift.to = this.held || Math.abs(this.x.to - this.x.at) > this.w * 0.12 ? 1 : 0;
          this.lift.step(dt);
          this.pull.to = clamp(Math.abs(this.x.v) / 2400, 0, 0.34);
          this.pull.step(dt);
        }
        const busy = this.held || Math.abs(this.x.to - this.x.at) > 0.1 || Math.abs(this.x.v) > 2 || Math.abs(this.lift.at) > 0.004 || Math.abs(this.pull.at) > 0.004;
        if (!busy) { this.x.at = this.x.to; this.x.v = this.lift.at = this.lift.v = this.pull.at = this.pull.v = 0; }
        this.draw();
        if (busy) this.frame = requestAnimationFrame(tick);
      };
      this.frame = requestAnimationFrame(tick);
    }
    draw() {
      const up = clamp(this.lift.at, 0, 1.1), pull = clamp(this.pull.at, -0.12, 0.4);
      const w = (this.w + 24 * up) * (1 + pull), h = (this.h + 20 * up) * (1 - pull * 0.42);
      const s = this.el.style, liquid = this.app.tweaks.glass === 'on' && G.refract;
      s.width = w + 'px'; s.height = h + 'px'; s.borderRadius = h / 2 + 'px';
      s.transform = `translate(${this.bar.offsetLeft + this.x.at - w / 2}px, ${this.bar.offsetTop + this.bar.offsetHeight / 2 - h / 2}px)`;
      s.setProperty('--up', liquid ? clamp(up, 0, 1) : 0);
      s.backdropFilter = liquid && up > 0.02 ? G.lens(w, h, up) : 'none';
      this.bar.style.setProperty('--up', clamp(up, 0, 1));
      this.tabs.forEach((t) => {
        const near = clamp(1 - Math.abs(this.mid(t) - this.x.at) / (this.w * 0.8), 0, 1);
        t.style.setProperty('--near', near.toFixed(3));
        t.style.setProperty('--grow', (1 + near * 0.16 * clamp(up, 0, 1)).toFixed(3));
      });
    }

    /* 按下就浮起并跟着手指走，松手落到最近的一项 */
    at(e) {
      const box = this.bar.getBoundingClientRect(), tabs = this.tabs;
      const x = (e.clientX - box.left) / (box.width / this.bar.offsetWidth);
      return clamp(x, this.mid(tabs[0]) - 6, this.mid(tabs.at(-1)) + 6);
    }
    down(e) {
      if (!this.on || e.button || e.target.closest('.ft-fab')) return;
      this.bar.setPointerCapture(e.pointerId);
      this.held = true;
      this.x.to = this.at(e);
      this.run();
    }
    move(e) { if (this.held) this.x.to = this.at(e); }
    up(e) {
      if (!this.held) return;
      const x = this.at(e), tab = this.tabs.reduce((a, b) => (Math.abs(this.mid(b) - x) < Math.abs(this.mid(a) - x) ? b : a));
      this.held = false;
      if (tab.classList.contains('is-active')) this.sync(); else tab.click();
    }
  };
})();
