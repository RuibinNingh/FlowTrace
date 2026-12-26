/// 一条链接请人做什么：加入一本账，或者同意被标成谁的人物。
enum LinkKind { join, know }

/// 别人发来的链接：整条，或者只有邀请码。
typedef InviteLink = ({LinkKind kind, String code, Uri? from});

final _link = RegExp(
  r'(\S*)/#?/?(join|know)/([A-Za-z0-9_-]{20,128})(?![A-Za-z0-9_-])',
);
final _bare = RegExp(r'^[A-Za-z0-9_-]{20,128}$');

/// 从粘贴的文字里找出链接；前后带着别的话也行。认不出来时为 null。
///
/// 只有一串码的，当作账本的邀请码。
InviteLink? readInvite(String text) {
  final trimmed = text.trim();
  if (_link.firstMatch(trimmed) case final match?) {
    final front = match.group(1)!;
    final at = front.indexOf(RegExp('https?://'));
    final from = at < 0 ? null : Uri.tryParse(front.substring(at));
    return (
      kind: LinkKind.values.byName(match.group(2)!),
      code: match.group(3)!,
      from: from != null && from.host.isNotEmpty ? from : null,
    );
  }
  return _bare.hasMatch(trimmed)
      ? (kind: LinkKind.join, code: trimmed, from: null)
      : null;
}

/// 打开应用时地址栏里的 `/join/<码>` 或 `/know/<码>`。
InviteLink? inviteInRoute(String route) =>
    route.startsWith('/join/') || route.startsWith('/know/')
    ? readInvite(route)
    : null;
