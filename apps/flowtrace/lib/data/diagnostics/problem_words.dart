import 'problem.dart';

/// Plain sentences for a problem. The page and the exported file share them.
extension ProblemWords on Problem {
  String get title => switch (kind) {
    ProblemKind.sync => '同步没有完成',
    ProblemKind.rejected => '有一处修改没被接受',
    ProblemKind.network => '连不上服务器',
    ProblemKind.import => '导入没有完成',
    ProblemKind.page => '页面出错',
    ProblemKind.program => '程序出错',
    ProblemKind.request => switch (step) {
      'health' || 'identity' => '账号操作没有完成',
      'books' => '账本操作没有完成',
      'attachments' => '图片没有处理好',
      'data_tools' => '导入或导出没有完成',
      _ => '有个操作没有完成',
    },
  };

  String get reason {
    if (row != null) return '文件第 $row 行${field == null ? '' : '的“$field”'}有问题';
    return switch (code) {
      'timeout' => '服务器太久没有回应',
      'unreachable' => '没有网络，或者服务器没有开',
      'certificate' => '服务器的安全证书有问题',
      'interrupted' => '传到一半断开了',
      'invalid_response' => '服务器的回复看不懂',
      'session_invalid' ||
      'session_revoked' ||
      'authentication_required' ||
      'refresh_reuse' => '登录过期了',
      'permission_changed' ||
      'scope_forbidden' ||
      'scope_revoked' ||
      'permission_denied' => '你在账本里的权限变了',
      'epoch_changed' ||
      'resync_required' ||
      'client_mismatch' ||
      'recovery_required' => '这台设备的资料要重新核对',
      _ when (status ?? 0) >= 500 => '服务器处理时出错',
      _ when type == 'FormatException' && kind == ProblemKind.sync =>
        '服务器的回复看不懂',
      _ when type != null => '流迹自己的问题',
      _ when status != null => '服务器没有接受',
      _ => '这一步没有做完',
    };
  }

  /// Null when there is nothing to do.
  String? get advice => resolved != null
      ? null
      : switch (kind) {
          ProblemKind.network => '连上以后会自动继续，记的账都在这台设备上。',
          ProblemKind.sync => switch (code) {
            'session_invalid' || 'session_revoked' => '重新登录就会接着同步。',
            'epoch_changed' ||
            'resync_required' ||
            'client_mismatch' => '到“同步”里按提示恢复。',
            _ => '会自动再试，记的账都在这台设备上。',
          },
          ProblemKind.rejected => '到“同步”里选留哪一份。',
          ProblemKind.import => '到“导入与导出”里接着处理，选好的都还在。',
          ProblemKind.page ||
          ProblemKind.program => '重新打开那一页试试。还会出现的话，把报告发给开发者。',
          ProblemKind.request => '可以再试一次。还不行的话，把报告发给开发者。',
        };

  String get where => stepLabels[step] ?? step;
}

const stepLabels = {
  'check': '检查能看哪些账本',
  'pull': '下载别的设备的改动',
  'prepare': '上传前准备图片',
  'push': '上传这台设备的改动',
  'finish': '上传以后再核对一遍',
  'health': '连接服务器',
  'identity': '登录或核对账号',
  'books': '账本',
  'sync': '同步',
  'attachments': '图片',
  'data_tools': '导入与导出',
  'dataTools': '导入与导出',
  'other': '其他请求',
  'upload': '上传文件',
  'parse': '读取文件',
  'render': '画出页面',
  'background': '后台执行',
  'unknown': '不清楚',
};

String activityWords(Map<String, Object?> value) {
  final step = stepLabels[value['category']] ?? '';
  final text = switch (value['event']) {
    'http_response' =>
      '请求（$step）${value['method'] ?? ''} ${value['status'] ?? '没有回应'}',
    'attachment_staged' => '图片存到这台设备',
    'attachment_ready' => '图片上传完成',
    'attachment_upload_failed' => '图片上传没有完成',
    'attachment_downloaded' => '图片下载完成',
    'scope_revoked' => '不再能看某个账本',
    'sync_completed' => '同步完成',
    'sync_failed' => '同步没有完成',
    'sync_conflict' => '有改动要核对',
    'sync_receipt' => '服务器收下一处修改',
    'page_opened' => '打开${pageLabels[value['page']] ?? '一页'}',
    'change_saved' => '保存了改动',
    _ => '其他',
  };
  return [
    text,
    if (value['code'] != null) '${value['code']}',
    if (value['duration_ms'] != null && value['count'] == null)
      '${value['duration_ms']} 毫秒',
    if (value['count'] != null) '共 ${value['count']} 次',
  ].join(' · ');
}
