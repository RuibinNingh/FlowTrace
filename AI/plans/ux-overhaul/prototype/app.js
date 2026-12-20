/* 流迹 UI 示例 v1 —— 应用原型（纯原生 JS，可离线打开） */
(function () {
  'use strict';

  const D = window.FT_DATA;
  const WEEK = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
  const ACC_GLYPH = { cmb: '招', wechat: '微', alipay: '支', cash: '现', credit: '信' };

  /* ---------- 图标（24 网格，1.7 描边） ---------- */
  const P = {
    plus: '<path d="M12 5v14M5 12h14"/>',
    search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/>',
    left: '<path d="M14.5 5.5L8 12l6.5 6.5"/>',
    right: '<path d="M9.5 5.5L16 12l-6.5 6.5"/>',
    down: '<path d="M6 9.5l6 6 6-6"/>',
    close: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    back: '<path d="M10.5 5.5L4 12l6.5 6.5M4.5 12H20"/>',
    arrow: '<path d="M5 12h13M13 6.5l5.5 5.5-5.5 5.5"/>',
    calendar: '<rect x="3.5" y="5" width="17" height="15" rx="3"/><path d="M3.5 10h17M8 3v4M16 3v4"/>',
    list: '<path d="M9 7h11M9 12h11M9 17h11"/><circle cx="4.75" cy="7" r=".9" fill="currentColor"/><circle cx="4.75" cy="12" r=".9" fill="currentColor"/><circle cx="4.75" cy="17" r=".9" fill="currentColor"/>',
    file: '<path d="M7 3.5h6.5L18.5 8.5V20.5H7z"/><path d="M13.5 3.5V8.5h5"/><path d="M12.75 18v-6M10.25 14.25l2.5-2.5 2.5 2.5"/>',
    more: '<circle cx="6" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="18" cy="12" r="1.3" fill="currentColor"/>',
    backspace: '<path d="M9 6h11v12H9l-5.5-6z"/><path d="M12.5 9.75l4.5 4.5M17 9.75l-4.5 4.5"/>',
    copy: '<rect x="8.5" y="8.5" width="11" height="11" rx="2.5"/><path d="M15.5 8.5V6a1.5 1.5 0 0 0-1.5-1.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5"/>',
    trash: '<path d="M5 7h14M10 7V5h4v2M7 7l1 12.5h8L17 7"/>',
    swap: '<path d="M7 7h12M15.5 3.5L19 7l-3.5 3.5M17 17H5M8.5 13.5L5 17l3.5 3.5"/>',
  };
  function icon(name, size = 20, sw = 1.7) {
    return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${P[name]}</svg>`;
  }

  /* ---------- 格式化 ---------- */
  const esc = (s) =>
    String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const yuan = (minor) =>
    (Math.abs(minor) / 100).toLocaleString('zh-CN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const short = (minor) => {
    const v = Math.abs(minor) / 100;
    if (v >= 10000) return (v / 10000).toFixed(1).replace(/\.0$/, '') + '万';
    if (v >= 1000) return (v / 1000).toFixed(1).replace(/\.0$/, '') + 'k';
    return String(Math.round(v));
  };
  function heroMoney(minor) {
    const [i, d] = yuan(minor).split('.');
    return `<span class="cur">${minor < 0 ? '−' : ''}¥</span>${i}<span class="dec">.${d}</span>`;
  }
  function signed(t) {
    if (t.kind === 'income' || t.kind === 'refund') return '+' + yuan(t.amount);
    return '−' + yuan(t.amount);
  }
  const parseDate = (s) => {
    const [y, m, d] = s.split('-').map(Number);
    return new Date(y, m - 1, d);
  };
  const isoDate = (dt) =>
    `${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, '0')}-${String(dt.getDate()).padStart(2, '0')}`;
  const md = (s) => {
    const d = parseDate(s);
    return `${d.getMonth() + 1}月${d.getDate()}日`;
  };
  const weekday = (s) => WEEK[parseDate(s).getDay()];
  function dayName(s) {
    const diff = Math.round((parseDate(D.TODAY) - parseDate(s)) / 86400000);
    if (diff === 0) return '今天';
    if (diff === 1) return '昨天';
    return md(s);
  }
  const monthNum = (m) => Number(m.slice(5, 7));
  function shiftMonth(m, delta) {
    const d = new Date(Number(m.slice(0, 4)), monthNum(m) - 1 + delta, 1);
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
  }
  const daysIn = (m) => new Date(Number(m.slice(0, 4)), monthNum(m), 0).getDate();

  function totals(list) {
    let exp = 0;
    let inc = 0;
    let ref = 0;
    list.forEach((t) => {
      if (t.kind === 'expense') exp += t.amount;
      else if (t.kind === 'income') inc += t.amount;
      else if (t.kind === 'refund') ref += t.amount;
    });
    return { exp: exp - ref, inc, net: inc - (exp - ref), ref };
  }
  function sumLine(t) {
    return [
      t.exp > 0 ? `支出 <span class="num">${yuan(t.exp)}</span>` : '',
      t.exp < 0 ? `退款 <span class="num">${yuan(t.ref)}</span>` : '',
      t.inc ? `收入 <span class="num">${yuan(t.inc)}</span>` : '',
    ]
      .filter(Boolean)
      .join('　');
  }
  function niceCeil(v) {
    if (v <= 0) return 100;
    const p = Math.pow(10, Math.floor(Math.log10(v)));
    for (const m of [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) if (m * p >= v + 1e-9) return m * p;
    return 10 * p;
  }

  /* ---------- 钱迹示例统计 ---------- */
  const Q = D.qianji;
  const qStats = {};
  Q.rows.forEach((r) => {
    const s = (qStats[r.key] ||= { n: 0, sum: 0 });
    s.n++;
    if (r.kind !== 'refund') s.sum += r.amount;
  });
  const qDates = Q.rows.map((r) => r.date).sort();
  const qRange = `${md(qDates[0])} – ${md(qDates[qDates.length - 1])}`;
  const srcName = (key) => key.split(' · ')[1];
  const srcKind = (key) => (key.startsWith('收入') ? 'income' : 'expense');

  function freshImport() {
    return { step: 'choose', book: 'daily', mapping: Q.mapping.map((m) => ({ ...m })), filter: 'all', phase: 0, busy: false, flash: null, batch: null };
  }

  function initialState() {
    return {
      tab: 'home',
      page: null,
      homeView: 'list',
      month: D.TODAY.slice(0, 7),
      selDay: D.TODAY,
      cats: D.categories.map((c) => ({ ...c })),
      txs: D.transactions.map((t) => ({ ...t })),
      sync: 'synced',
      overlay: null,
      newIds: [],
      banner: null,
      imp: freshImport(),
      records: [],
    };
  }

  let lastActiveApp = null;

  /* =================================================================
     应用实例
     ================================================================= */
  class FlowApp {
    constructor(host, tweaks) {
      this.host = host;
      this.timers = [];
      host.innerHTML = `<div class="ft-app">
        <aside class="ft-side"></aside>
        <main class="ft-main"></main>
        <nav class="ft-tabbar" aria-label="主导航"></nav>
        <div class="ft-overlay-host"></div>
        <div class="ft-toast-host" aria-live="polite"></div>
      </div>`;
      this.el = host.firstElementChild;
      this.side = this.el.querySelector('.ft-side');
      this.main = this.el.querySelector('.ft-main');
      this.tabbar = this.el.querySelector('.ft-tabbar');
      this.overlayHost = this.el.querySelector('.ft-overlay-host');
      this.toastHost = this.el.querySelector('.ft-toast-host');
      this.el.addEventListener('click', (e) => this.onClick(e));
      this.el.addEventListener('input', (e) => this.onInput(e));
      this.el.addEventListener('pointerdown', () => (lastActiveApp = this));
      this.el.addEventListener('pointerover', (e) => this.onChartHover(e));
      this.el.addEventListener('focusin', (e) => this.onChartHover(e));
      this.el.addEventListener('pointerout', (e) => this.onChartOut(e));
      this.el.addEventListener('dragover', (e) => this.onDrag(e, true));
      this.el.addEventListener('dragleave', (e) => this.onDrag(e, false));
      this.el.addEventListener('drop', (e) => {
        if (!e.target.closest('.ft-drop')) return;
        e.preventDefault();
        this.startReading();
      });
      this.setTweaks(tweaks);
      this.reset();
    }

    reset() {
      this.clearTimers();
      this.s = initialState();
      this.lastKey = null;
      this.lastOverlayKey = null;
      this.toastHost.innerHTML = '';
      this.overlayHost.innerHTML = '';
      this.entry = null;
      this.render();
    }

    setTweaks(t) {
      this.tweaks = t;
      const a = this.el.dataset;
      a.theme = t.theme;
      a.accent = t.accent;
      a.ground = t.ground;
      a.density = t.density;
      a.motion = t.motion;
    }

    get desktop() {
      return this.host.clientWidth >= 880;
    }

    schedule(fn, ms) {
      const id = setTimeout(() => {
        this.timers = this.timers.filter((x) => x !== id);
        fn();
      }, ms);
      this.timers.push(id);
    }
    clearTimers() {
      this.timers.forEach(clearTimeout);
      this.timers = [];
    }

    set(patch) {
      Object.assign(this.s, patch);
      this.render();
    }
    setImp(patch) {
      Object.assign(this.s.imp, patch);
      this.render();
    }

    cat(id) {
      return this.s.cats.find((c) => c.id === id);
    }

    /* ---------- 渲染 ---------- */
    screenKey() {
      const s = this.s;
      if (s.page && s.page !== 'import') return s.page;
      if (s.page === 'import') return 'import:' + (s.imp.step === 'importing' ? 'preview' : s.imp.step);
      return s.tab + ':' + (s.tab === 'home' ? s.month + ':' + s.homeView : s.tab === 'stats' ? s.month : '');
    }

    render() {
      const s = this.s;
      this.el.classList.toggle('is-pushed', !!s.page);
      this.side.innerHTML = this.renderSide();
      this.tabbar.innerHTML = this.renderTabbar();

      const key = this.screenKey();
      const same = key === this.lastKey;
      const scroll = this.main.scrollTop;
      const html = s.page === 'import' ? this.renderImport() : s.page ? this.renderTools() : this[{ home: 'renderHome', stats: 'renderStats', assets: 'renderAssets', me: 'renderMe' }[s.tab]]();
      this.main.innerHTML = `<div class="ft-screen${same ? ' no-anim' : ''}${this.goingBack && !same ? ' is-back' : ''}">${html}</div>`;
      this.main.scrollTop = same ? scroll : 0;
      this.goingBack = false;
      this.lastKey = key;
      if (this.renderedNew) {
        this.renderedNew = false;
        this.schedule(() => (this.s.newIds = []), 950);
      }

      const ov = s.overlay;
      const okey = ov ? ov.type + ':' + (ov.id || ov.key || '') : null;
      if (okey !== this.lastOverlayKey) {
        this.overlayHost.innerHTML = ov ? this.renderOverlay(ov) : '';
        this.lastOverlayKey = okey;
        if (ov && ov.type === 'entry') this.paintEntry();
        const focus = this.overlayHost.querySelector('[data-autofocus]');
        if (focus && this.desktop) focus.focus();
      }
    }

    renderSide() {
      const s = this.s;
      const item = (tab, label) =>
        `<button class="ft-side-item${!s.page && s.tab === tab ? ' is-active' : ''}" data-act="tab" data-arg="${tab}">${label}</button>`;
      return `
        <div class="ft-brand"><img src="../../../../apps/flowtrace/assets/branding/flowtrace-icon.png" alt="">流迹</div>
        <button class="ft-btn is-primary" data-act="entry">${icon('plus', 18, 2)}记一笔</button>
        ${item('home', '流水')}${item('stats', '统计')}${item('assets', '资产')}${item('me', '我的')}
        <div class="ft-side-label">工具</div>
        <button class="ft-side-item${s.page === 'import' ? ' is-active' : ''}" data-act="import">从钱迹导入</button>
        <div class="ft-side-foot">
          ${this.syncBadge()}
          <span>日常生活 · ruibin</span>
        </div>`;
    }

    renderTabbar() {
      const s = this.s;
      const tab = (t, label) =>
        `<button class="ft-tab${s.tab === t ? ' is-active' : ''}" data-act="tab" data-arg="${t}">${label}</button>`;
      return `${tab('home', '流水')}${tab('stats', '统计')}
        <button class="ft-fab" data-act="entry" aria-label="记一笔">${icon('plus', 22, 2)}</button>
        ${tab('assets', '资产')}${tab('me', '我的')}`;
    }

    syncBadge() {
      const n = this.s.sync === 'pending' ? 1 : 0;
      return `<span class="ft-sync${n ? ' is-pending' : ''}">${n ? '1 笔待同步' : '已同步'}</span>`;
    }

    monthNav() {
      const m = this.s.month;
      const atEnd = m >= D.TODAY.slice(0, 7);
      return `<div class="ft-month">
        <button class="ft-icon-btn" data-act="month" data-arg="-1" aria-label="上个月">${icon('left', 18)}</button>
        <span class="ft-month-label">${monthNum(m)}月<small class="ft-label" style="margin-left:6px">${m.slice(0, 4)}</small></span>
        <button class="ft-icon-btn" data-act="month" data-arg="1" aria-label="下个月" ${atEnd ? 'disabled style="opacity:.25"' : ''}>${icon('right', 18)}</button>
      </div>`;
    }

    /* ---------- 流水 ---------- */
    renderHome() {
      const s = this.s;
      const list = s.txs.filter((t) => t.date.startsWith(s.month));
      const tot = totals(list);
      const cal = s.homeView === 'calendar';
      const top = `<header class="ft-top">
          ${this.monthNav()}
          <span class="ft-spacer"></span>
          <span class="ft-mobile-only">${this.syncBadge()}</span>
          <button class="ft-icon-btn" data-act="view" aria-label="${cal ? '列表' : '日历'}">${icon(cal ? 'list' : 'calendar')}</button>
          <button class="ft-icon-btn" data-act="tool" data-arg="搜索账单" aria-label="搜索账单">${icon('search')}</button>
        </header>`;
      const banner = s.banner
        ? `<div class="ft-banner"><span>刚从钱迹导入 ${s.banner.count} 笔账单</span>
            <button class="ft-btn is-text" data-act="undo-ask">撤销</button>
            <button class="ft-icon-btn" style="width:30px;height:30px" data-act="banner-close" aria-label="关闭">${icon('close', 16)}</button></div>`
        : '';
      if (!list.length) {
        const imported = s.records.some((r) => r.status === 'done');
        return `${top}${banner}<div class="ft-empty">
            <div class="ft-label">${monthNum(s.month)}月</div>
            <div class="ft-empty-title">这个月还没有账单</div>
            <p>${imported ? '这个月份没有记录。' : '以前在钱迹记过账？把导出的文件导入进来，历史账单就都在这里了。'}</p>
            ${imported ? '' : `<button class="ft-btn is-primary" data-act="import">从钱迹导入</button>`}
            <button class="ft-btn is-text" data-act="entry">记一笔</button>
          </div>`;
      }
      const hero = this.heroBlock(`${monthNum(s.month)}月支出`, tot, s.month === D.TODAY.slice(0, 7));
      const body = cal ? this.calendar(list) : this.ledger(list);
      return `${top}${banner}
        <div class="ft-home">
          <div class="ft-home-list">${hero}${body}<div style="height:24px"></div></div>
          <aside class="ft-home-aside">
            ${hero}
            <div class="ft-section-title"><b>每日支出</b></div>
            ${this.chart(s.month, list, 'home')}
            <div class="ft-section-title"><b>花在哪儿</b><button class="ft-link" data-act="tab" data-arg="stats">全部统计</button></div>
            ${this.ranking(list, 4)}
          </aside>
        </div>`;
    }

    heroBlock(label, tot, withBudget) {
      const used = tot.exp / D.budget;
      const meter = withBudget
        ? `<div class="ft-meter${used > 1 ? ' is-over' : ''}">
            <div class="ft-meter-track"><div class="ft-meter-fill" style="width:${Math.min(used, 1) * 100}%"></div></div>
            <div class="ft-meter-text"><span>预算 ${yuan(D.budget)}</span><span class="num">${used > 1 ? '超出 ' + yuan(tot.exp - D.budget) : '还剩 ' + yuan(D.budget - tot.exp)}</span></div>
          </div>`
        : '';
      return `<section class="ft-hero">
          <div class="ft-label">${label}</div>
          <div class="ft-hero-num">${heroMoney(tot.exp)}</div>
          <div class="ft-kv">
            <div><span class="k">收入</span><span class="v num is-income">${yuan(tot.inc)}</span></div>
            <div><span class="k">结余</span><span class="v num">${tot.net < 0 ? '−' : ''}${yuan(tot.net)}</span></div>
          </div>
          ${meter}
        </section>`;
    }

    ledger(list) {
      const days = {};
      list.forEach((t) => (days[t.date] ||= []).push(t));
      return Object.keys(days)
        .sort()
        .reverse()
        .map((d) => {
          const rows = days[d].slice().reverse();
          const right = sumLine(totals(rows));
          const name = dayName(d);
          return `<div class="ft-day"><span><b>${name}</b>${name === md(d) ? weekday(d) : md(d) + ' ' + weekday(d)}</span><span>${right}</span></div>
            <div>${rows.map((x) => this.row(x)).join('')}</div>`;
        })
        .join('');
    }

    row(t, { button = true } = {}) {
      const c = this.cat(t.category) || { name: '未分类', glyph: '?', kind: 'expense' };
      const fresh = this.s.newIds.includes(t.id);
      if (fresh) this.renderedNew = true;
      const main = t.kind === 'refund' && t.refundOf ? `原支出 ${md(t.refundOf.date)} ${t.refundOf.note}` : t.note;
      const sub = [t.when, main, t.account ? D.accounts.find((a) => a.id === t.account)?.name : '']
        .filter(Boolean)
        .map(esc)
        .join(' · ');
      const tag = t.kind === 'refund' ? ' <span class="ft-tag">退款</span>' : '';
      const inner = `<span class="ft-tile${c.kind === 'income' ? ' is-income' : ''}">${esc(c.glyph)}</span>
        <span class="ft-row-main"><span class="ft-row-title">${esc(c.name)}${tag}</span><span class="ft-row-sub">${sub || '&nbsp;'}</span></span>
        <span class="ft-amt num${t.kind === 'income' ? ' is-income' : t.kind === 'refund' ? ' is-refund' : ''}">${signed(t)}</span>`;
      return button
        ? `<button class="ft-row${fresh ? ' is-new' : ''}" data-act="detail" data-id="${t.id}">${inner}</button>`
        : `<div class="ft-row">${inner}</div>`;
    }

    calendar(list) {
      const s = this.s;
      const m = s.month;
      const first = parseDate(m + '-01').getDay();
      const lead = (first + 6) % 7; // 周一开头
      const byDay = {};
      list.forEach((t) => {
        if (t.kind === 'expense') byDay[t.date] = (byDay[t.date] || 0) + t.amount;
        if (t.kind === 'refund') byDay[t.date] = (byDay[t.date] || 0) - t.amount;
      });
      const cells = [];
      for (let i = 0; i < lead; i++) cells.push('<span class="ft-cal-cell is-out"></span>');
      for (let d = 1; d <= daysIn(m); d++) {
        const iso = `${m}-${String(d).padStart(2, '0')}`;
        const cls = [iso === D.TODAY ? 'is-today' : '', iso > D.TODAY ? 'is-future' : '', iso === s.selDay ? 'is-selected' : ''].join(' ');
        cells.push(`<button class="ft-cal-cell ${cls}" data-act="day" data-arg="${iso}"><span class="num">${d}</span><small class="num">${byDay[iso] ? short(byDay[iso]) : ''}</small></button>`);
      }
      const sel = s.selDay.startsWith(m) ? s.selDay : null;
      const dayList = sel ? list.filter((t) => t.date === sel) : [];
      return `<div class="ft-cal">
          <div class="ft-cal-head">${['一', '二', '三', '四', '五', '六', '日'].map((w) => `<span>${w}</span>`).join('')}</div>
          <div class="ft-cal-grid">${cells.join('')}</div>
        </div>
        ${sel ? `<div class="ft-day"><span><b>${dayName(sel)}</b>${weekday(sel)}</span><span>${dayList.length ? dayList.length + ' 笔' : ''}</span></div>` : ''}
        ${dayList.length ? dayList.map((t) => this.row(t)).join('') : sel ? '<p class="ft-note" style="padding-top:16px">这天没有记账。</p>' : ''}`;
    }

    /* ---------- 图表 ---------- */
    chart(month, list, ctx) {
      const n = daysIn(month);
      const vals = new Array(n).fill(0);
      list.forEach((t) => {
        const i = Number(t.date.slice(8, 10)) - 1;
        if (t.kind === 'expense') vals[i] += t.amount;
        if (t.kind === 'refund') vals[i] -= t.amount;
      });
      const isCurrent = month === D.TODAY.slice(0, 7);
      const todayIdx = isCurrent ? Number(D.TODAY.slice(8, 10)) - 1 : -1;
      const sorted = vals.filter((v) => v > 0).sort((a, b) => b - a);
      const max = sorted[0] || 0;
      const second = sorted[1] || max;
      const clipped = max > second * 2.2 && sorted.length > 2;
      const cap = niceCeil((clipped ? second * 1.1 : max) / 100) * 100;
      const W = ctx === 'stats' && this.desktop ? 560 : this.desktop ? 340 : Math.max(300, this.host.clientWidth - 40);
      const H = 132;
      const top = 18;
      const left = 34;
      const plotW = W - left;
      const base = top + H;
      const slot = plotW / n;
      const bw = Math.min(24, Math.max(3, slot * 0.56));
      const r = Math.min(4, bw / 2);
      const y = (v) => base - (Math.min(v, cap) / cap) * H;
      let svg = '';
      [0, cap / 2, cap].forEach((tv) => {
        const ty = y(tv);
        svg += `<line class="grid" x1="${left}" x2="${W}" y1="${ty}" y2="${ty}"/>`;
        svg += `<text class="tick" x="${left - 8}" y="${ty + 3.5}" text-anchor="end">${(tv / 100).toLocaleString('zh-CN')}</text>`;
      });
      vals.forEach((v, i) => {
        const x = left + i * slot + (slot - bw) / 2;
        const future = isCurrent && i > todayIdx;
        if (v > 0) {
          const yt = Math.min(y(v), base - 1.5);
          const rr = Math.min(r, (base - yt) / 2);
          const cls = i === todayIdx ? 'bar is-hot' : 'bar';
          svg += `<path class="${cls}" data-bar="${i}" d="M${x},${base} V${yt + rr} Q${x},${yt} ${x + rr},${yt} H${x + bw - rr} Q${x + bw},${yt} ${x + bw},${yt + rr} V${base} Z"/>`;
          if (v > cap) {
            const by = yt + 10;
            svg += `<path d="M${x - 2},${by + 3} L${x + bw + 2},${by - 1} M${x - 2},${by + 7} L${x + bw + 2},${by + 3}" stroke="var(--ground)" stroke-width="2"/>`;
            svg += `<text class="tick" x="${x + bw + 5}" y="${yt + 8}" text-anchor="start" style="fill:var(--ink-2)">${yuan(v).replace(/\.00$/, '')}</text>`;
          }
        } else if (!future) {
          svg += `<rect class="bar is-dim" x="${x}" y="${base - 1.5}" width="${bw}" height="1.5" rx=".75"/>`;
        }
        svg += `<rect class="hit" data-i="${i}" data-v="${v}" data-d="${month}-${String(i + 1).padStart(2, '0')}" x="${left + i * slot}" y="${top}" width="${slot}" height="${H + 4}" tabindex="${future ? -1 : 0}" aria-label="${i + 1}日 支出 ${yuan(Math.max(v, 0))}"/>`;
      });
      [1, 8, 15, 22, 29].filter((d) => d <= n).forEach((d) => {
        const x = left + (d - 1) * slot + slot / 2;
        svg += `<text class="tick" x="${x}" y="${base + 16}" text-anchor="middle">${d}日</text>`;
      });
      return `<div class="ft-chart"><div style="position:relative" data-chart data-w="${W}" data-h="${base + 22}">
          <svg viewBox="0 0 ${W} ${base + 22}" role="img" aria-label="${monthNum(month)}月每日支出">${svg}</svg>
          <div class="ft-tip" hidden></div>
        </div></div>`;
    }

    onChartHover(e) {
      const hit = e.target.closest && e.target.closest('.hit');
      if (!hit) return;
      const wrap = hit.closest('[data-chart]');
      const tip = wrap.querySelector('.ft-tip');
      const i = Number(hit.dataset.i);
      const v = Number(hit.dataset.v);
      const W = Number(wrap.dataset.w);
      const Hh = Number(wrap.dataset.h);
      const x = Number(hit.getAttribute('x')) + Number(hit.getAttribute('width')) / 2;
      const bar = wrap.querySelector(`[data-bar="${i}"]`);
      wrap.querySelectorAll('.bar.is-hover').forEach((b) => b.classList.remove('is-hover', 'is-hot'));
      let topY = 132 + 18;
      if (bar) {
        bar.classList.add('is-hover', 'is-hot');
        topY = bar.getBBox().y;
      }
      tip.hidden = false;
      tip.textContent = '';
      const strong = document.createElement('b');
      strong.textContent = v > 0 ? '¥' + yuan(v) : '没有支出';
      tip.append(strong, document.createTextNode('  ' + md(hit.dataset.d) + ' ' + weekday(hit.dataset.d)));
      tip.style.left = Math.min(Math.max((x / W) * 100, 14), 86) + '%';
      tip.style.top = `calc(${(topY / Hh) * 100}% - 8px)`;
    }
    onChartOut(e) {
      const hit = e.target.closest && e.target.closest('.hit');
      if (!hit) return;
      const wrap = hit.closest('[data-chart]');
      wrap.querySelector('.ft-tip').hidden = true;
      const todayIdx = this.s.month === D.TODAY.slice(0, 7) ? Number(D.TODAY.slice(8, 10)) - 1 : -1;
      wrap.querySelectorAll('.bar.is-hover').forEach((b) => {
        b.classList.remove('is-hover');
        if (Number(b.dataset.bar) !== todayIdx) b.classList.remove('is-hot');
      });
    }

    ranking(list, limit) {
      const by = {};
      list.forEach((t) => {
        if (t.kind === 'expense') by[t.category] = (by[t.category] || 0) + t.amount;
        if (t.kind === 'refund') by[t.category] = (by[t.category] || 0) - t.amount;
      });
      const total = Object.values(by).reduce((a, b) => a + b, 0) || 1;
      const rows = Object.entries(by)
        .filter(([, v]) => v > 0)
        .sort((a, b) => b[1] - a[1]);
      const shown = rows.slice(0, limit);
      const rest = rows.slice(limit).reduce((a, [, v]) => a + v, 0);
      const max = shown[0]?.[1] || 1;
      const item = (glyph, name, v) => `<div class="ft-rank">
          <span class="ft-tile is-sm">${esc(glyph)}</span>
          <div class="ft-rank-name"><span>${esc(name)}</span><span class="num">${Math.round((v / total) * 100)}%</span></div>
          <span class="ft-amt num">${yuan(v)}</span>
          <div class="ft-rank-bar"><i style="width:${(v / max) * 100}%"></i></div>
        </div>`;
      return `<div>${shown.map(([id, v]) => item(this.cat(id)?.glyph || '?', this.cat(id)?.name || '未分类', v)).join('')}${rest > 0 ? item('…', `其他 ${rows.length - limit} 类`, rest) : ''}</div>`;
    }

    /* ---------- 统计 ---------- */
    renderStats() {
      const s = this.s;
      const list = s.txs.filter((t) => t.date.startsWith(s.month));
      const tot = totals(list);
      const prevM = shiftMonth(s.month, -1);
      const prev = totals(s.txs.filter((t) => t.date.startsWith(prevM)));
      const isCurrent = s.month === D.TODAY.slice(0, 7);
      const elapsed = isCurrent ? Number(D.TODAY.slice(8, 10)) : daysIn(s.month);
      let delta;
      if (prev.exp > 0) {
        const diff = tot.exp - prev.exp;
        delta = `比 ${monthNum(prevM)} 月${diff > 0 ? '多' : '少'} <span class="num">¥${yuan(diff)}</span>`;
      } else {
        delta = s.records.some((r) => r.status === 'done')
          ? `${monthNum(prevM)} 月没有支出记录`
          : `${monthNum(prevM)} 月还没有记录 · <button class="ft-link" data-act="import">导入历史账单</button>后可对比`;
      }
      const top = `<header class="ft-top">${this.monthNav()}<span class="ft-spacer"></span>
          <div class="ft-seg" role="tablist"><button class="is-active">月</button><button data-act="todo" data-arg="年度统计">年</button></div>
        </header>`;
      if (!list.length) {
        return `${top}<div class="ft-empty"><div class="ft-empty-title">${monthNum(s.month)}月没有账单</div><p>换个月份看看，或者先记一笔。</p></div>`;
      }
      const used = tot.exp / D.budget;
      return `${top}
        <div class="ft-stats-grid">
          <div>
            <section class="ft-hero">
              <div class="ft-label">${monthNum(s.month)}月支出</div>
              <div class="ft-hero-num">${heroMoney(tot.exp)}</div>
              <p class="ft-label" style="margin:10px 0 0;letter-spacing:0">${delta}</p>
              <div class="ft-kv">
                <div><span class="k">收入</span><span class="v num is-income">${yuan(tot.inc)}</span></div>
                <div><span class="k">结余</span><span class="v num">${tot.net < 0 ? '−' : ''}${yuan(tot.net)}</span></div>
                <div><span class="k">日均支出</span><span class="v num">${yuan(Math.round(tot.exp / elapsed))}</span></div>
              </div>
            </section>
            <div class="ft-section-title"><b>每日支出</b><span>点柱子看当天</span></div>
            ${this.chart(s.month, list, 'stats')}
          </div>
          <div>
            <div class="ft-section-title"><b>花在哪儿</b><span>${monthNum(s.month)}月 · 共 ${list.filter((t) => t.kind === 'expense').length} 笔</span></div>
            ${this.ranking(list, 6)}
            ${isCurrent ? `<div class="ft-section-title"><b>预算</b><button class="ft-link" data-act="todo" data-arg="预算设置">调整</button></div>
            <div class="ft-budget">
              <div class="ft-hero-num is-sm num" style="margin:0">${Math.round(used * 100)}<span class="dec">%</span></div>
              <div class="ft-meter${used > 1 ? ' is-over' : ''}" style="margin-top:12px">
                <div class="ft-meter-track"><div class="ft-meter-fill" style="width:${Math.min(used, 1) * 100}%"></div></div>
                <div class="ft-meter-text"><span>已用 ${yuan(tot.exp)} / ${yuan(D.budget)}</span><span>${used > 1 ? '已超出' : `剩 ${daysIn(s.month) - elapsed} 天`}</span></div>
              </div>
            </div>` : ''}
          </div>
        </div><div style="height:32px"></div>`;
    }

    /* ---------- 资产 ---------- */
    renderAssets() {
      const asset = D.accounts.filter((a) => a.balance > 0).reduce((x, a) => x + a.balance, 0);
      const debt = D.accounts.filter((a) => a.balance < 0).reduce((x, a) => x + a.balance, 0);
      const groups = {};
      D.accounts.forEach((a) => (groups[a.group] ||= []).push(a));
      return `<header class="ft-top"><span class="ft-top-title">资产</span>
          <button class="ft-icon-btn" data-act="todo" data-arg="添加账户">${icon('plus')}</button></header>
        <div class="ft-narrow">
        <section class="ft-hero">
          <div class="ft-label">净资产</div>
          <div class="ft-hero-num">${heroMoney(asset + debt)}</div>
          <div class="ft-kv">
            <div><span class="k">资产</span><span class="v num">${yuan(asset)}</span></div>
            <div><span class="k">负债</span><span class="v num">${yuan(debt)}</span></div>
          </div>
        </section>
        ${Object.entries(groups)
          .map(
            ([g, items]) => `<div class="ft-section-title">${g}<span class="num">${yuan(items.reduce((x, a) => x + a.balance, 0))}</span></div>
          <div class="ft-group">${items
            .map(
              (a) => `<button class="ft-item" data-act="todo" data-arg="账户详情">
                <span class="ft-tile">${ACC_GLYPH[a.id]}</span>
                <span class="ft-item-main">${esc(a.name)}${a.balance < 0 ? '<small>本期待还</small>' : ''}</span>
                <span class="ft-amt num">${a.balance < 0 ? '−' : ''}${yuan(a.balance)}</span>
              </button>`,
            )
            .join('')}</div>`,
          )
          .join('')}
        <div style="height:32px"></div></div>`;
    }

    /* ---------- 我的 ---------- */
    renderMe() {
      const s = this.s;
      const pending = ['map', 'preview', 'error'].includes(s.imp.step);
      const done = s.records.filter((r) => r.status === 'done').length;
      const item = (label, value, act = 'todo', arg = label) =>
        `<button class="ft-item" data-act="${act}" data-arg="${arg}"><span class="ft-item-main">${label}</span><span class="ft-item-value">${value}</span>${icon('right', 18)}</button>`;
      return `<header class="ft-top"><span class="ft-top-title">我的</span></header>
        <div class="ft-narrow">
        <div class="ft-profile"><span class="ft-avatar">R</span>
          <div><div class="ft-profile-name">ruibin</div>${this.syncBadge()}</div></div>
        <div class="ft-section-title">数据</div>
        <div class="ft-group">
          <button class="ft-item is-feature" data-act="import">
            <span class="ft-tile is-lg" style="font-size:16px">钱</span>
            <span class="ft-item-main">从钱迹导入<small>${pending ? '上次的导入还没完成，可以接着来' : done ? `已导入 ${done} 次 · 可以再导入新的导出文件` : '把以前的账单搬进流迹，大约一分钟'}</small></span>
            ${icon('right', 18)}
          </button>
          ${item('导入记录', s.records.length ? s.records.length + ' 次' : '', 'import-records')}
          ${item('导出账单', 'Excel')}
        </div>
        <div class="ft-section-title">账本</div>
        <div class="ft-group">${item('当前账本', '日常生活', 'tool', '账本')}${item('分类与标签', s.cats.length + ' 个分类', 'tool', '分类')}${item('预算', '每月 ' + yuan(D.budget).replace('.00', ''))}</div>
        <div class="ft-section-title">通用</div>
        <div class="ft-group">${item('外观', '跟随系统')}${item('币种', '人民币')}${item('同步与备份', '已同步')}${item('应用保护', '本机', 'tool')}${item('帮助与反馈', '', 'tool')}</div>
        <div style="height:40px"></div></div>`;
    }

    /* =================================================================
       导入
       ================================================================= */
    renderTools() {
      const s = this.s, page = s.page;
      const row = (title, value, next, glyph = '') =>
        `<button class="ft-item" data-act="${next ? 'tool' : 'demo'}" data-arg="${next || '示例 · ' + esc(title)}">
        ${glyph ? `<span class="ft-tile">${esc(glyph)}</span>` : ''}
        <span class="ft-item-main">${esc(title)}</span><span class="ft-item-value">${esc(value)}</span>${icon('right', 18)}</button>`;
      const section = text => `<div class="ft-section-title">${text}</div>`;
      const books = ['账本', '分类', '标签'];
      const choose = (a) => `<div class="ft-seg">${a.map(x => `<button data-act="tool" data-arg="${x}" class="${page === x ? 'is-active' : ''}">${x}</button>`).join('')}</div>`;
      const group = rows => `<div class="ft-group">${rows}</div>`;
      const input = (label, value = '') => `<label class="ft-picker-search"><input aria-label="${label}" placeholder="${label}" value="${value}"></label>`;
      let body, action;
      if (books.includes(page)) {
        body = section('日常生活') + group(choose(books)) + section(page === '分类' ? '支出 · 长按排序' : page === '账本' ? '我的账本' : '常用标签');
        body += group(page === '账本' ? row('日常生活', '当前账本', '编辑账本', '日') + row('旅行', '人民币', '编辑账本', '旅') :
          page === '标签' ? row('出差', '工作', '编辑标签', '差') + row('周末', '', '编辑标签', '周') :
          s.cats.filter(c => c.kind === 'expense').map(c => row(c.name, '', '编辑分类', c.glyph)).join(''));
        action = '添加' + page;
      } else if (page === '搜索账单') {
        body = `<label class="ft-picker-search">${icon('search',18)}<input data-role="search-ledger" placeholder="搜索分类、备注或日期"></label>` +
          group(row('批量操作', '选择账单', '批量操作')) + `<div data-results>${this.ledger(s.txs)}</div>`;
      } else if (page === '批量操作' || page === '移动到账本') {
        body = section('已选择 2 笔') + group(page === '批量操作' ? row('修改分类', '不变', '编辑分类') + row('移动到账本', '', '移动到账本') + row('导出图片', 'ZIP') :
          row('目标账本', '旅行') + row('分类对应', '沿用同名分类')) + section('核对账单') + this.ledger(s.txs.slice(0, 2));
        action = '预览更改';
      } else if (page === '帮助与反馈') {
        body = section('本机') + group(row('运行诊断', '已开启', '运行诊断') + row('应用保护', '未开启', '应用保护'));
      } else if (page === '运行诊断') {
        body = section('记录范围') + group(row('本机诊断', '已开启') + row('保存时间', '7 天')) + section('仅包含排查问题需要的信息');
        action = '导出诊断记录';
      } else if (page === '应用保护') {
        body = section('只对这台设备生效') + group(row('自动锁定', '5 分钟')) + section('设置解锁密码') + input('输入密码') + input('再次输入');
        action = '开启保护';
      } else {
        body = section('名称') + input('名称') + (page.endsWith('分类') ? section('字标') + input('默认取名称首字') + group(row('上级分类', '无')) : '');
        action = '保存';
      }
      const back = page.startsWith('编辑') ? page.slice(2) : page === '移动到账本' ? '批量操作' : page === '批量操作' ? '搜索账单' : null;
      return `<header class="ft-top has-back"><button class="ft-icon-btn" data-act="${back ? 'tool' : 'back'}" data-arg="${back || ''}" aria-label="返回">${icon('back')}</button>
        <span class="ft-top-title">${books.includes(page) ? '账本与分类' : esc(page)}</span></header>
        <div class="ft-narrow">${body}${action ? `<div style="padding:var(--pad)"><button class="ft-btn is-primary is-block" data-act="${books.includes(page) ? 'tool' : 'demo'}" data-arg="${books.includes(page) ? action : '示例 · ' + action}">${action}</button></div>` : ''}</div>`;
    }

    renderImport() {
      const s = this.s;
      const imp = s.imp;
      const step = { choose: 0, reading: 0, error: 0, map: 1, preview: 2, importing: 2, done: 3, undone: 3 }[imp.step];
      const menu = ['map', 'preview', 'error'].includes(imp.step)
        ? `<button class="ft-icon-btn" data-act="imp-menu" aria-label="更多">${icon('more')}</button>`
        : '';
      const top = `<header class="ft-top has-back">
          <button class="ft-icon-btn" data-act="back" aria-label="返回">${icon('back')}</button>
          <span class="ft-top-title">从钱迹导入</span>${menu}</header>`;
      const steps =
        step < 3
          ? `<div class="ft-steps">${['选择文件', '核对分类', '确认导入']
              .map((l, i) => `<div class="ft-step${i < step ? ' is-done' : i === step ? ' is-current' : ''}"><i></i><span>${i + 1}　${l}</span></div>`)
              .join('')}</div>`
          : '';
      const body = this['imp_' + (imp.step === 'importing' ? 'preview' : imp.step)]();
      return `${top}<div class="ft-imp">${steps}${body}</div>`;
    }

    imp_choose() {
      const book = D.books.find((b) => b.id === this.s.imp.book);
      return `<div class="ft-imp-lead">
          <h2>把钱迹的账单搬进流迹</h2>
          <p>选好文件后，流迹会自动读取、对好分类。你只需要看一眼，再点一次导入。</p>
        </div>
        <div class="ft-drop" data-act="imp-pick" tabindex="0" role="button">
          <span class="ft-drop-icon">${icon('file', 26, 1.5)}</span>
          <strong>选择钱迹导出的文件</strong>
          <span>Excel 或 CSV，最大 50 MB${this.desktop ? ' · 也可以直接拖到这里' : ''}</span>
          <span class="ft-btn is-primary">选择文件</span>
        </div>
        <div class="ft-group" style="margin-top:24px">
          <button class="ft-item" data-act="imp-book"><span class="ft-item-main">导入到</span><span class="ft-item-value">${esc(book.name)}</span>${icon('right', 18)}</button>
        </div>
        <details class="ft-howto" style="border-top:0">
          <summary>怎样从钱迹导出文件？${icon('down', 18)}</summary>
          <ol>
            <li>在钱迹里找到“数据导出”，选择 Excel 格式。</li>
            <li>把文件发到这台设备，比如用微信文件传输助手或网盘。</li>
            <li>回到这里，点“选择文件”。</li>
          </ol>
          <p class="ft-label" style="margin:0 0 16px;letter-spacing:0">菜单名称以你用的钱迹版本为准。</p>
        </details>
        ${this.importRecords()}`;
    }

    importRecords() {
      const r = this.s.records;
      if (!r.length) return '';
      return `<div class="ft-section-title" style="padding-top:36px"><b>导入记录</b></div>
        <div class="ft-group">${r
          .map(
            (x) => `<div class="ft-item"><span class="ft-item-main">${esc(x.file)}<small>${x.when} · ${x.count} 笔</small></span>
              <span class="ft-item-value">${x.status === 'done' ? '已导入' : '已撤销'}</span>
              ${x.status === 'done' ? `<button class="ft-btn is-text" data-act="undo-ask">撤销</button>` : ''}</div>`,
          )
          .join('')}</div>`;
    }

    imp_reading() {
      const ph = this.s.imp.phase;
      const items = ['上传文件', `读取账单`, '对照你的分类'];
      return `<div class="ft-file" style="margin-top:28px">${icon('file', 22, 1.5)}<span><strong>${esc(Q.fileName)}</strong>${Q.fileSize}</span></div>
        <div class="ft-reading">
          <div class="ft-imp-lead" style="padding:0"><h2>${ph < 3 ? '正在读取…' : '读好了'}</h2><p>一般几秒钟，不用离开这个页面。</p></div>
          <div class="ft-reading-bar"><i style="width:${[8, 38, 72, 100][ph]}%"></i></div>
          <ul>${items
            .map((l, i) => `<li class="${i < ph ? 'is-done' : i === ph ? 'is-now' : ''}"><span class="dot">${i < ph ? icon('check', 16, 2) : ''}</span>${l}${i === 1 && ph > 1 ? `<span class="num">　${Q.rows.length} 笔</span>` : ''}</li>`)
            .join('')}</ul>
        </div>`;
    }

    imp_error() {
      return `<div class="ft-imp-lead">
          <h2>有 ${Q.problems.length} 行读不出来</h2>
          <p>为了不让账单缺一块，这个文件先不导入。在钱迹里改好这 ${Q.problems.length} 笔后重新导出，再选新文件就可以。</p>
        </div>
        <div class="ft-file">${icon('file', 22, 1.5)}<span><strong>${esc(Q.fileName)}</strong>共 ${Q.rows.length} 行</span></div>
        <div class="ft-section-title"><b>需要修改的地方</b></div>
        <div style="border-top:1px solid var(--line);margin:0 var(--pad)">${Q.problems
          .map((p) => `<div class="ft-problem" style="padding-left:0;padding-right:0"><b>第 ${p.line} 行</b><div>${p.field}写的是「${esc(p.value)}」</div><span>${p.reason}</span></div>`)
          .join('')}</div>
        <div class="ft-actionbar">
          <button class="ft-btn is-primary is-block" data-act="imp-restart">重新选择文件</button>
          <button class="ft-btn is-text" data-act="copy" data-arg="问题清单">${icon('copy', 16)}复制问题清单</button>
        </div>`;
    }

    mappingRow(m) {
      const name = srcName(m.key);
      const st = qStats[m.key];
      const target = m.target ? this.cat(m.target) : null;
      const tile = target
        ? `<span class="ft-tile is-sm${target.kind === 'income' ? ' is-income' : ''}">${esc(target.glyph)}</span>`
        : `<span class="ft-tile is-sm is-new">${esc(name[0])}</span>`;
      const tag = { same: '<span class="ft-tag">同名</span>', similar: '<span class="ft-tag">相近</span>', create: '<span class="ft-tag is-accent">将新建</span>', user: '<span class="ft-tag">你选的</span>' }[m.status];
      return `<button class="ft-map-row${this.s.imp.flash === m.key ? ' is-flash' : ''}" data-act="imp-pickcat" data-arg="${esc(m.key)}">
          <span class="ft-map-src"><strong>${esc(name)}</strong><span class="num">${st.n} 笔 · ${yuan(st.sum)}</span></span>
          <span class="ft-map-dst"><span class="arrow">${icon('arrow', 16)}</span>${tile}
            <span class="ft-map-dst-name"><span>${esc(target ? target.name : name)}</span>${tag}</span>
            <span class="chev">${icon('right', 16)}</span></span>
        </button>`;
    }

    imp_map() {
      const imp = this.s.imp;
      const groups = { expense: [], income: [] };
      imp.mapping.forEach((m) => groups[srcKind(m.key)].push(m));
      const count = (st) => imp.mapping.filter((m) => m.status === st).length;
      const parts = [count('same') && `${count('same')} 个同名直接对应`, count('similar') && `${count('similar')} 个按相近分类`, count('create') && `${count('create')} 个会新建`, count('user') && `${count('user')} 个是你选的`].filter(Boolean);
      return `<div class="ft-imp-lead">
          <h2>${imp.mapping.length} 个分类已经对好了</h2>
          <p>${parts.join('，')}。不合适的，点一下就能改。</p>
        </div>
        <div class="ft-file">${icon('file', 22, 1.5)}<span><strong>${esc(Q.fileName)}</strong><span class="num">${Q.rows.length} 笔 · ${qRange}</span></span>
          <button class="ft-btn is-text" data-act="imp-restart">换文件</button></div>
        <div class="ft-section-title"><b>支出分类</b><span>${groups.expense.length} 个</span></div>
        <div style="border-top:1px solid var(--line)">${groups.expense.map((m) => this.mappingRow(m)).join('')}</div>
        <div class="ft-section-title"><b>收入分类</b><span>${groups.income.length} 个</span></div>
        <div style="border-top:1px solid var(--line)">${groups.income.map((m) => this.mappingRow(m)).join('')}</div>
        <div class="ft-actionbar">
          <button class="ft-btn is-primary is-block" data-act="imp-confirm-map" ${imp.busy ? 'disabled' : ''}>${imp.busy ? '<span class="spin"></span>正在核对账单…' : '确认分类，预览账单'}</button>
          <small>到这一步都不会改动你的账本</small>
        </div>`;
    }

    previewRows() {
      const imp = this.s.imp;
      const map = Object.fromEntries(imp.mapping.map((m) => [m.key, m]));
      return Q.rows.map((r) => {
        const m = map[r.key];
        return {
          id: 'q' + r.line,
          date: r.date,
          category: m.target || 'new:' + srcName(r.key),
          note: r.note,
          amount: r.amount,
          kind: r.kind,
          refundOf: r.refundOf,
          source: 'qianji',
        };
      });
    }

    imp_preview() {
      const imp = this.s.imp;
      const rows = this.previewRows();
      this.ensurePendingCats();
      const tot = totals(rows);
      const counts = { all: rows.length, expense: rows.filter((r) => r.kind === 'expense').length, income: rows.filter((r) => r.kind === 'income').length, refund: rows.filter((r) => r.kind === 'refund').length };
      const shown = imp.filter === 'all' ? rows : rows.filter((r) => r.kind === imp.filter);
      const creates = imp.mapping.filter((m) => m.status === 'create').map((m) => `「${srcName(m.key)}」`);
      const months = {};
      shown.forEach((r) => (months[r.date.slice(0, 7)] ||= []).push(r));
      const chip = (k, l) => `<button class="ft-chip${imp.filter === k ? ' is-active' : ''}" data-act="imp-filter" data-arg="${k}">${l}<span class="n num">${counts[k]}</span></button>`;
      const busy = imp.step === 'importing';
      return `<section class="ft-hero" style="padding-top:28px">
          <div class="ft-label">将导入</div>
          <div class="ft-hero-num num">${rows.length}<span class="dec"> 笔</span></div>
          <div class="ft-kv">
            <div><span class="k">支出</span><span class="v num">${yuan(tot.exp)}</span></div>
            <div><span class="k">收入</span><span class="v num is-income">${yuan(tot.inc)}</span></div>
            <div><span class="k">退款</span><span class="v num">${counts.refund} 笔已关联</span></div>
          </div>
          <p class="ft-label" style="margin:14px 0 0;letter-spacing:0;line-height:1.7">${qRange}${creates.length ? ' · 新建分类' + creates.join('') : ''} · 不会改动已有账单</p>
        </section>
        <div class="ft-chips">${chip('all', '全部')}${chip('expense', '支出')}${chip('income', '收入')}${chip('refund', '退款')}</div>
        <div style="margin-top:8px">${Object.keys(months)
          .sort()
          .reverse()
          .map((mo) => {
            return `<div class="ft-day"><span><b>${monthNum(mo)}月</b>${months[mo].length} 笔</span><span>${sumLine(totals(months[mo]))}</span></div>
              <div>${months[mo].map((r) => this.row({ ...r, when: md(r.date) }, { button: false })).join('')}</div>`;
          })
          .join('')}</div>
        <div class="ft-actionbar">
          <button class="ft-btn is-primary is-block" data-act="imp-apply" ${busy ? 'disabled' : ''}>${busy ? '<span class="spin"></span>正在导入…' : `导入 ${rows.length} 笔`}</button>
          <small>导入后随时可以一键撤销</small>
        </div>`;
    }

    ensurePendingCats() {
      // 预览阶段为“将新建”的分类提供显示名称与字标，但不写入账本。
      this.s.imp.mapping
        .filter((m) => m.status === 'create')
        .forEach((m) => {
          const id = 'new:' + srcName(m.key);
          if (!this.cat(id)) this.s.cats.push({ id, name: srcName(m.key), glyph: srcName(m.key)[0], kind: srcKind(m.key), pending: true });
        });
    }

    imp_done() {
      const rec = this.s.records[0];
      return `<div class="ft-done">
          <svg class="ft-done-mark" viewBox="0 0 64 64" aria-hidden="true"><circle cx="32" cy="32" r="32"/><path d="M20 33l8 8 16-17"/></svg>
          <div class="ft-label">${esc(rec.file)}</div>
          <h2 style="margin-top:6px">已导入 ${rec.count} 笔</h2>
          <p class="num">支出 ¥${yuan(rec.exp)} · 收入 ¥${yuan(rec.inc)}${rec.created.length ? ' · 新建分类' + rec.created.map((c) => `「${esc(c)}」`).join('') : ''}</p>
          <div class="ft-done-actions">
            <button class="ft-btn is-primary" data-act="imp-view">查看这些账单</button>
            <button class="ft-btn is-quiet" data-act="undo-ask">撤销这次导入</button>
          </div>
        </div>
        ${this.importRecords()}<div style="height:32px"></div>`;
    }

    imp_undone() {
      return `<div class="ft-done">
          <div class="ft-label">已撤销</div>
          <h2 style="margin-top:6px">账本已恢复到导入前</h2>
          <p>这次导入的账单和新建的分类都已删除。需要的话可以重新导入。</p>
          <div class="ft-done-actions">
            <button class="ft-btn is-primary" data-act="imp-restart">重新导入</button>
            <button class="ft-btn is-quiet" data-act="back">返回</button>
          </div>
        </div>${this.importRecords()}`;
    }

    startReading() {
      if (this.s.page !== 'import' || !['choose', 'undone'].includes(this.s.imp.step)) return;
      this.setImp({ step: 'reading', phase: 0 });
      const problem = this.tweaks.scenario === 'problem';
      [1, 2, 3].forEach((ph, i) =>
        this.schedule(() => {
          if (problem && ph === 2) {
            this.setImp({ step: 'error' });
            return;
          }
          if (this.s.imp.step === 'reading') this.setImp({ phase: ph });
        }, 520 * (i + 1)),
      );
      if (!problem) this.schedule(() => this.s.imp.step === 'reading' && this.setImp({ step: 'map' }), 520 * 3 + 420);
    }

    applyImport() {
      const imp = this.s.imp;
      this.setImp({ step: 'importing' });
      this.schedule(() => {
        const rows = this.previewRows();
        const created = [];
        imp.mapping
          .filter((m) => m.status === 'create')
          .forEach((m) => {
            const c = this.cat('new:' + srcName(m.key));
            if (c) {
              c.pending = false;
              c.batch = 'b1';
            }
            created.push(srcName(m.key));
          });
        rows.forEach((r) => (r.batch = 'b1'));
        const tot = totals(rows);
        this.s.txs.push(...rows);
        this.s.records.unshift({ id: 'b1', file: Q.fileName, when: '今天 ' + new Date().toTimeString().slice(0, 5), count: rows.length, exp: tot.exp, inc: tot.inc, created, status: 'done' });
        this.s.banner = { count: rows.length };
        this.s.newIds = rows.map((r) => r.id);
        this.setImp({ step: 'done' });
        this.pulseSync();
      }, 1100);
    }

    undoImport() {
      const rec = this.s.records.find((r) => r.status === 'done');
      if (!rec) return;
      this.s.txs = this.s.txs.filter((t) => t.batch !== rec.id);
      this.s.cats = this.s.cats.filter((c) => c.batch !== rec.id && !c.pending);
      rec.status = 'undone';
      this.s.banner = null;
      this.s.newIds = [];
      if (this.s.page === 'import') this.s.imp = { ...freshImport(), step: 'undone' };
      this.toast('已撤销，账本恢复到导入前');
      this.pulseSync();
      this.render();
    }

    /* =================================================================
       弹层
       ================================================================= */
    renderOverlay(ov) {
      if (ov.type === 'entry') return this.entrySheet();
      if (ov.type === 'detail') return this.detailSheet(ov.id);
      if (ov.type === 'picker') return this.pickerSheet(ov.key);
      if (ov.type === 'book') return this.bookSheet();
      if (ov.type === 'menu') {
        return `<div class="ft-overlay" style="background:transparent" data-act="scrim">
          <div class="ft-menu" data-act="noop" role="menu">
            <button data-act="imp-restart">${icon('swap', 18)}换一个文件</button>
            <button data-act="copy" data-arg="诊断信息">${icon('copy', 18)}复制诊断信息</button>
            <button class="is-danger" data-act="discard-ask">${icon('trash', 18)}放弃这次导入</button>
          </div></div>`;
      }
      const dialogs = {
        undo: ['撤销这次导入？', `会删除这次导入的 ${this.s.records.find((r) => r.status === 'done')?.count || 0} 笔账单和新建的分类。如果其中有账单在导入后被你改过，撤销会停下并告诉你是哪几笔。`, '撤销导入', 'undo-yes'],
        discard: ['放弃这次导入？', '已经对好的分类会丢掉，账本不受影响。', '放弃', 'discard-yes'],
        delete: ['删除这笔账单？', '删除后可以在提示里撤销。', '删除', 'delete-yes'],
      };
      const [title, text, ok, act] = dialogs[ov.type];
      return `<div class="ft-overlay is-center" data-act="scrim">
          <div class="ft-dialog" data-act="noop" role="alertdialog" aria-label="${title}">
            <h3>${title}</h3><p>${text}</p>
            <div class="ft-dialog-actions">
              <button class="ft-btn is-text" data-act="close" data-autofocus>取消</button>
              <button class="ft-btn is-quiet is-danger" data-act="${act}">${ok}</button>
            </div>
          </div></div>`;
    }

    sheet(title, body, { head = true } = {}) {
      return `<div class="ft-overlay" data-act="scrim">
          <div class="ft-sheet" data-act="noop" role="dialog" aria-label="${esc(title || '详情')}">
            <div class="ft-sheet-grip"></div>
            ${head ? `<div class="ft-sheet-head"><h3>${title}</h3><button class="ft-icon-btn" data-act="close" aria-label="关闭">${icon('close')}</button></div>` : ''}
            <div class="ft-sheet-body">${body}</div>
          </div></div>`;
    }

    detailSheet(id) {
      const t = this.s.txs.find((x) => x.id === id);
      if (!t) return '';
      const c = this.cat(t.category);
      const acc = D.accounts.find((a) => a.id === t.account);
      return this.sheet(
        '',
        `<div class="ft-detail-hero">
          <span class="ft-tile is-lg${c.kind === 'income' ? ' is-income' : ''}">${esc(c.glyph)}</span>
          <div><div class="ft-label">${esc(c.name)}${t.kind === 'refund' ? ' · 退款' : ''}</div>
          <div class="ft-hero-num num${t.kind === 'income' ? '' : ''}" style="${t.kind === 'income' ? 'color:var(--income)' : ''}">${signed(t)}</div></div>
        </div>
        <dl class="ft-detail-list">
          <div><dt>日期</dt><dd>${md(t.date)} ${weekday(t.date)}</dd></div>
          <div><dt>账户</dt><dd>${acc ? esc(acc.name) : '未关联账户'}</dd></div>
          <div><dt>备注</dt><dd>${esc(t.note || '—')}</dd></div>
          <div><dt>来源</dt><dd>${t.source === 'qianji' ? '从钱迹导入' : '手动记账'}</dd></div>
        </dl>
        <div class="ft-detail-actions">
          <button class="ft-btn is-quiet" data-act="todo" data-arg="编辑">编辑</button>
          <button class="ft-btn is-text is-danger" data-act="delete-ask" data-arg="${t.id}">${icon('trash', 18)}删除</button>
        </div>`,
      );
    }

    pickerSheet(key) {
      const m = this.s.imp.mapping.find((x) => x.key === key);
      const name = srcName(key);
      const kind = srcKind(key);
      return this.sheet(
        `「${esc(name)}」对应到`,
        `<label class="ft-picker-search">${icon('search', 18)}<input data-role="picker-q" placeholder="搜索流迹分类" data-autofocus></label>
         <div data-role="picker-list">${this.pickerList(m, name, kind, '')}</div>`,
      );
    }

    pickerList(m, name, kind, q) {
      const cats = this.s.cats.filter((c) => c.kind === kind && !c.pending && (!q || c.name.includes(q)));
      const similar = (m.similar || []).map((id) => this.cat(id)).filter((c) => c && (!q || c.name.includes(q)));
      const opt = (c) => `<button class="ft-pick${m.target === c.id ? ' is-active' : ''}" data-act="imp-setcat" data-arg="${c.id}" data-key="${esc(m.key)}">
          <span class="ft-tile is-sm${c.kind === 'income' ? ' is-income' : ''}">${esc(c.glyph)}</span><span class="ft-item-main">${esc(c.name)}</span><span class="check">${icon('check', 18, 2)}</span></button>`;
      const exact = this.s.cats.some((c) => c.kind === kind && c.name === name && !c.pending);
      return `${exact ? '' : `<button class="ft-pick${!m.target ? ' is-active' : ''}" data-act="imp-setcat" data-arg="" data-key="${esc(m.key)}">
          <span class="ft-tile is-sm is-new">${esc(name[0])}</span><span class="ft-item-main">新建分类「${esc(name)}」<small>${kind === 'income' ? '收入' : '支出'}分类，导入时一起创建</small></span><span class="check">${icon('check', 18, 2)}</span></button>`}
        ${similar.length ? `<div class="ft-pick-group">相近</div>${similar.map(opt).join('')}` : ''}
        <div class="ft-pick-group">全部${kind === 'income' ? '收入' : '支出'}分类</div>
        ${cats.length ? cats.map(opt).join('') : '<p class="ft-note" style="padding:8px var(--pad)">没有找到，换个词试试。</p>'}`;
    }

    bookSheet() {
      const cur = this.s.imp.book;
      return this.sheet(
        '导入到哪个账本',
        D.books
          .map(
            (b) => `<button class="ft-pick${b.id === cur ? ' is-active' : ''}" data-act="imp-setbook" data-arg="${b.id}">
              <span class="ft-tile is-sm">${b.name[0]}</span><span class="ft-item-main">${b.name}</span><span class="check">${icon('check', 18, 2)}</span></button>`,
          )
          .join(''),
      );
    }

    /* ---------- 记一笔 ---------- */
    openEntry() {
      this.entry = { kind: 'expense', expr: '', cat: 'food', date: D.TODAY, account: 'wechat', note: '' };
      this.set({ overlay: { type: 'entry' } });
    }

    entrySheet() {
      return `<div class="ft-overlay" data-act="scrim">
        <div class="ft-sheet" data-act="noop" role="dialog" aria-label="记一笔">
          <div class="ft-sheet-grip"></div>
          <div class="ft-entry-head">
            <button class="ft-icon-btn" data-act="close" aria-label="关闭">${icon('close')}</button>
            <div class="ft-seg" data-role="kind"></div>
            <span></span>
          </div>
          <div class="ft-entry-amount"><div class="ft-entry-expr num" data-role="expr"></div><div class="ft-entry-value num" data-role="value"></div></div>
          <div data-role="cats"></div>
          <div class="ft-entry-meta" data-role="meta"></div>
          <label class="ft-entry-note"><input data-role="note" placeholder="备注（可不填）" maxlength="40"></label>
          <div class="ft-keypad">
            ${['1', '2', '3', 'del', '4', '5', '6', '+', '7', '8', '9', '−', 'again', '0', '.', 'done']
              .map((k) => {
                const label = { del: icon('backspace', 22, 1.6), again: '再记', done: '完成' }[k] || k;
                const cls = k === 'done' ? ' is-done' : k === 'again' ? ' is-fn' : ['+', '−', 'del'].includes(k) ? ' is-op' : '';
                return `<button class="ft-key${cls}" data-act="key" data-arg="${k}" aria-label="${k === 'del' ? '删除' : k}">${label}</button>`;
              })
              .join('')}
          </div>
        </div></div>`;
    }

    entryValue() {
      const e = this.entry;
      const terms = e.expr.split(/(?=[+−])/).filter(Boolean);
      let total = 0;
      terms.forEach((t) => {
        const sign = t[0] === '−' ? -1 : 1;
        const n = parseFloat(t.replace(/[+−]/, '')) || 0;
        total += sign * Math.round(n * 100);
      });
      return total;
    }

    paintEntry(bump) {
      const e = this.entry;
      const q = (r) => this.overlayHost.querySelector(`[data-role="${r}"]`);
      if (!q('value')) return;
      q('kind').innerHTML = [
        ['expense', '支出'],
        ['income', '收入'],
        ['transfer', '转账'],
      ]
        .map(([k, l]) => `<button class="${e.kind === k ? 'is-active' : ''}" data-act="entry-kind" data-arg="${k}">${l}</button>`)
        .join('');
      const v = this.entryValue();
      const hasOp = /[+−]/.test(e.expr.slice(1));
      q('expr').textContent = hasOp ? e.expr + ' =' : '';
      const val = q('value');
      val.classList.toggle('is-empty', !e.expr);
      val.innerHTML = `<span class="cur">¥</span>${e.expr ? (hasOp ? yuan(v) : e.expr.replace(/\B(?=(\d{3})+(?!\d))/g, ',')) : '0'}`;
      if (bump) {
        val.classList.remove('is-bump');
        void val.offsetWidth;
        val.classList.add('is-bump');
      }
      if (e.kind === 'transfer') {
        q('cats').innerHTML = `<div class="ft-group" style="margin-top:12px">
            <div class="ft-item"><span class="ft-tile">招</span><span class="ft-item-main"><small>从</small>招行储蓄卡</span></div>
            <div class="ft-item"><span class="ft-tile">微</span><span class="ft-item-main"><small>到</small>微信零钱</span></div></div>`;
      } else {
        const cats = this.s.cats.filter((c) => c.kind === e.kind && !c.pending).slice(0, 10);
        if (!cats.some((c) => c.id === e.cat)) e.cat = cats[0].id;
        q('cats').innerHTML = `<div class="ft-cat-grid">${cats
          .map((c) => `<button class="ft-cat${c.id === e.cat ? ' is-active' : ''}" data-act="entry-cat" data-arg="${c.id}"><span class="ft-tile${c.kind === 'income' ? ' is-income' : ''}">${esc(c.glyph)}</span>${esc(c.name)}</button>`)
          .join('')}</div>`;
      }
      const acc = D.accounts.find((a) => a.id === e.account);
      q('meta').innerHTML = `<button class="ft-chip" data-act="entry-date">${dayName(e.date)}${dayName(e.date) === '今天' ? '' : ' ' + weekday(e.date)}</button>
        ${e.kind === 'transfer' ? '' : `<button class="ft-chip" data-act="entry-acc">${esc(acc.name)}</button>`}
        <button class="ft-chip" data-act="todo" data-arg="更多选项（优惠、手续费、图片、标签、不计入统计）">更多</button>`;
    }

    entryKey(k) {
      const e = this.entry;
      if (k === 'del') e.expr = e.expr.slice(0, -1);
      else if (k === '+' || k === '−') {
        if (!e.expr) return;
        e.expr = /[+−]$/.test(e.expr) ? e.expr.slice(0, -1) + k : e.expr + k;
      } else if (k === '.') {
        const last = e.expr.split(/[+−]/).pop();
        if (last.includes('.')) return;
        e.expr += last === '' ? '0.' : '.';
      } else if (k === 'done' || k === 'again') {
        this.saveEntry(k === 'again');
        return;
      } else {
        const last = e.expr.split(/[+−]/).pop();
        if (/\.\d{2}$/.test(last) || last.replace('.', '').length >= 9) return;
        e.expr = last === '0' ? e.expr.slice(0, -1) + k : e.expr + k;
      }
      this.paintEntry(true);
    }

    saveEntry(again) {
      const e = this.entry;
      const v = this.entryValue();
      if (v <= 0 || e.kind === 'transfer') {
        const val = this.overlayHost.querySelector('[data-role="value"]');
        if (e.kind === 'transfer' && v > 0) this.toast('示例里转账只演示界面');
        val.animate([{ transform: 'translateX(0)' }, { transform: 'translateX(-6px)' }, { transform: 'translateX(6px)' }, { transform: 'translateX(0)' }], { duration: 220 });
        return;
      }
      const id = 'n' + Date.now();
      const tx = { id, date: e.date, category: e.cat, note: e.note.trim(), amount: v, kind: e.kind, account: e.account, source: 'manual' };
      this.s.txs.push(tx);
      this.s.newIds = [id];
      this.s.month = e.date.slice(0, 7);
      if (!this.s.page && this.s.tab !== 'home' && !again) this.s.tab = 'home';
      const c = this.cat(e.cat);
      this.toast(`已记一笔 · ${c.name} ${signed(tx)}`, '撤销', () => {
        this.s.txs = this.s.txs.filter((t) => t.id !== id);
        this.render();
      });
      this.pulseSync();
      if (again) {
        e.expr = '';
        e.note = '';
        this.overlayHost.querySelector('[data-role="note"]').value = '';
        this.render();
        this.paintEntry();
      } else {
        this.closeOverlay();
      }
    }

    /* ---------- 通用行为 ---------- */
    toast(text, action, fn) {
      clearTimeout(this.toastTimer);
      this.toastHost.innerHTML = `<div class="ft-toast" role="status"><span></span>${action ? `<button data-act="toast-action">${action}</button>` : ''}</div>`;
      this.toastHost.querySelector('span').textContent = text;
      this.toastFn = fn;
      this.toastTimer = setTimeout(() => (this.toastHost.innerHTML = ''), 3200);
    }

    pulseSync() {
      this.s.sync = 'pending';
      this.render();
      this.schedule(() => {
        this.s.sync = 'synced';
        this.render();
      }, 1600);
    }

    closeOverlay() {
      const ov = this.overlayHost.firstElementChild;
      if (!ov) return this.set({ overlay: null });
      ov.classList.add('is-closing');
      setTimeout(() => this.set({ overlay: null }), 200);
    }

    onDrag(e, over) {
      const drop = e.target.closest && e.target.closest('.ft-drop');
      if (!drop) return;
      e.preventDefault();
      drop.classList.toggle('is-over', over);
    }

    onInput(e) {
      const role = e.target.dataset.role;
      if (role === 'note' && this.entry) this.entry.note = e.target.value;
      if (role === 'search-ledger') {
        const q = e.target.value.trim();
        const items = this.s.txs.filter(t => [this.cat(t.category)?.name, t.note, t.date].join(' ').includes(q));
        this.main.querySelector('[data-results]').innerHTML = this.ledger(items) || '<div class="ft-section-title">没有找到匹配的账单</div>';
      }
      if (role === 'picker-q') {
        const key = this.s.overlay.key;
        const m = this.s.imp.mapping.find((x) => x.key === key);
        this.overlayHost.querySelector('[data-role="picker-list"]').innerHTML = this.pickerList(m, srcName(key), srcKind(key), e.target.value.trim());
      }
    }

    onKey(e) {
      if (!this.s.overlay) return false;
      if (e.key === 'Escape') {
        this.closeOverlay();
        return true;
      }
      if (this.s.overlay.type !== 'entry' || e.target.tagName === 'INPUT') return false;
      const map = { Backspace: 'del', Enter: 'done', '-': '−', '+': '+', '.': '.' };
      const k = /^[0-9]$/.test(e.key) ? e.key : map[e.key];
      if (!k) return false;
      this.entryKey(k);
      return true;
    }

    onClick(e) {
      const t = e.target.closest('[data-act]');
      if (!t || !this.el.contains(t)) return;
      const act = t.dataset.act;
      const arg = t.dataset.arg;
      const s = this.s;
      switch (act) {
        case 'noop':
          return;
        case 'scrim':
        case 'close':
          return this.closeOverlay();
        case 'tab':
          if (arg !== 'home' && arg !== 'stats') this.s.newIds = [];
          return this.set({ tab: arg, page: null, overlay: null });
        case 'month':
          if (Number(arg) > 0 && s.month >= D.TODAY.slice(0, 7)) return;
          this.goingBack = Number(arg) < 0;
          return this.set({ month: shiftMonth(s.month, Number(arg)), newIds: [] });
        case 'view':
          return this.set({ homeView: s.homeView === 'list' ? 'calendar' : 'list' });
        case 'day':
          return this.set({ selDay: arg });
        case 'detail':
          return this.set({ overlay: { type: 'detail', id: t.dataset.id } });
        case 'delete-ask':
          return this.set({ overlay: { type: 'delete', id: arg } });
        case 'delete-yes': {
          const id = s.overlay.id;
          const tx = s.txs.find((x) => x.id === id);
          s.txs = s.txs.filter((x) => x.id !== id);
          this.toast('已删除一笔账单', '撤销', () => {
            this.s.txs.push(tx);
            this.render();
          });
          this.pulseSync();
          return this.closeOverlay();
        }
        case 'entry':
          return this.openEntry();
        case 'entry-kind':
          this.entry.kind = arg;
          return this.paintEntry();
        case 'entry-cat':
          this.entry.cat = arg;
          return this.paintEntry();
        case 'entry-date': {
          const order = [D.TODAY, isoDate(new Date(parseDate(D.TODAY) - 86400000)), isoDate(new Date(parseDate(D.TODAY) - 2 * 86400000))];
          this.entry.date = order[(order.indexOf(this.entry.date) + 1) % order.length];
          return this.paintEntry();
        }
        case 'entry-acc': {
          const ids = D.accounts.map((a) => a.id);
          this.entry.account = ids[(ids.indexOf(this.entry.account) + 1) % ids.length];
          return this.paintEntry();
        }
        case 'key':
          return this.entryKey(arg);
        case 'toast-action':
          this.toastHost.innerHTML = '';
          return this.toastFn && this.toastFn();
        case 'tool':
          return this.set({ page: arg, overlay: null });
        case 'demo':
          return this.toast(arg);
        case 'todo':
          return this.toast(`示例未包含：${arg}`);
        case 'copy':
          return this.toast(`已复制${arg}，可以直接发给开发者`);
        case 'banner-close':
          return this.set({ banner: null });
        case 'import':
          return this.set({ page: 'import', overlay: null });
        case 'import-records':
          return this.set({ page: 'import', overlay: null });
        case 'back':
          this.goingBack = true;
          return this.set({ page: null, overlay: null });
        case 'imp-pick':
          return this.startReading();
        case 'imp-book':
          return this.set({ overlay: { type: 'book' } });
        case 'imp-setbook':
          s.imp.book = arg;
          return this.closeOverlay();
        case 'imp-restart':
          this.clearTimers();
          this.cleanPending();
          s.imp = freshImport();
          s.overlay = null;
          this.lastOverlayKey = '-';
          return this.render();
        case 'imp-menu':
          return this.set({ overlay: { type: 'menu' } });
        case 'discard-ask':
          return this.set({ overlay: { type: 'discard' } });
        case 'discard-yes':
          this.cleanPending();
          s.imp = freshImport();
          this.toast('已放弃，账本没有变化');
          return this.closeOverlay();
        case 'imp-pickcat':
          return this.set({ overlay: { type: 'picker', key: arg } });
        case 'imp-setcat': {
          const m = s.imp.mapping.find((x) => x.key === t.dataset.key);
          const orig = Q.mapping.find((x) => x.key === m.key);
          m.target = arg || null;
          m.status = !arg ? 'create' : arg === orig.target ? orig.status : 'user';
          s.imp.flash = m.key;
          this.cleanPending();
          return this.closeOverlay();
        }
        case 'imp-confirm-map':
          this.setImp({ busy: true });
          return this.schedule(() => this.setImp({ busy: false, step: 'preview', filter: 'all', flash: null }), 900);
        case 'imp-filter':
          return this.setImp({ filter: arg });
        case 'imp-apply':
          return this.applyImport();
        case 'imp-view':
          return this.set({ page: null, tab: 'home', month: '2026-11', homeView: 'list' });
        case 'undo-ask':
          return this.set({ overlay: { type: 'undo' } });
        case 'undo-yes':
          this.closeOverlay();
          return setTimeout(() => this.undoImport(), 210);
      }
    }

    cleanPending() {
      this.s.cats = this.s.cats.filter((c) => !c.pending);
    }
  }

  window.FlowApp = FlowApp;
  window.addEventListener('keydown', (e) => {
    if (lastActiveApp && lastActiveApp.onKey(e)) e.preventDefault();
  });
})();
