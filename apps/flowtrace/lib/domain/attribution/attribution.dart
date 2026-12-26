/// 谁付的、谁记的、谁能改。服务器和这里跑同一份样本
/// `contracts/fixtures/ledger/attribution-cases.json`，规则改了要两边一起改。
library;

/// 有“谁付的”（收入叫“谁收的”）的类型。转账、还款、借贷、调整余额没有。
const payerBillTypes = {'expense', 'income', 'refund', 'reimbursement'};

/// 算“备注那一列”的字段，其余一律算“金额那一列”。
const billNoteFields = {'note', 'category_id', 'tag_ids', 'attachment_ids'};

enum PayerKind { member, person, unknown }

/// 谁付的：一起记的人、某个人自己建的人物，或者明说“没写”。
final class Payer {
  const Payer.member(String this.id) : kind = PayerKind.member;
  const Payer.person(String this.id) : kind = PayerKind.person;
  const Payer.unknown() : kind = PayerKind.unknown, id = null;

  /// 不认识的写法当作没有，不猜。
  static Payer? tryParse(Object? raw) => switch (raw) {
    {'kind': 'member', 'user_id': final String id} => Payer.member(id),
    {'kind': 'person', 'person_id': final String id} => Payer.person(id),
    {'kind': 'unknown'} => const Payer.unknown(),
    _ => null,
  };

  final PayerKind kind;
  final String? id;

  String? get member => kind == PayerKind.member ? id : null;
  String? get person => kind == PayerKind.person ? id : null;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (kind == PayerKind.member) 'user_id': id,
    if (kind == PayerKind.person) 'person_id': id,
  };

  @override
  bool operator ==(Object other) =>
      other is Payer && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
}

/// 服务器写在账单外面的归属。没有的项就是不知道，不当成“没写”。
final class BillAttribution {
  const BillAttribution({
    this.payer,
    this.confirmed = false,
    this.payerSetAt,
    this.recordedBy,
    this.recordedAt,
    this.editedBy,
    this.editedAt,
    this.moneyEditedAt,
  });

  static BillAttribution? tryParse(Object? raw) {
    if (raw is! Map) return null;
    String? text(String key) => raw[key] is String ? raw[key] as String : null;
    DateTime? time(String key) => DateTime.tryParse(text(key) ?? '');
    return BillAttribution(
      payer: Payer.tryParse(raw['payer']),
      confirmed: raw['payer_confirmed'] == true,
      payerSetAt: time('payer_set_at'),
      recordedBy: text('recorded_by'),
      recordedAt: time('recorded_at'),
      editedBy: text('edited_by'),
      editedAt: time('edited_at'),
      moneyEditedAt: time('money_edited_at'),
    );
  }

  final Payer? payer;

  /// 付款人接手了：点过“没错”、改过这笔，或者用了自己的账户。
  final bool confirmed;
  final DateTime? payerSetAt, recordedAt, editedAt, moneyEditedAt;
  final String? recordedBy, editedBy;

  Map<String, Object?> toJson() => {
    if (payer != null) 'payer': payer!.toJson(),
    'payer_confirmed': confirmed,
    for (final (key, time) in [
      ('payer_set_at', payerSetAt),
      ('recorded_at', recordedAt),
      ('edited_at', editedAt),
      ('money_edited_at', moneyEditedAt),
    ])
      if (time != null) key: time.toUtc().toIso8601String(),
    'recorded_by': ?recordedBy,
    'edited_by': ?editedBy,
  };
}

/// 能改两列的各是谁；为 null 时大家都能改。
typedef BillRights = ({Set<String>? money, Set<String>? notes});

/// 谁能改这笔账。[members] 是现在一起记的人，值是“大家都能改归我管的账”。
BillRights billRights({
  required Map<String, bool> members,
  Set<String> privateOwners = const {},
  String? payer,
  bool confirmed = false,
  String? recordedBy,
  bool alone = false,
}) {
  final inside = members.keys.toSet();
  if (privateOwners.isNotEmpty) {
    // Nothing gets around the owner of a private account.
    return (
      money: privateOwners.intersection(inside),
      notes: {...privateOwners, ?recordedBy}.intersection(inside),
    );
  }
  if (alone) return (money: null, notes: null);
  final notes = {?payer, ?recordedBy}.intersection(inside);
  final money = payer != null && confirmed
      ? {payer}.intersection(inside)
      : notes;
  if (money.any((id) => members[id]!)) return (money: null, notes: null);
  return (
    money: money.isEmpty ? null : money,
    notes: notes.isEmpty ? null : notes,
  );
}

/// 一笔记成某人付的账，算不算到其名下。[consent] 是 `none`、`on`、`off`；
/// 收回以后，[cutoff] 之前写上的还算。
bool countsForPayer({
  required bool confirmed,
  required String consent,
  DateTime? cutoff,
  DateTime? payerSetAt,
}) =>
    confirmed ||
    consent == 'on' ||
    consent == 'off' &&
        cutoff != null &&
        payerSetAt != null &&
        !payerSetAt.isAfter(cutoff);

/// 还没同步的一笔，服务器会把归属写成什么。
///
/// [before] 是服务器上次给的，新记的为 null；[submitted] 是这次写明的付款人，
/// 没写明为 null；[accountOwner] 是所用私人账户的主人。
BillAttribution attributionAfterWrite({
  required String? billType,
  required String me,
  required bool created,
  required DateTime at,
  BillAttribution? before,
  Payer? submitted,
  String? accountOwner,
  bool alone = false,
}) {
  final was = before?.payer;
  final Payer? payer;
  if (!payerBillTypes.contains(billType)) {
    payer = null;
  } else if (accountOwner != null) {
    payer = Payer.member(accountOwner);
  } else if (submitted != null) {
    payer = submitted;
  } else if (created) {
    payer = alone ? Payer.member(me) : null;
  } else {
    payer = was;
  }
  final same = !created && payer == was;
  return BillAttribution(
    payer: payer,
    confirmed:
        payer?.member != null &&
        (accountOwner != null ||
            payer!.member == me ||
            same && before!.confirmed),
    payerSetAt: same
        ? before?.payerSetAt
        : payer == null
        ? null
        : at,
    recordedBy: created ? me : before?.recordedBy,
    recordedAt: created ? at : before?.recordedAt,
    editedBy: created ? null : me,
    editedAt: created ? null : at,
    moneyEditedAt: before?.moneyEditedAt,
  );
}
