import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_batch.dart';
import '../shared/bill_undo.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/assets/asset_config_store.dart';
import '../../data/ledger/ledger_validation.dart' show ordinaryFundAccountKinds;
import '../../data/attachments/attachment_transfer.dart';
import '../../data/sync/snapshot_protocol.dart' show canonicalSyncJson;
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/postings.dart';
import '../../domain/assets/asset_config.dart';
import '../../domain/search/note_text.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../assets/assets_page.dart';
import '../attachments/attachment_panel.dart';
import '../management/management_page.dart';
import '../shared/money_format.dart';
import '../../ui/ui.dart';
import 'entry_tags.dart';
import 'exact_calculator.dart';

class EntryPage extends StatefulWidget {
  const EntryPage({
    required this.app,
    required this.space,
    required this.bookId,
    this.existing,
    this.draft,
    this.initialBusinessDate,
    this.initialType = 'expense',
    this.initialAccountId,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String bookId;
  final LedgerEntity? existing;
  final LedgerDraft? draft;
  final String? initialBusinessDate;
  final String initialType;
  final String? initialAccountId;
  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> with WidgetsBindingObserver {
  late final Stream<LedgerView> _stream;
  late final TextEditingController _note,
      _fee,
      _discount,
      _target,
      _rate,
      _feeRate,
      _transferRate,
      _adjustmentTarget;
  late ExactCalculator _calculator;
  late String _type, _currency, _day;
  late String _feeCurrency;
  String? _category, _account, _from, _to, _feeAccount, _draftId, _parent;
  TimeOfDay? _time;
  Set<String> _tags = {};
  // Tags picked here that do not exist yet; they are written with the bill.
  final _createdTags = <String, NewTag>{};
  final _noteFocus = FocusNode();
  List<String> _attachments = [];
  bool _excludeStats = false,
      _excludeBudget = false,
      _busy = false,
      _dirty = false,
      _allowPop = false;
  String? _error;
  late String _entityId;
  String? _editingBaseRevision;
  late bool _isEditing;
  String? _entryTimezone;
  Map<String, Object?>? _originalTemporal;
  late final Map<String, Object?> _originalPayload;
  bool _dateTimeEdited = false, _attachmentBusy = false, _finished = false;
  bool _revealAmounts = false;
  // 只影响展示：“更多”是否展开、金额为 0 时晃动的次数。
  bool _moreOpen = false;
  int _shakes = 0;
  late bool _wasHidden;
  final _retainedFields = <String>{};
  AppPreferences get _preferences => widget.app.preferences.value;
  bool get _concealAmounts => _preferences.hideAmounts && !_revealAmounts;
  bool _showField(String key, bool enabled, bool populated) =>
      enabled || populated || _retainedFields.contains(key);

  void _privacyChanged() {
    final hidden = _preferences.hideAmounts;
    if (_wasHidden != hidden && mounted) {
      setState(() {
        _wasHidden = hidden;
        _revealAmounts = false;
      });
    }
  }

  Timer? _draftTimer;
  Future<void> _draftQueue = Future.value();
  int _editVersion = 0;
  LedgerView? _latest;
  List<String> _preferredCurrencies = const ['CNY'];
  bool get _current =>
      mounted &&
      !_finished &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  String get _timezone =>
      _entryTimezone ??
      _latest?.find('book', widget.bookId)?.payload['timezone'] as String? ??
      'Asia/Shanghai';
  bool get _showAssets =>
      (_preferences.assetsEnabled &&
          _latest?.find('book', widget.bookId)?.payload['show_assets'] ==
              true) ||
      _retainedFields.contains('assets') ||
      _account != null ||
      _from != null ||
      _to != null ||
      _feeAccount != null ||
      _twoAccounts ||
      _type == 'balance_adjustment';
  bool get _twoAccounts => twoAccountBillTypes.contains(_type);
  static const _supportedTypes = {
    'income',
    'expense',
    ...twoAccountBillTypes,
    'balance_adjustment',
  };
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

  @override
  void initState() {
    super.initState();
    _wasHidden = _preferences.hideAmounts;
    widget.app.preferences.addListener(_privacyChanged);
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _stream = widget.app.ledger
        .watch(widget.space, query: LedgerQuery(bookId: widget.bookId))
        .asyncMap((view) async {
          try {
            final snapshot = await AssetConfigStore(
              widget.app.repository,
            ).readSection(widget.space, AssetConfigSection.preferences);
            _preferredCurrencies =
                snapshot?.preferences?.enabledCodes ?? const ['CNY'];
          } on DomainError {
            // A new local-only or recovering space still retains its original
            // currency choices. Preferences never authorize or reinterpret money.
            _preferredCurrencies = const ['CNY'];
          }
          return view;
        });
    final payload =
        widget.draft?.payload ??
        widget.existing?.editablePayload ??
        widget.existing?.payload ??
        <String, Object?>{};
    final ui = widget.draft?.ui ?? <String, Object?>{};
    _originalPayload = ledgerCopy(
      ui['original_payload'] is Map<String, Object?>
          ? ledgerObject(ui['original_payload'])
          : payload,
    );
    _entryTimezone = payload['business_timezone'] as String?;
    if (payload['business_date'] is String &&
        payload['business_timezone'] is String) {
      _originalTemporal = {
        for (final key in ['business_date', 'business_timezone', 'occurred_at'])
          key: payload[key],
      };
    }
    _dateTimeEdited = ui['time_edited'] == true;
    _entityId =
        widget.existing?.id ??
        ui['entry_entity_id'] as String? ??
        const Uuid().v4();
    _isEditing = widget.existing != null || ui['editing_entity_id'] is String;
    _editingBaseRevision =
        ui['editing_base_revision'] as String? ?? widget.existing?.revision;
    final money = payload['money'] == null
        ? null
        : Money.fromJson(payload['money']);
    _currency = money?.currency ?? 'CNY';
    _calculator = ExactCalculator(
      currency: _currency,
      scale: currencyScales[_currency]!,
      initial: ui['expression'] as String? ?? money?.display() ?? '',
    );
    _type = payload['bill_type'] as String? ?? widget.initialType;
    _day =
        ui['day'] as String? ??
        payload['business_date'] as String? ??
        widget.initialBusinessDate ??
        '';
    _category = payload['category_id'] as String?;
    _account = payload['account_id'] as String?;
    _from = payload['from_account_id'] as String?;
    _to = payload['to_account_id'] as String?;
    if (widget.existing == null &&
        widget.draft == null &&
        widget.initialAccountId != null) {
      switch (_type) {
        case 'credit_repayment' || 'loan_lend' || 'loan_repay':
          _to = widget.initialAccountId;
        case 'transfer' || 'loan_borrow' || 'loan_collect':
          _from = widget.initialAccountId;
        default:
          _account = widget.initialAccountId;
      }
    }
    _tags = (payload['tag_ids'] as List? ?? []).cast<String>().toSet();
    if (ui['new_tags'] case final Map<String, Object?> created) {
      for (final MapEntry(:key, :value) in created.entries) {
        if (value case {
          'name': final String name,
          'color': final String color,
        } when _tags.contains(key)) {
          _createdTags[key] = (name: name, color: color);
        }
      }
    }
    _attachments = (payload['attachment_ids'] as List? ?? [])
        .cast<String>()
        .toList();
    final flags = payload['flags'] as Map? ?? {};
    _excludeStats = flags['exclude_from_statistics'] == true;
    _excludeBudget = flags['exclude_from_budget'] == true;
    final fee = payload['fee'] as Map?;
    _feeCurrency =
        ui['fee_currency'] as String? ??
        (fee == null ? _currency : Money.fromJson(fee['money']).currency);
    _feeAccount = fee?['account_id'] as String?;
    _note = TextEditingController(text: payload['note'] as String? ?? '');
    _fee = TextEditingController(
      text:
          ui['fee'] as String? ??
          (fee == null ? '' : Money.fromJson(fee['money']).display()),
    );
    _discount = TextEditingController(
      text:
          ui['discount'] as String? ??
          (payload['discount_minor'] == null
              ? ''
              : Money(
                  _currency,
                  currencyScales[_currency]!,
                  parseMinor(payload['discount_minor']),
                ).display()),
    );
    _target = TextEditingController(
      text:
          ui['target'] as String? ??
          (payload['target_money'] == null
              ? ''
              : Money.fromJson(payload['target_money']).display()),
    );
    _rate = TextEditingController(
      text:
          ui['rate'] as String? ??
          (payload['reporting'] as Map?)?['rate'] as String? ??
          '',
    );
    _feeRate = TextEditingController(
      text:
          ui['fee_rate'] as String? ??
          (fee?['reporting'] as Map?)?['rate'] as String? ??
          '',
    );
    _transferRate = TextEditingController(
      text:
          ui['transfer_rate'] as String? ??
          (payload['transfer_fx'] as Map?)?['rate'] as String? ??
          '',
    );
    _adjustmentTarget = TextEditingController(
      text:
          ui['adjustment_target'] as String? ??
          (payload['target_balance_minor'] == null
              ? ''
              : Money(
                  _currency,
                  currencyScales[_currency]!,
                  parseMinor(payload['target_balance_minor']),
                ).display()),
    );
    _draftId = widget.draft?.id;
    final time = (ui['time'] as String?)?.split(':');
    if (time != null && time.length == 2) {
      _time = TimeOfDay(hour: int.parse(time[0]), minute: int.parse(time[1]));
    } else if (payload['occurred_at'] is String) {
      final zone = payload['business_timezone'] as String;
      instantBusinessDate(payload['occurred_at'] as String, zone);
      final wall = tz.TZDateTime.from(
        DateTime.parse(payload['occurred_at'] as String),
        tz.getLocation(zone),
      );
      _time = TimeOfDay(hour: wall.hour, minute: wall.minute);
    }
    _retainedFields.addAll({
      if (_time != null) 'time',
      if (_discount.text.isNotEmpty) 'discount',
      if (_tags.isNotEmpty) 'tags',
      if (_attachments.isNotEmpty) 'images',
      if (_excludeStats || _excludeBudget) 'flags',
      if (_account != null ||
          _from != null ||
          _to != null ||
          _feeAccount != null)
        'assets',
      if (money != null) 'currency',
    });
    for (final field in [
      _note,
      _fee,
      _discount,
      _target,
      _rate,
      _feeRate,
      _transferRate,
      _adjustmentTarget,
    ]) {
      field.addListener(_changed);
    }
  }

  void _changed() {
    _dirty = true;
    ++_editVersion;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), _autoSave);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.app.registerUpdateParticipant(
      this,
      route: ModalRoute.of(context),
      prepare: _prepareUpdate,
    );
  }

  Future<bool> _prepareUpdate() async {
    _draftTimer?.cancel();
    if (_busy || _attachmentBusy || !_current) return false;
    await _draftQueue;
    if (_dirty) {
      if (_latest == null) return false;
      await _saveDraft();
    }
    return _current && !_dirty && !_busy && !_attachmentBusy;
  }

  void _autoSave() {
    if (!_dirty || _busy || !_current || _latest == null) return;
    unawaited(
      _saveDraft().catchError((Object _) {
        if (mounted && _current) {
          setState(() => _error = '草稿没能自动保存，输入还在，请稍后再试。');
        }
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted && _revealAmounts) {
      setState(() => _revealAmounts = false);
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _draftTimer?.cancel();
      _autoSave();
    }
  }

  @override
  void dispose() {
    widget.app.preferences.removeListener(_privacyChanged);
    widget.app.unregisterUpdateParticipant(this);
    _draftTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    WidgetsBinding.instance.removeObserver(this);
    _noteFocus.dispose();
    for (final field in [
      _note,
      _fee,
      _discount,
      _target,
      _rate,
      _feeRate,
      _transferRate,
      _adjustmentTarget,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> _payload({required bool validate}) {
    Money amount;
    try {
      amount = _type == 'balance_adjustment'
          ? (_originalPayload['money'] == null
                ? Money(_currency, currencyScales[_currency]!, BigInt.one)
                : Money.fromJson(_originalPayload['money']))
          : _calculator.evaluate(positive: validate);
    } on DomainError {
      if (validate) rethrow;
      amount = Money(_currency, currencyScales[_currency]!, BigInt.one);
    }
    final book = _latest?.find('book', widget.bookId);
    if (validate && (book == null || !_latest!.writable)) {
      throw const DomainError('ledger.read_only');
    }
    final reportCurrency = book?.payload['currency'] as String? ?? _currency;
    Map<String, Object?>? reporting(
      Money value, {
      Map? previous,
      bool fee = false,
    }) {
      final original = fee ? previous : _originalPayload['reporting'] as Map?;
      if (value.currency == reportCurrency && original == null) return null;
      if (!validate && _rate.text.trim().isEmpty) return null;
      final rate = fee
          ? (_feeRate.text.trim().isNotEmpty
                ? _feeRate.text.trim()
                : (value.currency == _currency ? _rate.text.trim() : ''))
          : _rate.text.trim();
      final converted = convertMoney(
        value,
        rate,
        reportCurrency,
        currencyScales[reportCurrency]!,
      );
      final keepSource = original?['rate'] == rate;
      return {
        'rate': rate,
        'rate_date': keepSource ? original!['rate_date'] : _day,
        'rate_source': keepSource ? original!['rate_source'] : 'manual',
        'report_currency': reportCurrency,
        'report_scale': converted.currencyScale,
        'report_amount_minor': converted.minor.toString(),
      };
    }

    final result = <String, Object?>{
      'bill_type': _type,
      'money': amount.toJson(),
      'book_id': widget.bookId,
      'business_date': _day,
      'business_timezone': _timezone,
      'occurred_at': null,
      'category_id': _twoAccounts || _type == 'balance_adjustment'
          ? null
          : _category,
      'tag_ids': _tags.toList(),
      'attachment_ids': _attachments,
      'source':
          widget.draft?.payload['source'] ??
          widget.existing?.payload['source'] ??
          'manual',
      'flags': {
        'exclude_from_statistics': _excludeStats,
        'exclude_from_budget': _excludeBudget,
      },
      'note': normalizeNote(_note.text),
      'reporting': validate ? reporting(amount) : null,
    };
    if (!_dateTimeEdited && _originalTemporal != null) {
      result.addAll(_originalTemporal!);
    } else if (_time != null) {
      final wall =
          '${_day}T${_time!.hour.toString().padLeft(2, '0')}:${_time!.minute.toString().padLeft(2, '0')}:00';
      final resolved = resolveLocalTime(wall, _timezone);
      // DST gap resolution can move the business date; store the resolved pair.
      result['occurred_at'] = resolved.toUtc().toIso8601String();
      result['business_date'] = isoBusinessDate(resolved);
    }
    if (!validate) {
      result['account_id'] = _account;
      result['from_account_id'] = _from;
      result['to_account_id'] = _to;
      for (final field in [
        'reporting',
        'transfer_fx',
        'target_money',
        'target_balance_minor',
      ]) {
        if (_originalPayload.containsKey(field)) {
          result[field] = _originalPayload[field];
        }
      }
      if (_fee.text.isNotEmpty) {
        result['fee'] = {
          'account_id': _feeAccount,
          'money': Money(
            _feeCurrency,
            currencyScales[_feeCurrency]!,
            BigInt.one,
          ).toJson(),
        };
      }
      return result;
    }
    if (_twoAccounts) {
      if (validate && (_from == null || _to == null || _from == _to)) {
        throw const DomainError('bill.two_accounts_required');
      }
      result['from_account_id'] = _from;
      result['to_account_id'] = _to;
      final targetAccount = _to == null ? null : _latest?.find('account', _to!);
      final targetMoney = targetAccount == null
          ? amount
          : Money.fromJson(targetAccount.payload['opening']);
      if (targetMoney.currency != amount.currency) {
        final target = parseDisplay(
          _target.text.trim(),
          targetMoney.currency,
          targetMoney.currencyScale,
        );
        result['target_money'] = target.toJson();
        final original = _originalPayload['transfer_fx'] as Map?;
        if (_transferRate.text.trim().isNotEmpty) {
          final keepSource = original?['rate'] == _transferRate.text.trim();
          result['transfer_fx'] = {
            'rate': _transferRate.text.trim(),
            'rate_date': keepSource ? original!['rate_date'] : _day,
            'rate_source': keepSource ? original!['rate_source'] : 'manual',
          };
        } else if (!_isEditing ||
            original != null ||
            _originalPayload['from_account_id'] != _from ||
            _originalPayload['to_account_id'] != _to ||
            canonicalSyncJson(_originalPayload['money']) !=
                canonicalSyncJson(amount.toJson()) ||
            canonicalSyncJson(_originalPayload['target_money']) !=
                canonicalSyncJson(target.toJson())) {
          throw const DomainError('fx.transfer_rate_required');
        }
      }
      if (_fee.text.trim().isNotEmpty) {
        final fee = parseDisplay(
          _fee.text.trim(),
          _feeCurrency,
          currencyScales[_feeCurrency]!,
        );
        if (fee.minor < BigInt.zero) {
          throw const DomainError('money.must_be_positive');
        }
        if (fee.minor > BigInt.zero) {
          final originalFee = _originalPayload['fee'] as Map?;
          result['fee'] = {
            'money': fee.toJson(),
            'account_id': _feeAccount ?? _from,
            'category_id': originalFee?['category_id'],
            'flags':
                originalFee?['flags'] ??
                {
                  'exclude_from_statistics': _excludeStats,
                  'exclude_from_budget': _excludeBudget,
                },
            'reporting': reporting(
              fee,
              previous: originalFee?['reporting'] as Map?,
              fee: true,
            ),
          };
        }
      }
    } else {
      result['account_id'] = _account;
      if (_type == 'balance_adjustment') {
        if (_account == null) {
          throw const DomainError('adjustment.target_required');
        }
        result['target_balance_minor'] = parseDisplay(
          _adjustmentTarget.text.trim(),
          _currency,
          currencyScales[_currency]!,
        ).minor.toString();
      }
      if (_type == 'expense' && _discount.text.trim().isNotEmpty) {
        final discount = parseDisplay(
          _discount.text.trim(),
          _currency,
          currencyScales[_currency]!,
        );
        if (discount.minor < BigInt.zero) {
          throw const DomainError('money.must_be_positive');
        }
        result['discount_minor'] = discount.minor.toString();
        result['gross_amount_minor'] = checkedMinor(
          amount.minor + discount.minor,
        ).toString();
      }
    }
    if (validate && _note.text.length > 2000) {
      throw const DomainError('bill.note_too_long');
    }
    return result;
  }

  Future<void> _saveDraft({List<String>? attachments}) {
    final next = _draftQueue.then((_) => _persistDraft(attachments));
    _draftQueue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _persistDraft(List<String>? attachments) async {
    if (!_current) throw const DomainError('identity_changed');
    final previous = _attachments;
    if (attachments != null) _attachments = List.of(attachments);
    final version = _editVersion;
    try {
      _draftId = await widget.app.ledger.saveDraft(
        widget.space,
        bookId: widget.bookId,
        draftId: _draftId,
        payload: _payload(validate: false),
        ui: {
          'expression': _calculator.expression,
          'fee': _fee.text,
          'fee_currency': _feeCurrency,
          'fee_rate': _feeRate.text,
          'discount': _discount.text,
          'target': _target.text,
          'rate': _rate.text,
          'day': _day,
          'time_edited': _dateTimeEdited,
          'transfer_rate': _transferRate.text,
          'adjustment_target': _adjustmentTarget.text,
          if (_isEditing) 'original_payload': _originalPayload,
          if (_time != null) 'time': '${_time!.hour}:${_time!.minute}',
          if (_isEditing) 'editing_entity_id': _entityId,
          if (_editingBaseRevision != null)
            'editing_base_revision': _editingBaseRevision,
          'entry_entity_id': _entityId,
          if (_createdTags.isNotEmpty)
            'new_tags': {
              for (final MapEntry(:key, :value) in _createdTags.entries)
                key: {'name': value.name, 'color': value.color},
            },
        },
      );
      if (!_current) throw const DomainError('identity_changed');
      _dirty = _editVersion != version;
    } catch (_) {
      _attachments = previous;
      rethrow;
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    try {
      if (_dirty && _current) await _saveDraft();
      if (mounted) {
        _finished = true;
        setState(() => _allowPop = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = '草稿没能保存，输入还在，请再试一次。');
    }
  }

  Future<void> _save(bool again) async {
    if (_busy || _attachmentBusy || !_current) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // A failed formal write always has a complete, recoverable draft.
      await _saveDraft();
      final payload = _payload(validate: true);
      if (_type == 'balance_adjustment' &&
          (!_isEditing ||
              _originalPayload['account_id'] != payload['account_id'] ||
              _originalPayload['target_balance_minor'] !=
                  payload['target_balance_minor'])) {
        payload['money'] = (await widget.app.ledger.adjustmentAmount(
          widget.space,
          accountId: payload['account_id'] as String,
          targetBalanceMinor: payload['target_balance_minor'] as String,
          existingBillId: _isEditing ? _entityId : null,
        )).toJson();
        if (!_current) throw const DomainError('identity_changed');
        if (payload['reporting'] is Map<String, Object?>) {
          final frozen = ledgerObject(payload['reporting']);
          final converted = convertMoney(
            Money.fromJson(payload['money']),
            frozen['rate'] as String,
            frozen['report_currency'] as String,
            frozen['report_scale'] as int,
          );
          payload['reporting'] = {
            ...frozen,
            'report_amount_minor': converted.minor.toString(),
          };
        }
      }
      if (_isEditing && _editingBaseRevision == null) {
        throw const DomainError('draft.missing_revision');
      }
      final savedId = _entityId, space = widget.space, app = widget.app;
      // New and restored tags belong to the same local write as the bill.
      final (tagWrites, tagIds) = await _tagWrites();
      if (!_current) throw const DomainError('identity_changed');
      payload['tag_ids'] = tagIds;
      final operation = (await app.ledger.saveBatch(space, [
        ...tagWrites,
        LedgerWrite(
          entityType: 'bill',
          scopeId: widget.bookId,
          entityId: _entityId,
          baseRevision: _editingBaseRevision,
          payload: payload,
        ),
      ])).last;
      final savedDraft = _draftId;
      if (savedDraft != null) {
        await widget.app.ledger.deleteDraft(widget.space, savedDraft);
      }
      if (!mounted || !_current) return;
      _dirty = false;
      if (!_isEditing) {
        showBillUndo(
          context,
          app,
          space,
          again ? '已记一笔，接着记下一笔' : '已记一笔',
          (current) => LedgerBatchService(
            app.ledger,
          ).undoCreation(space, savedId, operation, isCurrent: current),
        );
      } else {
        showFtToast(context, '修改已保存');
      }
      if (again && !_isEditing) {
        setState(() {
          _entityId = const Uuid().v4();
          _draftId = null;
          _calculator.expression = '';
          _note.clear();
          _fee.clear();
          _discount.clear();
          _attachments = [];
          _tags = tagIds.toSet();
          _createdTags.clear();
          _dirty = false;
        });
      } else {
        _finished = true;
        setState(() => _allowPop = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context, true);
        });
      }
    } on DomainError catch (e) {
      if (mounted && _current) {
        setState(
          () => _error = switch (e.code) {
            'money.must_be_positive' => '金额必须大于零。',
            'bill.two_accounts_required' => '请选择两个不同的账户。',
            'fx.rate_invalid' || 'fx.rate_required' => '请填写这笔折算到账本币种的汇率。',
            'fx.transfer_rate_required' => '请填写本次转出到转入币种的冻结汇率。',
            'fx.amount_mismatch' => '到账金额和汇率对不上，请核对后再保存。',
            'adjustment.no_change' => '目标余额和当前余额一样，不用调整。',
            'calculator.incomplete' => '算式还没写完，请补全金额。',
            _ => '没能记下这笔：请检查金额、分类和账户，输入已存为草稿。',
          },
        );
      }
    } catch (_) {
      if (mounted && _current) setState(() => _error = '这笔没能记下，输入还在，请再试一次。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- 标签 ----------

  /// What has to be written before the bill, and the bill's final tag ids. A
  /// tag of the same name that arrived meanwhile is used instead of a second.
  Future<(List<LedgerWrite>, List<String>)> _tagWrites() async {
    if (_tags.isEmpty) return (const <LedgerWrite>[], const <String>[]);
    final view = await widget.app.ledger.read(widget.space);
    final writes = <LedgerWrite>[], ids = <String>{};
    for (final id in _tags) {
      final created = _createdTags[id];
      final tag =
          view.find('tag', id) ??
          (created == null
              ? null
              : tagNamed(view, widget.bookId, created.name));
      if (tag == null) {
        ids.add(id);
        if (created == null) continue;
        writes.add(
          LedgerWrite(
            entityType: 'tag',
            scopeId: widget.bookId,
            entityId: id,
            payload: {
              'name': created.name,
              'color': created.color,
              'kind': 'tag',
              'group_id': null,
              'archived': false,
              'sort_order': entryTags(view, widget.bookId).length,
            },
          ),
        );
        continue;
      }
      ids.add(tag.id);
      final kept = (_originalPayload['tag_ids'] as List? ?? const []).contains(
        tag.id,
      );
      if (!tag.effectiveArchived || kept) continue;
      final group = tag.payload['group_id'];
      writes.add(
        LedgerWrite(
          entityType: 'tag',
          scopeId: widget.bookId,
          entityId: tag.id,
          baseRevision: tag.revision,
          payload: {
            ...tag.payload,
            'archived': false,
            // Leaving an archived group is what makes the tag usable again.
            'group_id':
                group is String &&
                    view.find('tag', group)?.effectiveArchived == true
                ? null
                : group,
          },
        ),
      );
    }
    return (writes, ids.toList());
  }

  void _useTag(String id, HashWord? hash) {
    if (_busy) return;
    setState(() {
      if (!_tags.remove(id)) {
        _tags.add(id);
      } else {
        _createdTags.remove(id);
      }
      _changed();
    });
    if (hash != null) _dropHash(hash);
  }

  void _createTag(String name, HashWord? hash) {
    if (_busy || _latest == null) return;
    final trimmed = name.trim();
    final existing = tagNamed(_latest!, widget.bookId, trimmed);
    if (existing != null) {
      if (!_tags.contains(existing.id)) return _useTag(existing.id, hash);
      if (hash != null) _dropHash(hash);
      return;
    }
    if (trimmed.isEmpty || trimmed.length > 80) return;
    setState(() {
      final id = const Uuid().v4();
      final used = entryTags(_latest!, widget.bookId).length;
      _createdTags[id] = (
        name: trimmed,
        color:
            FtColorSwatch.palette[(used + _createdTags.length) %
                FtColorSwatch.palette.length],
      );
      _tags.add(id);
      _changed();
    });
    if (hash != null) _dropHash(hash);
  }

  void _dropHash(HashWord hash) {
    final (text, cursor) = removeHashWord(_note.text, hash);
    _note.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _noteFocus.requestFocus();
  }

  /// “＋标签”：在光标处开始输入 `#`，候选随即出现。
  void _startHash() {
    if (_busy) return;
    final text = _note.text, selection = _note.selection;
    final at = selection.isValid ? selection.end : text.length;
    final gap = at > 0 && !RegExp(r'\s').hasMatch(text[at - 1]) ? ' #' : '#';
    if (hashWordAt(text, at) == null && text.length + gap.length <= 2000) {
      _note.value = TextEditingValue(
        text: text.replaceRange(at, at, gap),
        selection: TextSelection.collapsed(offset: at + gap.length),
      );
    }
    _noteFocus.requestFocus();
  }

  void _changeType(String value) {
    if (value == _type) return;
    setState(() {
      _type = value;
      _category = null;
      _parent = null;
      _account = null;
      _from = null;
      _to = null;
      _feeAccount = null;
      _fee.clear();
      _feeCurrency = _currency;
      _feeRate.clear();
      _discount.clear();
      _target.clear();
      _transferRate.clear();
      _adjustmentTarget.clear();
      _changed();
    });
  }

  void _setCurrency(String currency) {
    _currency = currency;
    _calculator = ExactCalculator(
      currency: currency,
      scale: currencyScales[currency]!,
    );
    _account = _from = _to = _feeAccount = null;
    _fee.clear();
    _feeCurrency = _currency;
    _discount.clear();
    _target.clear();
    _rate.clear();
    _feeRate.clear();
    _transferRate.clear();
    _adjustmentTarget.clear();
    _changed();
  }

  void _swapAccounts() {
    final from = _from;
    final next = _to == null ? null : _latest?.find('account', _to!);
    if (next != null) {
      final money = Money.fromJson(next.payload['opening']);
      if (money.currency != _currency) {
        final oldAmount = _calculator.preview ?? '';
        _calculator = ExactCalculator(
          currency: money.currency,
          scale: money.currencyScale,
          initial: _target.text.trim(),
        );
        _currency = money.currency;
        _target.text = oldAmount;
        _rate.clear();
        _feeRate.clear();
        _transferRate.clear();
        _fee.clear();
        _feeCurrency = _currency;
      }
    }
    _from = _to;
    _to = from;
    _feeAccount = null;
    _changed();
  }

  Future<void> _date() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: businessDate(_day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (selected != null && mounted && _current) {
      setState(() {
        _day = isoBusinessDate(selected);
        _dateTimeEdited = true;
        _changed();
      });
    }
  }

  // ---------------------------------------------------------------------------
  // 界面（「纸面账页」）。以下只负责展示与收集输入，账务规则全部在上方方法里。
  // ---------------------------------------------------------------------------

  static const _manageAccounts = '\u0000manage-accounts';
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  bool get _canSave =>
      !_busy &&
      !_attachmentBusy &&
      (_latest?.canCreate('bill', widget.bookId) ?? false);

  String? get _bookCurrency =>
      _latest?.find('book', widget.bookId)?.payload['currency'] as String?;

  Set<String> get _fromKinds => switch (_type) {
    'loan_borrow' => {'loan_payable'},
    'loan_collect' => {'loan_receivable'},
    'transfer' => {...ordinaryFundAccountKinds, 'credit_card'},
    _ => ordinaryFundAccountKinds,
  };

  Set<String> get _toKinds => switch (_type) {
    'credit_repayment' => {'credit_card'},
    'loan_lend' => {'loan_receivable'},
    'loan_repay' => {'loan_payable'},
    'transfer' => {...ordinaryFundAccountKinds, 'credit_card'},
    _ => ordinaryFundAccountKinds,
  };

  String? _accountCurrency(String? id) {
    final account = id == null ? null : _latest?.find('account', id);
    return account == null
        ? null
        : Money.fromJson(account.payload['opening']).currency;
  }

  String _accountName(String? id, {String empty = '不关联账户'}) {
    if (id == null) return empty;
    return _latest?.find('account', id)?.name ?? '原有账户';
  }

  List<LedgerEntity> _accountChoices(
    String? value, {
    bool matching = true,
    Set<String>? kinds,
  }) => _latest!.accounts
      .where(
        (a) =>
            (a.payload['hidden'] != true || a.id == value) &&
            (a.payload['archived'] != true || _isEditing && a.id == value) &&
            (kinds == null || kinds.contains(a.payload['kind'])) &&
            (!matching ||
                Money.fromJson(a.payload['opening']).currency == _currency),
      )
      .toList();

  Future<void> _pickAccount(
    String title,
    String? value,
    void Function(String?) change, {
    bool nullable = true,
    bool matching = true,
    Set<String>? kinds,
  }) async {
    if (_busy || _latest == null) return;
    final accounts = _accountChoices(value, matching: matching, kinds: kinds);
    final picked = await showFtSheet<String>(
      context,
      title: title,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (nullable)
            FtPickItem(
              title: '不关联账户',
              selected: value == null,
              onTap: () => Navigator.pop(context, ''),
            ),
          for (final a in accounts)
            FtPickItem(
              leading: FtGlyph.of(a.name, size: FtGlyphSize.small),
              title: a.name,
              subtitle:
                  Money.fromJson(a.payload['opening']).currency == _currency
                  ? null
                  : Money.fromJson(a.payload['opening']).currency,
              selected: a.id == value,
              onTap: () => Navigator.pop(context, a.id),
            ),
          if (accounts.isEmpty)
            Padding(
              padding: ftPagePadding(context, top: 8, bottom: 8),
              child: Text(
                '还没有可选的账户。',
                style: FlowText.caption.copyWith(color: context.ft.ink2),
              ),
            ),
          FtPickItem(
            leading: const FtGlyph(
              '',
              icon: Icons.tune_rounded,
              size: FtGlyphSize.small,
            ),
            title: '管理账户',
            onTap: () => Navigator.pop(context, _manageAccounts),
          ),
        ],
      ),
    );
    if (picked == null || !mounted || !_current) return;
    if (picked == _manageAccounts) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => AssetsPage(app: widget.app, space: widget.space),
        ),
      );
      return;
    }
    setState(() {
      change(picked.isEmpty ? null : picked);
      _changed();
    });
  }

  // ---------- 日期 ----------

  String _today() =>
      instantBusinessDate(DateTime.now().toUtc().toIso8601String(), _timezone);

  String _dayLabel() {
    if (_day.isEmpty) return '今天';
    final DateTime day;
    final DateTime today;
    try {
      day = businessDate(_day);
      today = businessDate(_today());
    } on DomainError {
      return _day;
    }
    final diff = today.difference(day).inDays;
    if (diff == 0) return '今天';
    if (diff == 1) return '昨天';
    if (diff == 2) return '前天';
    final week = '周${_weekdays[day.weekday - 1]}';
    return day.year == today.year
        ? '${day.month}月${day.day}日 $week'
        : '${day.year}年${day.month}月${day.day}日 $week';
  }

  String _shortDate(String iso) {
    final day = businessDate(iso);
    return '${day.month}月${day.day}日 周${_weekdays[day.weekday - 1]}';
  }

  Future<void> _pickDay() async {
    if (_busy) return;
    final DateTime today;
    try {
      today = businessDate(_today());
    } on DomainError {
      return _date();
    }
    final options = [
      for (final (offset, label) in [(0, '今天'), (1, '昨天'), (2, '前天')])
        (isoBusinessDate(today.subtract(Duration(days: offset))), label),
    ];
    final picked = await showFtSheet<String>(
      context,
      title: '选择日期',
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (iso, label) in options)
            FtPickItem(
              title: label,
              subtitle: _shortDate(iso),
              selected: iso == _day,
              onTap: () => Navigator.pop(context, iso),
            ),
          FtPickItem(
            leading: const FtGlyph(
              '',
              icon: Icons.calendar_month_outlined,
              size: FtGlyphSize.small,
            ),
            title: '选择其他日期',
            onTap: () => Navigator.pop(context, ''),
          ),
        ],
      ),
    );
    if (picked == null || !mounted || !_current) return;
    if (picked.isEmpty) return _date();
    if (picked == _day) return;
    setState(() {
      _day = picked;
      _dateTimeEdited = true;
      _changed();
    });
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (t != null && mounted && _current) {
      setState(() {
        _time = t;
        _dateTimeEdited = true;
        _changed();
      });
    }
  }

  // ---------- 键盘 ----------

  /// 金额为空或为 0 时不弹错误，只让金额区晃一下。
  bool get _amountIsZero {
    if (_calculator.expression.isEmpty) return true;
    try {
      return _calculator.evaluate().minor == BigInt.zero;
    } on DomainError {
      return false;
    }
  }

  void _submit(bool again) {
    if (!_canSave) return;
    if (_type != 'balance_adjustment' && _amountIsZero) {
      setState(() => _shakes++);
      return;
    }
    _save(again);
  }

  void _submitNote() =>
      _type == 'balance_adjustment' ? _save(false) : _submit(false);

  void _press(String key) {
    if (_busy || _attachmentBusy || _type == 'balance_adjustment') return;
    setState(() {
      _calculator.input(key);
      _changed();
    });
  }

  /// 桌面键盘：数字、`.`、`+`、`-`、退格、回车（完成）、Esc（关闭）。
  /// 光标在输入框里或上面盖着弹层时不拦截。
  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (!mounted || !_current || _finished || _latest == null) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null &&
        (focus.widget is EditableText ||
            focus.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) _leave();
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) {
        if (_type != 'balance_adjustment') {
          _submit(false);
        } else if (_canSave) {
          _save(false);
        }
      }
      return true;
    }
    if (_type == 'balance_adjustment') return false;
    if (key == LogicalKeyboardKey.backspace) {
      _press('⌫');
      return true;
    }
    final character = key == LogicalKeyboardKey.numpadAdd
        ? '+'
        : key == LogicalKeyboardKey.numpadSubtract
        ? '-'
        : key == LogicalKeyboardKey.numpadDecimal
        ? '.'
        : event.character;
    if (character != null && RegExp(r'^[0-9.+-]$').hasMatch(character)) {
      _press(character);
      return true;
    }
    return false;
  }

  // ---------- 分类 ----------

  Widget _categories(LedgerView view) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    final categories = view.categories
        .where((c) => c.payload['kind'] == _type && !c.effectiveArchived)
        .toList();
    final roots = categories
        .where((c) => c.payload['parent_id'] == null)
        .toList();
    final selected = _category == null
        ? null
        : view.find('category', _category!);
    final parent =
        _parent ??
        (selected == null
            ? null
            : selected.payload['parent_id'] as String? ?? selected.id);
    final children = parent == null
        ? const <LedgerEntity>[]
        : categories.where((c) => c.payload['parent_id'] == parent).toList();
    bool active(LedgerEntity c) =>
        _category == c.id ||
        (c.payload['parent_id'] == null &&
            selected?.payload['parent_id'] == c.id);
    Widget cell(LedgerEntity c) {
      final on = active(c);
      final icons = _preferences.showCategoryIcons;
      final name =
          _preferences.showFullCategory && c.payload['parent_id'] is String
          ? '${view.find('category', c.payload['parent_id'] as String)?.name ?? '分类'} / ${c.name}'
          : c.name;
      final label = Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: FlowText.captionSmall.copyWith(
          color: on && !icons
              ? t.onAccent
              : on
              ? t.ink
              : t.ink2,
          fontWeight: on ? FontWeight.w600 : null,
        ),
      );
      return Semantics(
        selected: on,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(FlowRadius.control),
          onTap: _busy
              ? null
              : () => setState(() {
                  _category = c.id;
                  if (c.payload['parent_id'] == null) _parent = c.id;
                  _changed();
                }),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: FlowSpace.x2,
              horizontal: 2,
            ),
            child: icons
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FtGlyph.of(
                        c.name,
                        glyph: c.payload['glyph'] as String?,
                        tone: on
                            ? FtGlyphTone.accent
                            : _type == 'income'
                            ? FtGlyphTone.income
                            : FtGlyphTone.neutral,
                      ),
                      const SizedBox(height: 6),
                      label,
                    ],
                  )
                : AnimatedContainer(
                    duration: FlowMotion.of(context, FlowMotion.fast),
                    height: 36,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: on ? t.accent : t.surface2,
                      borderRadius: BorderRadius.circular(FlowRadius.glyph),
                    ),
                    child: label,
                  ),
          ),
        ),
      );
    }

    Widget grid(List<LedgerEntity> list) => LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth / 5;
        return Wrap(
          children: [
            for (final c in list) SizedBox(width: width, child: cell(c)),
          ],
        );
      },
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: x - FlowSpace.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (roots.isEmpty)
            Padding(
              padding: const EdgeInsets.all(FlowSpace.x6),
              child: Text(
                '这个账本还没有分类，可以从右上角“⋯”里添加。',
                textAlign: TextAlign.center,
                style: FlowText.caption.copyWith(color: t.ink2),
              ),
            ),
          grid(roots),
          if (parent != null && children.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FlowSpace.x2,
                vertical: FlowSpace.x1,
              ),
              child: Divider(height: 1, thickness: 1, color: t.line),
            ),
            grid(children),
          ],
        ],
      ),
    );
  }

  // ---------- 转账、还款、借贷 ----------

  Widget _transfer(LedgerView view) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    final toCurrency = _accountCurrency(_to);
    final crossCurrency = toCurrency != null && toCurrency != _currency;
    final originalFx = _originalPayload['transfer_fx'] as Map?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtGroup(
          children: [
            FtListItem(
              key: const Key('entry-from-account'),
              title: '转出账户',
              value: _accountName(_from, empty: '请选择'),
              onTap: _busy
                  ? null
                  : () => _pickAccount(
                      '选择转出账户',
                      _from,
                      (v) => _from = v,
                      nullable: false,
                      kinds: _fromKinds,
                    ),
            ),
            FtListItem(
              key: const Key('entry-to-account'),
              title: '转入账户',
              value: _accountName(_to, empty: '请选择'),
              onTap: _busy
                  ? null
                  : () => _pickAccount(
                      '选择转入账户',
                      _to,
                      (v) => _to = v,
                      nullable: false,
                      matching: false,
                      kinds: _toKinds,
                    ),
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(x, FlowSpace.x1, x - FlowSpace.x2, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '转账、还款和借贷本金不计入收支，手续费单独记为支出。',
                  style: FlowText.captionSmall.copyWith(color: t.ink2),
                ),
              ),
              if (_type == 'transfer')
                IconButton(
                  tooltip: '交换账户',
                  onPressed: _busy ? null : () => setState(_swapAccounts),
                  icon: const Icon(Icons.swap_vert_rounded),
                ),
            ],
          ),
        ),
        if (crossCurrency || _target.text.isNotEmpty)
          _field(
            TextField(
              key: const Key('entry-target-money'),
              controller: _target,
              obscureText: _concealAmounts,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '到账金额（${toCurrency ?? '转入币种'}）',
              ),
            ),
          ),
        if (crossCurrency)
          _field(
            TextField(
              key: const Key('entry-transfer-rate'),
              controller: _transferRate,
              obscureText: _concealAmounts,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '1 $_currency 折合多少 $toCurrency',
                helperText: originalFx?['rate'] == _transferRate.text.trim()
                    ? '沿用原汇率（${originalFx!['rate_date']} · ${originalFx['rate_source']}）'
                    : '按这次实际的汇率填写。',
              ),
            ),
          ),
      ],
    );
  }

  // ---------- 余额调整 ----------

  Widget _adjustment(LedgerView view) {
    final t = context.ft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: FlowSpace.x3),
        FtGroup(
          children: [
            FtListItem(
              key: const Key('entry-account'),
              title: '调整账户',
              value: _accountName(_account, empty: '请选择'),
              onTap: _busy
                  ? null
                  : () => _pickAccount(
                      '选择要调整的账户',
                      _account,
                      (v) {
                        _account = v;
                        if (v != null) {
                          final currency = Money.fromJson(
                            view.find('account', v)!.payload['opening'],
                          );
                          if (_currency != currency.currency) {
                            _currency = currency.currency;
                            _adjustmentTarget.clear();
                          }
                        }
                      },
                      nullable: false,
                      matching: false,
                    ),
            ),
          ],
        ),
        _field(
          TextField(
            key: const Key('entry-adjustment-target'),
            controller: _adjustmentTarget,
            obscureText: _concealAmounts,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: InputDecoration(
              labelText: '目标余额（$_currency）',
              helperText: '欠款填负数；保存时按当前余额记一笔差额。',
            ),
          ),
        ),
        Padding(
          padding: ftPagePadding(context, top: FlowSpace.x2),
          child: Text(
            '余额调整不计入收支。',
            style: FlowText.captionSmall.copyWith(color: t.ink2),
          ),
        ),
      ],
    );
  }

  Widget _field(Widget child) => Padding(
    padding: ftPagePadding(context, top: FlowSpace.x3),
    child: child,
  );

  // ---------- 标签行与“更多” ----------

  bool _hasMore(LedgerView view) =>
      _showField('time', _preferences.billTimeEnabled, _time != null) ||
      _showField(
        'currency',
        _preferences.multiCurrencyEnabled,
        _currency != _bookCurrency,
      ) ||
      (_type == 'expense' &&
          _showField(
            'discount',
            _preferences.discountEnabled,
            _discount.text.isNotEmpty,
          )) ||
      _twoAccounts ||
      _showField(
        'flags',
        _preferences.billFlagsEnabled,
        _excludeStats || _excludeBudget,
      ) ||
      (view.epoch != null &&
          _showField(
            'images',
            _preferences.billImagesEnabled,
            _attachments.isNotEmpty,
          ));

  /// 已填写的低频字段，收起时以小标签显示在标签行里。
  List<String> _setValues() => [
    if (_time != null) _time!.format(context),
    if (_bookCurrency != null && _currency != _bookCurrency) _currency,
    if (_type == 'expense' && _discount.text.trim().isNotEmpty)
      _concealAmounts ? '优惠' : '优惠 ${_discount.text.trim()}',
    if (_twoAccounts && _fee.text.trim().isNotEmpty)
      _concealAmounts ? '手续费' : '手续费 ${_fee.text.trim()}',
    if (_attachments.isNotEmpty) '${_attachments.length} 张图片',
    if (_excludeStats) '不计入收支',
    if (_excludeBudget) '不计入预算',
  ];

  Widget _pills(LedgerView view) {
    final hasMore = _hasMore(view);
    return Padding(
      padding: ftPagePadding(context, top: FlowSpace.x3),
      child: Wrap(
        spacing: FlowSpace.x2,
        runSpacing: FlowSpace.x2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FtPillButton(
            _dayLabel(),
            key: const Key('entry-date'),
            icon: Icons.calendar_today_outlined,
            onTap: _busy ? null : _pickDay,
            onLongPress: _busy ? null : _date,
          ),
          if (_showAssets && !_twoAccounts && _type != 'balance_adjustment')
            FtPillButton(
              _accountName(_account, empty: '选择账户'),
              key: const Key('entry-account'),
              icon: Icons.account_balance_wallet_outlined,
              onTap: _busy
                  ? null
                  : () => _pickAccount('选择账户', _account, (v) => _account = v),
            ),
          if (hasMore)
            FtPillButton(
              _moreOpen ? '收起' : '更多',
              key: const Key('entry-more'),
              icon: _moreOpen
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              onTap: () => setState(() => _moreOpen = !_moreOpen),
            ),
          if (hasMore && !_moreOpen)
            for (final value in _setValues())
              _SetValueChip(
                value,
                onTap: () => setState(() => _moreOpen = true),
              ),
        ],
      ),
    );
  }

  Widget _more(LedgerView view) {
    final t = context.ft;
    final bookCurrency = _bookCurrency;
    final rows = <Widget>[
      if (_showField('time', _preferences.billTimeEnabled, _time != null))
        FtListItem(
          key: const Key('entry-time'),
          title: '时间',
          value: _time == null ? '不指定' : _time!.format(context),
          onTap: _busy ? null : _pickTime,
          trailing: _time == null
              ? null
              : IconButton(
                  tooltip: '清除时间',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _time = null;
                    _dateTimeEdited = true;
                    _changed();
                  }),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
        ),
      if (_showField(
        'currency',
        _preferences.multiCurrencyEnabled,
        _currency != bookCurrency,
      ))
        FtListItem(
          title: '币种',
          trailing: DropdownButton<String>(
            key: const Key('entry-currency'),
            value: _currency,
            underline: const SizedBox.shrink(),
            style: FlowText.body.copyWith(color: t.ink),
            items: [
              ..._preferredCurrencies,
              ...currencyScales.keys.where(
                (code) => !_preferredCurrencies.contains(code),
              ),
            ].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: _busy
                ? null
                : (v) => setState(() {
                    _setCurrency(v!);
                  }),
          ),
        ),
      if (_showField(
        'flags',
        _preferences.billFlagsEnabled,
        _excludeStats || _excludeBudget,
      )) ...[
        FtListItem(
          key: const Key('entry-statistics-flag'),
          title: '不计入收支',
          subtitle: '统计和合计里不算这笔',
          onTap: () => setState(() {
            _excludeStats = !_excludeStats;
            _changed();
          }),
          trailing: Switch(
            value: _excludeStats,
            onChanged: (v) => setState(() {
              _excludeStats = v;
              _changed();
            }),
          ),
        ),
        FtListItem(
          key: const Key('entry-budget-flag'),
          title: '不计入预算',
          onTap: () => setState(() {
            _excludeBudget = !_excludeBudget;
            _changed();
          }),
          trailing: Switch(
            value: _excludeBudget,
            onChanged: (v) => setState(() {
              _excludeBudget = v;
              _changed();
            }),
          ),
        ),
      ],
    ];
    return Column(
      key: const Key('entry-more-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: FlowSpace.x3),
        if (rows.isNotEmpty) FtGroup(children: rows),
        if (_type == 'expense' &&
            _showField(
              'discount',
              _preferences.discountEnabled,
              _discount.text.isNotEmpty,
            ))
          _field(
            TextField(
              key: const Key('entry-discount'),
              controller: _discount,
              obscureText: _concealAmounts,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '优惠金额',
                helperText: '上面填实付金额；原价 = 实付 + 优惠。',
              ),
            ),
          ),
        if (_twoAccounts) ...[
          _field(
            TextField(
              key: const Key('entry-fee'),
              controller: _fee,
              obscureText: _concealAmounts,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: '手续费（$_feeCurrency）'),
            ),
          ),
          const SizedBox(height: FlowSpace.x2),
          FtGroup(
            children: [
              FtListItem(
                key: const Key('entry-fee-account'),
                title: '手续费从哪个账户扣',
                value: _accountName(_feeAccount, empty: '转出账户'),
                onTap: _busy
                    ? null
                    : () => _pickAccount('选择手续费账户', _feeAccount, (v) {
                        _feeAccount = v;
                        final currency = v == null
                            ? _currency
                            : Money.fromJson(
                                view.find('account', v)!.payload['opening'],
                              ).currency;
                        if (_feeCurrency != currency) {
                          _feeCurrency = currency;
                          _fee.clear();
                          _feeRate.clear();
                        }
                      }, matching: false),
              ),
            ],
          ),
          if (_feeCurrency != bookCurrency)
            _field(
              TextField(
                key: const Key('entry-fee-rate'),
                controller: _feeRate,
                obscureText: _concealAmounts,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '手续费：1 $_feeCurrency 折合多少 $bookCurrency',
                  helperText: _feeCurrency == _currency
                      ? '不填就沿用这笔的汇率；单独填写可固定手续费的折算。'
                      : '手续费币种不同，请单独填写折算到账本币种的汇率。',
                ),
              ),
            ),
        ],
        if (view.epoch != null &&
            _showField(
              'images',
              _preferences.billImagesEnabled,
              _attachments.isNotEmpty,
            )) ...[
          const FtPickGroup('图片'),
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
                  scopeId: widget.bookId,
                  transfer: transfer,
                  lease: widget.app.identity == null
                      ? null
                      : () => AttachmentLease.capture(widget.app.identity!),
                  attachmentIds: _attachments,
                  isCurrent: () => _current,
                  contextChanges: widget.app,
                  readOnly: _busy,
                  onBusyChanged: (value) {
                    if (mounted) setState(() => _attachmentBusy = value);
                  },
                  onChanged: (ids) async {
                    await _saveDraft(attachments: ids);
                    if (mounted && _current) setState(() {});
                  },
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  // ---------- 金额 ----------

  Widget _amount() {
    final t = context.ft;
    final x = FlowSpace.page(context);
    final expression = _calculator.expression;
    final hasOperator = expression.contains(RegExp('[+-]'));
    final shown = _concealAmounts
        ? '••••'
        : expression.isEmpty
        ? '0'
        : expression;
    String result() {
      if (_concealAmounts) return '••••';
      var preview = _calculator.preview;
      if (preview == null && RegExp(r'[+-]$').hasMatch(expression)) {
        preview = ExactCalculator(
          currency: _currency,
          scale: currencyScales[_currency]!,
          initial: expression.substring(0, expression.length - 1),
        ).preview;
      }
      if (preview == null) return '…';
      return _preferences.formatMoney(
        parseDisplay(preview, _currency, currencyScales[_currency]!),
        reveal: _revealAmounts,
      );
    }

    final big = FlowText.entry.copyWith(
      color: expression.isEmpty ? t.ink3 : t.ink,
      fontFeatures: FlowText.tabular,
    );
    return TweenAnimationBuilder<double>(
      key: ValueKey('entry-shake-$_shakes'),
      tween: Tween(begin: _shakes == 0 ? 1.0 : 0.0, end: 1.0),
      duration: FlowMotion.of(context, FlowMotion.base),
      builder: (context, v, child) => Transform.translate(
        offset: Offset(math.sin(v * math.pi * 6) * 8 * (1 - v), 0),
        child: child,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(x, FlowSpace.x3, x, FlowSpace.x2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SizedBox(
              height: 20,
              child: hasOperator
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Flexible(
                          child: Text(
                            shown,
                            key: const Key('entry-expression'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FlowText.caption.copyWith(
                              color: t.ink2,
                              fontFeatures: FlowText.tabular,
                            ),
                          ),
                        ),
                        Text(
                          ' =',
                          style: FlowText.caption.copyWith(color: t.ink2),
                        ),
                      ],
                    )
                  : null,
            ),
            Row(
              children: [
                if (_preferences.hideAmounts)
                  IconButton(
                    key: const Key('entry-reveal-amounts'),
                    tooltip: _revealAmounts ? '隐藏这次输入的金额' : '显示这次输入的金额',
                    onPressed: () =>
                        setState(() => _revealAmounts = !_revealAmounts),
                    icon: Icon(
                      _revealAmounts
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: t.ink2,
                    ),
                  ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(right: 6, top: 12),
                  child: Text(
                    MoneyFormat.symbol(_currency).trim(),
                    style: FlowText.section.copyWith(color: t.ink2),
                  ),
                ),
                Flexible(
                  flex: 8,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: hasOperator
                        ? Text(result(), maxLines: 1, style: big)
                        : Text(
                            shown,
                            key: const Key('entry-expression'),
                            maxLines: 1,
                            style: big,
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 键盘区 ----------

  Widget _keypad() {
    final t = context.ft;
    final canSave = _canSave;
    const rows = [
      ['1', '2', '3', '⌫'],
      ['4', '5', '6', '+'],
      ['7', '8', '9', '-'],
      ['再记', '0', '.', '保存'],
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < rows.length; r++)
              Row(
                children: [
                  for (var c = 0; c < rows[r].length; c++)
                    Expanded(
                      child: _KeypadKey(
                        key: Key('entry-key-${rows[r][c]}'),
                        label: switch (rows[r][c]) {
                          '-' => '−',
                          '保存' => '完成',
                          final other => other,
                        },
                        semanticLabel: switch (rows[r][c]) {
                          '⌫' => '退格',
                          '-' => '减',
                          '+' => '加',
                          '保存' => '完成',
                          '再记' => '保存并再记一笔',
                          final other => other,
                        },
                        icon: rows[r][c] == '⌫'
                            ? Icons.backspace_outlined
                            : null,
                        primary: rows[r][c] == '保存',
                        secondary: const {
                          '⌫',
                          '+',
                          '-',
                          '再记',
                        }.contains(rows[r][c]),
                        right: c < rows[r].length - 1,
                        bottom: r < rows.length - 1,
                        onTap: switch (rows[r][c]) {
                          '保存' => canSave ? () => _submit(false) : null,
                          '再记' =>
                            canSave && !_isEditing ? () => _submit(true) : null,
                          final key =>
                            _busy || _attachmentBusy ? null : () => _press(key),
                        },
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _menu() => PopupMenuButton<String>(
    tooltip: '更多操作',
    enabled: !_busy,
    icon: const Icon(Icons.more_horiz_rounded),
    onSelected: (value) async {
      if (!_current) return;
      if (value == 'manage') {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ManagementPage(
              supportsGlyph:
                  widget.app.identity?.serverIdentity?.supports(
                    'category-glyph-v1',
                  ) ??
                  false,
              repository: widget.app.ledger,
              space: widget.space,
              initialBookId: widget.bookId,
              isCurrent: () => _current,
              sessionChanges: widget.app,
            ),
          ),
        );
        return;
      }
      try {
        await _saveDraft();
        if (mounted && _current) showFtToast(context, '已存为草稿');
      } catch (_) {
        if (mounted && _current) {
          setState(() => _error = '没能存为草稿，输入还在，请再试一次。');
        }
      }
    },
    itemBuilder: (context) => const [
      PopupMenuItem(value: 'manage', child: Text('管理分类和标签')),
      PopupMenuItem(value: 'draft', child: Text('存为草稿')),
    ],
  );

  Widget _title() {
    if (!{'income', 'expense', 'transfer'}.contains(_type)) {
      return Text(
        _typeLabels[_type] ?? '记一笔',
        textAlign: TextAlign.center,
        style: FlowText.title.copyWith(color: context.ft.ink),
      );
    }
    return FtSegmented<String>(
      segments: [
        ('expense', '支出'),
        ('income', '收入'),
        if (_showAssets) ('transfer', '转账'),
      ],
      selected: _type,
      onChanged: _busy || _isEditing ? null : _changeType,
    );
  }

  Widget _message(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(FlowSpace.x6),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: FlowText.body.copyWith(color: context.ft.ink2),
      ),
    ),
  );

  Widget _editor(LedgerView view) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    final bookCurrency = _bookCurrency;
    final tags = _showField('tags', _preferences.tagsEnabled, _tags.isNotEmpty);
    return AbsorbPointer(
      absorbing: _busy,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: FlowSpace.x4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_type != 'balance_adjustment') _amount(),
                  if (_twoAccounts)
                    _transfer(view)
                  else if (_type == 'balance_adjustment')
                    _adjustment(view)
                  else
                    _categories(view),
                  _pills(view),
                  if (_currency != bookCurrency)
                    _field(
                      TextField(
                        key: const Key('entry-rate'),
                        controller: _rate,
                        obscureText: _concealAmounts,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: '1 $_currency 折合多少 $bookCurrency',
                          helperText: '按你填写的汇率折算到账本币种，不会自动换算。',
                        ),
                      ),
                    ),
                  if (_moreOpen) _more(view),
                  if (tags)
                    Padding(
                      padding: const EdgeInsets.only(top: FlowSpace.x3),
                      child: EntryTagBar(
                        view: view,
                        bookId: widget.bookId,
                        note: _note,
                        selected: _tags,
                        created: _createdTags,
                        canCreate: view.canCreate('tag', widget.bookId),
                        onToggle: _useTag,
                        onCreate: _createTag,
                        onHash: _startHash,
                      ),
                    ),
                  _field(
                    FtNoteField(
                      fieldKey: const Key('entry-note'),
                      controller: _note,
                      focusNode: _noteFocus,
                      hint: tags ? '备注，输入 # 加标签' : '备注（可不填）',
                      onSubmit: _canSave ? _submitNote : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!view.writable)
            Padding(
              padding: EdgeInsets.fromLTRB(x, FlowSpace.x1, x, FlowSpace.x1),
              child: Text(
                '同步完成前只能存为草稿。',
                textAlign: TextAlign.center,
                style: FlowText.captionSmall.copyWith(color: t.ink2),
              ),
            ),
          if (_error != null)
            Padding(
              padding: EdgeInsets.fromLTRB(x, FlowSpace.x1, x, FlowSpace.x2),
              child: Text(
                _error!,
                style: FlowText.caption.copyWith(color: t.danger),
              ),
            ),
          if (_type == 'balance_adjustment')
            FtActionBar(
              button: FtButton(
                '保存余额调整',
                key: const Key('entry-key-保存'),
                expand: true,
                busy: _busy,
                onPressed: _canSave ? () => _save(false) : null,
              ),
            )
          else
            _keypad(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        final t = context.ft;
        final wide = FlowLayout.isWide(context);
        final body = _finished
            ? const SizedBox.shrink()
            : !_current
            ? _message('已切换到其他账号的数据，请关闭这个页面。')
            : StreamBuilder<LedgerView>(
                stream: _stream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _message('账本没能打开，请返回后再试。');
                  }
                  final view = snapshot.data;
                  if (view == null) return const SizedBox.shrink();
                  _latest = view;
                  _entryTimezone ??=
                      view.find('book', widget.bookId)?.payload['timezone']
                          as String?;
                  final book = view.find('book', widget.bookId);
                  if (book == null) {
                    return _message('暂时打不开这个账本，没记完的内容已存为草稿。');
                  }
                  if (_day.isEmpty) {
                    _day = instantBusinessDate(
                      DateTime.now().toUtc().toIso8601String(),
                      _timezone,
                    );
                    if (widget.existing == null && widget.draft == null) {
                      final source = _from ?? _account;
                      _currency =
                          source != null && view.find('account', source) != null
                          ? Money.fromJson(
                              view.find('account', source)!.payload['opening'],
                            ).currency
                          : book.payload['currency'] as String;
                      _calculator = ExactCalculator(
                        currency: _currency,
                        scale: currencyScales[_currency]!,
                      );
                    }
                  }
                  if (!_supportedTypes.contains(_type) ||
                      _isEditing &&
                          view.find('bill', _entityId)?.editablePayload ==
                              null) {
                    return _message('这笔账单关联了你无法查看的账户，或是暂不支持编辑的类型，请保留原记录。');
                  }
                  return _editor(view);
                },
              );
        return Scaffold(
          backgroundColor: t.ground,
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: wide ? 500 : double.infinity,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: wide
                      ? Border.symmetric(vertical: BorderSide(color: t.line))
                      : null,
                ),
                child: Column(
                  children: [
                    FtTopBar(
                      back: false,
                      leading: IconButton(
                        tooltip: '返回并保留草稿',
                        onPressed: _leave,
                        icon: const Icon(Icons.close_rounded),
                      ),
                      titleWidget: Center(child: _title()),
                      actions: [
                        if (_current) _menu() else const SizedBox(width: 48),
                      ],
                    ),
                    Expanded(child: body),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// 已填写的低频字段：标签行里的小标签，点按展开“更多”。
class _SetValueChip extends StatelessWidget {
  const _SetValueChip(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(6),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: FtTag(text, tone: FtTagTone.accent),
    ),
  );
}

/// 记账键盘的一个键：细线分隔，“完成”为强调色实底。
class _KeypadKey extends StatelessWidget {
  const _KeypadKey({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.secondary = false,
    this.right = true,
    this.bottom = true,
    super.key,
  });
  final String label, semanticLabel;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary, secondary, right, bottom;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final color = primary
        ? t.onAccent
        : secondary
        ? t.ink2
        : t.ink;
    final style = label.length == 1
        ? FlowText.key.copyWith(color: color)
        : FlowText.section.copyWith(color: color);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: primary ? t.accent : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: wide ? 56 : 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                right: right ? BorderSide(color: t.line) : BorderSide.none,
                bottom: bottom ? BorderSide(color: t.line) : BorderSide.none,
              ),
            ),
            child: AnimatedOpacity(
              opacity: onTap == null ? .4 : 1,
              duration: FlowMotion.of(context, FlowMotion.fast),
              child: icon != null
                  ? Icon(icon, size: 22, color: color)
                  : Text(label, style: style),
            ),
          ),
        ),
      ),
    );
  }
}
