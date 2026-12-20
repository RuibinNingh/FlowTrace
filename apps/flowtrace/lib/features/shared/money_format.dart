import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/preferences/app_preferences.dart';
import '../../ui/ui.dart';

/// 把账务金额转成界面上的文字和语气。只做展示，不参与任何计算。
abstract final class MoneyFormat {
  static const _symbols = {
    'CNY': '¥',
    'JPY': '¥',
    'USD': r'$',
    'HKD': r'HK$',
    'EUR': '€',
    'GBP': '£',
    'TWD': r'NT$',
    'KRW': '₩',
  };

  /// 大数字前的货币符号；没有常用符号的币种直接显示代码。
  static String symbol(String currency) => _symbols[currency] ?? '$currency ';

  /// 账单的语气：支出、收入、退款 / 报销回款、转账（中性）。
  static FtTone tone(Object? billType) => switch (billType) {
    'income' => FtTone.income,
    'refund' || 'reimbursement' => FtTone.refund,
    'expense' => FtTone.expense,
    _ => FtTone.neutral,
  };

  /// 列表里的带符号金额，例如 “−48.00”“+200.00”；币种与账本不同时追加币种代码。
  static String signed(
    AppPreferences preferences,
    Money money,
    Object? billType, {
    String? bookCurrency,
  }) {
    final text = preferences.formatMoney(money);
    final hidden = preferences.hideAmounts;
    final sign = hidden
        ? ''
        : switch (billType) {
            'expense' => '−',
            'income' || 'refund' || 'reimbursement' => '+',
            _ => '',
          };
    final code = bookCurrency == null || bookCurrency == money.currency
        ? ''
        : ' ${money.currency}';
    return '$sign${text.replaceFirst('-', '−')}$code';
  }

  /// 用户可以把“收入”设成红色（`IncomeExpenseColors.incomeRed`）。
  /// 默认支出为墨色、收入为绿色。
  static Color? colorOverride(
    BuildContext context,
    AppPreferences preferences,
    FtTone tone,
  ) {
    if (preferences.incomeExpenseColors != IncomeExpenseColors.incomeRed) {
      return null;
    }
    final t = context.ft;
    return switch (tone) {
      FtTone.income => t.danger,
      FtTone.expense => t.income,
      _ => null,
    };
  }

  /// 不带符号的金额（合计、大数字）。
  static String plain(AppPreferences preferences, Money money) =>
      preferences.formatMoney(money).replaceFirst('-', '−');
}
