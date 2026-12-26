import '../../features/identity/identity_controller.dart';

final class BookMember {
  BookMember.fromJson(Map<String, Object?> json)
    : userId = json['user_id'] as String,
      username = json['username'] as String,
      role = json['role'] as String;
  final String userId, username;

  /// owner, editor or viewer; only the server decides what they may do.
  final String role;
}

/// 一次性的邀请码；只在这一次回答里出现，不写到设备上。
typedef BookInvitation = ({String code, String role, DateTime expiresAt});

/// Members of a book. Online only: nothing here is kept on the device, and the
/// server checks every request against the current role.
final class BookMembers {
  BookMembers(this.identity) : _space = identity.accountSpace?.id;
  final IdentityController identity;
  final String? _space;

  Future<Map<String, Object?>> _send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) => identity.authorizedRequest(
    method,
    path,
    body: body,
    expectedSpaceId: _space,
  );

  Future<List<BookMember>> list(String bookId) async {
    final data = await _send('GET', '/books/$bookId/members');
    const order = ['owner', 'editor', 'viewer'];
    return [
      for (final item in data['items'] as List)
        BookMember.fromJson((item as Map).cast<String, Object?>()),
    ]..sort((a, b) {
      final role = order.indexOf(a.role).compareTo(order.indexOf(b.role));
      return role != 0 ? role : a.username.compareTo(b.username);
    });
  }

  Future<BookInvitation> invite(
    String bookId, {
    required String role,
    int days = 7,
  }) async {
    final data = await _send('POST', '/books/$bookId/invites', {
      'role': role,
      'days': days,
    });
    return (
      code: data['token'] as String,
      role: data['role'] as String,
      expiresAt: DateTime.parse(data['expires_at'] as String).toLocal(),
    );
  }

  Future<void> changeRole(String bookId, String userId, String role) =>
      _send('PATCH', '/books/$bookId/members/$userId', {'role': role});

  Future<void> remove(String bookId, String userId) =>
      _send('DELETE', '/books/$bookId/members/$userId');

  /// 用别人给的邀请码加入，返回那本账的编号。
  Future<String> join(String code) async =>
      (await _send('POST', '/books/join', {'token': code.trim()}))['book_id']
          as String;
}
