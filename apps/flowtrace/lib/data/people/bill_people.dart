import '../../core/config/data_space.dart';
import '../../domain/attribution/attribution.dart';
import '../ledger/ledger_models.dart';
import '../ledger/ledger_projection.dart' show accountIds;
import 'people_models.dart';

/// 我能改到哪一步。
enum BillReach { all, notes, none }

/// 把账本和人放在一起看：谁付的、谁记的、算不算我花的、我能不能改。
/// 页面都从这里问，不各算各的。
final class BillPeople {
  BillPeople({
    required this.space,
    required this.view,
    required this.on,
    this.info,
    this.persons = const [],
    this.older = const {},
  });
  final DataSpace space;
  final LedgerView view;

  /// 服务器会记谁付的，而且人员信息取到了。false 时一切和以前一样。
  final bool on;
  final PeopleSnapshot? info;
  final List<MyPerson> persons;

  /// 旧账的归属，同步的账单里没有带。
  final Map<String, BillAttribution> older;
  String get me => space.userId;

  BookPeople? book(String id) => info?.books[id];
  List<PeopleMember> inside(String book) => _inside[book] ??= List.unmodifiable(
    this.book(book)?.inside ?? const <PeopleMember>[],
  );
  late final _inside = <String, List<PeopleMember>>{};

  /// 除了我还有别人在记。
  bool shared(String book) => inside(book).length > 1;

  /// 现在或以前有别人在记。人都走了以后，以前的账仍按原来的算法，不然别人一退出，
  /// 我花了多少会突然变多。
  bool mixed(String book) => _mixed[book] ??=
      this.book(book)?.members.any((member) => member.userId != me) ?? false;
  late final _mixed = <String, bool>{};

  // ---------------------------------------------------------------- 称呼

  /// 这几本账里出现过的人，名字不带说明，同一个人只有一项；搜索和筛选用。
  List<({String id, String name})> everyone(Set<String>? books) {
    if (!on) return const [];
    final names = <String, String>{me: '我'};
    for (final book in info!.books.values) {
      if (books != null && !books.contains(book.bookId)) continue;
      for (final member in book.members) {
        if (member.name ?? member.username case final name?) {
          names.putIfAbsent(member.userId, () => name);
        }
      }
      for (final person in book.persons) {
        names.putIfAbsent(person.id, () => person.name);
      }
    }
    for (final person in persons) {
      names[person.id] = person.name;
    }
    return [
      for (final MapEntry(:key, :value) in names.entries)
        (id: key, name: value),
    ];
  }

  /// 一起记的人叫什么；离开的写明已退出。
  String user(String? id, String book) {
    if (id == null) return '不知道是谁';
    if (id == me) return '我';
    final known =
        this.book(book)?.member(id) ??
        info?.books.values
            .map((book) => book.member(id))
            .nonNulls
            .where((member) => member.name != null)
            .firstOrNull;
    if (known?.state == MemberState.closed) return '已注销的人';
    final name = known?.name ?? known?.username;
    if (name == null) return '退出的人';
    return this.book(book)?.member(id)?.state == MemberState.left
        ? '$name（已退出）'
        : name;
  }

  /// 付款人叫什么；没写时为 null。别人建的人物写清是谁的。
  String? payerName(Payer? payer, String book) {
    if (payer == null || payer.kind == PayerKind.unknown) return null;
    if (payer.member case final id?) return user(id, book);
    final own = persons.where((person) => person.id == payer.id).firstOrNull;
    if (own != null) return own.name;
    final used = this
        .book(book)
        ?.persons
        .where((person) => person.id == payer.id)
        .firstOrNull;
    return used == null ? '别人建的人物' : '${used.name}（${user(used.of, book)}的）';
  }

  // ---------------------------------------------------------------- 一笔账

  static bool pays(LedgerEntity bill) =>
      payerBillTypes.contains(bill.brief.billType);

  late final _known = <String, BillAttribution?>{};

  /// 谁付的、谁记的。刚改过还没同步的，先按服务器会写成的样子。
  BillAttribution? of(LedgerEntity bill) => _known.putIfAbsent(bill.id, () {
    final before = bill.attribution ?? older[bill.id];
    if (!bill.edited) return before;
    return attributionAfterWrite(
      billType: bill.brief.billType,
      me: me,
      created: before == null && bill.revision == '0',
      at: DateTime.now(),
      before: before,
      submitted: Payer.tryParse(bill.payload['payer']),
      accountOwner: _ownsAccount(bill) ? me : null,
      alone: !shared(bill.scopeId),
    );
  });

  bool _ownsAccount(LedgerEntity bill) {
    final full = bill.editablePayload;
    return full != null &&
        accountIds(
          full,
        ).any((id) => view.find('account', id)?.scopeId == space.userId);
  }

  Payer? payer(LedgerEntity bill) => pays(bill) ? of(bill)?.payer : null;

  /// 这笔花销是谁的。转账、还款这些没有付款人，手续费算记的那个人的。
  Payer? spender(LedgerEntity bill) {
    if (pays(bill)) return payer(bill);
    final by = of(bill)?.recordedBy;
    return by == null ? null : Payer.member(by);
  }

  /// 算不算到我名下。
  bool counts(LedgerEntity bill) {
    if (!on) return true;
    if (!pays(bill)) {
      final by = mixed(bill.scopeId) ? of(bill)?.recordedBy : null;
      return by == null || by == me;
    }
    final who = of(bill), member = who?.payer?.member;
    // Nobody else was ever here: what is not said to be another's is mine.
    if (!mixed(bill.scopeId)) return member == null || member == me;
    if (member != me) return false;
    final mine = book(bill.scopeId)!.member(me);
    return countsForPayer(
      confirmed: who!.confirmed,
      consent: mine?.consent ?? 'none',
      cutoff: mine?.consentUntil,
      payerSetAt: who.payerSetAt,
    );
  }

  /// 记成 [user] 付的这笔，还在等其同意。
  bool waits(LedgerEntity bill) {
    final who = of(bill), member = who?.payer?.member;
    if (!on || member == null || !shared(bill.scopeId)) return false;
    final known = book(bill.scopeId)!.member(member);
    return known != null &&
        known.inside &&
        !countsForPayer(
          confirmed: who!.confirmed,
          consent: known.consent,
          cutoff: known.consentUntil,
          payerSetAt: who.payerSetAt,
        );
  }

  /// 别人记成我付的，我还没点过“没错”，也没改过。
  bool claimed(LedgerEntity bill) {
    if (!on || !pays(bill) || !mixed(bill.scopeId)) return false;
    final who = of(bill);
    return who != null &&
        who.payer?.member == me &&
        !who.confirmed &&
        who.recordedBy != me;
  }

  /// 所有 [claimed] 的账。
  late final List<LedgerEntity> claims = List.unmodifiable([
    if (on)
      for (final bill in view.bills)
        if (claimed(bill)) bill,
  ]);

  /// 记成我付的以后，别人又改过金额。
  bool amended(LedgerEntity bill) {
    final who = of(bill), money = who?.moneyEditedAt, set = who?.payerSetAt;
    return money != null && set != null && money.isAfter(set);
  }

  // ---------------------------------------------------------------- 谁能改

  BillReach reach(LedgerEntity bill) {
    if (!on || !shared(bill.scopeId)) return BillReach.all;
    final who = of(bill), hidden = bill.projection['hidden_account_fields'];
    final rights = billRights(
      members: {
        for (final member in inside(bill.scopeId))
          member.userId: member.openEdits,
      },
      privateOwners: _ownsAccount(bill)
          ? {me}
          : hidden is List && hidden.isNotEmpty && !bill.edited
          ? {?who?.payer?.member}
          : const {},
      payer: who?.payer?.member,
      confirmed: who?.confirmed ?? false,
      recordedBy: who?.recordedBy,
    );
    bool may(Set<String>? some) => some == null || some.contains(me);
    return may(rights.money)
        ? BillReach.all
        : may(rights.notes)
        ? BillReach.notes
        : BillReach.none;
  }

  /// 改不了的时候，归谁管。
  String keeper(LedgerEntity bill) {
    final who = of(bill), member = who?.payer?.member;
    return user(
      member != null && (who!.confirmed || who.recordedBy == null)
          ? member
          : who?.recordedBy ?? member,
      bill.scopeId,
    );
  }

  // ---------------------------------------------------------------- 可以选谁

  /// 记到 [book] 时能选成付款人的：我、一起记的人、我自己建的人物。
  List<Payer> choices(String book) {
    final members = inside(book);
    return [
      Payer.member(me),
      for (final member in members)
        if (member.userId != me) Payer.member(member.userId),
      for (final person in persons)
        if (!person.archived &&
            !members.any((member) => member.userId == person.linkedUserId))
          Payer.person(person.id),
    ];
  }
}

/// 退出时归我、跟我走的账：算到我名下的、用了我自己账户的、我记的而且人物付或
/// 没写谁付的。别的都留在账本里照常算。规则和后端计划 7.1 一致。
bool goesWithMe(BillPeople people, LedgerEntity bill) {
  if (people._ownsAccount(bill)) return true;
  final who = people.of(bill), payer = who?.payer;
  if (BillPeople.pays(bill) && payer?.member != null) {
    return people.counts(bill);
  }
  return who?.recordedBy == people.me;
}
