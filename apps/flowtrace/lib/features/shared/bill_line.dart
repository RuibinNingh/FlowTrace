import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/bill_people.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/bill_search.dart';
import '../../ui/ui.dart';
import 'money_format.dart';

/// 一笔账在列表里的样子：流水、统计、资产、搜索都用它。
class BillLine extends StatelessWidget {
  const BillLine({
    required this.view,
    required this.bill,
    required this.preferences,
    required this.currency,
    this.fresh = false,
    this.dense = false,
    this.faint = false,
    this.place,
    this.people,
    this.words = const [],
    this.full = false,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    super.key,
  });

  /// 搜的词，在标题和小字里标出来。
  final List<String> words;

  /// 小字里再写上账户，后面跟着标签。
  final bool full;

  /// 正在选几笔时，这一笔选上了没有；不在选时为 null。
  final bool? selected;
  final VoidCallback? onLongPress;
  final LedgerView view;
  final LedgerEntity bill;
  final AppPreferences preferences;

  /// 账本的币种；别的币种会写明代码。
  final String currency;
  final bool fresh, dense;

  /// 不算进上面那个数，见 [FtBillLine.faint]。
  final bool faint;

  /// 看几本账时写在小字里的账本名，代替分类。
  final String? place;

  /// 给出时，小字里写上谁付的；和平时一样的不写。
  final BillPeople? people;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onMenu;

  /// 标题和小字各写什么。
  static BillPresentation present(
    LedgerView view,
    LedgerEntity bill,
    AppPreferences preferences, {
    List<String> words = const [],
  }) {
    final p = bill.payload, type = p['bill_type'];
    final category = p['category_id'] == null
        ? null
        : view.find('category', p['category_id'] as String);
    final parentId = category?.payload['parent_id'];
    return BillPresentation.create(
      preferences: preferences,
      searchWords: words,
      category: category?.name ?? _kind(view, bill, type),
      note: p['note'] as String? ?? '',
      parentCategory: parentId is String
          ? view.find('category', parentId)?.name
          : null,
    );
  }

  /// 谁付的那句小字：“阿宁付”“没写谁付”；我付而别人记的写“阿宁记”。
  /// 自己付自己记的不用写。
  static String? told(BillPeople people, LedgerEntity bill) {
    if (!people.on || !BillPeople.pays(bill)) return null;
    final who = people.of(bill), payer = who?.payer;
    final verb = bill.brief.billType == 'expense' ? '付' : '收';
    if (payer?.member == people.me) {
      final by = who!.recordedBy;
      return by == null || by == people.me
          ? null
          : '${people.user(by, bill.scopeId)}记';
    }
    final name = people.payerName(payer, bill.scopeId);
    return name != null
        ? '$name$verb'
        : people.shared(bill.scopeId)
        ? '没写谁$verb'
        : null;
  }

  static String _kind(LedgerView view, LedgerEntity bill, Object? type) {
    // The public copy leaves the user's own accounts out.
    final id = type == 'transfer' || type == 'credit_repayment'
        ? (bill.editablePayload ?? bill.payload)['to_account_id']
        : null;
    final to = id is String ? view.find('account', id)?.name : null;
    return switch (type) {
      'income' => '收入',
      'expense' => '未分类',
      'transfer' => to == null ? '转账' : '转到$to',
      'credit_repayment' => to == null ? '还款' : '还$to',
      'refund' => '退款',
      'reimbursement' => '报销',
      _ => '账务记录',
    };
  }

  /// 多大一笔，决定笔画粗细；转账、退款和隐藏金额时都是 0。
  static double yuanOf(LedgerEntity bill, AppPreferences preferences) {
    final type = bill.payload['bill_type'];
    if (preferences.hideAmounts || type != 'expense' && type != 'income') {
      return 0;
    }
    final money = Money.fromJson(bill.payload['money']);
    return money.minor.toDouble() /
        BigInt.from(10).pow(money.currencyScale).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final p = bill.payload, type = p['bill_type'];
    final category = p['category_id'] == null
        ? null
        : view.find('category', p['category_id'] as String);
    final shown = present(view, bill, preferences, words: words);
    final account = !full ? null : p['account_id'] ?? p['from_account_id'];
    final who = [
      place ?? shown.subtitle ?? '',
      if (people case final people?) ?told(people, bill),
    ].where((part) => part.isNotEmpty).join('，');
    final detail = [
      who,
      if (account is String) ?view.find('account', account)?.name,
    ].where((part) => part.isNotEmpty).join(' · ');
    final tone = MoneyFormat.tone(type);
    return FtBillLine(
      leading: selected != null
          ? Icon(
              selected!
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: selected! ? context.ft.accent : context.ft.ink3,
            )
          : !preferences.showCategoryIcons
          ? null
          : type == 'transfer'
          ? const FtGlyph(
              '',
              icon: Icons.swap_horiz_rounded,
              size: FtGlyphSize.small,
            )
          : FtGlyph.of(
              category?.name ?? _kind(view, bill, type),
              glyph: category?.payload['glyph'] as String?,
              tone: type == 'income' ? FtGlyphTone.income : FtGlyphTone.neutral,
              size: FtGlyphSize.small,
            ),
      title: shown.title,
      titleMarks: searchHighlights(shown.title, words),
      detail: detail.isEmpty ? null : detail,
      detailMarks: searchHighlights(detail, words),
      tags: [
        if (full)
          for (final id in p['tag_ids'] as List? ?? const [])
            ?view.find('tag', id as String)?.name,
      ],
      selected: selected ?? false,
      tag: bill.conflicted
          ? '有冲突'
          : type == 'refund' && shown.title != '退款'
          ? '退款'
          : type == 'reimbursement' && shown.title != '报销'
          ? '报销'
          : null,
      amount: MoneyFormat.listed(
        preferences,
        Money.fromJson(p['money']),
        type,
        bookCurrency: currency,
      ),
      yuan: yuanOf(bill, preferences),
      tone: tone == FtTone.neutral ? FtTone.muted : tone,
      color: MoneyFormat.colorOverride(context, preferences, tone),
      fresh: fresh,
      dense: dense,
      faint: faint,
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTapDown: onMenu == null
          ? null
          : (details) => onMenu!(details.globalPosition),
    );
  }
}

/// 新的在前；同一天里后记的在前。
int latestFirst(LedgerEntity a, LedgerEntity b) {
  final day = b.brief.day!.compareTo(a.brief.day!);
  return day != 0 ? day : b.id.compareTo(a.id);
}

/// 按天排的账单，跨月也能用：日期下面写“今天”或“11月”。[bills] 要先排好。
class BillDays extends StatelessWidget {
  const BillDays({
    required this.bills,
    required this.line,
    this.today,
    this.dense = false,
    super.key,
  });
  final List<LedgerEntity> bills;
  final Widget Function(LedgerEntity bill) line;
  final String? today;
  final bool dense;

  /// 每一天一块，放进很长的列表时用。
  static List<(String, List<LedgerEntity>)> group(List<LedgerEntity> bills) {
    final days = <(String, List<LedgerEntity>)>[];
    for (final bill in bills) {
      final day = bill.brief.day!;
      if (days.isEmpty || days.last.$1 != day) days.add((day, []));
      days.last.$2.add(bill);
    }
    return days;
  }

  static Widget block(
    String day,
    List<Widget> lines, {
    String? today,
    bool dense = false,
    bool divider = true,
  }) {
    final open = day == '9999-12-31';
    final date = businessDate(day);
    return FtDayBlock(
      day: open ? '未定' : '${date.day}',
      word: open
          ? null
          : day == today
          ? '今天'
          : today != null && day.substring(0, 4) != today.substring(0, 4)
          ? '${date.year % 100}年${date.month}月'
          : '${date.month}月',
      dense: dense,
      divider: divider,
      children: lines,
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = group(bills);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (day, list)) in days.indexed)
          block(
            day,
            [for (final bill in list) line(bill)],
            today: today,
            dense: dense,
            divider: i < days.length - 1,
          ),
      ],
    );
  }
}
