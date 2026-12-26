import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../ui/ui.dart';
import 'report_daily_chart.dart';

/// 按天看收支。独立的一页，自己盯着账本：失去权限或换了账号时立即收起数字。
class ReportChartPage extends StatefulWidget {
  const ReportChartPage({
    required this.app,
    required this.space,
    required this.lens,
    required this.query,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerLens lens;
  final ReportQuery query;
  @override
  State<ReportChartPage> createState() => _ReportChartPageState();
}

class _ReportChartPageState extends State<ReportChartPage> {
  late final _stream = LedgerReportingService(widget.app.repository)
      .watchReading(widget.space)
      .map(
        (reading) => LensReading(
          reading,
          widget.lens,
        ).reports([(query: widget.query, category: null)]).single,
      );

  Widget _page(Widget child) => FtTopPage(title: '收支趋势', children: [child]);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (widget.app.space?.id != widget.space.id ||
          widget.app.switchingSpace) {
        return _page(const FtEmpty(title: '已切换到其他账号', message: '请返回后重新打开。'));
      }
      return StreamBuilder<ReportResult>(
        stream: _stream,
        builder: (context, snapshot) {
          final report = snapshot.data;
          if (snapshot.hasError) {
            return _page(
              const FtEmpty(title: '趋势暂时读不出来', message: '请返回后再试一次。'),
            );
          }
          if (report == null) return _page(const SizedBox.shrink());
          if (!report.available) {
            return _page(
              const FtEmpty(title: '暂时算不出汇总', message: '同步完成或重新获得查看权限后再看。'),
            );
          }
          return _page(
            FtPad(
              top: 16,
              child: ReportDailyChart(
                report: report,
                query: widget.query,
                preferences: widget.app.preferences.value,
              ),
            ),
          );
        },
      );
    },
  );
}
