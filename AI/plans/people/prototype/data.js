/* 流迹示例 · 样例数据（全部虚构）。
   日常只有自己记；装修和阿宁一起；合租里周舟已经退出；国庆旅行三个人、已归档；京都是日元。 */
(function () {
  'use strict';

  const TODAY = '2026-12-25';
  /** 预算一本账一份，单位是分。limit 是整月，by 是单个分类。 */
  const plans = {
    home: { limit: 600000, by: { housing: 280000, food: 120000, shopping: 90000, transport: 20000, fun: 20000 } },
    deco: { limit: 800000, by: { material: 200000, labor: 200000, gear: 250000 } },
    flat: { limit: 90000, by: { housing: 60000 } },
  };
  /** yes：谁同意了别人替自己记账。open：谁打开了“大家都能改归我管的账”。gone：退出的人，只剩快照。 */
  const books = [
    { id: 'home', name: '日常', cur: 'CNY', from: 1, people: ['me'] },
    { id: 'deco', name: '装修', cur: 'CNY', from: 1, people: ['me', 'ning'], yes: { me: true, ning: true }, cats: 'material labor gear furniture design food transport redpacket other' },
    { id: 'flat', name: '合租', cur: 'CNY', from: 15, people: ['me', 'jie'], gone: [{ id: 'zhou', on: '2026-12-20' }] },
    { id: 'trip', name: '国庆旅行', cur: 'CNY', from: 1, people: ['me', 'ning', 'jie'], yes: { ning: true }, archived: true },
    { id: 'kyoto', name: '京都', cur: 'JPY', from: 1, people: ['me'] },
  ].map((b) => ({ yes: {}, open: {}, gone: [], ...b }));
  /** 有账号的人，用昵称。 */
  const members = { me: '小满', ning: '阿宁', jie: '阿杰', zhou: '周舟' };
  /** 人物：p 开头是我建的，q 开头是别人建的。is 只有我自己看得到。 */
  const folks = [{ id: 'p:mom', name: '妈妈' }, { id: 'p:dad', name: '爸爸' }, { id: 'p:nn', name: '宁宁', is: 'ning' }, { id: 'q:dad', name: '爸爸', whose: 'ning' }];
  /** 人情：没有钱的事也能记。dir in 是对方帮了我，out 是我帮了对方。 */
  const deeds = {
    'p:mom': [{ date: '2026-12-16', dir: 'in', what: '寄来一箱冬笋' }, { date: '2026-11-08', dir: 'out', what: '陪着去医院做检查' }, { date: '2026-10-06', dir: 'in', what: '帮忙照看猫三天' }],
    'p:dad': [{ date: '2026-12-12', dir: 'in', what: '来装了书房的灯' }],
    'p:nn': [{ date: '2026-11-21', dir: 'out', what: '帮忙搬家' }],
  };
  /** 显示设置，「我的」里改，马上生效。 */
  const prefs = { hide: false, title: 'note', week: 1 };

  const categories = [
    ['food', '餐饮'], ['transport', '交通'], ['shopping', '购物'], ['daily', '日用'], ['housing', '居住'],
    ['fun', '娱乐'], ['phone', '通讯'], ['health', '医疗'], ['gift', '人情'], ['study', '学习'],
    ['material', '材料'], ['labor', '人工'], ['gear', '家电'], ['furniture', '家具'], ['design', '设计'],
    ['salary', '工资', 'income'], ['bonus', '奖金', 'income'], ['redpacket', '红包', 'income'],
    ['interest', '理财', 'income'], ['other', '其他', 'income'],
  ].map(([id, name, kind = 'expense']) => ({ id, name, kind, subs: [] }));

  // 二级分类
  const subs = {
    food: '早餐 午餐 晚餐 咖啡 外卖 聚餐', transport: '地铁 公交 打车 火车 加油', shopping: '衣服 数码 家具 美妆',
    daily: '超市 清洁 宠物', housing: '房租 水电 物业', fun: '电影 游戏 演出 旅行', phone: '话费 宽带',
    material: '瓷砖 涂料 五金 门窗', labor: '水电 木工 保洁',
    health: '看病 买药 体检', gift: '礼物 红包 请客', study: '书 课程 考试',
  };
  categories.forEach((c) => { if (subs[c.id]) c.subs = subs[c.id].split(' '); });

  const tags = ['网购', '家用', '旅行', '聚会', '礼物', '出差', '换季'];
  const currencies = [['CNY', '人民币'], ['USD', '美元'], ['HKD', '港币'], ['JPY', '日元'], ['EUR', '欧元']].map(([id, name]) => ({ id, name }));

  const accounts = [
    { id: 'wechat', name: '微信零钱', words: ['微信'], left: 128640 },
    { id: 'alipay', name: '支付宝', words: ['支付宝'], left: 352177 },
    { id: 'credit', name: '招行信用卡', words: ['信用卡'], left: -135000, owe: true, due: '1月5日' },
    { id: 'cmb', name: '招行储蓄卡', words: ['储蓄卡', '银行卡', '招行'], left: 2864015 },
    { id: 'cash', name: '现金', words: ['现金'], left: 32000 },
    { id: 'owemom', name: '欠妈妈', words: ['欠妈妈'], left: -50000, owe: true, due: '' },
  ];

  // 日 分类 备注 金额 账户
  const months = {
    '2026-10': `
      1 housing 房租 2800 cmb
      6 daily 超市 88.6 alipay
      7 food 早餐 8 wechat
      8 food 午饭 26 wechat
      8 phone 话费充值 50 alipay
      9 food 咖啡 18 wechat
      10 salary 10月工资 12000 cmb
      10 food 晚饭 37 wechat
      12 transport 地铁 4 alipay
      13 food 午饭 25 wechat
      15 shopping 跑鞋 529 credit
      16 food 外卖 33 wechat
      17 fun 音乐会 380 credit
      18 food 早午餐 56 wechat
      20 transport 地铁 4 alipay
      21 food 午饭 27 wechat
      22 health 洗牙 160 alipay
      24 food 烤肉 198 credit
      25 daily 猫粮 119 alipay
      27 food 咖啡 19 wechat
      28 food 午饭 24 wechat
      30 transport 打车 26 alipay
      31 fun 万圣节聚会 145 wechat`,
    '2026-11': `
      1 housing 房租 2800 cmb
      1 transport 地铁 4 alipay
      2 food 午饭 24 wechat
      2 daily 超市 58.2 alipay
      3 food 早餐 8 wechat
      3 phone 话费充值 50 alipay
      4 food 晚饭 36 wechat
      5 transport 打车 19.8 alipay
      5 food 咖啡 18 wechat
      7 food 朋友聚餐 142 credit
      7 fun 电影 45 wechat
      8 food 午饭 26 wechat
      9 transport 地铁 4 alipay
      9 food 午饭 25 wechat
      10 salary 11月工资 12000 cmb
      11 shopping 羊毛衫 389 credit
      11 shopping 机械键盘 429 credit
      11 daily 纸巾 39.9 alipay
      12 food 外卖 31 wechat
      13 transport 打车 28 alipay
      14 food 火锅 158 credit
      15 daily 牙膏 26.9 alipay
      16 food 午饭 24 wechat
      17 food 咖啡 19 wechat
      17 transport 地铁 4 alipay
      19 health 牙科检查 120 alipay
      20 food 晚饭 44 wechat
      21 food 早午餐 52 wechat
      21 fun 桌游 60 wechat
      23 food 午饭 27 wechat
      24 transport 地铁 4 alipay
      24 study 网课 99 alipay
      25 food 早餐 9 wechat
      26 food 晚饭 48 wechat
      26 health 体检 500 owemom
      27 transport 打车 32 alipay
      28 food 朋友聚餐 176 credit
      28 shopping 围巾 129 credit
      29 daily 超市 73.4 alipay
      30 food 午饭 26 wechat`,
    '2026-12': `
      1 food 早餐 8.5 wechat
      1 transport 地铁 4 alipay
      1 housing 房租 2800 cmb
      2 food 午饭 26 wechat
      2 daily 超市 64.3 alipay
      3 food 晚饭 38 wechat
      3 phone 话费充值 50 alipay
      4 transport 打车 23.6 alipay
      4 food 咖啡 18 wechat
      5 shopping 冬季外套 459 credit
      6 fun 电影两张 76 wechat
      6 food 朋友聚餐 168 credit
      7 food 早餐 9 wechat
      8 transport 地铁 4 alipay
      8 food 午饭 24 wechat
      9 study 技术书 89 alipay
      10 salary 12月工资 12000 cmb
      10 food 午饭 27 wechat
      11 health 感冒药 36.8 alipay
      12 shopping 耳机 299 credit
      12 food 外卖 32 wechat
      13 fun 游戏 68 alipay
      14 food 火锅 186 credit
      14 transport 打车 31 alipay
      15 daily 洗衣液、纸巾 45.9 alipay
      16 food 午饭 25 wechat
      16 transport 地铁 4 alipay
      17 gift 同事生日礼物 120 wechat
      17 food 晚饭 42 wechat
      18 food 咖啡 22 wechat
      18 transport 地铁 4 alipay
      19 shopping 书架 159 alipay
      19 food 午饭 28 wechat
      20 redpacket 收到红包 200 wechat
      20 food 早午餐 48 wechat
      21 transport 地铁 4 alipay
      21 food 午饭 26 wechat
      22 food 咖啡 19 wechat
      22 daily 超市 72.5 alipay
      23 food 午饭 29 wechat
      23 transport 打车 27.4 alipay
      24 food 平安夜晚饭 238 credit
      24 food 苹果 15.8 wechat
      25 food 早餐 9 wechat
      25 transport 地铁 4 alipay`,
  };

  // 和别人一起的账：日 分类 备注 金额 账户 谁付的 谁记的 其他
  const ours = {
    deco: {
      '2026-10': `
        12 design 量房设计 1200 cmb me me
        18 material 地砖 3260 - ning ning
        20 labor 拆旧 1800 cmb me me
        26 material 水管电线 742 - ning me taken
        30 food 师傅的水 36 wechat me me`,
      '2026-11': `
        3 labor 水电 2600 - ning ning
        8 material 乳胶漆 890 credit me me
        12 gear 油烟机 1999 credit me me
        15 material 美缝剂 168 - - me
        19 material 木门定金 1000 - - ning
        22 gear 热水器 1499 - ning me
        27 gear 冰箱定金 500 - q:dad ning`,
      '2026-12': `
        2 labor 木工 1500 cmb me me
        6 material 灯具 468 - ning ning
        9 gear 洗碗机 2199 - p:mom me
        13 material 五金件 132 - me ning
        18 labor 保洁 360 - me ning was=300
        20 furniture 餐桌 1280 - ning ning
        22 material 窗帘 486 - me ning
        23 food 商量尾款吃饭 96 wechat me me
        24 material 开关面板 215 - - me`,
    },
    flat: {
      '2026-10': `
        9 housing 电费 186 wechat me me
        14 daily 垃圾袋 42 - jie jie
        17 housing 燃气费 88 - zhou zhou snap
        25 food 一起涮火锅 213 - zhou zhou snap`,
      '2026-11': `
        6 housing 宽带 99 - zhou zhou snap
        9 housing 电费 203 alipay me me
        13 daily 净水滤芯 159 - zhou zhou snap
        16 food 米和油 128 - jie jie
        21 daily 电热水壶 139 - zhou zhou snap
        27 housing 燃气费 92 - jie jie`,
      '2026-12': `
        3 daily 扫地机配件 118 - zhou zhou snap
        7 housing 宽带 99 - jie jie
        9 housing 电费 241 wechat me me
        11 housing 水费 76 - zhou zhou snap
        15 daily 拖把 56 - jie me
        18 food 披萨 168 - zhou zhou snap,shots=2
        19 housing 燃气费 104 - me jie
        21 food 牛奶鸡蛋 73 - me jie`,
    },
    trip: {
      '2026-10': `
        1 transport 高铁票 326 alipay me me
        2 fun 古镇门票 80 wechat me me
        2 food 本帮菜 214 credit me me
        3 housing 民宿两晚 688 credit me me
        3 food 小吃街 63 wechat me me
        3 fun 游船 270 - jie jie
        4 food 早茶 156 - ning ning
        4 transport 打车 41.5 alipay me me
        5 transport 高铁票 326 alipay me me
        5 food 车上零食 45 - jie ning`,
    },
    kyoto: {
      '2026-11': `
        18 fun 和服体验定金 5000 - me me
        29 housing 酒店两晚 32000 - me me`,
      '2026-12': `
        10 transport 机场快线 3600 - me me
        21 fun 乐园门票 8600 - me me`,
    },
  };
  // 妈妈替我付的，不算我花的
  const gifts = [['2026-11-22', 'food', '一箱橙子', 98], ['2026-12-08', 'shopping', '羽绒服', 860]];
  // 还没加入的一本账，打开邀请链接时看到的
  const invited = {
    book: { id: 'ski', name: '滑雪', cur: 'CNY', from: 1, people: ['jie', 'zhou'], yes: {}, open: {}, gone: [] },
    '2026-12': `
        14 transport 租车定金 300 - jie jie
        16 housing 木屋两晚 1180 - zhou zhou
        20 fun 雪票 960 - jie jie`,
  };

  // 有些账记得更细：时间、标签、优惠、第二行备注
  const more = {
    '2026-12-24 平安夜晚饭': { time: '19:20', sub: '聚餐', tags: ['聚会'], off: 3000, memo: '三个人，下次轮到阿杰请' },
    '2026-12-19 书架': { sub: '家具', tags: ['网购', '家用'], memo: '周日送货，要自己装' },
    '2026-12-17 同事生日礼物': { sub: '礼物', tags: ['礼物'] },
    '2026-12-15 洗衣液、纸巾': { sub: '清洁', tags: ['家用'] },
    '2026-12-12 耳机': { time: '21:05', sub: '数码', tags: ['网购'], off: 10000 },
    '2026-12-05 冬季外套': { sub: '衣服', tags: ['网购', '换季'], off: 8000 },
    '2026-11-11 羊毛衫': { tags: ['网购', '换季'] }, '2026-11-11 机械键盘': { tags: ['网购'] }, '2026-11-11 纸巾': { tags: ['网购', '家用'] },
    '2026-10-01 高铁票': { tags: ['旅行'] }, '2026-10-02 古镇门票': { tags: ['旅行'] }, '2026-10-03 民宿两晚': { tags: ['旅行'] }, '2026-10-05 高铁票': { tags: ['旅行'] },
  };

  const kindOf = Object.fromEntries(categories.map((c) => [c.id, c.kind]));
  const bills = [];
  /** 读一段文字，变成账单。没写谁付的那几列，就是我付、我记。 */
  const read = (book, month, text, at) => text.trim().split('\n').map((row, i) => {
    const [day, cat, note, yuan, account, payer = 'me', by = 'me', extra = ''] = row.trim().split(' ');
    const date = `${month}-${day.padStart(2, '0')}`;
    const { memo, ...rest } = more[`${date} ${note}`] || {}, has = (k) => extra.split(',').find((x) => x.split('=')[0] === k);
    const bill = { id: at + i, book, date, kind: kindOf[cat], cat, note: memo ? `${note}\n${memo}` : note, amount: Math.round(Number(yuan) * 100), account: account === '-' ? null : account, payer: payer === '-' ? null : payer, by, ...rest };
    if (has('taken')) bill.taken = true;
    if (has('was')) bill.was = has('was').split('=')[1] * 100; // 别人改过金额，原来是这么多
    if (has('snap')) bill.snap = by;
    if (has('shots')) bill.shots = +has('shots').split('=')[1];
    return bill;
  });
  Object.entries(months).forEach(([m, text]) => bills.push(...read('home', m, text, bills.length + 1)));
  Object.entries(ours).forEach(([id, by]) => Object.entries(by).forEach(([m, text]) => bills.push(...read(id, m, text, bills.length + 1))));
  gifts.forEach(([date, cat, note, yuan]) => bills.push({ id: bills.length + 1, book: 'home', date, kind: 'expense', cat, note, amount: yuan * 100, account: null, payer: 'p:mom', by: 'me', noStats: true, noBudget: true }));

  // 每月 5 日还上个月的信用卡
  [['2026-10-05', 142000], ['2026-11-05', 200900], ['2026-12-05', 142300]].forEach(([date, amount]) => bills.push({ id: bills.length + 1, book: 'home', payer: 'me', by: 'me', date, kind: 'transfer', cat: null, note: '还信用卡', amount, account: 'cmb', to: 'credit' }));

  /** 分类也是一本账一份：没单独列的账本，用日常那一套。 */
  const own = new Set(['material', 'labor', 'gear', 'furniture', 'design']);
  const catsOf = (id, kind) => { const b = books.find((x) => x.id === id), list = b && b.cats && b.cats.split(' '); return categories.filter((c) => c.kind === kind && (list ? list.includes(c.id) || c.book === id : !own.has(c.id) && (!c.book || c.book === id))); };

  window.FT = { TODAY, plans, prefs, books, members, folks, deeds, categories, catsOf, accounts, tags, currencies, bills, invited: { book: invited.book, bills: (at) => read('ski', '2026-12', invited['2026-12'], at) } };
})();
