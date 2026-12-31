import 'package:flutter/material.dart';

import '../../ui/ui.dart';
import 'package:flutter/services.dart';

import '../../core/config/data_space.dart';
import '../../data/diagnostics/client_diagnostics.dart';

class ClientDiagnosticsPage extends StatefulWidget {
  const ClientDiagnosticsPage({
    super.key,
    required this.diagnostics,
    required this.space,
    required this.isCurrent,
  });
  final ClientDiagnostics diagnostics;
  final DataSpace space;
  final bool Function() isCurrent;
  @override
  State<ClientDiagnosticsPage> createState() => _ClientDiagnosticsPageState();
}

class _ClientDiagnosticsPageState extends State<ClientDiagnosticsPage> {
  List<Map<String, Object?>>? _records;
  String? _error;
  int _generation = 0;
  bool _copying = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ClientDiagnosticsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.space.id != widget.space.id ||
        oldWidget.diagnostics != widget.diagnostics) {
      _records = null;
      _error = null;
      _copying = false;
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final records = await widget.diagnostics.read(widget.space);
      if (!mounted || generation != _generation || !widget.isCurrent()) return;
      setState(() {
        _records = records;
        _error = null;
      });
    } catch (_) {
      if (mounted && generation == _generation && widget.isCurrent()) {
        setState(() {
          _error = '本机诊断暂时不可读，请重试。';
        });
      }
    }
  }

  Future<void> _copy() async {
    if (_copying || !widget.isCurrent()) return;
    final generation = _generation;
    setState(() => _copying = true);
    try {
      final text = await widget.diagnostics.exportJsonl(widget.space);
      if (!mounted || generation != _generation || !widget.isCurrent()) return;
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted && generation == _generation && widget.isCurrent()) {
        showFtToast(context, '已复制脱敏诊断');
      }
    } catch (_) {
      if (mounted && generation == _generation && widget.isCurrent()) {
        setState(() => _error = '诊断未复制，请重试。');
      }
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  static const _labels = {
    'http_response': '网络请求',
    'attachment_staged': '附件已保存到本机',
    'attachment_ready': '附件已上传',
    'attachment_upload_failed': '附件上传未完成',
    'attachment_downloaded': '附件已校验下载',
    'scope_revoked': '访问权限已取消',
    'sync_started': '同步开始',
    'sync_completed': '同步结束',
    'sync_failed': '同步未完成',
    'sync_conflict': '有改动需要核对',
    'sync_receipt': '同步结果已确认',
    'recovery_required': '本机资料待恢复核对',
  };

  String _time(Object? value) {
    final time = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return time == null ? '时间未知' : time.toString().substring(0, 19);
  }

  String _value(Object? value) => value?.toString() ?? 'unknown';

  Future<void> _showDetails(Map<String, Object?> record) async {
    if (!mounted || !widget.isCurrent()) return;
    await showFtSheet<void>(
      context,
      title: _labels[record['event']] ?? 'Other activity',
      builder: (context) => FtPad(
        bottom: FlowSpace.x4,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FtKeyValues([
              FtKeyValue('Time', _time(record['time_utc'])),
              if (record['phase'] != null)
                FtKeyValue('Phase', _value(record['phase'])),
              if (record['code'] != null)
                FtKeyValue(
                  'Error',
                  _value(record['code']),
                  tone: FtTone.danger,
                ),
              if (record['retryable'] != null)
                FtKeyValue(
                  'Retryable',
                  record['retryable'] == true ? 'Yes' : 'No',
                ),
            ]),
            const SizedBox(height: FlowSpace.x4),
            Text(
              'Related IDs',
              style: FlowText.label.copyWith(color: context.ft.ink2),
            ),
            const SizedBox(height: FlowSpace.x2),
            SelectableText(
              [
                if (record['case_id'] != null) 'case_id: ${record['case_id']}',
                if (record['attempt_id'] != null)
                  'attempt_id: ${record['attempt_id']}',
                if (record['operation_id'] != null)
                  'operation_id: ${record['operation_id']}',
                if (record['request_id'] != null)
                  'request_id: ${record['request_id']}',
                if (record['sequence'] != null)
                  'sequence: ${record['sequence']}',
              ].join('\\n'),
              style: FlowText.caption.copyWith(color: context.ft.ink2),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, List<Map<String, Object?>>> _groupRecords(
    List<Map<String, Object?>> records,
  ) {
    final groups = <String, List<Map<String, Object?>>>{};
    for (final record in records.reversed) {
      final key =
          record['attempt_id'] ?? record['operation_id'] ?? record['event'];
      groups.putIfAbsent(key?.toString() ?? 'other', () => []).add(record);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) {
      return const FtPage(
        title: '本机诊断',
        children: [FtEmpty(title: '账号已切换，请重新打开。')],
      );
    }
    final records = _records;
    return FtPage(
      title: '本机诊断',
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: _copying ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      bottom: FtActionBar(
        button: FtButton(
          '复制脱敏诊断',
          expand: true,
          busy: _copying,
          icon: Icons.copy_rounded,
          onPressed: records == null ? null : _copy,
        ),
      ),
      children: [
        const FtSectionHeader('最近的活动'),
        FtPad(
          bottom: FlowSpace.x3,
          child: Text(
            '只保留这台设备最近的 100 条记录，最多 32 KiB。复制的内容不含登录凭据、账单正文或图片。',
            style: FlowText.caption.copyWith(color: context.ft.ink2),
          ),
        ),
        if (_error != null)
          FtBanner(
            message: _error!,
            danger: true,
            action: '重试',
            onAction: _load,
          ),
        if (records == null && _error == null)
          const Center(child: CircularProgressIndicator()),
        if (records?.isEmpty == true) const FtEmpty(title: '暂无本机诊断记录'),
        if (records != null)
          for (final group in _groupRecords(records).entries) ...[
            if (group.value.length > 1)
              FtSectionHeader(
                group.key == 'other' ? '一组时间线' : '复盘组 ${group.value.length} 条',
              ),
            for (final record in group.value)
              FtLedgerRow(
                title: _labels[record['event']] ?? '其他活动',
                subtitle: [
                  _time(record['time_utc']),
                  if (record['phase'] != null) record['phase'],
                  if (record['code'] != null) record['code'],
                ].join(' · '),
                tag: record['retryable'] == true ? '可重试' : null,
                onTap: () => _showDetails(record),
                leading: FtGlyph(
                  '',
                  icon: switch (record['event']) {
                    'sync_failed' ||
                    'sync_conflict' ||
                    'attachment_upload_failed' => Icons.info_outline_rounded,
                    'http_response' => Icons.language_rounded,
                    _ => Icons.history_rounded,
                  },
                ),
              ),
          ],
      ],
    );
  }
}
