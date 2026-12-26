import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_models.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/attribution/attribution.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';
import '../shared/money_format.dart';
import '../transactions/bill_detail_page.dart';
import 'people_shell.dart';

/// 一次变动怎么说：一句话，加一行细节。
final class NewsWords {
  const NewsWords({
    required this.people,
    required this.book,
    required this.persons,
    required this.preferences,
    required this.currency,
    required this.today,
  });
  final BillPeople people;
  final String book, currency, today;
  final Map<String, String> persons;
  final AppPreferences preferences;

  static const _things = {
    'category': '分类',
    'tag': '标签',
    'account': '账户',
    'budget': '预算',
    'book': '账本设置',
  };
  static const _types = {
    'income': '收入',
    'transfer': '转账',
    'credit_repayment': '还款',
    'refund': '退款',
    'reimbursement': '报销',
    'balance_adjustment': '调整余额',
  };

  String name(String? id) => people.user(id, book).replaceFirst('（已退出）', '');

  String _payer(Object? raw) {
    final payer = Payer.tryParse(raw);
    if (payer?.member case final id?) return name(id);
    if (payer?.person case final id?) {
      final known = people.payerName(payer, book);
      return known == null || known == '别人建的人物' ? persons[id] ?? '人物' : known;
    }
    return '没写';
  }

  static String _line(Object? note) =>
      (note as String? ?? '').split('\n').first.trim();

  String _bill(Map<String, Object?> data) {
    final note = _line(data['note']);
    return note.isNotEmpty
        ? note
        : data['category'] as String? ?? _types[data['type']] ?? '一笔账';
  }

  String title(BookNews one) {
    final who = one.by == null ? '' : name(one.by), data = one.data;
    final [thing, act] = one.kind.split('.');
    final does = data['ai'] == true ? '$who让 AI ' : who;
    switch (thing) {
      case 'bill':
        final what = data.isEmpty ? '一笔账' : '「${_bill(data)}」';
        if (act == 'changed' && _parts(data).firstOrNull == 'confirmed') {
          return '$does认了$what是自己付的';
        }
        return switch (act) {
          'added' => '$does记了$what',
          'changed' => '$does改了$what',
          'deleted' => '$does删了$what',
          'restored' => '$does找回了$what',
          'moved_in' => '$does从别的账本搬来$what',
          'moved_out' => '$does搬走了$what',
          _ => '$does动了$what',
        };
      case 'import':
        return act == 'undone'
            ? '$does撤销了导入的 ${data['count']} 笔账'
            : '$does导入了 ${data['count']} 笔账';
      case 'member':
        final subject = name(one.subject);
        return switch (act) {
          'joined' => '$subject来一起记了',
          'removed' => '$subject被请离开了',
          'closed' => '一位成员注销了账号',
          _ => '$subject退出了',
        };
      case 'request':
        final what = data['request'] == 'remove'
            ? '请${name(one.subject)}离开'
            : '再请一个人';
        return switch (act) {
          'opened' => '$who提出$what',
          'approved' => '$who同意了$what',
          'declined' => '$who没同意$what',
          _ => '$who收回了$what',
        };
    }
    final kind = _things[thing];
    if (kind == null) return '$does改了这本账';
    final called = _line(data['name']);
    final what = thing == 'book' || called.isEmpty ? kind : '$kind「$called」';
    return switch (act) {
      'added' => '$does加了$what',
      'deleted' => '$does删了$what',
      _ => '$does改了$what',
    };
  }

  static List<String> _parts(Map<String, Object?> data) => [
    for (final change in data['changes'] as List? ?? const [])
      (change as Map)['part'] as String,
  ];

  String _money(Object? raw) => MoneyFormat.plain(
    preferences,
    Money.fromJson((raw! as Map).cast<String, Object?>()),
  );

  String? _change(Map<Object?, Object?> change) {
    final from = change['from'], to = change['to'];
    switch (change['part']) {
      case 'money':
        return preferences.hideAmounts || from == null
            ? '改了金额'
            : '${_money(from)} 改成 ${_money(to)}';
      case 'date':
        return from == null
            ? '改了时间'
            : '${dayWords(from as String, today)}改到${dayWords(to! as String, today)}';
      case 'category':
        return '分类从${from ?? '没写'}改成${to ?? '没写'}';
      case 'note':
        return _line(from).isEmpty ? '补了备注' : '备注原来是“${_line(from)}”';
      case 'payer':
        return '付款人从${_payer(from)}改成${_payer(to)}';
      case 'confirmed':
        return null;
      case final Object? part:
        return switch (part) {
          'type' => '换了账单类型',
          'tags' => '改了标签',
          'images' => '改了图片',
          'flags' => '改了算不算进统计',
          'links' => '改了退款或报销',
          'account' => '改了账户',
          _ => null,
        };
    }
  }

  /// 几点，加上标题里没说的。
  String detail(BookNews one) {
    final data = one.data, at = one.at.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final parts = <String>['${two(at.hour)}:${two(at.minute)}'];
    if (one.kind.startsWith('bill.')) {
      if (data.isEmpty) {
        parts.add('账已经跟着人离开，不再留着内容');
      } else if (data['changes'] case final List<Object?> changes) {
        for (final change in changes) {
          if (_change(change! as Map) case final words?) parts.add(words);
        }
      } else {
        // 右边让给了“找回来”。
        if (one.canRestore) parts.add(amount(one)!);
        final day = data['date'] as String?;
        if (day != null && dayWords(day, today) != momentWords(one.at, today)) {
          parts.add('${dayWords(day, today)}的账');
        }
        final payer = Payer.tryParse(data['payer']);
        if (payer != null && payer.member != one.by) {
          parts.add(
            '${_payer(data['payer'])}${data['type'] == 'income' ? '收' : '付'}',
          );
        }
      }
    } else if (_line(data['was']).isNotEmpty) {
      parts.add('原来叫“${_line(data['was'])}”');
    } else if (data['date'] case final String day) {
      parts.add('${dayWords(day, today)}起的那份');
    }
    return parts.join('，');
  }

  /// 右边写多少钱；改账时细节里已经写了前后。
  String? amount(BookNews one) => one.data['money'] == null
      ? null
      : MoneyFormat.listed(
          preferences,
          Money.fromJson((one.data['money']! as Map).cast<String, Object?>()),
          one.data['type'],
          bookCurrency: currency,
        );
}

/// 「最近变动」：谁记了、改了、删了什么，自己误删的能找回来。
class NewsPage extends StatelessWidget {
  const NewsPage({
    required this.app,
    required this.space,
    required this.bookId,
    required this.clock,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String bookId;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => app.identity == null
      ? _News(page: this)
      : AccountGuard(
          app: app,
          title: '最近变动',
          builder: (_) => _News(page: this),
        );
}

class _News extends StatefulWidget {
  const _News({required this.page});
  final NewsPage page;
  @override
  State<_News> createState() => _NewsState();
}

class _NewsState extends State<_News> with PeopleDoing {
  AppController get _app => widget.page.app;
  String get _book => widget.page.bookId;
  final _items = <BookNews>[], _persons = <String, String>{};
  int? _next;
  bool _asked = false;
  String? _failed;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// 从头取一遍，或者接着往前取。
  Future<void> _load({bool more = false}) async {
    try {
      final page = await _app.people.source!.news(
        _book,
        before: more ? _next : null,
      );
      if (!mounted) return;
      setState(() {
        if (!more) _items.clear();
        _items.addAll(page.items);
        _persons.addAll(page.persons);
        _next = page.next;
        _failed = null;
        _asked = true;
      });
    } catch (error) {
      if (!mounted) return;
      if (more || _items.isNotEmpty) {
        showFtToast(context, peopleFailure(error));
      } else {
        setState(() {
          _failed = peopleFailure(error);
          _asked = true;
        });
      }
    }
  }

  Future<void> _restore(BookNews one) async {
    final done = await perform(
      () => _app.people.source!.restoreBill(_book, one.subject!),
      done: '找回来了，又算进这本账',
    );
    // Even a refusal can mean that somebody was faster.
    if (mounted) await _load();
    if (done) unawaited(_app.autoSync.syncNow());
  }

  void _open(LedgerEntity bill) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => BillDetailPage(
        app: _app,
        space: widget.page.space,
        entityId: bill.id,
      ),
    ),
  );

  Widget _row(BookNews one, NewsWords words, Map<String, LedgerEntity> live) {
    final bill = live[one.subject];
    final face = one.kind.startsWith('member.') ? one.subject : one.by;
    return FtListItem(
      key: ValueKey('news-${one.seq}'),
      leading: faceOf(_app, one.kind == 'member.closed' ? null : face),
      title: words.title(one),
      subtitle: words.detail(one),
      value: one.canRestore ? null : words.amount(one),
      trailing: one.canRestore
          ? FtTextAction(
              '找回来',
              key: ValueKey('news-restore-${one.seq}'),
              onPressed: busy ? null : () => _restore(one),
            )
          : null,
      chevron: false,
      onTap: bill == null ? null : () => _open(bill),
    );
  }

  @override
  Widget build(BuildContext context) => PeopleReader(
    app: _app,
    space: widget.page.space,
    title: '最近变动',
    builder: (context, seen) {
      final (:view, :people, reading: _) = seen;
      final book = view.books.where((one) => one.id == _book).firstOrNull;
      if (book == null || !_asked || _failed != null || _items.isEmpty) {
        return FtTopPage(
          title: '最近变动',
          onRefresh: _load,
          children: [
            if (book == null)
              const FtEmpty(title: '这本账已经不在这里了', message: '可能已经退出，或者被删掉了。')
            else if (_failed case final why?)
              FtEmpty(
                title: '暂时看不到',
                message: why,
                action: '再试一次',
                onAction: _load,
              )
            else if (_asked)
              const FtEmpty(title: '还没有变动', message: '有两个人一起记以后，谁动了什么会写在这里。'),
          ],
        );
      }
      final now = widget.page.clock();
      final today = todayIn(book, now);
      final yesterday = momentWords(
        now.subtract(const Duration(days: 1)),
        today,
      );
      final words = NewsWords(
        people: people,
        book: _book,
        persons: _persons,
        preferences: _app.preferences.value,
        currency: book.payload['currency'] as String? ?? 'CNY',
        today: today,
      );
      final live = {
        for (final bill in view.bills)
          if (bill.scopeId == _book) bill.id: bill,
      };
      final days = <String, List<BookNews>>{};
      for (final one in _items) {
        (days[momentWords(one.at, today)] ??= []).add(one);
      }
      final current = momentWords(now, today);
      return FtTopPage(
        title: '最近变动',
        listKey: const Key('news'),
        maxWidth: FlowLayout.isWide(context) ? 760 : FlowLayout.page,
        figure: FtTopFigure(
          lead: book.name,
          text: '谁动了什么都在这里，误删的能找回来',
          inline: false,
        ),
        onRefresh: _load,
        children: [
          for (final MapEntry(key: day, value: rows) in days.entries)
            FtBlock(
              day == current
                  ? '今天'
                  : day == yesterday
                  ? '昨天'
                  : day,
              children: [for (final one in rows) _row(one, words, live)],
            ),
          if (_next != null)
            FtPad(
              top: FlowSpace.x4,
              child: Center(
                child: FtButton.quiet(
                  '看更早的',
                  key: const Key('news-more'),
                  onPressed: busy
                      ? null
                      : () => perform(() => _load(more: true)),
                ),
              ),
            ),
          const SizedBox(height: FlowSpace.x6),
        ],
      );
    },
  );
}
