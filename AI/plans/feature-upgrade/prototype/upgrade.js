/* 功能升级示例：在旧版 FlowApp 上叠加多行备注、标签、搜索、连接 AI 和液态玻璃。 */
(function () {
  'use strict';
  const D = window.FT_DATA, S = window.FT_SEARCH, G = window.FT_GLASS, Base = window.FlowApp;
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const PATH = {
    back: '<path d="M10.5 5.5L4 12l6.5 6.5M4.5 12H20"/>', right: '<path d="M9.5 5.5L16 12l-6.5 6.5"/>',
    close: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>', search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/>',
    copy: '<rect x="8.5" y="8.5" width="11" height="11" rx="2.5"/><path d="M15.5 8.5V6a1.5 1.5 0 0 0-1.5-1.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5"/>',
    trash: '<path d="M5 7h14M10 7V5h4v2M7 7l1 12.5h8L17 7"/>', plus: '<path d="M12 5v14M5 12h14"/>',
  };
  const icon = (n, size = 20, sw = 1.7) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${PATH[n]}</svg>`;
  const money = (t) => (t.kind === 'income' ? '+' : '−') + (t.amount / 100).toLocaleString('zh-CN', { minimumFractionDigits: 2 });
  const dateText = (s) => { const [y, m, d] = s.split('-').map(Number); return `${y}年${m}月${d}日`; };
  const RISKY = D.perms.filter((p) => p.risk);
  const PRESET = {
    只读: ['bills.read'],
    日常记账: ['bills.read', 'assets.read', 'bills.write', 'catalog.write'],
    完全访问: D.perms.map((p) => p.id),
  };
  const newKey = () => ({ name: '', preset: '只读', perms: [...PRESET.只读], book: 'daily', days: '90 天' });
  const firstLine = (note) => {
    const lines = (note || '').split('\n').map((x) => x.trim()).filter(Boolean);
    return (lines[0] || '') + (lines.length > 1 ? ' …' : '');
  };

  class UpgradeApp extends Base {
    constructor(...args) {
      super(...args);
      this.el.addEventListener('contextmenu', (e) => this.openRowMenu(e));
    }
    reset() {
      super.reset();
      Object.assign(this.s, {
        tags: D.tags.map((t) => ({ ...t })), search: { q: '', chips: [], book: 'daily' },
        keys: D.aiKeys.map((k) => ({ ...k })), log: D.aiLog.map((l) => ({ ...l })), draft: newKey(), made: null,
      });
      this.render();
    }
    setTweaks(t) {
      super.setTweaks(t);
      this.el.dataset.glass = t.glass;
      if (this.s) { this.render(); G.paint(this.el, t.glass); this.lens.sync(); }
    }
    render() {
      const order = ['home', 'stats', 'assets', 'me'], from = this.shownTab;
      super.render();
      this.shownTab = this.s.page ? null : this.s.tab;
      if (this.tweaks.glass !== 'off' && !this.desktop && from && this.shownTab && from !== this.shownTab) {
        this.main.firstElementChild.classList.add(order.indexOf(from) < order.indexOf(this.shownTab) ? 'from-right' : 'from-left');
      }
      this.el.classList.toggle('has-overlay', !!this.s.overlay);
      G.paint(this.el, this.tweaks.glass);
      (this.lens ||= new window.FT_LENS(this)).sync();
      const area = this.overlayHost.querySelector('textarea');
      if (area) this.grow(area);
    }
    /* 顶栏右侧按钮放进一组，电脑端开启玻璃时成为一块悬浮玻璃 */
    renderHome() {
      return super.renderHome().replace(/(<button class="ft-icon-btn" data-act="view"[\s\S]*?)(<\/header>)/, '<span class="up-tools">$1</span>$2');
    }
    renderStats() {
      return super.renderStats().replace('<div class="ft-seg" role="tablist">', '<div class="ft-seg up-tools" role="tablist">');
    }
    openRowMenu(e) {
      const row = e.target.closest('.ft-row[data-id]');
      if (!row || !this.desktop) return;
      e.preventDefault();
      const box = this.el.getBoundingClientRect(), k = box.width / this.el.offsetWidth;
      const x = Math.min((e.clientX - box.left) / k, this.el.offsetWidth - 212), y = Math.min((e.clientY - box.top) / k, this.el.offsetHeight - 150);
      this.set({ overlay: { type: 'rowmenu', id: row.dataset.id, x, y } });
    }
    toast(...args) {
      super.toast(...args);
      G.paint(this.el, this.tweaks.glass);
    }
    tag(id) { return this.s.tags.find((t) => t.id === id); }
    grow(area) {
      area.style.height = 'auto';
      area.style.height = Math.min(area.scrollHeight, 22 * 5) + 'px';
    }

    /* ---------- 账单行与详情 ---------- */
    mark(text) {
      const words = (this.hl || []).filter(Boolean);
      if (!words.length) return esc(text);
      const re = new RegExp('(' + words.map((w) => w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|') + ')', 'gi');
      return text.split(re).map((x, i) => (i % 2 ? `<mark>${esc(x)}</mark>` : esc(x))).join('');
    }
    row(t, opt) {
      let note = firstLine(t.note);
      if (this.hl?.length) {
        const hit = (t.note || '').split('\n').find((l) => this.hl.some((w) => l.toLowerCase().includes(w.toLowerCase())));
        if (hit) note = hit;
      }
      let html = super.row({ ...t, note }, opt);
      if (this.hl) {
        html = html.replace(/(<span class="ft-row-(?:title|sub)">)([^<]*)/g, (_, a, b) => a + this.mark(b.replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&')));
        const tags = (t.tags || []).map((id) => this.tag(id)).filter(Boolean);
        if (tags.length) html = html.replace('</span><span class="ft-row-sub">', tags.map((x) => ` <span class="ft-tag">#${esc(x.name)}</span>`).join('') + '</span><span class="ft-row-sub">');
      }
      return html;
    }
    detailSheet(id) {
      const t = this.s.txs.find((x) => x.id === id) || D.otherBook.find((x) => x.id === id);
      if (!t) return '';
      const c = this.cat(t.category), acc = D.accounts.find((a) => a.id === t.account);
      const tags = (t.tags || []).map((x) => this.tag(x)).filter(Boolean);
      return this.sheet('', `<div class="ft-detail-hero"><span class="ft-tile is-lg${c.kind === 'income' ? ' is-income' : ''}">${esc(c.glyph)}</span>
          <div><div class="ft-label">${esc(c.name)}</div><div class="ft-hero-num num">${money(t)}</div></div></div>
        ${t.note ? `<p class="up-note">${esc(t.note)}</p>` : ''}
        ${tags.length ? `<div class="up-tags is-detail">${tags.map((x) => `<button class="up-tagbtn" data-act="tag-search" data-arg="${x.id}"><i style="background:${x.color}"></i>${esc(x.name)}</button>`).join('')}</div>` : ''}
        <dl class="ft-detail-list"><div><dt>日期</dt><dd>${dateText(t.date)}</dd></div><div><dt>账户</dt><dd>${esc(acc?.name || '未关联账户')}</dd></div>
          <div><dt>来源</dt><dd>${t.source === 'qianji' ? '从钱迹导入' : '手动记账'}</dd></div></dl>
        <div class="ft-detail-actions"><button class="ft-btn is-quiet" data-act="todo" data-arg="编辑">编辑</button>
          <button class="ft-btn is-text is-danger" data-act="delete-ask" data-arg="${t.id}">${icon('trash', 18)}删除</button></div>`);
    }

    /* ---------- 记一笔：标签行与多行备注 ---------- */
    openEntry() {
      super.openEntry();
      this.entry.tags = [];
      this.paintEntry();
    }
    entrySheet() {
      return super.entrySheet().replace(/<label class="ft-entry-note">.*?<\/label>/s,
        `<div class="up-tags" data-role="tags"></div><div class="up-tags is-suggest" data-role="suggest" hidden></div>
         <label class="ft-entry-note is-multi"><textarea data-role="note" rows="1" maxlength="2000" placeholder="备注，输入 # 加标签"></textarea></label>`);
    }
    paintEntry(bump) {
      super.paintEntry(bump);
      const box = this.overlayHost.querySelector('[data-role="tags"]');
      if (!box || !this.entry) return;
      const on = this.entry.tags || [];
      const used = (id) => this.s.txs.filter((t) => (t.tags || []).includes(id)).length;
      const rest = this.s.tags.filter((t) => !t.archived && !on.includes(t.id)).sort((a, b) => used(b.id) - used(a.id)).slice(0, 5);
      box.innerHTML = [...on.map((id) => [this.tag(id), true]), ...rest.map((t) => [t, false])]
        .map(([t, sel]) => `<button class="up-tagbtn${sel ? ' is-on' : ''}" aria-pressed="${sel}" data-act="entry-tag" data-arg="${t.id}"><i style="background:${t.color}"></i>${esc(t.name)}${sel ? icon('close', 13, 2) : ''}</button>`)
        .join('') + `<button class="up-tagbtn is-new" data-act="entry-hash">${icon('plus', 14, 2)}标签</button>`;
    }
    hash() {
      const area = this.overlayHost.querySelector('textarea');
      const m = area && area.value.slice(0, area.selectionStart).match(/[#＃]([^\s#＃]*)$/);
      return m ? { area, word: m[1], from: area.selectionStart - m[0].length, to: area.selectionStart } : null;
    }
    paintSuggest() {
      const box = this.overlayHost.querySelector('[data-role="suggest"]'), h = this.hash();
      if (!box) return;
      const list = h ? this.s.tags.filter((t) => t.name.includes(h.word) && !this.entry.tags.includes(t.id)).slice(0, 4) : [];
      const exact = h && this.s.tags.some((t) => t.name.toLowerCase() === h.word.toLowerCase());
      box.hidden = !h || (!list.length && !h.word);
      this.overlayHost.querySelector('[data-role="tags"]').hidden = !box.hidden;
      box.innerHTML = list.map((t) => `<button class="up-tagbtn" data-act="entry-pick" data-arg="${t.id}"><i style="background:${t.color}"></i>${esc(t.name)}${t.archived ? '<small>恢复并使用</small>' : ''}</button>`).join('') +
        (h?.word && !exact ? `<button class="up-tagbtn is-new" data-act="entry-create" data-arg="${esc(h.word)}">${icon('plus', 14, 2)}新建「${esc(h.word)}」</button>` : '');
    }
    useTag(id) {
      const h = this.hash();
      if (h) {
        h.area.value = (h.area.value.slice(0, h.from) + h.area.value.slice(h.to)).replace(/[ \t]+$/gm, '');
        h.area.setSelectionRange(h.from, h.from);
        this.entry.note = h.area.value;
        this.grow(h.area);
        h.area.focus();
      }
      this.tag(id).archived = false;
      if (!this.entry.tags.includes(id)) this.entry.tags.push(id);
      this.paintSuggest();
      this.paintEntry();
    }
    saveEntry(again) {
      const n = this.s.txs.length, tags = [...this.entry.tags];
      super.saveEntry(again);
      if (this.s.txs.length === n) return;
      Object.assign(this.s.txs[this.s.txs.length - 1], { tags, book: 'daily' });
      if (again) { this.entry.tags = []; this.paintEntry(); this.grow(this.overlayHost.querySelector('textarea')); }
    }

    /* ---------- 页面 ---------- */
    renderMe() {
      const item = (label, value, page) => `<button class="ft-item" data-act="tool" data-arg="${page}"><span class="ft-item-main">${label}</span><span class="ft-item-value">${value}</span>${icon('right', 18)}</button>`;
      const n = this.s.keys.filter((k) => k.active).length;
      const mark = '<div class="ft-section-title">通用</div>\n        <div class="ft-group">';
      return super.renderMe().replace(mark, `<div class="ft-section-title">连接</div><div class="ft-group">${item('连接 AI', n ? n + ' 把密钥' : '未开启', '连接 AI')}</div>${mark}`)
        .replace(/(<button class="ft-item" data-act="tool" data-arg="帮助与反馈">)/, item('实验室', this.tweaks.glass === 'off' ? '' : '液态玻璃已开启', '实验室') + '$1');
    }
    top(title, back = '') {
      return `<header class="ft-top has-back"><button class="ft-icon-btn" data-act="${back ? 'tool' : 'back'}" data-arg="${back}" aria-label="返回">${icon('back')}</button><span class="ft-top-title">${title}</span></header>`;
    }
    renderTools() {
      const page = { 搜索账单: 'pageSearch', '连接 AI': 'pageAi', 创建密钥: 'pageNewKey', 密钥已创建: 'pageMade', '操作记录': 'pageLog', 实验室: 'pageLab' }[this.s.page];
      return page ? this[page]() : super.renderTools();
    }

    /* 搜索 */
    ctx() { return { today: D.TODAY, tags: this.s.tags, cats: this.s.cats, accounts: D.accounts }; }
    pageSearch() {
      const q = this.s.search;
      return `${this.top('搜索账单')}<div class="ft-narrow">
        <label class="ft-picker-search up-search">${icon('search', 18)}<input data-role="q" value="${esc(q.q)}" placeholder="试试：上个月 餐饮 大于100 #出差" aria-label="搜索账单" autocomplete="off"></label>
        <div data-role="chips">${this.chipsHtml()}</div><div data-role="found">${this.foundHtml()}</div></div>`;
    }
    chipsHtml() {
      const { chips } = this.s.search;
      return chips.length ? `<div class="up-chips">${chips.map((c, i) => `<span class="up-cond"><button data-act="chip-text" data-arg="${i}" title="改回普通文字">${esc(c.label)}${c.hint && c.hint !== c.label ? `<small>${esc(c.hint)}</small>` : ''}</button><button data-act="chip-del" data-arg="${i}" aria-label="去掉条件 ${esc(c.label)}">${icon('close', 13, 2)}</button></span>`).join('')}</div>` : '';
    }
    foundHtml() {
      const { q, chips, book } = this.s.search, words = S.split(q);
      if (!chips.length && !words.length) {
        const eg = ['上个月 餐饮 大于100', '#出差 #待报销', '星巴克 信用卡', '去年 红包'];
        return `<div class="ft-section-title">可以这样搜</div><div class="up-chips is-eg">${eg.map((x) => `<button class="ft-chip" data-act="eg" data-arg="${x}">${x}</button>`).join('')}</div>
          <p class="ft-note" style="padding:12px var(--pad)">用空格隔开，会同时满足。日期、金额、分类和标签会自动变成条件。</p>`;
      }
      const ctx = this.ctx(), all = [...this.s.txs, ...D.otherBook];
      const hits = all.filter((t) => S.matches(t, chips, words, ctx));
      const here = hits.filter((t) => t.book === book || (!t.book && book === 'daily')), rest = hits.length - here.length;
      const other = book === 'daily' ? ['travel', '旅行账本'] : ['daily', '日常生活'];
      const more = rest ? `<div class="up-other"><span>${other[1]}有 ${rest} 笔符合</span><button class="ft-link" data-act="book-switch" data-arg="${other[0]}">去看看</button></div>` : '';
      if (!here.length) return `<div class="ft-empty"><div class="ft-empty-title">${book === 'daily' ? '日常生活' : '旅行账本'}里没有找到</div><p>${chips.length ? '去掉一个条件再试试。' : '换个词试试。'}</p></div>${more}`;
      const out = here.filter((t) => t.kind === 'expense').reduce((a, t) => a + t.amount, 0), inc = here.filter((t) => t.kind === 'income').reduce((a, t) => a + t.amount, 0);
      const y = (v) => (v / 100).toLocaleString('zh-CN', { minimumFractionDigits: 2 });
      this.hl = words.map((w) => w.replace(/^[#＃]/, ''));
      const html = `<div class="up-sum"><b class="num">${here.length}</b> 笔${out ? `<span>支出 <b class="num">${y(out)}</b></span>` : ''}${inc ? `<span>收入 <b class="num">${y(inc)}</b></span>` : ''}</div>${this.ledger(here)}${more}<div style="height:32px"></div>`;
      this.hl = null;
      return html;
    }
    paintSearch(keepInput) {
      const at = (r) => this.main.querySelector(`[data-role="${r}"]`);
      at('chips').innerHTML = this.chipsHtml();
      at('found').innerHTML = this.foundHtml();
      if (!keepInput) { at('q').value = this.s.search.q; at('q').focus(); }
    }
    absorb(final) {
      const s = this.s.search, end = final || /[\s　]$/.test(s.q), words = S.split(s.q);
      const keep = [];
      let took = false;
      words.forEach((w, i) => {
        const chip = end || i < words.length - 1 ? S.recognize(w, this.ctx()) : null;
        if (chip && !(s.plain || []).includes(w)) { s.chips = S.combine(s.chips, chip); took = true; } else keep.push(w);
      });
      if (took) s.q = keep.join(' ') + (keep.length && !final ? ' ' : '');
      return took;
    }

    /* 连接 AI */
    pageAi() {
      const keys = this.s.keys;
      return `${this.top('连接 AI')}<div class="ft-narrow">
        <div class="ft-imp-lead"><h2>让 AI 帮你查账和记账</h2><p>创建一把密钥，填进支持 MCP 的 AI 客户端。它只能做你允许的事，随时可以停用。</p></div>
        <div class="ft-section-title">密钥</div><div class="ft-group">${keys.map((k) => `<button class="ft-item" data-act="key-open" data-arg="${k.id}"><span class="ft-item-main">${esc(k.name)}<small>${k.preset} · ${k.books} · ${k.active ? '到 ' + k.until : '已停用'}</small></span><span class="ft-item-value">${k.active ? k.used : ''}</span>${icon('right', 18)}</button>`).join('') || '<p class="ft-note">还没有密钥</p>'}</div>
        <div class="ft-section-title">记录</div><div class="ft-group"><button class="ft-item" data-act="tool" data-arg="操作记录"><span class="ft-item-main">操作记录<small>AI 改过什么，7 天内可以撤销</small></span>${icon('right', 18)}</button></div>
        <div style="padding:24px var(--pad)"><button class="ft-btn is-primary is-block" data-act="tool" data-arg="创建密钥">创建密钥</button></div></div>`;
    }
    pageNewKey() {
      const d = this.s.draft, full = d.preset === '完全访问';
      const seg = (key, list) => `<div class="ft-seg up-seg">${list.map((x) => `<button class="${d[key] === x ? 'is-active' : ''}" data-act="draft" data-key="${key}" data-arg="${x}">${x}</button>`).join('')}</div>`;
      const books = [['daily', '日常生活'], ['travel', '旅行账本'], ['all', '全部账本，包括以后新建的']];
      return `${this.top('创建密钥', '连接 AI')}<div class="ft-narrow">
        <div class="ft-section-title">名称</div><label class="ft-picker-search"><input data-role="key-name" maxlength="80" value="${esc(d.name)}" placeholder="例如：书房电脑" aria-label="密钥名称"></label>
        <div class="ft-section-title">可以做什么</div><div style="padding:0 var(--pad) 8px">${seg('preset', ['只读', '日常记账', '完全访问', '自定义'])}</div>
        <div class="ft-group">${D.perms.map((p) => {
          const on = d.perms.includes(p.id);
          return `<button class="ft-item up-perm" role="switch" aria-checked="${on}" data-act="perm" data-arg="${p.id}" ${p.locked ? 'disabled' : ''}><span class="ft-item-main">${p.name}<small>${p.desc}</small>${on && p.risk ? `<small class="up-risk">${p.risk}</small>` : ''}</span><span class="up-switch${on ? ' is-on' : ''}"></span></button>`;
        }).join('')}</div>
        <div class="ft-section-title">可以看哪些账本</div><div class="ft-group">${books.map(([id, name]) => `<button class="ft-item" role="radio" aria-checked="${d.book === id}" data-act="draft" data-key="book" data-arg="${id}" ${full && id !== 'all' ? 'disabled' : ''}><span class="ft-item-main">${name}</span><span class="up-radio${d.book === id ? ' is-on' : ''}"></span></button>`).join('')}</div>
        <div class="ft-section-title">有效期</div><div style="padding:0 var(--pad)">${seg('days', ['30 天', '90 天', '1 年'])}</div>
        <p class="ft-note" style="padding:18px var(--pad) 0">AI 查到的账单内容会发给你连接的 AI 服务商。</p>
        <div class="ft-actionbar"><button class="ft-btn is-primary is-block" data-act="key-create">创建密钥</button></div></div>`;
    }
    pageMade() {
      const m = this.s.made;
      const line = (label, value) => `<div class="up-secret"><span class="ft-label">${label}</span><code>${esc(value)}</code><button class="ft-btn is-quiet" data-act="copied" data-arg="${label}">${icon('copy', 16)}复制</button></div>`;
      return `${this.top('密钥已创建', '连接 AI')}<div class="ft-narrow"><div class="ft-imp-lead"><h2>「${esc(m.name)}」可以用了</h2><p>把下面两项填进你的 AI 客户端。密钥只显示这一次，离开页面后就看不到了。</p></div>
        ${line('地址', 'https://home.ruibin-ningh.top:18473/mcp')}${line('密钥', m.secret)}
        <div style="padding:24px var(--pad)"><button class="ft-btn is-primary is-block" data-act="tool" data-arg="连接 AI">我已保存</button></div></div>`;
    }
    pageLog() {
      const state = { ok: ['', '撤销'], undone: ['已撤销', ''], changed: ['你后来改过，不能撤销', ''], expired: ['超过 7 天', ''] };
      return `${this.top('操作记录', '连接 AI')}<div class="ft-narrow"><div class="ft-group" style="margin-top:8px">${this.s.log.map((l) => `<div class="ft-item up-log"><span class="ft-item-main">${esc(l.title)}<small>${l.when} · ${esc(l.key)}</small>${l.lines.map((x) => `<small class="up-line">${esc(x)}</small>`).join('')}</span>${state[l.state][1] ? `<button class="ft-btn is-quiet up-undo" data-act="log-undo" data-arg="${l.id}">撤销</button>` : `<span class="ft-item-value">${state[l.state][0]}</span>`}</div>`).join('')}</div></div>`;
    }
    pageLab() {
      const on = this.tweaks.glass !== 'off';
      return `${this.top('实验室')}<div class="ft-narrow"><p class="ft-note" style="padding:4px var(--pad) 12px">还在打磨的功能，只影响这台设备，随时可以关掉。</p>
        <div class="ft-group"><button class="ft-item" role="switch" aria-checked="${on}" data-act="glass"><span class="ft-item-main">液态玻璃<small>${!this.desktop ? '导航、弹层和提示变得通透，底部导航会悬浮起来' : this.tweaks.shell === 'web' ? '顶部工具条悬浮起来，菜单变得通透' : '侧栏透出桌面壁纸的颜色，顶部工具条悬浮起来'}</small>${this.desktop ? '' : '<small>手机浏览器上可能会卡</small>'}</span><span class="up-switch${on ? ' is-on' : ''}"></span></button></div></div>`;
    }

    renderOverlay(ov) {
      if (ov.type === 'rowmenu') return `<div class="ft-overlay is-clear" data-act="scrim"><div class="ft-menu is-row" style="left:${ov.x}px;top:${ov.y}px" data-act="noop" role="menu">
        <button role="menuitem" data-act="detail" data-id="${ov.id}">打开账单详情</button><button role="menuitem" data-act="row-day" data-arg="${ov.id}">查看当天流水</button></div></div>`;
      const chosen = RISKY.filter((p) => this.s.draft.perms.includes(p.id));
      const list = (a) => `<ul class="up-risks">${a.map((p) => `<li><b>${p.name}</b>${p.risk}</li>`).join('')}</ul>`;
      const dialog = (title, body, actions, cls = '') => `<div class="ft-overlay is-center" data-act="scrim"><div class="ft-dialog ${cls}" data-act="noop" role="alertdialog" aria-label="${title}"><h3>${title}</h3>${body}<div class="ft-dialog-actions"><button class="ft-btn is-text" data-act="close">取消</button>${actions}</div></div></div>`;
      if (ov.type === 'risk') return dialog('这把密钥有这些风险', list(chosen), '<button class="ft-btn is-primary" data-act="key-yes" data-autofocus>我知道了，创建</button>');
      if (ov.type === 'full') return dialog('这把密钥可以操作你的全部账本', `<p>AI 可以查看、修改和删除账单，管理账户、账本和成员，还能导出整本账。创建后，它做这些事不会再逐次问你。</p>
          <p>账单备注、导入的文件里如果有误导性的文字，AI 可能会照着做。</p><p>只在你信任的设备和 AI 客户端里使用。</p>
          <details><summary>查看全部风险</summary>${list(RISKY)}</details>
          <label class="ft-picker-search up-pass"><input type="password" data-role="pass" placeholder="输入登录密码" aria-label="登录密码" autocomplete="off" data-autofocus></label><p class="up-error" data-role="pass-error" role="alert"></p>`,
        '<button class="ft-btn up-dangerbtn" data-act="key-full">创建完全访问密钥</button>', 'is-warning');
      if (ov.type === 'key') {
        const k = this.s.keys.find((x) => x.id === ov.id);
        return this.sheet(esc(k.name), `<dl class="ft-detail-list"><div><dt>权限</dt><dd>${k.preset}</dd></div><div><dt>账本</dt><dd>${k.books}</dd></div><div><dt>有效期</dt><dd>到 ${k.until}</dd></div><div><dt>上次使用</dt><dd>${k.used}</dd></div></dl>
          <div class="ft-detail-actions">${k.active ? `<button class="ft-btn is-quiet is-danger" data-act="key-stop" data-arg="${k.id}">停用这把密钥</button>` : '<button class="ft-btn is-quiet" disabled>已停用</button>'}</div>`);
      }
      return super.renderOverlay(ov);
    }
    makeKey() {
      const d = this.s.draft, name = d.name.trim() || 'AI 助手';
      const until = new Date(2026, 11, 20 + { '30 天': 30, '90 天': 90, '1 年': 365 }[d.days]);
      this.s.made = { name, secret: 'ftai_示例密钥_不可使用_7Qm2xV9c' };
      this.s.keys.unshift({ id: 'k' + Date.now(), name, preset: d.preset, active: true, used: '还没用过', books: { daily: '日常生活', travel: '旅行账本', all: '全部账本' }[d.book], until: `${until.getFullYear()}-${String(until.getMonth() + 1).padStart(2, '0')}-${String(until.getDate()).padStart(2, '0')}` });
      this.s.draft = newKey();
      this.set({ page: '密钥已创建', overlay: null });
    }

    /* ---------- 事件 ---------- */
    onInput(e) {
      const role = e.target.dataset.role;
      if (role === 'q') {
        this.s.search.q = e.target.value;
        const took = !e.isComposing && this.absorb(false);
        return this.paintSearch(!took);
      }
      if (role === 'key-name') { this.s.draft.name = e.target.value; return; }
      super.onInput(e);
      if (role === 'note') { this.grow(e.target); if (!e.isComposing) this.paintSuggest(); }
    }
    onKey(e) {
      if (e.target.dataset?.role === 'q' && e.key === 'Enter' && !e.isComposing) {
        this.absorb(true);
        this.paintSearch();
        return true;
      }
      if (e.target.tagName === 'TEXTAREA') {
        if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { this.saveEntry(false); return true; }
        if (e.key !== 'Escape') return false;
      }
      return super.onKey(e);
    }
    onClick(e) {
      const t = e.target.closest('[data-act]');
      if (!t || t.disabled) return;
      const arg = t.dataset.arg, s = this.s, q = s.search;
      switch (t.dataset.act) {
        case 'entry-tag': {
          const on = this.entry.tags;
          this.entry.tags = on.includes(arg) ? on.filter((x) => x !== arg) : [...on, arg];
          return this.paintEntry();
        }
        case 'entry-hash': {
          const a = this.overlayHost.querySelector('textarea');
          a.focus();
          a.setRangeText('#', a.selectionStart, a.selectionEnd, 'end');
          this.entry.note = a.value;
          return this.paintSuggest();
        }
        case 'entry-pick': return this.useTag(arg);
        case 'entry-create': {
          const id = 'g' + Date.now();
          s.tags.push({ id, name: arg, color: ['#2a66e8', '#217555', '#b3701a', '#a3456f'][s.tags.length % 4] });
          return this.useTag(id);
        }
        case 'tag-search': {
          const x = this.tag(arg);
          s.search = { q: '', book: 'daily', chips: [{ type: 'tag', word: '#' + x.name, id: x.id, label: '#' + x.name }] };
          return this.set({ page: '搜索账单', overlay: null });
        }
        case 'row-day': {
          const [, m, d] = s.txs.find((x) => x.id === arg).date.split('-').map(Number);
          s.search = { q: `${m}月${d}日`, book: 'daily', chips: [] };
          this.absorb(true);
          return this.set({ page: '搜索账单', overlay: null });
        }
        case 'eg': q.q = arg; this.absorb(true); return this.paintSearch();
        case 'chip-del': q.chips.splice(+arg, 1); return this.paintSearch();
        case 'chip-text': {
          const [c] = q.chips.splice(+arg, 1);
          (q.plain ||= []).push(c.word);
          q.q = (q.q.trim() + ' ' + c.word).trim() + ' ';
          return this.paintSearch();
        }
        case 'book-switch': q.book = arg; return this.paintSearch(true);
        case 'draft': {
          const d = s.draft, key = t.dataset.key;
          d[key] = arg;
          if (key === 'preset' && PRESET[arg]) d.perms = [...PRESET[arg]];
          if (key === 'preset' && arg === '完全访问') d.book = 'all';
          return this.render();
        }
        case 'perm': {
          const d = s.draft;
          d.perms = d.perms.includes(arg) ? d.perms.filter((x) => x !== arg) : [...d.perms, arg];
          const same = Object.keys(PRESET).find((k) => PRESET[k].length === d.perms.length && PRESET[k].every((x) => d.perms.includes(x)));
          d.preset = same && (same !== '完全访问' || d.book === 'all') ? same : '自定义';
          return this.render();
        }
        case 'key-create': {
          const d = s.draft, full = d.perms.length === D.perms.length && d.book === 'all';
          if (full) return this.set({ overlay: { type: 'full' } });
          return RISKY.some((p) => d.perms.includes(p.id)) ? this.set({ overlay: { type: 'risk' } }) : this.makeKey();
        }
        case 'key-yes': return this.makeKey();
        case 'key-full': {
          const pass = this.overlayHost.querySelector('[data-role="pass"]');
          if (pass.value) return this.makeKey();
          this.overlayHost.querySelector('[data-role="pass-error"]').textContent = '请输入登录密码。示例里随便填就行。';
          return pass.focus();
        }
        case 'key-open': return this.set({ overlay: { type: 'key', id: arg } });
        case 'key-stop':
          s.keys.find((k) => k.id === arg).active = false;
          this.toast('已停用，AI 不能再使用这把密钥');
          return this.closeOverlay();
        case 'copied': return this.toast('已复制' + arg);
        case 'log-undo':
          s.log.find((l) => l.id === arg).state = 'undone';
          this.render();
          return this.toast('已撤销，账本恢复到操作前');
        case 'glass':
          this.tweaks.glass = this.tweaks.glass === 'off' ? 'on' : 'off';
          return window.FT_APPLY();
      }
      if (t.dataset.act === 'tool' && arg === '搜索账单') s.search = { q: '', chips: [], book: 'daily' };
      super.onClick(e);
    }
  }
  window.FlowApp = UpgradeApp;
})();
