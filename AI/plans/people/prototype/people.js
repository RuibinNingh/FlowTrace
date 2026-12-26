/* 一起记的人、退出、打开邀请、账号、人物。
   图还是各画各的，因为问的问题不同：
     一起记的人  谁付了多少，一人一根柱子
     退出        哪些账跟你走，哪些留下
     人物        自己建的几个人，点一个看来往
   规则出自 ../decisions.md。 */
(function () {
  'use strict';
  const { TODAY, books, members, folks, deeds, accounts, invited, prefs, lens, bookOf, isFolk, nameOf, mine, face, photos } = window.FT;

  window.FT.people = (kit) => {
    const { book, money, esc, cat, catName, dayOf, sum, digits, words, cnDay, ICON, THIS, options, figure, line, block, cell, hero, bar, foot, go, aside, pill, doing, field, adder, setRow, say, two, lit, me, devices, server, serverName } = kit;
    const back = (page, title, side = '') => bar(title, side).replace('data-open="我的"', `data-open="${page}"`);
    const withWho = (id) => { const k = bookOf(id); return !k || k.people.length < 2 ? '只有我' : k.people.slice(1).map(nameOf).join('、'); };
    const others = (k, but) => k.people.filter((p) => p !== 'me' && p !== but);
    /** 能在圆里显示谁的名字，左边都有头像。 */
    const faceLine = ({ id, title, note = '', amount = '', heavy = 0, attrs = '', cls = '' }) => `<button class="line face-line ${cls}" ${attrs}>${id === 'none' ? '<i class="face blank" style="--s:28px"></i>' : face(id)}<span class="t" style="font-weight:${words(heavy)}">${esc(title)}</span><span class="c">${note}</span><span class="a" style="font-weight:${digits(heavy)}">${amount}</span></button>`;
    const choice = (key, on, name, note) => `<button class="set tall" data-flip="${key}" role="switch" aria-checked="${!!on}"><span>${name}<small>${note}</small></span><i class="flip"></i></button>`;
    const notes = (...l) => `<ul class="how plain">${l.map((x) => `<li>${x}</li>`).join('')}</ul>`;

    // ---------- 一起记的人 ----------
    /** 等点头的事。我提出的也列在这里，能收回。 */
    const asks = { deco: [{ id: 1, kind: 'join', by: 'ning' }], trip: [{ id: 2, kind: 'kick', by: 'jie', who: 'ning' }] };
    const paid = (k, month) => book.of(k.id).filter((b) => b.kind === 'expense' && (!month || b.date.startsWith(THIS)));
    const waits = (k, l, id) => l.filter((b) => b.payer === id && b.by !== id && !b.taken && !k.yes[id]);
    function groups(k, list) {
      const extra = [...new Set(list.map((b) => b.payer).filter((p) => p && !k.people.includes(p)))];
      return [...k.people, ...extra, ...(list.some((b) => !b.payer) ? ['none'] : [])].map((id) => {
        const l = list.filter((b) => (b.payer || 'none') === id);
        return { id, name: id === 'none' ? '没写谁付的' : nameOf(id), tag: id === 'none' ? '没写' : isFolk(id) ? nameOf(id).replace(/（.*/, '') : nameOf(id), list: l, v: sum(l) };
      });
    }
    function kinds(g) {
      const by = new Map();
      g.list.forEach((b) => by.set(b.cat, (by.get(b.cat) || 0) + b.amount));
      return [...by].sort((a, b) => b[1] - a[1]).slice(0, 4).map(([id, x]) => `<p class="item"><span>${catName(id)}</span><b>${money(x)}</b></p>`).join('');
    }

    /** 选中一个人，只讲这个人。 */
    function about(k, g) {
      const see = g.list.length ? pill(`seeby:${g.id}`, '看这些账') : '';
      if (g.id === 'none') {
        const own = g.list.filter((b) => b.by === 'me');
        return g.list.map((b) => line({ title: b.note.split('\n')[0], note: `${cnDay(b.date)}，${b.by === 'me' ? '我记的' : `归${nameOf(b.by)}管`}`, amount: money(b.amount), attrs: 'disabled' })).join('') + (own.length ? doing(pill('fill', `我记的 ${own.length} 笔都是我付的`)) : '');
      }
      if (g.id === 'me') return kinds(g) + doing(see);
      if (isFolk(g.id)) return kinds(g) + say(g.id[0] === 'p' ? `${g.name}是你建的人物，别人看到的是“${g.name}（${esc(me.name)}的）”。` : '别人建的人物，不算到谁名下。') + doing(see);
      const w = waits(k, g.list, g.id), n = g.name;
      return kinds(g) + (w.length ? say(`${n}还没同意别人替记。这 ${w.length} 笔先算进这本账，不算到${n}名下。`) : '')
        + (k.people.length < 3 ? say(`只有两个人，谁也移不走谁。不想一起记了，可以自己退出。`) : '')
        + doing(see, k.people.length > 2 ? pill(`kick:${g.id}`, `请${n}离开`, true) : '');
    }

    /** 谁付了多少，一人一根。金额藏起来时一样高。 */
    function columns(v, gs, at) {
      const most = Math.max(...gs.map((g) => g.v), 1), H = v.phone ? 96 : 104;
      return `<div class="folk-cols" data-drop="pwho" data-style="lens" data-live>${gs.map((g) => `<button data-put="pwho:${g.id}" class="${g.id === at ? 'at' : at ? 'dim' : ''}" aria-pressed="${g.id === at}" aria-label="${esc(g.name)} ${money(g.v)}"><b>${g.v ? kit.short(g.v) : ''}</b><i class="${g.id === 'none' ? 'unsaid' : isFolk(g.id) ? 'folk' : ''}" style="height:${prefs.hide ? 40 : Math.max(3, (g.v / most) * H).toFixed(1)}px"></i><span>${esc(g.tag)}</span></button>`).join('')}</div>`;
    }

    function members(v) {
      const M = v.s.mem;
      if (!bookOf(M.book)) M.book = 'home';
      const k = bookOf(M.book), alone = k.people.length < 2, list = paid(k, M.span === 'month'), gs = groups(k, list), total = sum(list), who = !alone && gs.find((g) => g.id === M.who);
      if (!who && M.who && !M.who.startsWith('gone')) M.who = null;
      const since = book.of(k.id).reduce((d, b) => (b.date < d ? b.date : d), TODAY);
      const summary = who ? figure(who.id === 'none' ? who.name : `${esc(who.name)}付了`, money(who.v), who.list.length ? `${who.list.length} 笔，占 ${Math.round((who.v / (total || 1)) * 100)}%` : '还没付过')
        : figure('一共花了', money(total), alone ? '现在只有你在记' : `${k.people.length} 个人，${M.span === 'month' ? '这个月' : `从${cnDay(since)}起`} ${list.length} 笔`);
      const tabs = options('mbook', 'mbook', books.map((b) => [b.id, b.name]), k.id, 'on-top', true);
      const span = `<div class="spans">${options('mspan', 'mspan', [['all', '全部'], ['month', '本月']], M.span)}</div>`;

      const todo = (asks[k.id] || []).map((q) => {
        const free = nameOf(others(k, q.who)[0]);
        if (q.by === 'me') return `<div class="note-row"><p>${q.kind === 'join' ? '你想请一个人加入' : `你想请${nameOf(q.who)}离开`}<small>等${free}点头</small></p><button data-x="nod:${q.id}:back">收回</button></div>`;
        return `<div class="note-row"><p>${nameOf(q.by)}${q.kind === 'join' ? '想请一个人加入' : `想请${nameOf(q.who)}离开`}<small>${q.kind === 'join' ? '你点头后，邀请才能用' : `${nameOf(q.who)}也看得到这个申请`}</small></p><button data-x="nod:${q.id}:yes">同意</button><button class="plain" data-x="nod:${q.id}:no">不同意</button></div>`;
      }).join('');
      const rows = gs.map((g) => {
        const w = g.id !== 'me' && !isFolk(g.id) ? waits(k, g.list, g.id).length : 0, open = who && who.id === g.id;
        const note = w ? `${w} 笔等同意` : g.id === 'none' ? `${g.list.length} 笔` : isFolk(g.id) ? '人物' : '';
        return `<div class="row${open ? ' open' : ''}">${faceLine({ id: g.id, title: g.name, note, amount: money(g.v), heavy: g.v / 3, attrs: `data-put="pwho:${g.id}" aria-expanded="${!!open}"` })}${open && v.phone ? `<div class="more">${about(k, g)}</div>` : ''}</div>`;
      }).join('') + k.gone.map((x) => {
        const l = book.all.filter((b) => b.snap === x.id && b.book === k.id), open = M.who === 'gone:' + x.id;
        return `<div class="row left-row${open ? ' open' : ''}">${faceLine({ id: x.id, title: nameOf(x.id), note: `已退出，留下快照 ${l.length} 笔`, amount: money(sum(l)), attrs: `data-put="pwho:gone:${x.id}" aria-expanded="${open}"`, cls: 'snap' })}${open ? `<div class="more">${say(`${nameOf(x.id)}在${cnDay(x.on)}退出，账都带走了。快照只能看，不算进上面的合计。`)}${doing(pill('seegone', '看这些快照'))}</div>` : ''}</div>`;
      }).join('');
      const mineSet = block('我付的账', '', choice(`yes:${k.id}`, k.yes.me, '别人可以替我记账', '记成我付的，直接算进我的花销') + choice(`open:${k.id}`, k.open.me, '大家都能改归我管的账', '关着时，金额只有我能改'));
      const code = 'K7QM-3XRD', invite = M.asking ? block('邀请一个人', '', `<div class="invite"><div class="qr">二维码</div><div><div class="secret"><small>邀请链接，只能用一次，7 天内有效</small><code>https://flowtrace.example/#/join/${code}</code><button data-x="copy:邀请链接">复制</button></div><div class="secret"><small>也可以把邀请码念给对方</small><code>${code}</code><button data-x="copy:邀请码">复制</button></div></div></div>`
        + say(alone ? '对方要先有这个服务器的账号。加入后，这本账就是你们两个人的。' : `对方要先有这个服务器的账号。等${others(k).map(nameOf).join('或')}点头后，邀请才能用。`)) : '';

      if (alone) {
        return hero(bar('一起记的人', span), summary, '', 'solo', tabs) + `<div class="body">${two(invite || block('请人一起记之后', '', notes('每个人都能记、能看，也都能改分类和预算，谁也不比谁多管一点。', '一笔账归付钱的那个人管，金额只有那个人能改。', '对方看不到你的账户、余额和别的账本。')), '')}</div>${foot(M.asking ? aside('mask:0', '收起') : '', M.asking ? go('copy:邀请链接', '复制邀请链接') : go('mask:1', '邀请一个人'))}`;
      }
      const right = v.phone ? '' : who ? block(who.name, `${who.list.length} 笔`, `<div class="more">${about(k, who)}</div>`) : '';
      return hero(bar('一起记的人', span), summary, columns(v, gs, who && who.id), 'cols', tabs)
        + `<div class="body">${two((v.phone ? invite : '') + (todo ? block('等点头的', '', todo) : '') + block('谁付的', '', rows), (v.phone ? '' : invite) + right + mineSet)}</div>${foot(M.asking ? aside('mask:0', '收起') : aside(`leave:${k.id}`, '退出这本账'), M.asking ? go('copy:邀请链接', '复制邀请链接') : go('mask:1', '邀请一个人'))}`;
    }

    // ---------- 退出 ----------
    /** 归我的跟我走：算到我名下的、从我账户出的、我记的而且人物付或没写谁付的。 */
    const goes = (b) => b.payer === 'me' ? mine(b) || !!b.account : b.by === 'me' && (!b.payer || isFolk(b.payer));
    function leaving(v) {
      const L = v.s.leave, k = bookOf(L.book);
      if (!k || k.people.length < 2) return hero(back('成员', '退出'), figure('不用退出', null, '只有你一个人的账本，直接删掉就行'), '', 'gone', '') + '<div class="body"></div>';
      const all = book.of(k.id), out = all.filter(goes), stay = all.filter((b) => !goes(b)), a = sum(out), b2 = sum(stay), rest = nameOf(others(k)[0]), group = others(k).map(nameOf).join('、');
      const run = L.step === 'run', wipe = L.way === 'wipe', share = run ? L.n / (out.length || 1) : 1, W = a * share + b2 || 1;
      const pic = `<div class="parting${wipe ? ' wipe' : ''}"><i class="goes" style="flex-grow:${(a * share).toFixed(0)}"></i><i class="stays" style="flex-grow:${b2}"></i></div><div class="names">${[[a * share, wipe ? '勾销' : '跟你走'], [b2, `留给${group}`]].map(([x, w]) => `<span style="flex-grow:${x.toFixed(0)}" class="at">${(x / W) * kit.wide(v) > w.length * 14 ? w : ''}</span>`).join('')}</div>`;
      const summary = run ? figure(wipe ? '正在勾销' : '正在搬', lit(L.n), '可以先去看别的，好了会告诉你') : figure('归你的', money(a), `${out.length} 笔，${wipe ? '会从你这里删掉' : '会跟你走'}`);
      if (run) return hero(back('成员', `退出「${esc(k.name)}」`), summary, pic, 'part', '') + '<div class="body"></div>';
      const homes = books.filter((x) => x.people.length < 2 && !x.archived && x.cur === k.cur);
      const way = (id, name, note, more = '') => `<div class="way${L.way === id ? ' on' : ''}"><button role="radio" aria-checked="${L.way === id}" data-put="lway:${id}"><i class="dot"></i><span>${name}<small>${note}</small></span></button>${L.way === id ? more : ''}</div>`;
      const extra = out.filter((b) => b.payer !== 'me').length;
      const kept = stay.filter((b) => b.by === 'me' && b.payer !== 'me').length;
      const body = two(
        block('你的账怎么办', '', `<div role="radiogroup">${way('back', '回到我的账本', '你的花销和账户余额都不变', `<div class="chips pickers"><button data-x="lto:new" aria-pressed="${L.to === 'new'}">新建一本“${esc(k.name)}”</button>${homes.map((h) => `<button data-x="lto:${h.id}" aria-pressed="${L.to === h.id}">${esc(h.name)}</button>`).join('')}</div>`)}${way('wipe', '一笔勾销', '从你这里删掉，不能找回。账户余额不变', `<div class="way-more">${field('lpass', '登录密码', '勾销前再确认一次', 'password')}</div>`)}</div>`)
          + (extra ? say(`里面有 ${extra} 笔是人物付的，或者没写谁付的。是你记的，所以也归你，搬过去后仍然不算你花的。`) : '')
          + (kept ? say(`你替${group}记的 ${kept} 笔留在这里，照常算。`) : ''),
        block(`${group}会看到`, '一份快照，只能看，不算数', `<div class="snaps stand">${v.slip(out.slice(-3).reverse().map((b) => ({ ...b, snap: 'me' })), true).replaceAll('我的快照', `${esc(me.name)}的快照`)}</div>` + say(`只留下现在这一刻的样子。以后你怎么改，${rest}都看不到。`)));
      return hero(back('成员', `退出「${esc(k.name)}」`), summary, pic, 'part', '') + `<div class="body">${body}</div>${foot(aside('lstop', '不退出'), go('lgo', wipe ? '勾销并退出' : '退出', wipe && !v.f.lpass).replace('class="go-on"', `class="go-on${wipe ? ' hard' : ''}"`))}`;
    }
    function depart(v) {
      const L = v.s.leave, k = bookOf(L.book), out = book.of(k.id).filter(goes), t0 = performance.now(), n = out.length;
      L.step = 'run'; L.n = n;
      clearInterval(v.leaving);
      v.leaving = setInterval(() => {
        const p = Math.min(1, (performance.now() - t0) / 1700);
        L.n = Math.round(n * (1 - p));
        if (p < 1) { if (v.page === '退出') v.render(); return; }
        clearInterval(v.leaving);
        let word = '勾销了，账户余额没变';
        if (L.way === 'wipe') {
          // 钱早就花出去了：删掉账单，补一笔调整，余额才对得上
          out.forEach((b) => { if (b.account) book.adjust.push({ date: TODAY, account: b.account, amount: b.kind === 'income' ? b.amount : -b.amount }); });
          const gone = new Set(out.map((b) => b.id));
          book.all = book.all.filter((b) => !gone.has(b.id));
        } else {
          let to = L.to;
          if (to === 'new') { to = 'own-' + k.id; books.splice(books.indexOf(k), 0, { ...k, id: to, people: ['me'], yes: {}, open: {}, gone: [], archived: false }); lens.on.add(to); }
          // 原来不算我花的，搬回一个人的账本也不能变成我花的
          out.forEach((b) => { if (!mine(b)) b.noStats = b.noBudget = true; });
          out.forEach((b) => { b.book = to; });
          word = `退出了，${n} 笔都在「${esc(bookOf(to).name)}」里`;
        }
        books.splice(books.indexOf(k), 1);
        lens.on.delete(k.id);
        if (!lens.list().length) lens.every();
        L.step = 'ask';
        book.views.forEach((q) => { q.s.book = 'home'; q.s.mem.book = 'home'; q.s.mem.who = null; q.filter = null; if (q.page === '退出') q.goto('流水'); });
        book.changed();
        v.toast(word);
      }, 60);
    }

    // ---------- 打开邀请 ----------
    function joining(v) {
      const k = invited.book, by = k.people.filter((p) => p !== 'me'), list = invited.bills(9000), had = !!bookOf(k.id);
      const pic = `<div class="meet">${by.map((p) => `<span>${face(p, 64)}${nameOf(p)}</span>`).join('')}<span class="${had ? '' : 'you'}">${had ? face('me', 64) : '<i class="face blank" style="--s:64px"></i>'}你</span></div>`;
      return hero(back('流水', '邀请'), figure(had ? '你在里面了' : `${nameOf(by[0])}请你一起记`, null, `「${k.name}」，${by.map(nameOf).join('和')}在记，已经有 ${list.length} 笔`), pic, 'meet', '')
        + `<div class="body">${two(block('加入以后', '', notes('大家看得到你在这本账里记的每一笔，还有你的昵称和头像。', '看不到你的账户、余额，也看不到你别的账本。', '每个人都一样，没有谁管着谁。想走的时候，可以带着自己的账退出。')),
          block('已经记了的', '', list.map((b) => line({ title: b.note, note: `${nameOf(b.payer)}付`, amount: money(b.amount), heavy: b.amount, attrs: 'disabled' })).join('')))}</div>${foot(had ? '' : aside('jno', '不加入'), go(had ? 'jsee' : 'jyes', had ? '去看看' : '加入'))}`;
    }

    // ---------- 账号 ----------
    function person(v) {
      const C = v.s.acc, on = (k) => v.s.board === k, live = devices.filter((d) => !d.off), keys = kit.keys().filter((x) => x.on);
      const summary = `<div class="sum whoami"><button class="portrait" data-x="photo" aria-label="换头像">${face('me', 76)}</button><div><p class="big"><span class="lead">${esc(me.name)}</span></p><p class="text">登录名 xiaoman，${esc(serverName())}服务器</p></div></div>`;
      const boards = {
        nick: () => adder('nick', '昵称', me.name, 'nick', '改好') + say('一起记的人看到的是这个名字，登录名不变。'),
        face: () => `<div class="face-pick">${face('me', 76)}<p>${photos.me ? '一起记的人看到的是这张照片。' : '没放照片时，按你的账号画没放照片。每个人的都不一样，也不会变。'}</p></div>` + doing(pill('photo', photos.me ? '换一张照片' : '选一张照片'), photos.me ? pill('nophoto', '用回笔迹') : ''),
        pass: () => (C.done ? say(`改好了，其他设备都已经退出。连着的 AI 还能用，要一起停掉吗？`) + doing(pill('keepai', '留着'), pill('stopai', '停掉', true))
          : field('p0', '现在的密码', '', 'password') + field('p1', '新密码', '至少 12 个字符', 'password') + field('p2', '再输一次', '', 'password') + doing(pill('newpass', '改好')) + say(C.why || '改好后，其他设备要重新登录。')),
        gear: () => devices.map((d) => `<div class="note-row"><p>${d.name}<small>${d.off ? '已经退出，不再同步' : `${d.used}，登录到${d.until}`}</small></p>${d.off || d.id === 'pc' ? '' : `<button class="bad" data-x="kickdev:${d.id}">让它退出</button>`}</div>`).join('') + say('退出后不能再同步，但已经存在上面的账没法远程删掉。'),
        server: () => server(v),
      };
      const tiles = `<div class="tiles">${cell('昵称', esc(me.name), 'data-put="board:nick"', on('nick'))}${cell('头像', photos.me ? '照片' : '没放照片', 'data-put="board:face"', on('face'))}${cell('密码', '改密码', 'data-put="board:pass"', on('pass'))}${cell('登录的设备', `${live.length} 台`, 'data-put="board:gear"', on('gear'))}${cell('登录名', 'xiaoman', 'data-x="none"')}${cell('服务器', esc(serverName()), 'data-put="board:server"', on('server'))}</div>${boards[v.s.board] ? `<div class="board">${boards[v.s.board]()}</div>` : ''}`;
      const seen = books.map((b) => line({ title: b.name, note: [withWho(b.id), b.archived && '已归档'].filter(Boolean).join('，'), amount: `${book.of(b.id).length} 笔`, attrs: `data-x="tobook:${b.id}"` })).join('');
      return hero(bar('账号'), summary, '', 'me', '') + `<div class="body">${two(block('资料', '', tiles) + (C.ask ? say('没记完的内容仍留在这台设备上。') + doing(pill('logout', '退出登录', true), pill('askout:', '不退出')) : doing(pill('askout:1', '退出登录'))), block('能看到的账本', '', seen))}</div>`;
    }

    // ---------- 人物 ----------
    function cast(v) {
      const P = v.s.cast, few = folks.filter((x) => !x.whose && !x.shut), one = few.find((x) => x.id === P.who);
      const pic = `<div class="faces" data-drop="fwho" data-style="lens">${few.map((p) => `<button data-put="fwho:${p.id}" class="${p.id === P.who ? 'at' : P.who ? 'dim' : ''}" aria-pressed="${p.id === P.who}">${face(p.id, 56)}<span>${esc(p.name)}</span></button>`).join('')}<button class="new" data-put="fwho:new" aria-label="加一个人"><i class="face blank" style="--s:56px">${ICON.add}</i><span>加一个</span></button></div>`;
      const bills = (id) => book.all.filter((b) => b.payer === id && !b.snap);
      if (!one) {
        const add = P.who === 'new' ? block('加一个人', '', adder('fname', '名字', '例如：外婆', 'fadd')) : '';
        const shut = folks.filter((x) => !x.whose && x.shut);
        return hero(bar('人物'), figure('建了', lit(few.length, '个'), '自己建的，只有你看得到'), pic, 'cast', '') + `<div class="body">${two(add + block('什么时候用得上', '', notes('家里人替你付了钱，付款人选这个人，就不会算成你花的。', '没有账号的人也能写进来，不用对方注册。', '帮过忙、搬过家这些没有钱的事，也可以记一笔人情。')), shut.length ? block('收起来的', '', shut.map((p) => `<div class="note-row"><p>${esc(p.name)}</p><button data-x="fback:${p.id}">放回来</button></div>`).join('')) : '')}</div>`;
      }
      const n = esc(one.name), events = [...(deeds[one.id] || []).map((d) => ({ ...d })), ...bills(one.id).map((b) => ({ date: b.date, dir: 'in', what: b.note.split('\n')[0], amount: b.amount, book: b.book }))].sort((a, b) => (a.date < b.date ? 1 : -1));
      const time = events.map((e) => `<section class="day"><h3><b>${dayOf(e.date)}</b><span>${+e.date.slice(5, 7)}月</span></h3><div><p class="line deed"><span class="t">${esc(e.what)}</span><span class="c">${e.amount ? `${n}替我付${e.book === 'home' ? '' : `，${esc(bookOf(e.book) ? bookOf(e.book).name : '')}`}` : e.dir === 'in' ? `${n}帮我` : `我帮${n}`}</span><span class="a">${e.amount ? money(e.amount, 'CNY') : ''}</span></p></div></section>`).join('');
      const form = P.adding ? `<div class="board">${setRow('谁帮谁', options('fdir', 'fdir', [['in', `${n}帮我`], ['out', `我帮${n}`]], P.dir, 'on-pad'))}${adder('deed', '什么事', '例如：帮忙搬家', 'deed', '记下')}</div>` : '';
      const pals = [...new Set(books.flatMap((b) => b.people))].filter((p) => p !== 'me'), on = (k) => v.s.board === k;
      const boards = {
        frename: () => adder('frename', '改名', one.name, 'frename', '改好'),
        fis: () => `<div class="chips pickers">${pals.map((p) => `<button data-x="fis:${p}" aria-pressed="${one.is === p}">${nameOf(p)}</button>`).join('')}<button data-x="fis:" aria-pressed="${!one.is}">都不是</button></div>${say('只是给你自己看的标记，对方不会知道，也不会改动对方的账。')}`,
      };
      const tiles = `<div class="tiles">${cell('名字', n, 'data-put="board:frename"', on('frename'))}${cell('是一起记的人吗', one.is ? `这是${nameOf(one.is)}` : '没标', 'data-put="board:fis"', on('fis'))}</div>${boards[v.s.board] ? `<div class="board">${boards[v.s.board]()}</div>` : ''}${doing(pill('fshut', '收起来'))}`;
      return hero(bar('人物'), figure(n, null, events.length ? `从${cnDay(events.at(-1).date)}起，记了 ${events.length} 件事` : '还没有记过'), pic, 'cast', '')
        + `<div class="body">${two(block('来往', `<button data-x="fdeed">${P.adding ? '收起' : '记一件'}</button>`, form + (time || '<p class="none">替你付的钱、帮过的忙，都会排在这里</p>'), 'tight'), block('这个人', '只有你看得到', tiles))}</div>`;
    }

    // ---------- 动作 ----------
    const clear = (v, ...k) => k.forEach((x) => { delete v.f[x]; });
    function put(v, k, x) {
      const s = v.s, M = s.mem, P = s.cast, top = () => { v.$('.sub').scrollTop = 0; };
      const does = {
        mbook() { M.book = s.book = x; M.who = null; M.asking = false; top(); }, mspan() { M.span = x; }, pwho() { M.who = v.tapped && M.who === x ? null : x; },
        lway() { s.leave.way = x; clear(v, 'lpass'); }, fwho() { P.who = v.tapped && P.who === x ? null : x; P.adding = false; s.board = null; }, fdir() { P.dir = x; },
      };
      if (!does[k]) return false;
      does[k]();
      v.render();
      return true;
    }
    function toggle(v, key) {
      const [k, id] = key.split(':');
      if (k !== 'yes' && k !== 'open') return false;
      const b = bookOf(id); b[k].me = !b[k].me;
      if (k === 'yes') v.toast(b.yes.me ? '以后记成你付的，直接算进你的花销' : '以后记成你付的，要你看过才算');
      book.changed();
      return true;
    }
    function photo() {
      const i = document.createElement('input');
      i.type = 'file'; i.accept = 'image/*';
      i.onchange = () => { if (i.files[0]) { photos.me = URL.createObjectURL(i.files[0]); book.changed(); } };
      i.click();
    }
    function act(v, code) {
      const at = code.indexOf(':'), k = at < 0 ? code : code.slice(0, at), a = at < 0 ? '' : code.slice(at + 1), s = v.s, M = s.mem, P = s.cast, L = s.leave, val = (x) => (v.f[x] || '').trim(), one = folks.find((x) => x.id === P.who);
      const show = (id, who) => { lens.only(id); v.goto('流水'); v.looked(); if (who) { v.s.q = who; v.goto('搜索'); } };
      const does = {
        mask() { M.asking = a === '1'; M.who = null; v.$('.sub').scrollTop = 0; },
        nod() {
          const [id, how] = a.split(':'), l = asks[M.book], i = l.findIndex((q) => q.id === +id), [q] = l.splice(i, 1), who = q.who;
          const undo = () => { l.splice(i, 0, q); book.changed(); };
          if (how === 'yes' && q.kind === 'kick') {
            const b = bookOf(M.book), keep = b.people.slice(), n = nameOf(who), was = book.all;
            b.people = b.people.filter((p) => p !== who); b.gone.push({ id: who, on: TODAY });
            book.all = book.all.map((x) => (x.book === b.id && (x.payer === who || (x.by === who && !x.payer)) ? { ...x, snap: who } : x));
            return v.toast(`${n}离开了，留下一份快照`, () => { b.people = keep; b.gone.pop(); book.all = was; undo(); });
          }
          v.toast(how === 'back' ? '收回了' : how === 'yes' ? `点头了，${nameOf(q.by)}的邀请可以用了` : `没同意，${nameOf(q.by)}会看到`, undo);
        },
        kick() { const l = asks[M.book] = asks[M.book] || []; if (!l.some((q) => q.who === a)) l.push({ id: Date.now(), kind: 'kick', by: 'me', who: a }); M.who = null; v.$('.sub').scrollTop = 0; v.toast(`要${nameOf(others(bookOf(M.book), a)[0])}点头，${nameOf(a)}也看得到`); },
        fill() { const few = book.of(M.book).filter((b) => !b.payer && b.by === 'me'); few.forEach((b) => { b.payer = 'me'; }); M.who = null; v.toast(`${few.length} 笔都记成你付的了`, () => { few.forEach((b) => { b.payer = null; }); book.changed(); }); },
        seeby() { show(M.book, a === 'me' ? '我付' : `${nameOf(a).replace(/（.*/, '')}付`); return true; },
        seegone() { show(M.book); return true; },
        leave() { Object.assign(L, { book: a, way: 'back', to: 'new', step: 'ask' }); v.goto('退出'); return true; },
        lto() { L.to = a; }, lstop() { v.goto('成员'); return true; }, lgo() { clear(v, 'lpass'); depart(v); },
        jno() { v.goto('流水'); v.toast('没加入。邀请 7 天内还能用'); return true; },
        jyes() { const b = invited.book; b.people = ['me', ...b.people]; books.push(b); book.all.push(...invited.bills(book.next)); book.next += 10; lens.on.add(b.id); show(b.id); v.toast('加入了，以后默认一起看'); return true; },
        jsee() { show(invited.book.id); return true; },
        // 账号
        photo, nophoto() { delete photos.me; }, nick() { if (val('nick')) { me.name = val('nick'); s.board = null; v.toast('改好了'); } clear(v, 'nick'); },
        newpass() { s.acc.why = !v.f.p0 ? '先输现在的密码' : (v.f.p1 || '').length < 12 ? '新密码至少 12 个字符' : v.f.p1 !== v.f.p2 ? '两次输的不一样' : ''; if (!s.acc.why) { devices.forEach((d) => { if (d.id !== 'pc') d.off = true; }); s.acc.done = true; clear(v, 'p0', 'p1', 'p2'); } },
        keepai() { s.acc.done = false; s.board = null; v.toast('AI 照常能用'); }, stopai() { kit.keys().forEach((x) => { x.on = false; }); s.acc.done = false; s.board = null; v.toast('AI 都停用了'); },
        kickdev() { const d = devices.find((x) => x.id === a); d.off = true; v.toast(`${d.name}已经退出`); }, askout() { s.acc.ask = a; }, logout() { s.acc.ask = ''; v.goto('登录'); return true; },
        tobook() { s.book = a; v.goto('成员'); return true; },
        // 人物
        fadd() { const name = val('fname'); if (!name) return; const p = { id: 'p:' + Date.now(), name }; folks.push(p); P.who = p.id; clear(v, 'fname'); }, fdeed() { P.adding = !P.adding; }, deed() { if (!val('deed')) return; (deeds[one.id] = deeds[one.id] || []).push({ date: TODAY, dir: P.dir, what: val('deed') }); P.adding = false; clear(v, 'deed'); v.toast('记下了'); },
        frename() { if (val('frename')) one.name = val('frename'); s.board = null; clear(v, 'frename'); }, fis() { one.is = a || undefined; s.board = null; v.toast(a ? `标好了，只有你知道` : '去掉了标记'); },
        fshut() { one.shut = true; P.who = null; v.toast(`${esc(one.name)}收起来了，记过的账不变`, () => { one.shut = false; book.changed(); }); }, fback() { folks.find((x) => x.id === a).shut = false; },
      };
      if (!does[k]) return false;
      if (does[k]() !== true) book.changed();
      return true;
    }
    function init(v) { Object.assign(v.s, { mem: { book: 'home', span: 'all' }, leave: { book: 'deco', way: 'back', to: 'new', step: 'ask' }, acc: {}, cast: { who: null, dir: 'in' } }); }
    function enter(v) {
      const s = v.s;
      Object.assign(s.mem, { asking: false, who: null }); s.acc = {}; s.cast.adding = false;
      if (v.page === '成员') s.mem.book = bookOf(s.book) ? s.book : 'home';
      if (v.page === '人物') s.cast.who = null;
    }

    return { make: { 成员: members, 退出: leaving, 加入: joining, 账号: person, 人物: cast }, solo: ['成员', '退出', '加入'], put, toggle, act, init, enter, withWho };
  };
})();
