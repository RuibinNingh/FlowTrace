/// 别人发来的邀请：整条链接，或者只有邀请码。
typedef InviteLink = ({String code, Uri? from});

final _link = RegExp(
  r'(\S*)/#?/?join/([A-Za-z0-9_-]{20,128})(?![A-Za-z0-9_-])',
);
final _bare = RegExp(r'^[A-Za-z0-9_-]{20,128}$');

/// 从粘贴的文字里找出邀请；链接前后带着别的话也行。认不出来时为 null。
InviteLink? readInvite(String text) {
  final trimmed = text.trim();
  if (_link.firstMatch(trimmed) case final match?) {
    final front = match.group(1)!;
    final at = front.indexOf(RegExp('https?://'));
    final from = at < 0 ? null : Uri.tryParse(front.substring(at));
    return (
      code: match.group(2)!,
      from: from != null && from.host.isNotEmpty ? from : null,
    );
  }
  return _bare.hasMatch(trimmed) ? (code: trimmed, from: null) : null;
}

/// 打开应用时地址栏里的 `/join/<码>`。
String? inviteInRoute(String route) =>
    route.startsWith('/join/') ? readInvite(route)?.code : null;
