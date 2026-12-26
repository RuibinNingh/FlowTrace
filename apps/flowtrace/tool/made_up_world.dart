// A made-up world for the UI preview and the people tests: five books, four
// people, and rows that look as if a server had confirmed them. Nothing here is
// part of a production build.
import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/ledger/ledger_projection.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/domain/attribution/attribution.dart';
import 'package:flowtrace/domain/ledger/postings.dart';

String madeId(int n) =>
    '77777777-7777-4777-8777-${n.toString().padLeft(12, '0')}';

/// 小满是“我”。周舟已经退出合租。
abstract final class MadeUp {
  static final me = madeId(1), ning = madeId(302), jie = madeId(303);
  static final zhou = madeId(304), epoch = madeId(3), client = madeId(2);
  static final mom = madeId(401), dad = madeId(402), nn = madeId(403);
  static final ningDad = madeId(404);
  static final home = madeId(10), deco = madeId(130), flat = madeId(131);
  static final trip = madeId(132), kyoto = madeId(133), ski = madeId(134);
  static final books = {
    'home': home,
    'deco': deco,
    'flat': flat,
    'trip': trip,
    'kyoto': kyoto,
    'ski': ski,
  };
  static final users = {'me': me, 'ning': ning, 'jie': jie, 'zhou': zhou};
  static final persons = {'p:mom': mom, 'p:dad': dad, 'q:dad': ningDad};
}

const _names = {
  'home': ('日常', 'CNY', 1),
  'deco': ('装修', 'CNY', 1),
  'flat': ('合租', 'CNY', 15),
  'trip': ('国庆旅行', 'CNY', 1),
  'kyoto': ('京都', 'JPY', 1),
  'ski': ('滑雪', 'CNY', 1),
};
const _categories = [
  ('food', '餐饮'),
  ('transport', '交通'),
  ('shopping', '购物'),
  ('daily', '日用'),
  ('housing', '居住'),
  ('fun', '娱乐'),
  ('phone', '通讯'),
  ('health', '医疗'),
  ('gift', '人情'),
  ('study', '学习'),
  ('material', '材料'),
  ('labor', '人工'),
  ('gear', '家电'),
  ('furniture', '家具'),
  ('design', '设计'),
  ('salary', '工资'),
  ('bonus', '奖金'),
  ('redpacket', '红包'),
];
const _income = {'salary', 'bonus', 'redpacket'};
const _building = {'material', 'labor', 'gear', 'furniture', 'design'};
const _accounts = {
  'wechat': ('微信零钱', 'cash', 400000),
  'alipay': ('支付宝', 'cash', 600000),
  'credit': ('招行信用卡', 'credit_card', 0),
  'cmb': ('招行储蓄卡', 'cash', 2000000),
  'cash': ('现金', 'cash', 32000),
  'owemom': ('欠妈妈', 'loan_payable', -50000),
};

/// 每行：账本 日期 分类 备注 金额（分） 账户 谁付的 谁记的 其他。
const _bills = '''
home 26-10-01 housing 房租 280000 cmb me me
home 26-10-06 daily 超市 8860 alipay me me
home 26-10-07 food 早餐 800 wechat me me
home 26-10-08 food 午饭 2600 wechat me me
home 26-10-08 phone 话费充值 5000 alipay me me
home 26-10-09 food 咖啡 1800 wechat me me
home 26-10-10 salary 10月工资 1200000 cmb me me
home 26-10-10 food 晚饭 3700 wechat me me
home 26-10-12 transport 地铁 400 alipay me me
home 26-10-13 food 午饭 2500 wechat me me
home 26-10-15 shopping 跑鞋 52900 credit me me
home 26-10-16 food 外卖 3300 wechat me me
home 26-10-17 fun 音乐会 38000 credit me me
home 26-10-18 food 早午餐 5600 wechat me me
home 26-10-20 transport 地铁 400 alipay me me
home 26-10-21 food 午饭 2700 wechat me me
home 26-10-22 health 洗牙 16000 alipay me me
home 26-10-24 food 烤肉 19800 credit me me
home 26-10-25 daily 猫粮 11900 alipay me me
home 26-10-27 food 咖啡 1900 wechat me me
home 26-10-28 food 午饭 2400 wechat me me
home 26-10-30 transport 打车 2600 alipay me me
home 26-10-31 fun 万圣节聚会 14500 wechat me me
home 26-11-01 housing 房租 280000 cmb me me
home 26-11-01 transport 地铁 400 alipay me me
home 26-11-02 food 午饭 2400 wechat me me
home 26-11-02 daily 超市 5820 alipay me me
home 26-11-03 food 早餐 800 wechat me me
home 26-11-03 phone 话费充值 5000 alipay me me
home 26-11-04 food 晚饭 3600 wechat me me
home 26-11-05 transport 打车 1980 alipay me me
home 26-11-05 food 咖啡 1800 wechat me me
home 26-11-07 food 朋友聚餐 14200 credit me me
home 26-11-07 fun 电影 4500 wechat me me
home 26-11-08 food 午饭 2600 wechat me me
home 26-11-09 transport 地铁 400 alipay me me
home 26-11-09 food 午饭 2500 wechat me me
home 26-11-10 salary 11月工资 1200000 cmb me me
home 26-11-11 shopping 羊毛衫 38900 credit me me
home 26-11-11 shopping 机械键盘 42900 credit me me
home 26-11-11 daily 纸巾 3990 alipay me me
home 26-11-12 food 外卖 3100 wechat me me
home 26-11-13 transport 打车 2800 alipay me me
home 26-11-14 food 火锅 15800 credit me me
home 26-11-15 daily 牙膏 2690 alipay me me
home 26-11-16 food 午饭 2400 wechat me me
home 26-11-17 food 咖啡 1900 wechat me me
home 26-11-17 transport 地铁 400 alipay me me
home 26-11-19 health 牙科检查 12000 alipay me me
home 26-11-20 food 晚饭 4400 wechat me me
home 26-11-21 food 早午餐 5200 wechat me me
home 26-11-21 fun 桌游 6000 wechat me me
home 26-11-23 food 午饭 2700 wechat me me
home 26-11-24 transport 地铁 400 alipay me me
home 26-11-24 study 网课 9900 alipay me me
home 26-11-25 food 早餐 900 wechat me me
home 26-11-26 food 晚饭 4800 wechat me me
home 26-11-26 health 体检 50000 owemom me me
home 26-11-27 transport 打车 3200 alipay me me
home 26-11-28 food 朋友聚餐 17600 credit me me
home 26-11-28 shopping 围巾 12900 credit me me
home 26-11-29 daily 超市 7340 alipay me me
home 26-11-30 food 午饭 2600 wechat me me
home 26-12-01 food 早餐 850 wechat me me
home 26-12-01 transport 地铁 400 alipay me me
home 26-12-01 housing 房租 280000 cmb me me
home 26-12-02 food 午饭 2600 wechat me me
home 26-12-02 daily 超市 6430 alipay me me
home 26-12-03 food 晚饭 3800 wechat me me
home 26-12-03 phone 话费充值 5000 alipay me me
home 26-12-04 transport 打车 2360 alipay me me
home 26-12-04 food 咖啡 1800 wechat me me
home 26-12-05 shopping 冬季外套 45900 credit me me
home 26-12-06 fun 电影两张 7600 wechat me me
home 26-12-06 food 朋友聚餐 16800 credit me me
home 26-12-07 food 早餐 900 wechat me me
home 26-12-08 transport 地铁 400 alipay me me
home 26-12-08 food 午饭 2400 wechat me me
home 26-12-09 study 技术书 8900 alipay me me
home 26-12-10 salary 12月工资 1200000 cmb me me
home 26-12-10 food 午饭 2700 wechat me me
home 26-12-11 health 感冒药 3680 alipay me me
home 26-12-12 shopping 耳机 29900 credit me me
home 26-12-12 food 外卖 3200 wechat me me
home 26-12-13 fun 游戏 6800 alipay me me
home 26-12-14 food 火锅 18600 credit me me
home 26-12-14 transport 打车 3100 alipay me me
home 26-12-15 daily 洗衣液、纸巾 4590 alipay me me
home 26-12-16 food 午饭 2500 wechat me me
home 26-12-16 transport 地铁 400 alipay me me
home 26-12-17 gift 同事生日礼物 12000 wechat me me
home 26-12-17 food 晚饭 4200 wechat me me
home 26-12-18 food 咖啡 2200 wechat me me
home 26-12-18 transport 地铁 400 alipay me me
home 26-12-19 shopping 书架 15900 alipay me me
home 26-12-19 food 午饭 2800 wechat me me
home 26-12-20 redpacket 收到红包 20000 wechat me me
home 26-12-20 food 早午餐 4800 wechat me me
home 26-12-21 transport 地铁 400 alipay me me
home 26-12-21 food 午饭 2600 wechat me me
home 26-12-22 food 咖啡 1900 wechat me me
home 26-12-22 daily 超市 7250 alipay me me
home 26-12-23 food 午饭 2900 wechat me me
home 26-12-23 transport 打车 2740 alipay me me
home 26-12-24 food 平安夜晚饭 23800 credit me me
home 26-12-24 food 苹果 1580 wechat me me
home 26-12-25 food 早餐 900 wechat me me
home 26-12-25 transport 地铁 400 alipay me me
deco 26-10-12 design 量房设计 120000 cmb me me
deco 26-10-18 material 地砖 326000 - ning ning
deco 26-10-20 labor 拆旧 180000 cmb me me
deco 26-10-26 material 水管电线 74200 - ning me taken
deco 26-10-30 food 师傅的水 3600 wechat me me
deco 26-11-03 labor 水电 260000 - ning ning
deco 26-11-08 material 乳胶漆 89000 credit me me
deco 26-11-12 gear 油烟机 199900 credit me me
deco 26-11-15 material 美缝剂 16800 - - me
deco 26-11-19 material 木门定金 100000 - - ning
deco 26-11-22 gear 热水器 149900 - ning me
deco 26-11-27 gear 冰箱定金 50000 - q:dad ning
deco 26-12-02 labor 木工 150000 cmb me me
deco 26-12-06 material 灯具 46800 - ning ning
deco 26-12-09 gear 洗碗机 219900 - p:mom me
deco 26-12-13 material 五金件 13200 - me ning
deco 26-12-18 labor 保洁 36000 - me ning was
deco 26-12-20 furniture 餐桌 128000 - ning ning
deco 26-12-22 material 窗帘 48600 - me ning
deco 26-12-23 food 商量尾款吃饭 9600 wechat me me
deco 26-12-24 material 开关面板 21500 - - me
flat 26-10-09 housing 电费 18600 wechat me me
flat 26-10-14 daily 垃圾袋 4200 - jie jie
flat 26-10-17 housing 燃气费 8800 - zhou zhou snap
flat 26-10-25 food 一起涮火锅 21300 - zhou zhou snap
flat 26-11-06 housing 宽带 9900 - zhou zhou snap
flat 26-11-09 housing 电费 20300 alipay me me
flat 26-11-13 daily 净水滤芯 15900 - zhou zhou snap
flat 26-11-16 food 米和油 12800 - jie jie
flat 26-11-21 daily 电热水壶 13900 - zhou zhou snap
flat 26-11-27 housing 燃气费 9200 - jie jie
flat 26-12-03 daily 扫地机配件 11800 - zhou zhou snap
flat 26-12-07 housing 宽带 9900 - jie jie
flat 26-12-09 housing 电费 24100 wechat me me
flat 26-12-11 housing 水费 7600 - zhou zhou snap
flat 26-12-15 daily 拖把 5600 - jie me
flat 26-12-18 food 披萨 16800 - zhou zhou snap
flat 26-12-19 housing 燃气费 10400 - me jie
flat 26-12-21 food 牛奶鸡蛋 7300 - me jie
trip 26-10-01 transport 高铁票 32600 alipay me me
trip 26-10-02 fun 古镇门票 8000 wechat me me
trip 26-10-02 food 本帮菜 21400 credit me me
trip 26-10-03 housing 民宿两晚 68800 credit me me
trip 26-10-03 food 小吃街 6300 wechat me me
trip 26-10-03 fun 游船 27000 - jie jie
trip 26-10-04 food 早茶 15600 - ning ning
trip 26-10-04 transport 打车 4150 alipay me me
trip 26-10-05 transport 高铁票 32600 alipay me me
trip 26-10-05 food 车上零食 4500 - jie ning
kyoto 26-11-18 fun 和服体验定金 500000 - me me
kyoto 26-11-29 housing 酒店两晚 3200000 - me me
kyoto 26-12-10 transport 机场快线 360000 - me me
kyoto 26-12-21 fun 乐园门票 860000 - me me
home 26-11-22 food 一箱橙子 9800 - p:mom me gift
home 26-12-08 shopping 羽绒服 86000 - p:mom me gift
ski 26-12-14 transport 租车定金 30000 - jie jie
ski 26-12-16 housing 木屋两晚 118000 - zhou zhou
ski 26-12-20 fun 雪票 96000 - jie jie
''';

final class _Row {
  _Row(this.n, String line) : parts = line.split(' ');
  final int n;
  final List<String> parts;
  String get book => parts[0];
  String get day => '20${parts[1]}';
  String get category => parts[2];
  String get note => parts[3];
  int get minor => int.parse(parts[4]) ~/ (book == 'kyoto' ? 100 : 1);
  String? get account => parts[5] == '-' ? null : parts[5];
  String get by => parts[7];
  bool has(String what) =>
      parts.length > 8 && parts[8].split(',').contains(what);
  Payer? get payer => switch (parts[6]) {
    '-' => null,
    final id when MadeUp.persons.containsKey(id) => Payer.person(
      MadeUp.persons[id]!,
    ),
    final id => Payer.member(MadeUp.users[id]!),
  };
  String get id => madeId(3000 + n);
}

/// 往本机资料里放“服务器已经确认过”的记录，也能像服务器那样搬走和删掉它们。
final class MadeUpWorld {
  MadeUpWorld(this.db, this.space);
  final AppDatabase db;
  final DataSpace space;
  late final repository = LocalRepository(db);
  final _open = <String>{'home', 'deco', 'flat', 'trip', 'kyoto'};
  final _made = <String>{};

  static final _rows = [
    for (final (n, line) in _bills.trim().split('\n').indexed) _Row(n, line),
  ];

  static String category(String book, String key) => madeId(
    100000 +
        MadeUp.books.keys.toList().indexOf(book) * 100 +
        _categories.indexWhere((c) => c.$1 == key),
  );
  static String account(String key) =>
      madeId(40 + _accounts.keys.toList().indexOf(key));

  /// 备注是 [note] 的那一笔。
  static String bill(String note) =>
      _rows.firstWhere((row) => row.note == note).id;

  Future<void> seed() => db.atomicWrite(() async {
    await repository.registerSpace(space);
    if (await SyncStore(repository).state(space) == null) {
      await SyncStore(repository).configure(space, MadeUp.client, MadeUp.epoch);
    }
    await _roles();
    final sums = <String, BigInt>{};
    for (final book in _open) {
      await _book(book);
      for (final row in _rows) {
        if (row.book != book || row.has('snap')) continue;
        for (final posting in await _bill(row)) {
          sums.update(
            posting.accountId,
            (sum) => sum + posting.money.minor,
            ifAbsent: () => posting.money.minor,
          );
        }
      }
    }
    for (final (i, MapEntry(:key, value: (name, kind, opening)))
        in _accounts.entries.indexed) {
      Map<String, Object?> money(BigInt minor) =>
          Money('CNY', 2, minor).toJson();
      await _put('account', account(key), space.userId, {
        'projection_kind': 'account',
        'payload': {
          'name': name,
          'kind': kind,
          'opening': money(BigInt.from(opening)),
          'opening_date': '2026-10-01',
          'include_in_net_assets': true,
          'hidden': false,
          'sort_order': i,
        },
        'balance': money(
          BigInt.from(opening) + (sums[account(key)] ?? BigInt.zero),
        ),
      });
    }
    for (final (book, limit) in const [
      ('home', 600000),
      ('deco', 800000),
      ('flat', 90000),
    ]) {
      final from = book == 'flat' ? 15 : 1;
      await _put(
        'budget',
        madeId(120 + MadeUp.books.keys.toList().indexOf(book)),
        MadeUp.books[book]!,
        {
          'projection_kind': 'budget',
          'payload': {
            'period_start': '2026-12-${'$from'.padLeft(2, '0')}',
            'period_end_exclusive': '2027-01-${'$from'.padLeft(2, '0')}',
            'total': Money('CNY', 2, BigInt.from(limit)).toJson(),
            'categories': const <Object?>[],
            'carry_forward': false,
          },
        },
      );
    }
  });

  Future<void> _book(String book) async {
    if (!_made.add(book)) return;
    final id = MadeUp.books[book]!;
    final (name, currency, start) = _names[book]!;
    await _put('book', id, id, {
      'projection_kind': 'book',
      'payload': {
        'name': name,
        'currency': currency,
        'timezone': 'Asia/Shanghai',
        'month_start_day': start,
        'show_assets': true,
      },
    });
    for (final (i, (key, name)) in _categories.indexed) {
      final common = const {'food', 'transport', 'redpacket'}.contains(key);
      if (book == 'deco'
          ? !common && !_building.contains(key)
          : _building.contains(key)) {
        continue;
      }
      await _put('category', category(book, key), id, {
        'projection_kind': 'category',
        'payload': {
          'name': name,
          'kind': _income.contains(key) ? 'income' : 'expense',
          'parent_id': null,
          'icon': 'book',
          'sort_order': i,
        },
      });
    }
    for (final (i, name) in const ['网购', '家用', '旅行', '聚会'].indexed) {
      await _put(
        'tag',
        madeId(200000 + MadeUp.books.keys.toList().indexOf(book) * 100 + i),
        id,
        {
          'projection_kind': 'tag',
          'payload': {
            'name': name,
            'color': '#2279D7',
            'kind': 'tag',
            'group_id': null,
            'archived': false,
            'sort_order': i,
          },
        },
      );
    }
  }

  Map<String, Object?> _attribution(_Row row) {
    final at = DateTime.parse('${row.day}T12:00:00Z'),
        by = MadeUp.users[row.by]!;
    return BillAttribution(
      payer: row.payer,
      confirmed:
          row.payer?.member == by || row.account != null || row.has('taken'),
      payerSetAt: row.payer == null ? null : at,
      recordedBy: by,
      recordedAt: at,
      moneyEditedAt: row.has('was') ? at.add(const Duration(hours: 9)) : null,
      editedBy: row.has('was') ? by : null,
      editedAt: row.has('was') ? at.add(const Duration(hours: 9)) : null,
    ).toJson();
  }

  Future<List<FinancialPosting>> _bill(_Row row) async {
    final book = MadeUp.books[row.book]!, currency = _names[row.book]!.$2;
    final account = row.account == null
        ? null
        : MadeUpWorld.account(row.account!);
    final full = normalizeLedgerPayload('bill', {
      'book_id': book,
      'bill_type': _income.contains(row.category) ? 'income' : 'expense',
      'money': {
        'currency': currency,
        'currency_scale': currency == 'JPY' ? 0 : 2,
        'amount_minor': '${row.minor}',
      },
      'business_date': row.day,
      'business_timezone': 'Asia/Shanghai',
      'category_id': row.category == '-'
          ? null
          : category(row.book, row.category),
      'account_id': account,
      'note': row.note,
      'flags': {
        'exclude_from_statistics': row.has('gift'),
        'exclude_from_budget': row.has('gift'),
      },
    });
    await _public(row.id, book, full, _attribution(row));
    if (account == null) return const [];
    final postings = financialPostings(full);
    await _shadow('bill', row.id, space.userId, {
      'projection_kind': 'bill_private_finance',
      'book_id': book,
      'bill_type': full['bill_type'],
      'business_date': row.day,
      'business_timezone': 'Asia/Shanghai',
      'occurred_at': null,
      'account_links': {
        'account_id': account,
        'from_account_id': null,
        'to_account_id': null,
        'fee_account_id': null,
      },
      'entries': postings.map(postingJson).toList(),
    });
    return postings;
  }

  Future<void> _public(
    String id,
    String book,
    Map<String, Object?> full,
    Map<String, Object?> attribution,
  ) => _put('bill', id, book, {
    'projection_kind': 'bill_public',
    'payload': {...full, 'account_id': null, 'book_id': book},
    'hidden_account_fields': [if (full['account_id'] != null) 'account_id'],
    'hidden_allocation_count': 0,
    'paid_by_user_ids': [if (full['account_id'] != null) space.userId],
    'nonfinancial_editable_fields': const [
      'note',
      'category_id',
      'tag_ids',
      'attachment_ids',
      'flags',
    ],
    'remaining_allocatable_minor': full['bill_type'] == 'expense'
        ? ledgerObject(full['money'])['amount_minor']
        : null,
    'attribution': attribution,
  });

  // ---------------------------------------------------------------- 像服务器那样

  /// 加入一本别人的账。
  Future<void> join(String book) => db.atomicWrite(() async {
    _open.add(book);
    await _roles();
    await _book(book);
    for (final row in _rows) {
      if (row.book == book) await _bill(row);
    }
  });

  /// 退出：[goes] 里的账回到 [target]，为 null 时删掉；然后就看不到那本账了。
  Future<void> leave(
    String book,
    Set<String> goes, {
    String? target,
  }) => db.atomicWrite(() async {
    final rows =
        await (db.select(db.localEntities)..where(
              (t) =>
                  t.spaceId.equals(space.id) &
                  t.scopeId.equals(book) &
                  t.entityType.equals('bill'),
            ))
            .get();
    for (final row in rows) {
      if (target == null || !goes.contains(row.entityId)) continue;
      final data = ledgerObject(jsonDecode(row.dataJson));
      final payload = normalizeLedgerPayload('bill', data);
      await _put('bill', row.entityId, target, {
        ...data,
        'payload': {...payload, 'book_id': target, 'category_id': null},
      });
    }
    await (db.delete(
      db.localEntities,
    )..where((t) => t.spaceId.equals(space.id) & t.scopeId.equals(book))).go();
    await (db.delete(
      db.serverShadows,
    )..where((t) => t.spaceId.equals(space.id) & t.scopeId.equals(book))).go();
    _open.removeWhere((key) => MadeUp.books[key] == book);
    _extra.remove(book);
    await _roles();
  });

  final _extra = <String>{};

  /// 新建一本只有自己的。
  Future<void> ownBook(String id, String name, String currency) =>
      db.atomicWrite(() async {
        _extra.add(id);
        await _roles();
        await _put('book', id, id, {
          'projection_kind': 'book',
          'payload': {
            'name': name,
            'currency': currency,
            'timezone': 'Asia/Shanghai',
            'month_start_day': 1,
            'show_assets': true,
          },
        });
      });

  /// 有人走了，归其的账变成快照，不再是账单。
  Future<void> remove(Iterable<String> bills) => db.atomicWrite(() async {
    for (final id in bills) {
      await (db.delete(
        db.localEntities,
      )..where((t) => t.spaceId.equals(space.id) & t.entityId.equals(id))).go();
      await (db.delete(
        db.serverShadows,
      )..where((t) => t.spaceId.equals(space.id) & t.entityId.equals(id))).go();
    }
  });

  /// 退出的人留下的快照，写法和 `GET …/departures/…/bills` 一样。
  static List<Map<String, Object?>> snapshots(String book, String user) => [
    for (final row in _rows)
      if (MadeUp.books[row.book] == book &&
          row.has('snap') &&
          MadeUp.users[row.by] == user)
        {
          'id': row.id,
          'bill_id': row.id,
          'business_date': row.day,
          'person_name': null,
          'data': {
            'bill_type': 'expense',
            'money': {
              'currency': 'CNY',
              'currency_scale': 2,
              'amount_minor': '${row.minor}',
            },
            'note': row.note,
            'category_name': _categories
                .firstWhere((c) => c.$1 == row.category)
                .$2,
            'tags': const <String>[],
            'image_count': row.note == '披萨' ? 2 : 0,
            'payer': {'kind': 'member', 'user_id': user},
            'recorded_by': user,
          },
        },
  ];

  Future<void> _roles() => repository.writeSetting(
    'sync.scope-details.${space.id}',
    jsonEncode({
      'version': 1,
      'epoch': MadeUp.epoch,
      'scopes': [
        for (final id in {
          for (final key in _open) MadeUp.books[key]!,
          ..._extra,
        })
          {
            'scope_id': id,
            'kind': 'book',
            'role': id == MadeUp.trip || id == MadeUp.ski ? 'editor' : 'owner',
            'permission_version': '1',
          },
      ],
    }),
  );

  Future<void> _put(
    String type,
    String id,
    String scope,
    Map<String, Object?> data,
  ) async {
    await db
        .into(db.localEntities)
        .insertOnConflictUpdate(
          LocalEntitiesCompanion.insert(
            spaceId: space.id,
            scopeId: Value(scope),
            entityType: type,
            entityId: id,
            dataJson: jsonEncode(data),
            serverRevision: const Value('1'),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    await _shadow(type, id, scope, data);
  }

  Future<void> _shadow(
    String type,
    String id,
    String scope,
    Map<String, Object?> data,
  ) => db
      .into(db.serverShadows)
      .insertOnConflictUpdate(
        ServerShadowsCompanion.insert(
          spaceId: space.id,
          scopeId: scope,
          entityType: type,
          entityId: id,
          revision: '1',
          dataJson: jsonEncode(data),
          deleted: false,
        ),
      );
}
