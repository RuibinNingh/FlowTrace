/* 流迹示例 v3 · 样例数据（全部虚构） */
(function () {
  'use strict';

  const TODAY = '2026-12-25';
  /** 预算，单位是分。limit 是整月，by 是单个分类。 */
  const plan = { limit: 600000, by: { housing: 280000, food: 120000, shopping: 90000, transport: 20000, fun: 20000 } };
  /** 显示设置，「我的」里改，马上生效。 */
  const prefs = { hide: false, title: 'note', week: 1 };

  const categories = [
    ['food', '餐饮'], ['transport', '交通'], ['shopping', '购物'], ['daily', '日用'], ['housing', '居住'],
    ['fun', '娱乐'], ['phone', '通讯'], ['health', '医疗'], ['gift', '人情'], ['study', '学习'],
    ['salary', '工资', 'income'], ['bonus', '奖金', 'income'], ['redpacket', '红包', 'income'],
    ['interest', '理财', 'income'], ['other', '其他', 'income'],
  ].map(([id, name, kind = 'expense']) => ({ id, name, kind, subs: [] }));

  // 二级分类
  const subs = {
    food: '早餐 午餐 晚餐 咖啡 外卖 聚餐', transport: '地铁 公交 打车 火车 加油', shopping: '衣服 数码 家具 美妆',
    daily: '超市 清洁 宠物', housing: '房租 水电 物业', fun: '电影 游戏 演出 旅行', phone: '话费 宽带',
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
  ];

  // 日 分类 备注 金额 账户
  const months = {
    '2026-10': `
      1 housing 房租 2800 cmb
      1 transport 高铁票 326 alipay
      2 fun 古镇门票 80 wechat
      2 food 本帮菜 214 credit
      3 housing 民宿两晚 688 credit
      3 food 小吃街 63 wechat
      4 transport 打车 41.5 alipay
      5 transport 高铁票 326 alipay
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
  Object.entries(months).forEach(([month, text]) => {
    text.trim().split('\n').forEach((row) => {
      const [day, cat, note, yuan, account] = row.trim().split(' ');
      const date = `${month}-${day.padStart(2, '0')}`;
      const { memo, ...rest } = more[`${date} ${note}`] || {};
      bills.push({
        id: bills.length + 1, date, kind: kindOf[cat],
        cat, note: memo ? `${note}\n${memo}` : note, amount: Math.round(Number(yuan) * 100), account, ...rest,
      });
    });
  });

  // 每月 5 日还上个月的信用卡
  [['2026-10-05', 142000], ['2026-11-05', 200900], ['2026-12-05', 142300]].forEach(([date, amount]) => bills.push({ id: bills.length + 1, date, kind: 'transfer', cat: null, note: '还信用卡', amount, account: 'cmb', to: 'credit' }));

  window.FT = { TODAY, plan, prefs, categories, accounts, tags, currencies, bills };
})();
