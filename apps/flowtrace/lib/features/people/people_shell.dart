import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/network/api_failure.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/people/bill_people.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../../ui/ui.dart';

/// 出错时说什么。
String peopleFailure(Object error) => switch (error) {
  ApiFailure(offline: true) => '现在没有联网，连上以后再试。',
  ApiFailure(:final message) => message,
  _ => '没有完成，请再试一次。',
};

/// 做一件要联网的事：一次只做一件，出错时说明原因。
mixin PeopleDoing<T extends StatefulWidget> on State<T> {
  bool busy = false;

  /// 做成了返回 true。
  Future<bool> perform(Future<void> Function() work, {String? done}) async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      await work();
      if (mounted && done != null) showFtToast(context, done);
      return true;
    } catch (error) {
      if (mounted) showFtToast(context, peopleFailure(error));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/// 页面要看的东西放在一起：账本、谁付的，还有算合计用的那份。
typedef PeopleSeen = ({
  LedgerView view,
  BillPeople people,
  LedgerReading? reading,
});

/// 盯着账本和人，变了就重画；还没读出来时给一个空页。
class PeopleReader extends StatefulWidget {
  const PeopleReader({
    required this.app,
    required this.space,
    required this.title,
    required this.builder,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String title;
  final Widget Function(BuildContext context, PeopleSeen seen) builder;

  @override
  State<PeopleReader> createState() => _PeopleReaderState();
}

class _PeopleReaderState extends State<PeopleReader> {
  final _heard = <StreamSubscription<Object?>>[];
  LedgerView? _view;
  LedgerReading? _reading;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final app = widget.app;
    unawaited(app.people.load(widget.space));
    _heard
      ..add(
        app.ledger
            .watch(
              widget.space,
              query: const LedgerQuery(includeArchived: true),
            )
            .listen(
              (view) => setState(() {
                _view = view;
                _failed = false;
              }),
              onError: (Object _) => setState(() => _failed = true),
            ),
      )
      ..add(
        LedgerReportingService(app.repository)
            .watchReading(widget.space)
            .listen(
              (reading) => setState(() => _reading = reading),
              onError: (Object _) => setState(() => _reading = null),
            ),
      );
  }

  @override
  void dispose() {
    for (final one in _heard) {
      one.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.app.people,
      widget.app.preferences,
      widget.app.lens,
    ]),
    builder: (context, _) {
      final view = _view;
      if (view == null) {
        return FtTopPage(
          title: widget.title,
          children: [
            if (_failed) const FtEmpty(title: '暂时读不出来', message: '请返回后再试一次。'),
          ],
        );
      }
      return widget.builder(context, (
        view: view,
        people: widget.app.people.of(view, widget.space),
        reading: _reading,
      ));
    },
  );
}

/// [book] 那里现在是哪一天。
String todayIn(LedgerEntity book, DateTime now) => instantBusinessDate(
  now.toUtc().toIso8601String(),
  book.payload['timezone'] as String? ?? 'Asia/Shanghai',
);

String nextDay(String day) =>
    isoBusinessDate(businessDate(day).add(const Duration(days: 1)));

/// “12月14日”，不是今年的写上年份。
String dayWords(String day, String today) {
  final date = businessDate(day);
  final year = day.substring(0, 4) == today.substring(0, 4)
      ? ''
      : '${date.year}年';
  return '$year${date.month}月${date.day}日';
}

String momentWords(DateTime moment, String today) =>
    dayWords(isoBusinessDate(moment.toLocal()), today);

/// 一个人的头像：一起记的人有照片用照片，人物是空心的一笔。
Widget faceOf(
  AppController app,
  String? id, {
  bool person = false,
  double size = 28,
}) => id == null
    ? FtFace.blank(size: size)
    : person
    ? FtFace.person(id, size: size)
    : FtFace(id, photo: app.people.face(id), size: size);

/// 一段说明小字，和它所在的那一块对齐。
class PeopleSay extends StatelessWidget {
  const PeopleSay(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => FtPad(
    top: FlowSpace.x2,
    child: Text(
      text,
      style: FlowText.caption.copyWith(color: context.ft.ink2, height: 1.5),
    ),
  );
}
