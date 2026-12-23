import 'package:flowtrace/data/ledger/ledger_models.dart';

LedgerEntity _entity(
  String type,
  String id,
  Map<String, Object?> payload, {
  String scope = 'book',
}) => LedgerEntity(
  id: id,
  type: type,
  scopeId: scope,
  revision: '1',
  payload: payload,
  projection: const {},
  pending: false,
  conflicted: false,
  deleted: false,
  canEdit: true,
  effectiveArchived: false,
  editablePayload: type == 'bill' ? payload : null,
);

/// A synthetic in-memory ledger for measuring local search.
LedgerView searchView(int count) {
  const names = ['餐饮', '交通', '日用', '娱乐', '医疗', '住房', '工资', '其他'];
  const notes = ['客户午饭\n地点：3 号楼', '地铁', '超市采购 牛奶 面包', '', '电影票 Coffee'];
  final categories = [
    for (var i = 0; i < 80; i++)
      _entity('category', 'c$i', {
        'name': i < 8 ? names[i] : '${names[i % 8]}$i',
        'parent_id': i < 8 ? null : 'c${i % 8}',
        'sort_order': i,
      }),
  ];
  final tags = [
    for (var i = 0; i < 60; i++)
      _entity('tag', 't$i', {'name': '标签$i', 'kind': 'tag', 'sort_order': i}),
  ];
  final accounts = [
    for (var i = 0; i < 20; i++)
      _entity('account', 'a$i', {'name': '合成账户$i'}, scope: 'user'),
  ];
  final bills = [
    for (var i = 0; i < count; i++)
      _entity('bill', 'b${i.toString().padLeft(6, '0')}', {
        'book_id': 'book',
        'bill_type': 'expense',
        'money': {
          'currency': 'CNY',
          'currency_scale': 2,
          'amount_minor': '${(i * 7919) % 200000 + 1}',
        },
        'business_date':
            '${2023 + i % 4}-${(i % 12 + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')}',
        'business_timezone': 'Asia/Shanghai',
        'occurred_at': null,
        'account_id': 'a${i % 20}',
        'from_account_id': null,
        'to_account_id': null,
        'category_id': 'c${i % 80}',
        'tag_ids': ['t${i % 60}', 't${(i + 7) % 60}'],
        'attachment_ids': <String>[],
        'note': notes[i % notes.length],
        'source': 'manual',
        'flags': {
          'exclude_from_statistics': false,
          'exclude_from_budget': false,
        },
        'allocations': <Object?>[],
        'fee': null,
        'reporting': null,
      }),
  ];
  final book = _entity('book', 'book', {
    'name': '合成账本',
    'currency': 'CNY',
    'month_start_day': 1,
  });
  return LedgerView(
    epoch: 'e',
    syncStatus: 'ready',
    pendingCount: 0,
    writable: true,
    entities: [book, ...categories, ...tags, ...accounts, ...bills],
    books: [book],
    categories: categories,
    tags: tags,
    accounts: accounts,
    bills: bills,
    balances: const {},
    scopeRoles: const {'book': 'owner'},
  );
}
