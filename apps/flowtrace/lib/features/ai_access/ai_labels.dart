import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../core/network/api_failure.dart';
import '../../data/ai_access/ai_access.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/search/bill_search.dart' show billTypeNames;
import '../../ui/ui.dart';
import '../shared/money_format.dart';

/// 权限的名称、说明和风险。风险为 null 表示不需要单独提醒。
const aiPermissionText = <String, (String, String, String?)>{
  AiPermission.billsRead: ('查看账单', '账本、分类、标签、账单、统计和预算', null),
  AiPermission.assetsRead: ('查看资产', '账户、余额和净资产', '账户名称和余额也会发给 AI。'),
  AiPermission.billsWrite: ('记账和修改', '新增账单，修改已有账单', '改错会影响余额和统计。'),
  AiPermission.catalogWrite: ('分类、标签、预算', '新建、修改和归档', null),
  AiPermission.delete: ('删除', '删除它本来就能修改的内容', '可能一次删掉很多账单。'),
  AiPermission.assetsWrite: ('管理资产', '新建和修改账户，调整余额', '改动账户或余额会直接改变净资产。'),
  AiPermission.booksManage: (
    '管理账本',
    '新建账本、改设置、跨账本移动账单',
    '可以改变账本设置，或把账单移到别的账本。',
  ),
  AiPermission.membersManage: ('管理成员', '邀请、改角色、移出', '可以让别人看到账本，或把人移出。'),
  AiPermission.dataTransfer: ('导入导出', '批量导入，导出账单', '可以一次写入大量账单，或取走整本账。'),
  AiPermission.favorsRead: ('查看人情', '你和谁的来往，只能看', '人情平时只有你看得到，打开后也会发给 AI。'),
};

/// 灯下面的两个字。
const aiPermissionTag = <String, String>{
  AiPermission.billsRead: '账单',
  AiPermission.assetsRead: '资产',
  AiPermission.billsWrite: '记账',
  AiPermission.catalogWrite: '分类',
  AiPermission.delete: '删除',
  AiPermission.assetsWrite: '账户',
  AiPermission.booksManage: '账本',
  AiPermission.membersManage: '成员',
  AiPermission.dataTransfer: '进出',
  AiPermission.favorsRead: '人情',
};

/// 权限排成一排灯。[fixed] 里的现在不能改。
List<FtLamp> aiLamps(
  Iterable<String> shown,
  Set<String> on, {
  Set<String> fixed = const {},
}) => [
  for (final permission in shown)
    FtLamp(
      permission,
      aiPermissionTag[permission]!,
      on: on.contains(permission),
      says: aiPermissionText[permission]!.$1,
      fixed: fixed.contains(permission),
    ),
];

enum AiPreset {
  readOnly('只能看', {AiPermission.billsRead}),
  daily('日常记账', {
    AiPermission.billsRead,
    AiPermission.assetsRead,
    AiPermission.billsWrite,
    AiPermission.catalogWrite,
  }),
  full('全部放开', {
    AiPermission.billsRead,
    AiPermission.assetsRead,
    AiPermission.billsWrite,
    AiPermission.catalogWrite,
    AiPermission.delete,
    AiPermission.assetsWrite,
    AiPermission.booksManage,
    AiPermission.membersManage,
    AiPermission.dataTransfer,
  }),
  custom('自己挑', {});

  const AiPreset(this.label, this.permissions);
  final String label;
  final Set<String> permissions;

  /// Full access also needs every book, with or without the private favours;
  /// the server checks the same rule and asks for the password.
  static AiPreset of(Set<String> permissions, {required bool allBooks}) =>
      values.firstWhere(
        (preset) =>
            preset != custom &&
            (preset == full
                ? allBooks
                : preset.permissions.length == permissions.length) &&
            permissions.containsAll(preset.permissions),
        orElse: () => custom,
      );
}

/// Turns one permission on or off together with what it cannot work without.
Set<String> togglePermission(Set<String> current, String permission) {
  final next = {...current};
  if (next.remove(permission)) {
    if (permission == AiPermission.assetsRead) {
      next.remove(AiPermission.assetsWrite);
    }
    if (next.intersection(AiPermission.editing).isEmpty) {
      next.remove(AiPermission.delete);
    }
  } else {
    next.add(permission);
    if (permission == AiPermission.assetsWrite) {
      next.add(AiPermission.assetsRead);
    }
  }
  return next;
}

String aiBooksLabel(AiKey key, Map<String, String> names) {
  if (key.allBooks) return '全部账本';
  final known = key.bookIds.map((id) => names[id]).nonNulls.toList();
  return key.bookIds.length == 1 && known.length == 1
      ? known.single
      : '${key.bookIds.length} 个账本';
}

/// “3月10日”，不是今年时带上年份。
String aiDay(DateTime value, DateTime now) =>
    value.year == now.year ? '${value.month}月${value.day}日' : aiDate(value);

String aiDate(DateTime value) => '${value.year}年${value.month}月${value.day}日';

/// “今天 09:12”“昨天 21:40”“12月18日 20:05”。
String aiTime(DateTime value, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(value.year, value.month, value.day)).inDays;
  final day = switch (days) {
    0 => '今天',
    1 => '昨天',
    _ when value.year == now.year => '${value.month}月${value.day}日',
    _ => aiDate(value),
  };
  return '$day ${two(value.hour)}:${two(value.minute)}';
}

const _typeNames = {
  'bill': '账单',
  'category': '分类',
  'tag': '标签',
  'budget': '预算',
  'account': '账户',
  'book': '账本',
  'rate': '汇率',
};

String aiChangeTitle(AiChange change) {
  final n = change.itemCount, first = change.items.firstOrNull;
  if (first == null) return '没有改动';
  final name = first.label['name'] as String? ?? '';
  final counted = first.label['count'] as int? ?? 0;
  switch (first.type) {
    case 'import':
      return '导入 $counted 笔账单';
    case 'export':
      return '导出 $counted 笔账单';
    case 'invite':
      return '创建了成员邀请';
    case 'member':
      return first.action == 'delete' ? '移出成员「$name」' : '修改成员「$name」的角色';
  }
  if (change.tool == 'move_bills') return '移动 $n 笔账单';
  if (change.tool == 'adjust_balance') return '调整账户余额';
  final verb = switch (first.action) {
    'create' => first.type == 'bill' ? '记了' : '新建',
    'delete' => '删除',
    _ => '修改',
  };
  if (change.items.any((item) => item.type != first.type))
    return '$verb $n 项内容';
  if (first.type == 'bill') return '$verb $n 笔账单';
  final type = _typeNames[first.type] ?? '内容';
  return n == 1 && name.isNotEmpty ? '$verb$type「$name」' : '$verb $n 个$type';
}

/// One line per item; empty when the title already says everything.
List<String> aiChangeLines(AiChange change, AppPreferences preferences) {
  final first = change.items.firstOrNull;
  if (first == null || first.type == 'member' || first.type == 'invite') {
    return const [];
  }
  if (change.itemCount == 1 &&
      _typeNames.containsKey(first.type) &&
      first.type != 'bill' &&
      first.type != 'budget') {
    return const [];
  }
  return [
    for (final item in change.items)
      [
        _itemLine(item, preferences),
        if (item.undone && change.undoneCount < change.itemCount) '（已撤销）',
      ].join(),
  ].where((line) => line.isNotEmpty).toList();
}

String _itemLine(AiChangeItem item, AppPreferences preferences) {
  final label = item.label;
  final name = label['name'] as String? ?? '';
  final date = DateTime.tryParse(label['date'] as String? ?? '');
  final day = date == null ? null : '${date.month}月${date.day}日';
  if (item.type == 'import') return name.isEmpty ? '' : '来源：$name';
  if (item.type == 'export') return name.isEmpty ? '' : '账本：$name';
  if (item.type == 'budget') return day == null ? '' : '从$day开始';
  if (item.type != 'bill') return name;
  final type = label['type'] as String?, currency = label['currency'];
  final scale = currencyScales[currency];
  final amount = label['amount'] as String?;
  return [
    ?day,
    name.isEmpty ? billTypeNames[type] ?? '账单' : name,
    if (amount != null && currency is String && scale != null)
      MoneyFormat.signed(
        preferences,
        parseDisplay(amount, currency, scale),
        type,
        bookCurrency: 'CNY',
      ),
  ].join(' · ');
}

String aiFailureText(Object error) => switch (error) {
  ApiFailure(code: 'reauthentication_failed') => '登录密码不正确。',
  ApiFailure(code: 'ai_key_limit') => '最多同时保留 20 把有效密钥，请先停用不用的。',
  ApiFailure(code: 'scope_forbidden') => '所选账本已经不能访问，请重新选择。',
  ApiFailure(code: 'ai_key_books_invalid') => '请选择至少一个账本。',
  ApiFailure(code: 'ai_key_permissions_invalid') => '这些权限不能这样搭配，请重新选择。',
  ApiFailure(:final message) => message,
  _ => '操作没有完成，请稍后重试。',
};
