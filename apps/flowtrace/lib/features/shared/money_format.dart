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

  static const _names = {
    'CNY': '人民币',
    'JPY': '日元',
    'USD': '美元',
    'HKD': '港币',
    'EUR': '欧元',
    'GBP': '英镑',
    'TWD': '新台币',
    'KRW': '韩元',
    'MOP': '澳门元',
    'SGD': '新加坡元',
    'THB': '泰铢',
    'AUD': '澳元',
    'CAD': '加元',
    'NZD': '新西兰元',
    'CHF': '瑞士法郎',
    'MYR': '马来西亚林吉特',
    'VND': '越南盾',
  };

  /// 平时怎么叫这种钱；不常见的写代码。
  static String currencyName(String currency) => _names[currency] ?? currency;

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

  /// 流水里的金额：支出不带符号，收入和回款带“+”；其他币种写明代码。
  static String listed(
    AppPreferences preferences,
    Money money,
    Object? billType, {
    String? bookCurrency,
  }) {
    final text = signed(
      preferences,
      money,
      billType,
      bookCurrency: bookCurrency,
    );
    return billType == 'expense' && text.startsWith('−')
        ? text.substring(1)
        : text;
  }

  /// 不带小数的整数，每三位一个逗号。
  static String whole(BigInt value) =>
      value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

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
