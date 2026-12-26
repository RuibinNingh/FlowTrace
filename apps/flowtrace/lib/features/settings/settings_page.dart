import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../../app/app_controller.dart';
import '../../core/config/build_profile.dart';
import '../../core/money/money.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/preferences/preferences_controller.dart';
import '../../ui/ui.dart';
import '../../platform/web/update_bridge.dart';
import '../updates/update_prompt.dart';
import '../protection/protection_controller.dart';
import '../protection/protection_settings_page.dart';
import '../shared/money_format.dart';
import 'server_picker.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    required this.controller,
    this.preferences,
    this.protection,
    this.updates,
    super.key,
  });
  final AppController controller;
  final PreferencesController? preferences;
  final ProtectionController? protection;
  final UpdatePrompts? updates;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _checking = false;
  late final Future<String?> _version = kIsWeb
      ? shellVersion()
      : widget.updates?.client.current().then((value) => value.toString()) ??
            Future<String?>.value();

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      if (kIsWeb) {
        final message = await checkShellUpdate();
        if (mounted && message != null) showFtToast(context, message);
      } else {
        await widget.updates?.check(manual: true);
      }
    } catch (_) {
      if (mounted) showFtToast(context, '暂时无法检查更新，请检查网络后重试。');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.controller,
      if (widget.preferences != null) widget.preferences!,
      widget.controller.labs,
    ]),
    builder: (context, _) => _scaffold(context),
  );

  Widget _scaffold(BuildContext context) {
    final t = context.ft;
    final identity = widget.controller.identity;
    final has = widget.preferences != null;
    final columns = [
      if (has) ...[_displayCards(context), _featureCards(context)],
      [
        if (!has) ...[
          const FtSectionHeader('外观'),
          FtGroup(
            children: [
              FtChoiceItem<ThemeMode>(
                key: ValueKey(widget.controller.themeMode),
                title: '外观',
                value: widget.controller.themeMode,
                options: const [
                  (ThemeMode.system, '跟随系统'),
                  (ThemeMode.light, '浅色'),
                  (ThemeMode.dark, '深色'),
                ],
                onChanged: (mode) async {
                  try {
                    await widget.controller.setTheme(mode);
                  } catch (_) {
                    if (context.mounted) showFtToast(context, '外观设置未能保存。');
                  }
                },
              ),
            ],
          ),
        ],
        const FtSectionHeader('质感'),
        FtGroup(
          children: [
            FtSwitchItem(
              key: const Key('labs-glass'),
              title: '液态玻璃',
              subtitle: _glassNote(context),
              value: widget.controller.labs.glass,
              onChanged: (value) async {
                try {
                  await widget.controller.labs.setGlass(value);
                } catch (_) {
                  if (context.mounted) showFtToast(context, '没能保存，请再试一次。');
                }
              },
            ),
            if (widget.controller.labs.glass)
              FtSwitchItem(
                key: const Key('labs-steady'),
                title: '滑过时按钮不变形',
                subtitle: '水滴从按钮底下过去，字和加号保持原样',
                value: widget.controller.labs.steady,
                onChanged: (value) async {
                  try {
                    await widget.controller.labs.setSteady(value);
                  } catch (_) {
                    if (context.mounted) showFtToast(context, '没能保存，请再试一次。');
                  }
                },
              ),
          ],
        ),
        const FtSectionHeader('安全与账号'),
        FtGroup(
          children: [
            if (widget.protection?.supported == true)
              FtListItem(
                title: '应用保护',
                subtitle: '启动和切到后台时遮住界面，没记完的内容保留',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ProtectionSettingsPage(controller: widget.protection!),
                  ),
                ),
              ),
            if (identity != null) ...[
              FtListItem(
                title: identity.account?.username ?? '登录账号',
                subtitle: identity.online ? '账号、可访问的账本与登录设备' : '注册、登录和登录设备',
                onTap: () => Navigator.pushNamed(context, '/account'),
              ),
              FtListItem(
                title: '导入与导出',
                subtitle: '从钱迹导入、导出账单、查看导入记录',
                onTap: () => Navigator.pushNamed(context, '/data-tools'),
              ),
            ],
            FtListItem(
              title: '本机诊断',
              subtitle: '查看连接与同步记录，复制给开发者',
              onTap: () => Navigator.pushNamed(context, '/diagnostics'),
            ),
          ],
        ),
        const FtSectionHeader('服务器'),
        ServerPicker(controller: widget.controller, inSettings: true),
        if (kIsWeb || widget.updates != null) ...[
          const FtSectionHeader('关于流迹'),
          FtGroup(
            children: [
              FutureBuilder<String?>(
                future: _version,
                builder: (context, version) => FtListItem(
                  key: const Key('check-updates'),
                  title: _checking ? '正在检查更新…' : '检查更新',
                  subtitle: version.hasData ? '当前版本 ${version.data}' : null,
                  onTap: _checking ? null : _checkForUpdates,
                ),
              ),
            ],
          ),
        ],
      ],
    ];
    return FtTopPage(
      title: '设置',
      maxWidth: has ? FlowLayout.page : FlowLayout.readable,
      children: [
        if (localTestBuild)
          const FtBanner(
            message: '本机测试构建：可连接本机或局域网的 HTTP 测试服务；公网服务仍须使用 HTTPS。',
          ),
        if (has) ..._trouble(context),
        FtSplit(columns: columns),
        Padding(
          padding: const EdgeInsets.only(top: FlowSpace.x12),
          child: Text(
            '流迹 FlowTrace',
            textAlign: TextAlign.center,
            style: FlowText.captionSmall.copyWith(color: t.ink2),
          ),
        ),
      ],
    );
  }

  String _glassNote(BuildContext context) => switch (context.glass) {
    // Said plainly, so that nobody wonders why nothing bends.
    FtGlassMode.frost => '这台设备上改用磨砂效果',
    _ when kIsWeb => '导航、菜单透出背后的内容。觉得卡就关掉它',
    _ => '导航、菜单透出背后的内容。只对这台设备生效',
  };

  Future<void> _savePreferences(AppPreferences next) async {
    try {
      await widget.preferences!.update(next);
    } catch (_) {
      if (mounted) {
        showFtToast(context, widget.preferences?.error ?? '设置未能保存，仍使用上次的设置。');
      }
    }
  }

  Widget _switch(
    String key,
    String title,
    String subtitle,
    bool value,
    AppPreferences Function(bool) change,
  ) => FtSwitchItem(
    key: Key(key),
    title: title,
    subtitle: subtitle,
    value: value,
    onChanged:
        !widget.preferences!.ready ||
            widget.preferences!.saving ||
            widget.preferences!.needsRecovery
        ? null
        : (next) => _savePreferences(change(next)),
  );

  /// 设置读不出来或存不下时怎么办。
  List<Widget> _trouble(BuildContext context) {
    final controller = widget.preferences!;
    return [
      if (controller.error != null) ...[
        FtBanner(danger: true, message: controller.error!),
        FtPad(
          bottom: FlowSpace.x2,
          child: Wrap(
            spacing: FlowSpace.x2,
            children: [
              if (controller.needsRecovery)
                FtButton.quiet(
                  '恢复默认设置（保留原值备份）',
                  key: const Key('preferences-restore-defaults'),
                  onPressed: !controller.ready || controller.saving
                      ? null
                      : () async {
                          try {
                            await controller.restoreDefaults();
                          } catch (_) {
                            if (context.mounted) {
                              showFtToast(context, '没能恢复，原来的设置仍保留。');
                            }
                          }
                        },
                ),
              if (!controller.ready)
                FtButton.quiet(
                  '重新读取设置',
                  key: const Key('preferences-reload'),
                  onPressed: controller.saving
                      ? null
                      : () async {
                          try {
                            await controller.initialize();
                          } catch (_) {
                            if (context.mounted) {
                              showFtToast(context, '设置仍读取不了，原来的设置没有改动。');
                            }
                          }
                        },
                ),
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _displayCards(BuildContext context) {
    final controller = widget.preferences!;
    final value = controller.value;
    final enabled =
        controller.ready && !controller.saving && !controller.needsRecovery;
    final preview = BillPresentation.create(
      preferences: value,
      category: '晚餐',
      parentCategory: '餐饮',
      note: '和朋友一起吃饭',
    );
    final sample = Money('CNY', 2, BigInt.from(123456));
    return [
      const FtSectionHeader('外观与显示', caption: '只对这台设备生效'),
      FtGroup(
        children: [
          FtOptionItem<ThemeMode>(
            key: ValueKey('preferences-theme-${value.themeMode.name}'),
            title: '外观',
            value: value.themeMode,
            options: const [
              FtOption(ThemeMode.system, '跟随系统'),
              FtOption(ThemeMode.light, '浅色'),
              FtOption(ThemeMode.dark, '深色'),
            ],
            onChanged: !enabled
                ? null
                : (mode) => _savePreferences(value.copyWith(themeMode: mode)),
          ),
          FtChoiceItem<IncomeExpenseColors>(
            key: ValueKey(
              'preferences-colors-${value.incomeExpenseColors.name}',
            ),
            title: '收支颜色',
            value: value.incomeExpenseColors,
            options: const [
              (IncomeExpenseColors.expenseRed, '支出黑色 · 收入绿色'),
              (IncomeExpenseColors.incomeRed, '收入红色 · 支出绿色'),
            ],
            onChanged: !enabled
                ? null
                : (colors) => _savePreferences(
                    value.copyWith(incomeExpenseColors: colors),
                  ),
          ),
          FtOptionItem<bool>(
            key: ValueKey('preferences-week-${value.weekStartsMonday}'),
            title: '一周从',
            value: value.weekStartsMonday,
            options: const [FtOption(true, '周一'), FtOption(false, '周日')],
            onChanged: !enabled
                ? null
                : (monday) => _savePreferences(
                    value.copyWith(weekStartsMonday: monday),
                  ),
          ),
          _switch(
            'preferences-thousands',
            '金额千分位',
            '只改变显示，不改变金额',
            value.groupThousands,
            (next) => value.copyWith(groupThousands: next),
          ),
          _switch(
            'preferences-hide-amounts',
            '隐藏金额',
            '在汇总和账单列表里遮住金额',
            value.hideAmounts,
            (next) => value.copyWith(hideAmounts: next),
          ),
        ],
      ),
      const FtSectionHeader('账单显示'),
      FtPad(
        child: FtBillLine(
          key: const Key('preferences-bill-preview'),
          leading: value.showCategoryIcons
              ? FtGlyph.of('晚餐', size: FtGlyphSize.small)
              : null,
          title: preview.title,
          detail: preview.subtitle,
          amount: MoneyFormat.listed(value, sample, 'expense'),
          yuan: value.hideAmounts ? 0 : 1234.56,
          color: MoneyFormat.colorOverride(context, value, FtTone.expense),
        ),
      ),
      FtGroup(
        children: [
          _switch(
            'preferences-icons',
            '分类字标',
            '账单前显示分类的第一个字',
            value.showCategoryIcons,
            (next) => value.copyWith(showCategoryIcons: next),
          ),
          _switch(
            'preferences-full-category',
            '完整分类',
            '同时显示一级和二级分类',
            value.showFullCategory,
            (next) => value.copyWith(showFullCategory: next),
          ),
          _switch(
            'preferences-note-first',
            '备注优先',
            '有备注时把备注放在标题位置',
            value.preferNote,
            (next) => value.copyWith(preferNote: next),
          ),
        ],
      ),
      const FtSectionHeader('首页'),
      FtGroup(
        children: [
          _switch(
            'preferences-home-summary',
            '本期收支',
            '流水顶部显示花了多少和各个分类',
            value.showHomeSummary,
            (next) => value.copyWith(showHomeSummary: next),
          ),
          _switch(
            'preferences-home-budget',
            '预算',
            '流水里显示预算线和还能花多少',
            value.showHomeBudget,
            (next) => value.copyWith(showHomeBudget: next),
          ),
          _switch(
            'preferences-home-trend',
            '走势线',
            '流水顶部画出花销怎样一天天累加',
            value.showHomeTrend,
            (next) => value.copyWith(showHomeTrend: next),
          ),
        ],
      ),
    ];
  }

  List<Widget> _featureCards(BuildContext context) {
    final value = widget.preferences!.value;
    return [
      const FtSectionHeader('功能', caption: '关闭只隐藏入口，已有记录保留'),
      FtGroup(
        children: [
          _switch(
            'preferences-assets',
            '资金账户',
            '显示净资产和各账户余额',
            value.assetsEnabled,
            (next) => value.copyWith(assetsEnabled: next),
          ),
          _switch(
            'preferences-currencies',
            '多币种',
            '记账时可以选择其他币种',
            value.multiCurrencyEnabled,
            (next) => value.copyWith(multiCurrencyEnabled: next),
          ),
          _switch(
            'preferences-reimbursements',
            '报销',
            '显示报销相关入口',
            value.reimbursementsEnabled,
            (next) => value.copyWith(reimbursementsEnabled: next),
          ),
          _switch(
            'preferences-discount',
            '优惠',
            '记支出时可以填写优惠金额',
            value.discountEnabled,
            (next) => value.copyWith(discountEnabled: next),
          ),
          _switch(
            'preferences-bill-time',
            '账单时间',
            '记账时可以精确到几点几分',
            value.billTimeEnabled,
            (next) => value.copyWith(billTimeEnabled: next),
          ),
          _switch(
            'preferences-images',
            '账单图片',
            '记账时可以添加图片',
            value.billImagesEnabled,
            (next) => value.copyWith(billImagesEnabled: next),
          ),
          _switch(
            'preferences-flags',
            '不计入统计 / 预算',
            '记账时可以把某笔排除在统计或预算之外',
            value.billFlagsEnabled,
            (next) => value.copyWith(billFlagsEnabled: next),
          ),
          _switch(
            'preferences-tags',
            '标签',
            '记账时可以添加标签',
            value.tagsEnabled,
            (next) => value.copyWith(tagsEnabled: next),
          ),
          _switch(
            'preferences-quick-entry',
            '打开就记账',
            '启动或解锁后直接进入记一笔',
            value.quickEntry,
            (next) => value.copyWith(quickEntry: next),
          ),
        ],
      ),
      if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows)
        FtPad(
          top: FlowSpace.x4,
          child: Text(
            '这个平台用文件选择和本机密码保护，不提供 Android 桌面小部件、震动反馈或生物识别解锁。',
            style: FlowText.captionSmall.copyWith(color: context.ft.ink2),
          ),
        ),
    ];
  }
}
