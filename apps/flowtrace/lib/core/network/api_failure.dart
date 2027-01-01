base class ApiFailure implements Exception {
  const ApiFailure(
    this.code,
    this.message, {
    this.status,
    this.offline = false,
    this.requestId,
    this.cause,
  });
  final String code;
  final String message;
  final int? status;
  final bool offline;
  final String? requestId;

  /// Why nothing usable came back: timeout, unreachable, certificate or
  /// interrupted. For the problem report only; the code stays the same.
  final String? cause;

  static String? sanitizedRequestId(Object? value) {
    if (value is! String || value.length != 36) return null;
    final normalized = value.toLowerCase();
    return RegExp(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
        ).hasMatch(normalized)
        ? normalized
        : null;
  }

  // Exception text must never contain a response body, token, URL or password.
  @override
  String toString() => 'ApiFailure($code)';

  factory ApiFailure.server(String code, int status, {Object? requestId}) =>
      ApiFailure(
        code,
        switch (code) {
          'credentials_invalid' || 'invalid_credentials' => '用户名或密码不正确。',
          'username_unavailable' => '这个用户名已被使用。',
          'invite_invalid' ||
          'invite_expired' ||
          'invite_revoked' ||
          'invite_unavailable' => '邀请码无效、过期或已被使用。',
          'session_invalid' ||
          'session_revoked' ||
          'refresh_reused' ||
          'user_disabled' => '会话已失效，请重新登录。',
          'csrf_invalid' ||
          'origin_invalid' => '浏览器身份校验失败，请重新登录，并确认服务器允许当前页面来源。',
          'validation_error' => '提交内容不符合要求，请检查填写格式。',
          'rate_limited' => '操作过于频繁，请稍后重试。',
          'not_found' => '该记录不存在或已不可访问。',
          'bill_not_yours' => '这笔归别人管，你的修改没有生效。',
          'bill_not_deleted' => '这笔账还在，不用恢复。',
          'bill_already_restored' => '这笔已经恢复过一次了。',
          'restore_not_supported' => '这笔恢复不了，请重新记一笔。',
          'payer.invalid' => '付款人选得不对，请重新选一次。',
          'payer.not_allowed' => '这种账没有付款人。',
          'payer.account_mismatch' => '用了自己的账户，付款人就只能是自己。',
          'book_approval_required' => '要账本里的另一位点头才行。',
          'book_invite_invalid' => '这个邀请用不了：可能过期、收回了，或者已经用过。',
          'book_invite_waiting' => '还在等账本里的另一位点头，晚点再打开。',
          'book_removal_impossible' => '只有两个人，谁也移不走谁。',
          'book_last_member' => '只剩你一个人了，不想要的话直接删掉这本账就行。',
          'book_has_members' => '还有别人在记，不能删。不想一起记了，可以自己退出。',
          'book_leaving' => '有人正在退出这本账，稍等一会儿再试。',
          'book_leave_attachment_pending' => '有照片还在整理，稍等一会儿再试。',
          'leave_target_invalid' => '这些账放不进那本账，换一本或者新建一本。',
          'request_closed' => '这件事已经有人处理过了。',
          'request_approver_required' => '自己提的不能自己点头，要等另一位。',
          'role_not_offered' => '现在加入的人都能一起记，没有别的选项了。',
          'invite_limit' => '没用掉的邀请太多了，先收回几个。',
          'person_limit' => '人物太多了，先删掉几个不用的。',
          'person_name_in_use' => '已经有一个叫这个名字的了。',
          'person_in_use' => '还有账或来往写着这个人，不能删，可以收起来。',
          'person_link_invalid' => '只能标成正和你一起记的人。',
          'person_link_expired' => '这个链接用不了：可能过期、收回了，或者已经用过。',
          'person_link_own' => '这是你自己发出去的链接，要发给对方打开。',
          'person_already_linked' => '已经标过了，要换人得先去掉。',
          'favor_limit' => '记得太多了，先删掉几件不用的。',
          'name_invalid' => '名字要在 1 到 20 个字之间，不能有特殊符号。',
          'password_incorrect' => '密码不对，什么都没有动。',
          'account_close_pending' => '这个账号申请了注销，还没到期。',
          'close_request_invalid' => '反悔的期限过了，或者已经处理过了。请重新登录看看。',
          'close_name_mismatch' => '登录名不对，什么都没有动。',
          'last_admin_protected' ||
          'last_owner_protected' => '服务器只剩你一个管理员了，先让另一个人当管理员。',
          'password_unchanged' => '新密码和现在的一样，换一个。',
          'password_rate_limited' => '输错太多次了，过 15 分钟再试。',
          'image_invalid' => '这张照片打不开，换一张。',
          'avatar_too_large' => '照片太大了，换一张小一点的。',
          _ =>
            status == 401
                ? '会话已失效，请重新登录。'
                : status == 403
                ? '当前账号没有执行此操作的权限。'
                : status == 503
                ? '服务器尚未就绪，请稍后重试。'
                : '服务器未完成请求，请稍后重试。',
        },
        status: status,
        requestId: sanitizedRequestId(requestId),
      );
}

/// 密码对，但这个账号正在等注销。到 [dueAt] 以前拿 [closing] 去撤销，
/// 就能接着用。
final class ClosePending extends ApiFailure {
  const ClosePending(this.closing, this.dueAt, {super.requestId})
    : super('account_close_pending', '这个账号申请了注销，还没到期。', status: 409);

  /// 哪一次申请。
  final String closing;
  final DateTime dueAt;

  static ClosePending? tryParse(Object? details, {String? requestId}) {
    if (details is! Map) return null;
    final closing = ApiFailure.sanitizedRequestId(details['close_request_id']);
    final due = details['due_at'];
    final at = due is String ? DateTime.tryParse(due) : null;
    return closing == null || at == null
        ? null
        : ClosePending(closing, at, requestId: requestId);
  }
}
