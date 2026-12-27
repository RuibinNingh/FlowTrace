/// 一起记的人和我的人物。字段和 `GET /people`、`GET /persons` 一致。
library;

import 'dart:typed_data';

import '../../core/money/money.dart';
import '../../domain/attribution/attribution.dart';

String _text(Map<String, Object?> json, String key) => json[key]! as String;
DateTime? _time(Object? raw) => raw is String ? DateTime.tryParse(raw) : null;
List<T> _list<T>(Object? raw, T Function(Map<String, Object?>) read) =>
    List.unmodifiable([
      for (final item in raw as List? ?? const [])
        read((item as Map).cast<String, Object?>()),
    ]);

enum MemberState { inside, left, closed }

final class PeopleMember {
  const PeopleMember({
    required this.userId,
    this.name,
    this.username,
    this.avatarVersion,
    this.state = MemberState.inside,
    this.canEdit = true,
    this.openEdits = false,
    this.consent = 'none',
    this.consentUntil,
  });
  PeopleMember.fromJson(Map<String, Object?> json)
    : this(
        userId: _text(json, 'user_id'),
        name: json['name'] as String?,
        username: json['username'] as String?,
        avatarVersion: json['avatar_version'] as String?,
        state: switch (json['state']) {
          'in' => MemberState.inside,
          'closed' => MemberState.closed,
          _ => MemberState.left,
        },
        canEdit: json['can_edit'] == true,
        openEdits: json['open_edits'] == true,
        consent: json['proxy_consent'] as String? ?? 'none',
        consentUntil: _time(json['proxy_until']),
      );
  final String userId;
  final String? name, username, avatarVersion;
  final MemberState state;

  /// 旧账本里“只能看”的人是 false。
  final bool canEdit;

  /// “大家都能改归我管的账”。
  final bool openEdits;

  /// 让不让别人替自己记账：`none` 还没说过，`on` 同意，`off` 收回了。
  final String consent;
  final DateTime? consentUntil;
  bool get inside => state == MemberState.inside;

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'name': name,
    'username': username,
    'avatar_version': avatarVersion,
    'state': switch (state) {
      MemberState.inside => 'in',
      MemberState.left => 'left',
      MemberState.closed => 'closed',
    },
    'can_edit': canEdit,
    'open_edits': openEdits,
    'proxy_consent': consent,
    'proxy_until': consentUntil?.toUtc().toIso8601String(),
  };
}

/// 账本里用到的人物：谁建的写在 [of]。
typedef BookPerson = ({String id, String name, String of});

/// 等另一个人点头的事：拉人或请人离开。
final class PeopleRequest {
  const PeopleRequest({
    required this.id,
    required this.kind,
    required this.by,
    this.subject,
    this.inviteId,
    this.expiresAt,
  });
  PeopleRequest.fromJson(Map<String, Object?> json)
    : this(
        id: _text(json, 'id'),
        kind: _text(json, 'kind'),
        by: _text(json, 'created_by'),
        subject: json['subject_user_id'] as String?,
        inviteId: json['invite_id'] as String?,
        expiresAt: _time(json['expires_at']),
      );
  final String id, by;

  /// `invite` 或 `remove`。
  final String kind;
  final String? subject, inviteId;
  final DateTime? expiresAt;
  bool get removes => kind == 'remove';

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'created_by': by,
    'subject_user_id': subject,
    'invite_id': inviteId,
    'expires_at': expiresAt?.toUtc().toIso8601String(),
  };
}

/// 谁退出过；账搬完以后留下几笔快照。
final class PeopleDeparture {
  const PeopleDeparture({
    required this.id,
    required this.userId,
    required this.count,
    this.done = true,
    this.finishedAt,
  });
  PeopleDeparture.fromJson(Map<String, Object?> json)
    : this(
        id: _text(json, 'id'),
        userId: _text(json, 'user_id'),
        count: json['bill_count'] as int? ?? 0,
        done: json['state'] == 'done',
        finishedAt: _time(json['finished_at']),
      );
  final String id, userId;
  final int count;
  final bool done;
  final DateTime? finishedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'user_id': userId,
    'bill_count': count,
    'state': done ? 'done' : 'running',
    'finished_at': finishedAt?.toUtc().toIso8601String(),
  };
}

final class BookPeople {
  const BookPeople({
    required this.bookId,
    this.members = const [],
    this.persons = const [],
    this.requests = const [],
    this.departures = const [],
  });
  BookPeople.fromJson(Map<String, Object?> json)
    : this(
        bookId: _text(json, 'book_id'),
        members: _list(json['members'], PeopleMember.fromJson),
        persons: _list(
          json['persons'],
          (row) => (
            id: _text(row, 'id'),
            name: _text(row, 'name'),
            of: _text(row, 'of_user_id'),
          ),
        ),
        requests: _list(json['requests'], PeopleRequest.fromJson),
        departures: _list(json['departures'], PeopleDeparture.fromJson),
      );
  final String bookId;
  final List<PeopleMember> members;
  final List<BookPerson> persons;
  final List<PeopleRequest> requests;
  final List<PeopleDeparture> departures;

  /// 现在一起记的人。
  List<PeopleMember> get inside => [
    for (final member in members)
      if (member.inside) member,
  ];
  PeopleMember? member(String? userId) =>
      members.where((member) => member.userId == userId).firstOrNull;

  Map<String, Object?> toJson() => {
    'book_id': bookId,
    'members': [for (final member in members) member.toJson()],
    'persons': [
      for (final person in persons)
        {'id': person.id, 'name': person.name, 'of_user_id': person.of},
    ],
    'requests': [for (final request in requests) request.toJson()],
    'departures': [for (final gone in departures) gone.toJson()],
  };
}

/// 一次取回的所有人员信息。[version] 没变时服务器只说一声“没变”。
final class PeopleSnapshot {
  PeopleSnapshot({required this.version, required Iterable<BookPeople> books})
    : books = Map.unmodifiable({for (final book in books) book.bookId: book});
  PeopleSnapshot.fromJson(Map<String, Object?> json)
    : this(
        version: _text(json, 'version'),
        books: _list(json['books'], BookPeople.fromJson),
      );
  final String version;
  final Map<String, BookPeople> books;

  Map<String, Object?> toJson() => {
    'version': version,
    'books': [for (final book in books.values) book.toJson()],
  };
}

/// 我自己建的人物，只有我看得到全部。
final class MyPerson {
  const MyPerson({
    required this.id,
    required this.name,
    this.linkedUserId,
    this.linkedName,
    this.askedUntil,
    this.archived = false,
  });
  MyPerson.fromJson(Map<String, Object?> json)
    : this(
        id: _text(json, 'id'),
        name: _text(json, 'name'),
        linkedUserId: json['linked_user_id'] as String?,
        linkedName: json['linked_name'] as String?,
        askedUntil: _time(json['link_expires_at']),
        archived: json['archived_at'] != null,
      );
  final String id, name;

  /// “这是阿宁”，对方不会知道。
  final String? linkedUserId;

  /// 对方现在的名字；已经没有来往的人为 null。
  final String? linkedName;

  /// 发给对方的链接到什么时候有效；没有等着的为 null。
  final DateTime? askedUntil;
  final bool archived;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'linked_user_id': linkedUserId,
    'linked_name': linkedName,
    'link_expires_at': askedUntil?.toUtc().toIso8601String(),
    'archived_at': archived ? '' : null,
  };
}

/// 一件来往的事：谁帮谁、什么事、哪天。金额可以没有，也从来不合计。
final class Favor {
  const Favor({
    required this.id,
    required this.person,
    required this.theyHelped,
    required this.what,
    required this.day,
    this.amount,
    this.bill,
  });
  Favor.fromJson(Map<String, Object?> json)
    : this(
        id: _text(json, 'id'),
        person: _text(json, 'person_id'),
        theyHelped: json['direction'] == 'they_helped',
        what: _text(json, 'what'),
        day: _text(json, 'day'),
        amount: json['amount'] == null ? null : Money.fromJson(json['amount']),
        bill: json['bill_id'] as String?,
      );
  final String id, person, what, day;

  /// 对方帮我；false 是我帮对方。
  final bool theyHelped;
  final Money? amount;

  /// 挂着的那笔账；看不到了就只剩文字。
  final String? bill;

  Map<String, Object?> toJson() => {
    'id': id,
    'person_id': person,
    'direction': theyHelped ? 'they_helped' : 'i_helped',
    'what': what,
    'day': day,
    'amount': amount?.toJson(),
    'bill_id': bill,
  };
}

/// 从 [cursor] 以后变过的事：[kept] 是新的样子，[gone] 是删掉的。
typedef FavorChanges = ({List<Favor> kept, List<String> gone, String cursor});

/// 请对方同意“标上你”的链接，码只在这次回答里有。
typedef KnowLink = ({String code, String link, DateTime expiresAt});

/// 打开这样一个链接看到的：是谁想标上我。
typedef KnowPreview = ({String name, Uint8List? photo, DateTime expiresAt});

/// 我同意过谁把我标成其人物。
typedef KnownBy = ({String id, String name, DateTime since});

final class MyProfile {
  const MyProfile({
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarVersion,
  });
  MyProfile.fromJson(Map<String, Object?> json)
    : this(
        userId: _text(json, 'id'),
        username: _text(json, 'username'),
        displayName: json['display_name'] as String?,
        avatarVersion: json['avatar_version'] as String?,
      );
  final String userId, username;
  final String? displayName, avatarVersion;
  String get name => displayName ?? username;

  Map<String, Object?> toJson() => {
    'id': userId,
    'username': username,
    'display_name': displayName,
    'avatar_version': avatarVersion,
  };
}

/// 退出的人留下的一笔。它不是账单：不算进任何合计，也不能改。
final class DepartedBill {
  const DepartedBill({
    required this.id,
    required this.billId,
    required this.day,
    required this.type,
    required this.money,
    this.note = '',
    this.category,
    this.tags = const [],
    this.images = 0,
    this.payer,
    this.personName,
    this.recordedBy,
  });
  factory DepartedBill.fromJson(Map<String, Object?> json) {
    final data = (json['data']! as Map).cast<String, Object?>();
    return DepartedBill(
      id: _text(json, 'id'),
      billId: _text(json, 'bill_id'),
      day: _text(json, 'business_date'),
      type: _text(data, 'bill_type'),
      money: Money.fromJson(data['money']),
      note: data['note'] as String? ?? '',
      category: data['category_name'] as String?,
      tags: List.unmodifiable(
        (data['tags'] as List? ?? const []).whereType<String>(),
      ),
      images: data['image_count'] as int? ?? 0,
      payer: Payer.tryParse(data['payer']),
      personName: json['person_name'] as String?,
      recordedBy: data['recorded_by'] as String?,
    );
  }
  final String id, billId, day, type, note;
  final Money money;
  final int images;
  final String? category, personName, recordedBy;
  final List<String> tags;
  final Payer? payer;

  Map<String, Object?> toJson() => {
    'id': id,
    'bill_id': billId,
    'business_date': day,
    'person_name': personName,
    'data': {
      'bill_type': type,
      'money': money.toJson(),
      'note': note,
      'category_name': category,
      'tags': tags,
      'image_count': images,
      'payer': payer?.toJson(),
      'recorded_by': recordedBy,
    },
  };
}

/// 一次性的邀请。码只在这次回答里有，不写到设备上。
typedef PeopleInvite = ({
  String id,
  String code,
  String link,
  DateTime expiresAt,
  bool waiting,
});

/// 还没用掉的邀请，不含码。
typedef OpenInvite = ({String id, String by, DateTime expiresAt, bool waiting});

/// 打开别人的邀请看到的。有谁在记、记了多少，要加入以后才知道。
typedef InvitePreview = ({
  String bookName,
  String bookId,
  String inviter,
  Uint8List? photo,
  DateTime expiresAt,
  bool waiting,
  bool already,
});

/// 退出前服务器数出来的：归我的有几笔，各种钱各多少。
typedef LeavePreview = ({int count, List<({String type, Money money})> totals});

/// 注销时一本账会怎样：[erased] 是整本删掉，不然就是我退出、别人接着记。
typedef ClosingBook = ({String id, String name, bool erased, int count});

/// 注销前服务器说清楚会发生什么；[blocked] 不为空时现在还不能注销。
/// [days] 是申请以后还能反悔几天。
typedef ClosePreview = ({
  int days,
  List<ClosingBook> books,
  int accounts,
  int persons,
  String? blocked,
});

/// 一本账里的一次变动。[data] 是服务器当时记下的样子；账离开以后是空的。
final class BookNews {
  const BookNews({
    required this.seq,
    required this.at,
    required this.kind,
    this.by,
    this.subject,
    this.data = const {},
    this.canRestore = false,
  });
  factory BookNews.fromJson(Map<String, Object?> json) => BookNews(
    seq: json['seq']! as int,
    at: DateTime.parse(json['at']! as String),
    kind: json['kind']! as String,
    by: json['actor_id'] as String?,
    subject: json['entity_id'] as String?,
    data: (json['data']! as Map).cast<String, Object?>(),
    canRestore: json['can_restore'] == true,
  );
  final int seq;
  final DateTime at;
  final String kind;

  /// 谁做的，和动到了哪一笔、哪个人。
  final String? by, subject;
  final Map<String, Object?> data;
  final bool canRestore;
}

/// 从新到旧的一段；[persons] 是里面提到的人物叫什么，[next] 为空时没有更早的了。
typedef BookNewsPage = ({
  List<BookNews> items,
  Map<String, String> persons,
  int? next,
});

/// 退出时账怎么办。
sealed class LeaveChoice {
  const LeaveChoice();
}

/// 回到自己的账本 [bookId]；[create] 时按这个编号新建一本叫 [name] 的。
final class LeaveReturn extends LeaveChoice {
  const LeaveReturn(this.bookId, {required this.name, this.create = false});
  final String bookId;
  final String name;
  final bool create;
}

/// 一笔勾销，不能找回。
final class LeaveWipe extends LeaveChoice {
  const LeaveWipe(this.password);
  final String password;
}
