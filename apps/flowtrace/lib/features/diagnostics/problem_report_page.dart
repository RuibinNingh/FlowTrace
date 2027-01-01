import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../data/diagnostics/problem.dart';
import '../../data/diagnostics/problem_report.dart';
import '../../data/diagnostics/problem_words.dart';
import '../../data/diagnostics/report_saver.dart';
import '../../ui/ui.dart';

/// 出过什么问题，现在好了没有，和一个能发给开发者的文件。没登录也能打开。
class ProblemReportPage extends StatefulWidget {
  const ProblemReportPage({
    required this.app,
    required this.version,
    this.save = saveReport,
    super.key,
  });
  final AppController app;
  final Future<String?> Function() version;
  final Future<ReportSaved> Function(String name, Uint8List bytes) save;
  @override
  State<ProblemReportPage> createState() => _ProblemReportPageState();
}

class _ProblemReportPageState extends State<ProblemReportPage> {
  final _note = TextEditingController();
  List<Problem>? _problems;
  String? _space, _open, _message;
  bool _busy = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_changed);
    _space = widget.app.space?.id;
    _load();
  }

  @override
  void dispose() {
    widget.app.removeListener(_changed);
    _note.dispose();
    super.dispose();
  }

  /// Another account's problems must be gone before its own are read.
  void _changed() {
    if (!mounted || widget.app.space?.id == _space) return;
    setState(() {
      _space = widget.app.space?.id;
      _problems = null;
      _open = null;
      _message = null;
    });
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final space = widget.app.space;
    try {
      final found = await widget.app.diagnostics.problems(
        space?.verified == true ? space : null,
      );
      if (!mounted || generation != _generation) return;
      setState(() => _problems = found);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _problems = const [];
        _message = '出过的问题暂时读不出来，仍然可以导出试试。';
      });
    }
  }

  Future<ProblemReport?> _report() async {
    final space = _space;
    String? version;
    try {
      version = await widget.version();
    } catch (_) {
      // The rest of the report is still worth having.
    }
    final report = await widget.app.problemReport(
      version: version ?? '未知',
      note: _note.text,
    );
    return mounted && widget.app.space?.id == space ? report : null;
  }

  Future<void> _run(Future<String?> Function(ProblemReport) act) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final report = await _report();
      if (report == null) return;
      final said = await act(report);
      if (mounted && said != null) showFtToast(context, said);
    } catch (_) {
      if (mounted) setState(() => _message = '报告没有存下来。换个位置再试，或者用“复制”。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run(
    (report) async => switch (await widget.save(
      report.fileName,
      utf8.encode(report.build()),
    )) {
      ReportSaved.saved => '报告存好了',
      ReportSaved.downloading => '报告开始下载了',
      ReportSaved.cancelled => null,
    },
  );

  Future<void> _copy() => _run((report) async {
    await Clipboard.setData(ClipboardData(text: report.build()));
    return '整份报告复制好了';
  });

  static bool _pending(Problem p) =>
      p.resolved == null &&
      (p.kind == ProblemKind.sync || p.kind == ProblemKind.network);

  Widget _figure(List<Problem>? problems) {
    final last = widget.app.autoSync.lastSynced;
    final synced = last == null ? '' : '上次同步成功 ${_time(last)}';
    if (problems == null) {
      return const FtTopFigure(lead: '正在看', text: '最近 30 天出过的问题');
    }
    if (problems.isEmpty) {
      return FtTopFigure(
        lead: '没有出过问题',
        text: synced.isEmpty ? '最近 30 天都好好的' : synced,
      );
    }
    final pending = problems.where(_pending).length;
    return pending > 0
        ? FtTopFigure(
            lead: '还没恢复',
            value: '$pending',
            unit: '个',
            text: '记的账都在这台设备上',
          )
        : FtTopFigure(
            lead: '最近 30 天出过',
            value: '${problems.length}',
            unit: '个问题',
            text: synced.isEmpty ? '点开看是怎么回事' : synced,
          );
  }

  @override
  Widget build(BuildContext context) {
    final problems = _problems;
    return FtTopPage(
      title: '问题报告',
      maxWidth: FlowLayout.readable,
      onRefresh: _load,
      figure: _figure(problems),
      bottom: FtActionBar(
        button: FtButton(
          '导出报告',
          key: const Key('export-report'),
          expand: true,
          busy: _busy,
          onPressed: _export,
        ),
      ),
      children: [
        if (_message != null) FtBanner(message: _message!, danger: true),
        if (problems != null && problems.isNotEmpty)
          FtBlock(
            '出过的问题',
            children: [for (final p in problems) ..._problem(p)],
          ),
        FtBlock(
          '发给开发者',
          children: [
            FtPad(
              top: FlowSpace.x2,
              child: FtInputCell(
                label: '当时在做什么',
                hint: '可以不写，比如“记完一笔以后一直转圈”',
                fieldKey: const Key('report-note'),
                controller: _note,
                lines: 3,
                maxLength: ProblemReport.maxNote,
              ),
            ),
            FtDoing(
              children: [
                FtButton.quiet(
                  '复制整份报告',
                  key: const Key('copy-report'),
                  onPressed: _busy ? null : _copy,
                ),
              ],
            ),
          ],
        ),
        const FtFoot(
          '报告里是时间、步骤和出错的位置，还有你写的这句话。没有账单内容、金额、备注、图片和密码。出过的问题保留 30 天。',
        ),
      ],
    );
  }

  List<Widget> _problem(Problem problem) {
    final open = _open == problem.id;
    final advice = problem.advice;
    final resolved = problem.resolved;
    return [
      FtLine(
        key: ValueKey('problem-${problem.id}'),
        title: problem.title,
        note: [
          problem.reason,
          if (resolved != null) '已经恢复',
          if (_pending(problem)) '还没恢复',
        ].join(' · '),
        amount: _time(problem.last),
        expanded: open,
        onTap: () => setState(() => _open = open ? null : problem.id),
      ),
      FtMore(
        open: open,
        child: FtBoard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FtKeyValues([
                FtKeyValue('做到哪一步', problem.where),
                if (problem.page != null)
                  FtKeyValue('当时在', pageLabels[problem.page]!),
                if (problem.count > 1)
                  FtKeyValue(
                    '出过几次',
                    '${problem.count} 次，从 ${_time(problem.first)} 开始',
                  ),
                if (resolved != null) FtKeyValue('恢复时间', _time(resolved)),
              ]),
              FtPad(
                top: FlowSpace.x2,
                child: Text(
                  advice ?? '已经好了，不用处理。',
                  style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  static String _time(DateTime value) {
    final t = value.toLocal(), now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final clock = '${two(t.hour)}:${two(t.minute)}';
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(t.year, t.month, t.day)).inHours;
    return switch ((days / 24).round()) {
      0 => '今天 $clock',
      1 => '昨天 $clock',
      _ => '${t.month}月${t.day}日 $clock',
    };
  }
}
