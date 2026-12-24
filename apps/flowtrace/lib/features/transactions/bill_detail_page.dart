import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/attachments/attachment_transfer.dart';
import '../../data/ledger/ledger_batch.dart';
import '../../data/local/local_repository.dart' show billUndoWindow;
import '../shared/bill_undo.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/note_text.dart';
import '../../ui/ui.dart';
import '../attachments/attachment_panel.dart';
import '../entry/entry_page.dart';
import '../search/search_page.dart';
import '../shared/money_format.dart';
import 'bill_batch_page.dart';

class BillDetailPage extends StatefulWidget {
  const BillDetailPage({
    required this.app,
    required this.space,
    required this.entityId,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String entityId;
  @override
  State<BillDetailPage> createState() => _BillDetailPageState();
}

class _BillDetailPageState extends State<BillDetailPage> {
  late final _stream = widget.app.ledger.watch(
    widget.space,
    query: const LedgerQuery(includeArchived: true),
  );
  bool _busy = false;
  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;

  static const _typeLabels = {
    'income': '收入',
    'expense': '支出',
    'transfer': '转账',
    'credit_repayment': '信用卡还款',
    'loan_borrow': '借入',
    'loan_lend': '借出',
    'loan_collect': '收回借款',
    'loan_repay': '归还借款',
    'balance_adjustment': '余额调整',
  };
  static const _sourceLabels = {
    'manual': '手动记账',
    'import': '导入',
    'recurring': '周期记账',
    'installment': '分期',
    'auto': '自动记账',
  };
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  Future<void> _action(BillBatchAction action) async {
    if (_busy || !_current) return;
    setState(() => _busy = true);
    try {
      final service = LedgerBatchService(widget.app.ledger);
      final preview = await service.preview(
        widget.space,
        ids: [widget.entityId],
        action: action,
      );
      if (!mounted || !_current) return;
      if (!preview.canConfirm) {
        showFtToast(context, '这笔账单现在不能这样操作，原记录没有变化。');
        return;
      }
      final copied = action == BillBatchAction.copy;
      final yes = await showFtConfirm(
        context,
        title: copied ? '复制这笔账单？' : '删除这笔账单？',
        message: copied
            ? '会在同一账本按原金额和日期新增一笔，账户余额会随之变化。'
            : '删除后，你的其他设备同步时也会删除这笔。',
        confirm: copied ? '复制账单' : '删除账单',
        danger: !copied,
      );
      if (!yes || !_current) return;
      final app = widget.app, space = widget.space;
      if (copied) {
        await service.confirm(space, preview);
        if (mounted && _current) showFtToast(context, '已复制一笔账单');
      } else {
        final ticket = await service.deleteWithUndo(space, preview);
        app.autoSync.wakeAfterUndo(billUndoWindow);
        if (!mounted || !_current) return;
        showBillUndo(
          context,
          app,
          space,
          '已删除一笔账单',
          (current) => service.undoDelete(space, ticket, isCurrent: current),
        );
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted && _current) {
        showFtToast(context, '这笔账单刚刚有变化，请重新打开后再试；没有做任何修改。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _date(Map<String, Object?> payload, String? bookTimezone) {
    final iso = payload['business_date'] as String?;
    var text = iso ?? '—';
    try {
      final day = businessDate(iso);
      text =
          '${day.year}年${day.month}月${day.day}日 周${_weekdays[day.weekday - 1]}';
    } on DomainError {
      // 保留原始文字。
    }
    final zone = payload['business_timezone'] as String?;
    final occurred = payload['occurred_at'] as String?;
    if (occurred != null && zone != null) {
      try {
        final wall = tz.TZDateTime.from(
          DateTime.parse(occurred),
          tz.getLocation(zone),
        );
        text +=
            ' ${wall.hour.toString().padLeft(2, '0')}:${wall.minute.toString().padLeft(2, '0')}';
      } catch (_) {
        // 时区数据不可用时只显示日期。
      }
    }
    if (zone != null && bookTimezone != null && zone != bookTimezone) {
      text += '（$zone）';
    }
    return text;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (!_current) {
        return const FtPage(
          title: '账单详情',
          children: [FtEmpty(title: '已切换到其他账号的数据', message: '请返回后重新打开这笔账单。')],
        );
      }
      return StreamBuilder<LedgerView>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const FtPage(
              title: '账单详情',
              children: [FtEmpty(title: '这笔账单没能打开', message: '请返回后再试一次。')],
            );
          }
          final view = snapshot.data;
          if (view == null) {
            return const FtPage(title: '账单详情', children: []);
          }
          final bill = view.find('bill', widget.entityId);
          if (bill == null || bill.deleted) {
            return const FtPage(
              title: '账单详情',
              children: [
                FtEmpty(title: '这笔账单已删除', message: '也可能是你暂时没有查看它的权限。'),
              ],
            );
          }
          return _detail(context, view, bill);
        },
      );
    },
  );

  Widget _detail(BuildContext context, LedgerView view, LedgerEntity bill) {
    final t = context.ft;
    final payload = bill.payload;
    final type = payload['bill_type'] as String?;
    final money = Money.fromJson(payload['money']);
    final category = payload['category_id'] == null
        ? null
        : view.find('category', payload['category_id'] as String);
    final preferences = widget.app.preferences.value;
    final presentation = BillPresentation.create(
      preferences: preferences,
      category: category?.name ?? _typeLabels[type] ?? '账单',
      note: payload['note'] as String? ?? '',
      parentCategory: category?.payload['parent_id'] is String
          ? view
                .find('category', category!.payload['parent_id'] as String)
                ?.name
          : null,
    );
    final book = view.find('book', bill.scopeId);
    final ids = (payload['attachment_ids'] as List).cast<String>();
    final tagIds = (payload['tag_ids'] as List).cast<String>();
    final flags = payload['flags'] as Map;
    final basic = _typeLabels.containsKey(type);
    final tone = MoneyFormat.tone(type);
    final note = normalizeNote(payload['note'] as String? ?? '').trim();
    String account(Object? id) =>
        id is String ? view.find('account', id)?.name ?? '你无法查看的账户' : '未关联账户';
    final target = payload['target_money'] == null
        ? null
        : Money.fromJson(payload['target_money']);
    final fee = payload['fee'] is Map ? payload['fee'] as Map : null;
    final fx = payload['transfer_fx'] is Map
        ? payload['transfer_fx'] as Map
        : null;
    final excluded = [
      if (flags['exclude_from_statistics'] == true) '收支统计',
      if (flags['exclude_from_budget'] == true) '预算',
    ];
    final twoAccounts =
        payload['from_account_id'] != null || payload['to_account_id'] != null;
    final rows = <(String, String)>[
      ('日期', _date(payload, book?.payload['timezone'] as String?)),
      if (category == null && basic && type != 'expense' && type != 'income')
        ('类型', _typeLabels[type]!),
      if (preferences.preferNote && note.isNotEmpty && category != null)
        ('分类', presentation.subtitle ?? category.name),
      if (twoAccounts) ...[
        ('转出账户', account(payload['from_account_id'])),
        ('转入账户', account(payload['to_account_id'])),
      ] else
        ('账户', account(payload['account_id'])),
      if (target != null)
        ('到账', '${target.currency} ${preferences.formatMoney(target)}'),
      if (target != null && fx != null)
        (
          '转账汇率',
          '${preferences.hideAmounts ? '••••' : fx['rate']} · ${fx['rate_date']} · ${fx['rate_source']}',
        )
      else if (target != null && target.currency != money.currency)
        ('转账汇率', '原记录没有保存汇率，两边金额按原样保留'),
      if (fee != null && fee['money'] != null)
        (
          '手续费',
          '${Money.fromJson(fee['money']).currency} ${preferences.formatMoney(Money.fromJson(fee['money']))}',
        ),
      if (payload['discount_minor'] != null)
        (
          '优惠',
          preferences.formatMoney(
            Money(
              money.currency,
              money.currencyScale,
              parseMinor(payload['discount_minor']),
            ),
          ),
        ),
      if (note.isEmpty) ('备注', '—'),
      ('统计', excluded.isEmpty ? '计入收支和预算' : '不计入${excluded.join('和')}'),
      ('来源', _sourceLabels[payload['source']] ?? '其他'),
    ];
    final editable = bill.canEdit && bill.editablePayload != null;
    final x = FlowSpace.page(context);
    return FtPage(
      title: '账单详情',
      bottom: editable || bill.editMode == 'metadata'
          ? SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(x, FlowSpace.x3, x, FlowSpace.x4),
                child: Row(
                  children: [
                    if (editable && basic)
                      Expanded(
                        child: FtButton.quiet(
                          '编辑',
                          key: const Key('bill-detail-edit'),
                          icon: Icons.edit_outlined,
                          expand: true,
                          onPressed: _busy
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute<bool>(
                                    builder: (_) => EntryPage(
                                      app: widget.app,
                                      space: widget.space,
                                      bookId: bill.scopeId,
                                      existing: bill,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    if (bill.editMode == 'metadata')
                      Expanded(
                        child: FtButton.quiet(
                          '修改备注和分类',
                          key: const Key('bill-detail-metadata'),
                          expand: true,
                          onPressed: _busy
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute<bool>(
                                    builder: (_) => BillBatchPage(
                                      app: widget.app,
                                      space: widget.space,
                                      ids: {bill.id},
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    if (editable) ...[
                      const SizedBox(width: FlowSpace.x2),
                      FtButton.text(
                        '复制',
                        key: const Key('bill-detail-copy'),
                        icon: Icons.copy_outlined,
                        onPressed: _busy
                            ? null
                            : () => _action(BillBatchAction.copy),
                      ),
                      FtButton.danger(
                        '删除',
                        key: const Key('bill-detail-delete'),
                        icon: Icons.delete_outline_rounded,
                        onPressed: _busy
                            ? null
                            : () => _action(BillBatchAction.delete),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : null,
      children: [
        FtHeroBlock(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (preferences.showCategoryIcons) ...[
                  category != null
                      ? FtGlyph.of(
                          category.name,
                          glyph: category.payload['glyph'] as String?,
                          size: FtGlyphSize.large,
                          tone: type == 'income'
                              ? FtGlyphTone.income
                              : FtGlyphTone.neutral,
                        )
                      : FtGlyph(
                          '',
                          icon: type == 'balance_adjustment'
                              ? Icons.balance_rounded
                              : Icons.swap_horiz_rounded,
                          size: FtGlyphSize.large,
                        ),
                  const SizedBox(width: FlowSpace.x4),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        presentation.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: FlowText.caption.copyWith(color: t.ink2),
                      ),
                      const SizedBox(height: FlowSpace.x1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              money.currency,
                              style: FlowText.section.copyWith(color: t.ink2),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              MoneyFormat.signed(preferences, money, type),
                              key: const Key('bill-detail-amount'),
                              maxLines: 1,
                              style:
                                  (FlowLayout.isWide(context)
                                          ? FlowText.heroWide
                                          : FlowText.hero)
                                      .copyWith(
                                        color:
                                            MoneyFormat.colorOverride(
                                              context,
                                              preferences,
                                              tone,
                                            ) ??
                                            tone.color(t),
                                        fontFeatures: FlowText.tabular,
                                      ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (bill.conflicted || bill.pending) ...[
              const SizedBox(height: FlowSpace.x3),
              Row(
                children: [
                  FtTag(
                    bill.conflicted ? '有冲突' : '等待同步',
                    tone: bill.conflicted
                        ? FtTagTone.danger
                        : FtTagTone.neutral,
                  ),
                  if (bill.conflicted) ...[
                    const SizedBox(width: FlowSpace.x2),
                    Expanded(
                      child: Text(
                        '这笔在另一台设备上也改过，请到“同步与备份”里选一个版本。',
                        style: FlowText.captionSmall.copyWith(color: t.ink2),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
        if (note.isNotEmpty)
          Padding(
            padding: ftPagePadding(context, bottom: FlowSpace.x4),
            child: SelectableText(
              note,
              key: const Key('bill-detail-note'),
              style: FlowText.body.copyWith(color: t.ink, height: 1.7),
            ),
          ),
        if (tagIds.isNotEmpty)
          Padding(
            padding: ftPagePadding(context, bottom: FlowSpace.x4),
            child: Wrap(
              spacing: FlowSpace.x2,
              runSpacing: FlowSpace.x2,
              children: [
                for (final id in tagIds)
                  FtTagChip(
                    view.find('tag', id)?.name ?? '原有标签',
                    key: ValueKey('bill-detail-tag-$id'),
                    color: view.find('tag', id)?.payload['color'] as String?,
                    onTap: view.find('tag', id) == null
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => SearchPage(
                                app: widget.app,
                                space: widget.space,
                                initialBookId: bill.scopeId,
                                initialWords: [
                                  '#${view.find('tag', id)!.name}',
                                ],
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ),
        FtGroup(
          children: [
            for (final (label, value) in rows) _DetailRow(label, value),
          ],
        ),
        if (bill.editMode == 'metadata')
          Padding(
            padding: ftPagePadding(context, top: FlowSpace.x3),
            child: Text(
              '这笔账单关联了你无法查看的账户，只能修改备注、分类、标签和统计标记。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          ),
        if (ids.isNotEmpty && view.epoch != null) ...[
          const FtSectionHeader('图片'),
          Padding(
            padding: ftPagePadding(context),
            child: FutureBuilder(
              future: widget.app.attachments(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    '图片暂时无法显示，已添加的图片不会丢失。',
                    style: FlowText.caption.copyWith(color: t.ink2),
                  );
                }
                final transfer = snapshot.data;
                if (transfer == null) {
                  return LinearProgressIndicator(
                    minHeight: 3,
                    color: t.accent,
                    backgroundColor: t.accentWash(),
                  );
                }
                return AttachmentPanel(
                  repository: transfer.repository,
                  space: widget.space,
                  epoch: view.epoch!,
                  scopeId: bill.scopeId,
                  attachmentIds: ids,
                  onChanged: (_) async {},
                  isCurrent: () => _current,
                  contextChanges: widget.app,
                  readOnly: true,
                  transfer: transfer,
                  lease: widget.app.identity == null
                      ? null
                      : () => AttachmentLease.capture(widget.app.identity!),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// 详情里的一行“名称 ……… 值”，下方 1px 细线。
class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label, style: FlowText.body.copyWith(color: t.ink2)),
          ),
          const SizedBox(width: FlowSpace.x3),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: FlowText.body.copyWith(color: t.ink),
            ),
          ),
        ],
      ),
    );
  }
}
