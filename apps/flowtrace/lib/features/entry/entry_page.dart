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
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_batch.dart';
import '../shared/bill_undo.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/assets/asset_config_store.dart';
import '../../data/ledger/ledger_validation.dart' show ordinaryFundAccountKinds;
import '../../data/attachments/attachment_transfer.dart';
import '../../data/sync/snapshot_protocol.dart' show canonicalSyncJson;
import '../../data/people/bill_people.dart';
import '../../data/people/people_source.dart';
import '../../domain/attribution/attribution.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/postings.dart';
import '../../domain/assets/asset_config.dart';
import '../../domain/search/bill_search.dart';
import '../../domain/search/note_text.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../assets/assets_page.dart';
import '../attachments/attachment_panel.dart';
import '../home/pulse_builder.dart';
import '../home/pulse_view.dart';
import '../management/management_page.dart';
import '../shared/money_format.dart';
import '../../ui/ui.dart';
import 'entry_boards.dart';
import 'entry_habits.dart';
import 'entry_preview.dart';
import 'entry_tags.dart';
import 'exact_calculator.dart';

/// 记一笔。手机是一整页，电脑是浮在流水上的一张卡片，两边是同一张表：
/// 每一格都写着名字，点哪格改哪格。用 `openEntry` 打开。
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
    this.behind,
    this.preview,
    this.onKept,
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

  /// 卡片背后的画面。
  final FtGlassLink? behind;

  /// 把正在写的这笔告诉后面的流水页，让它先画出来。
  final ValueNotifier<EntryPreview?>? preview;

  /// 没记就离开、内容留成了草稿时，收到草稿的编号。
  final ValueChanged<String>? onKept;
  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> with WidgetsBindingObserver {
  late Stream<LedgerView> _stream;

  /// 记到哪一本。
  late String _bookId = widget.bookId;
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
  String? _category, _account, _from, _to, _feeAccount, _draftId;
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

  /// 谁付的；改一笔没写付款人的旧账时是 null。[_payerWas] 是打开时的样子，没变就
  /// 不提交。
  Payer? _payer, _payerWas;
  bool _payerRead = false;

  /// “不计入”是因为别人替我付才打开的，换回我付时一起关掉。
  bool _gift = false;

  /// 换成别人付以前选的账户，换回来时放回去。
  String? _accountKept;

  /// 要还给某人的账户，还没有这个账户时和账单一起写进去。
  ({String id, String name})? _owed;

  /// 换账本以后，没能带过去的分类和标签；改了别的就不再提。
  String? _lost;
  late String _entityId;
  String? _editingBaseRevision;
  late bool _isEditing;
  String? _entryTimezone;
  Map<String, Object?>? _originalTemporal;
  late final Map<String, Object?> _originalPayload;
  bool _dateTimeEdited = false, _attachmentBusy = false, _finished = false;
  bool _revealAmounts = false;
  // 只影响展示：打开的选择板、键盘正在填的那个数、金额为 0 时晃动的次数。
  String? _board, _side;
  int _shakes = 0;
  bool _allCategories = false;
  // Until someone picks a category, the page fills in the usual one.
  bool _categoryPicked = false;
  EntryHabits? _habits;
  (String, String)? _guessedFor;
  String? _guess;
  LedgerView? _spentView;
  Map<String, double> _spent = const {};
  final _amountField = TextEditingController();
  final _amountFocus = FocusNode();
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
      _latest?.find('book', _bookId)?.payload['timezone'] as String? ??
      'Asia/Shanghai';
  bool get _showAssets =>
      (_preferences.assetsEnabled &&
          _latest?.find('book', _bookId)?.payload['show_assets'] == true) ||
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
    _stream = _watch();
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
    _amountField.text = _calculator.expression;
    _type = payload['bill_type'] as String? ?? widget.initialType;
    _day =
        ui['day'] as String? ??
        payload['business_date'] as String? ??
        widget.initialBusinessDate ??
        '';
    _category = payload['category_id'] as String?;
    _categoryPicked = _isEditing || _category != null;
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

  Stream<LedgerView> _watch() => widget.app.ledger
      .watch(widget.space, query: LedgerQuery(bookId: _bookId))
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

  void _changed() {
    _dirty = true;
    _lost = null;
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
    _amountFocus.dispose();
    _amountField.dispose();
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
    final book = _latest?.find('book', _bookId);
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
      'book_id': _bookId,
      'business_date': _day,
      'business_timezone': _timezone,
      'occurred_at': null,
      'category_id': _twoAccounts || _type == 'balance_adjustment'
          ? null
          : validate
          ? _chosen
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
      if (_payer case final payer?) result['payer'] = payer.toJson();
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
    if (_payer case final payer?
        when _asksPayer && (!_isEditing || payer != _payerWas)) {
      result['payer'] = payer.toJson();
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
        bookId: _bookId,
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
          if (_payerWas case final was?) 'payer_was': was.toJson(),
          if (_gift) 'gift': true,
          if (_owed case final owed?)
            'owed': {'id': owed.id, 'name': owed.name},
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
      final draft = _draftId;
      if (draft != null && _current && !_isEditing) {
        if (_blank && widget.draft == null) {
          await widget.app.ledger.deleteDraft(widget.space, draft);
        } else {
          widget.onKept?.call(draft);
        }
      }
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

  /// 什么都没填，不用留草稿。
  bool get _blank =>
      _calculator.expression.isEmpty &&
      _note.text.trim().isEmpty &&
      _tags.isEmpty &&
      _attachments.isEmpty &&
      [
        _fee,
        _discount,
        _target,
        _adjustmentTarget,
      ].every((field) => field.text.trim().isEmpty);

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
        ?_owedWrite(),
        LedgerWrite(
          entityType: 'bill',
          scopeId: _bookId,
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
      if (!_isEditing) unawaited(app.lens.wrote(_bookId));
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
          _syncAmount();
          _category = null;
          _categoryPicked = false;
          _board = _side = null;
          _note.clear();
          _fee.clear();
          _discount.clear();
          _attachments = [];
          _tags = tagIds.toSet();
          _createdTags.clear();
          _owed = null;
          _paidBy(Payer.member(widget.space.userId));
          _dirty = false;
        });
        if (FlowLayout.isWide(context)) _amountFocus.requestFocus();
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

  // ---------- 谁付的 ----------

  /// 服务器会记谁付的，而且这种账有付款人。
  bool get _asksPayer =>
      payerBillTypes.contains(_type) &&
      widget.app.people.has(PeopleFeature.attribution);

  BillPeople _peopleOf(LedgerView view) =>
      widget.app.people.of(view, widget.space);

  Payer get _me => Payer.member(widget.space.userId);

  /// 明确写了不是我付的（包括“先不写”）。
  bool get _othersPaid => _asksPayer && _payer != null && _payer != _me;

  bool _giftBy(Payer? payer) =>
      payer?.person != null &&
      _type == 'expense' &&
      _latest != null &&
      !_peopleOf(_latest!).shared(_bookId);

  void _readPayer(LedgerView view) {
    if (_payerRead) return;
    _payerRead = true;
    final draft = widget.draft, existing = widget.existing;
    _payerWas = draft == null
        ? existing == null
              ? null
              : _peopleOf(view).payer(existing)
        : Payer.tryParse(draft.ui['payer_was']);
    _payer =
        Payer.tryParse(draft?.payload['payer']) ??
        (_isEditing ? _payerWas : _me);
    _gift = draft == null
        ? _isEditing && _giftBy(_payer) && _excludeStats && _excludeBudget
        : draft.ui['gift'] == true;
    if (draft?.ui['owed'] case {
      'id': final String id,
      'name': final String name,
    }) {
      _owed = (id: id, name: name);
    }
  }

  /// 不是我付的，就不动我的账户；自己的账本里别人替我付，默认不算我花的。
  void _paidBy(Payer payer) {
    if (_asksPayer && payer != _me) {
      _accountKept ??= _account;
      _account = null;
    } else {
      _account ??= _accountKept;
      _accountKept = null;
    }
    _payer = payer;
    final gift = _giftBy(payer);
    if (gift != _gift) _excludeStats = _excludeBudget = gift;
    _gift = gift;
  }

  void _pickPayer(Payer payer) => setState(() {
    _paidBy(payer);
    _board = null;
    _changed();
  });

  /// 要还的钱：付款人还是我，从“欠妈妈”这个账户出，还钱时再记归还借款。
  void _owe() {
    final view = _latest!;
    final name = _peopleOf(view).payerName(_payer, _bookId);
    if (name == null || _busy) return;
    final known = view.accounts
        .where(
          (account) =>
              account.name == '欠$name' &&
              account.payload['kind'] == 'loan_payable' &&
              account.payload['archived'] != true &&
              _accountCurrency(account.id) == _currency,
        )
        .firstOrNull;
    setState(() {
      _paidBy(_me);
      if (known == null) _owed = (id: const Uuid().v4(), name: '欠$name');
      _account = known?.id ?? _owed!.id;
      _board = null;
      _changed();
    });
  }

  LedgerWrite? _owedWrite() {
    final owed = _owed;
    if (owed == null ||
        _account != owed.id ||
        _latest!.find('account', owed.id) != null) {
      return null;
    }
    return LedgerWrite(
      entityType: 'account',
      scopeId: widget.space.userId,
      entityId: owed.id,
      payload: {
        'name': owed.name,
        'kind': 'loan_payable',
        'opening': Money(
          _currency,
          currencyScales[_currency]!,
          BigInt.zero,
        ).toJson(),
        'include_in_net_assets': true,
        'hidden': false,
      },
    );
  }

  /// 不是我付的，顶上那句话就说清会算到谁头上。
  String? _toWhom(LedgerView view) {
    final people = _peopleOf(view), payer = _payer;
    if (!people.on || !_othersPaid || payer == null) return null;
    final verb = _type == 'income' ? '收' : '付';
    final name = people.payerName(payer, _bookId);
    if (name == null) return '没写谁$verb的，只算进大家一起花的';
    if (payer.person != null) {
      return people.shared(_bookId)
          ? '$name$verb的，只算进大家一起花的'
          : _excludeStats
          ? '$name替你$verb的，不算你花的'
          : '$name$verb的，也算进你的合计';
    }
    return people.book(_bookId)?.member(payer.member)?.consent == 'on'
        ? '$name$verb的，算到$name名下'
        : '$name$verb的，等同意了才算到$name名下';
  }

  Widget? _payerCell(LedgerView view) {
    final people = _peopleOf(view);
    if (!_asksPayer || !people.on) return null;
    final all = people.choices(_bookId);
    final now = _payer?.id == null ? null : _payer;
    if (all.length < 2 && (now == null || now == _me)) return null;
    final few = all.take(3).toList();
    if (now != null && !few.contains(now)) {
      few.length < 3 ? few.add(now) : few[2] = now;
    }
    return FtChoiceCell<Payer>(
      key: const Key('entry-payer'),
      label: _type == 'income' ? '谁收的' : '谁付的',
      options: [
        for (final payer in few)
          FtOption(
            payer,
            people.payerName(payer, _bookId)!,
            key: ValueKey('entry-payer-${payer.id}'),
          ),
      ],
      selected: now,
      onSelected: _busy ? null : _pickPayer,
      more: now == null ? '先不写' : '更多',
      moreKey: const Key('entry-payer-more'),
      active: _board == 'payer',
      onMore: _busy ? null : () => _open('payer'),
    );
  }

  Widget _accountCell(LedgerView view) {
    if (_othersPaid && _type != 'balance_adjustment') {
      final payer = _payer!, people = _peopleOf(view);
      final owes = payer.person != null && _type == 'expense';
      return FtCell(
        key: const Key('entry-account'),
        label: '账户',
        empty: owes
            ? '以后要还？'
            : payer.member != null
            ? '${people.payerName(payer, _bookId)}自己补'
            : '不用填',
        locked: !owes,
        onTap: owes && !_busy ? _owe : null,
      );
    }
    return _boardCell(
      'account',
      'entry-account',
      _type == 'balance_adjustment' ? '调整哪个账户' : '账户',
      _accountName(_account),
      _type == 'balance_adjustment' ? '选账户' : '不关联',
    );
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
          (created == null ? null : tagNamed(view, _bookId, created.name));
      if (tag == null) {
        ids.add(id);
        if (created == null) continue;
        writes.add(
          LedgerWrite(
            entityType: 'tag',
            scopeId: _bookId,
            entityId: id,
            payload: {
              'name': created.name,
              'color': created.color,
              'kind': 'tag',
              'group_id': null,
              'archived': false,
              'sort_order': entryTags(view, _bookId).length,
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
          scopeId: _bookId,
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

  void _useTag(String id) {
    if (_busy) return;
    setState(() {
      if (!_tags.remove(id)) {
        _tags.add(id);
      } else {
        _createdTags.remove(id);
      }
      _changed();
    });
  }

  void _createTag(String name) {
    if (_busy || _latest == null) return;
    final trimmed = name.trim();
    final existing = tagNamed(_latest!, _bookId, trimmed);
    if (existing != null) {
      if (!_tags.contains(existing.id)) _useTag(existing.id);
      return;
    }
    if (trimmed.isEmpty || trimmed.length > 80) return;
    final folded = foldSearchText(trimmed);
    if (_createdTags.values.any((tag) => foldSearchText(tag.name) == folded)) {
      return;
    }
    setState(() {
      final id = const Uuid().v4();
      final used = entryTags(_latest!, _bookId).length;
      _createdTags[id] = (
        name: trimmed,
        color:
            FtColorSwatch.palette[(used + _createdTags.length) %
                FtColorSwatch.palette.length],
      );
      _tags.add(id);
      _changed();
    });
  }

  // ---------- 记到哪一本 ----------

  /// 能记账的账本。改已有的账不在这里换账本，用“移到别的账本”。
  List<LedgerEntity> _booksFor(LedgerView view) => _isEditing
      ? const []
      : [
          for (final book in view.books)
            if (book.id == _bookId ||
                !book.effectiveArchived && view.canCreate('bill', book.id))
              book,
        ];

  /// 换一本：同名的分类和标签带过去，那本没有的放下并说一声。
  void _setBook(LedgerView view, String id) {
    if (_busy || id == _bookId) return setState(() => _board = null);
    if (_attachments.isNotEmpty) {
      showFtToast(context, '图片已经放进原来的账本，先去掉图片再换');
      return;
    }
    final from = view.find('book', _bookId), to = view.find('book', id);
    if (to == null) return;
    String? pathOf(LedgerEntity category) {
      final parent = category.brief.parent;
      final above = parent == null ? null : view.find('category', parent)?.name;
      return '${category.payload['kind']}\n${above ?? ''}\n${category.name}';
    }

    final lost = <String>[];
    var category = _category;
    if (category != null) {
      final old = view.find('category', category);
      category = old == null
          ? null
          : view.allCategories
                .where(
                  (c) =>
                      c.scopeId == id &&
                      !c.effectiveArchived &&
                      pathOf(c) == pathOf(old),
                )
                .firstOrNull
                ?.id;
      if (category == null && old != null) lost.add(old.name);
    }
    final tags = <String>{};
    for (final tag in _tags) {
      final created = _createdTags[tag];
      final name = created?.name ?? view.find('tag', tag)?.name;
      final same = name == null ? null : tagNamed(view, id, name);
      if (same != null && !same.effectiveArchived) {
        tags.add(same.id);
      } else if (created != null) {
        tags.add(tag);
      } else if (name != null) {
        lost.add('#$name');
      }
    }
    setState(() {
      final currency = to.payload['currency'] as String;
      if (_currency == from?.payload['currency'] && _currency != currency) {
        _setCurrency(currency);
      }
      bool stays(String? account) =>
          account == null ||
          to.payload['show_assets'] == true &&
              view.find('account', account)?.scopeId == widget.space.userId;
      if (!stays(_account)) _account = null;
      if (!stays(_from)) _from = null;
      if (!stays(_to)) _to = null;
      if (!stays(_feeAccount)) _feeAccount = null;
      _bookId = id;
      if (_payer case final payer?) {
        // Someone who does not keep that book cannot have paid in it.
        final stays = _peopleOf(view).choices(id).contains(payer);
        _paidBy(stays || payer.kind == PayerKind.unknown ? payer : _me);
      }
      _stream = _watch();
      _entryTimezone = to.payload['timezone'] as String?;
      _category = category;
      _categoryPicked = category != null;
      _tags = tags;
      _createdTags.removeWhere((tag, _) => !tags.contains(tag));
      _allCategories = false;
      _board = null;
      _changed();
      // Not a toast: that would lie on top of the save key.
      if (lost.isNotEmpty) {
        _lost = '「${to.name}」里没有${lost.join('、')}，请重新选';
      }
    });
  }

  void _changeType(String value) {
    if (value == _type) return;
    setState(() {
      _type = value;
      _category = null;
      _categoryPicked = false;
      _allCategories = false;
      _board = _side = null;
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
      _accountKept = null;
      if (_payer case final payer?) _paidBy(payer);
      _changed();
    });
  }

  void _setCurrency(String currency) {
    _currency = currency;
    final scale = currencyScales[currency]!;
    // What has been typed stays; only decimals the currency lacks go.
    final typed = _calculator.expression.replaceAllMapped(
      RegExp(r'\.(\d*)'),
      (m) => scale == 0
          ? ''
          : '.${m[1]!.length > scale ? m[1]!.substring(0, scale) : m[1]}',
    );
    _calculator = ExactCalculator(
      currency: currency,
      scale: scale,
      initial: typed,
    );
    _syncAmount();
    _account = _from = _to = _feeAccount = _accountKept = null;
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
        _syncAmount();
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

  // ---------------------------------------------------------------------------
  // 界面。以下只负责展示与收集输入，账务规则全部在上方方法里。
  // ---------------------------------------------------------------------------

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  bool get _wide => FlowLayout.isWide(context);

  bool get _canSave =>
      !_busy &&
      !_attachmentBusy &&
      (_latest?.canCreate('bill', _bookId) ?? false);

  String? get _bookCurrency =>
      _latest?.find('book', _bookId)?.payload['currency'] as String?;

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

  String? _accountName(String? id) => id == null
      ? null
      : _latest?.find('account', id)?.name ??
            (_owed?.id == id ? _owed!.name : '原有账户');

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

  // ---------- 分类的习惯 ----------

  EntryHabits get _habit {
    final view = _latest!;
    final now = _habits;
    return now != null && identical(now.view, view) && now.type == _type
        ? now
        : _habits = EntryHabits(view, _type, today: _today());
  }

  /// 选好的分类；还没选时是按以前的账猜的那个。
  String? get _chosen {
    if (_categoryPicked || _latest == null) return _category;
    if (_type != 'expense' && _type != 'income') return null;
    final habit = _habit;
    final key = (_note.text, '${_calculator.preview} $_currency');
    if (_guessedFor != key || !identical(habit, _guessedBy)) {
      _guessedFor = key;
      _guessedBy = habit;
      Money? money;
      try {
        money = _calculator.evaluate();
      } on DomainError {
        // Nothing to compare yet.
      }
      _guess = habit.guess(_note.text, money);
    }
    return _guess;
  }

  EntryHabits? _guessedBy;

  void _pickCategory(String? id) => setState(() {
    _category = id;
    _categoryPicked = true;
    _changed();
  });

  void _pickUsual(UsualBill usual) {
    setState(() {
      if (usual.money.currency == _currency) {
        _calculator.expression = _short(usual.money);
        _syncAmount();
      }
      _note.text = usual.note;
      _category = usual.category;
      _categoryPicked = usual.category != null;
      if (_showAssets &&
          !_othersPaid &&
          _accountChoices(null).any((a) => a.id == usual.account)) {
        _account = usual.account;
      }
      _changed();
    });
  }

  // ---------- 日期 ----------

  String _today() =>
      instantBusinessDate(DateTime.now().toUtc().toIso8601String(), _timezone);

  String _back(int days) =>
      isoBusinessDate(businessDate(_today()).subtract(Duration(days: days)));

  String _dayLabel() {
    if (_day.isEmpty) return '今天';
    final DateTime day, today;
    try {
      day = businessDate(_day);
      today = businessDate(_today());
    } on DomainError {
      return _day;
    }
    final week = '周${_weekdays[day.weekday - 1]}';
    return switch (today.difference(day).inDays) {
      0 => '今天',
      1 => '昨天',
      2 => '前天',
      _ when day.year == today.year => '${day.month}月${day.day}日 $week',
      _ => '${day.year}年${day.month}月${day.day}日',
    };
  }

  void _setDay(String day) => setState(() {
    _board = null;
    if (day == _day) return;
    _day = day;
    _dateTimeEdited = true;
    _changed();
  });

  Future<void> _date() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: businessDate(_day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (selected != null && mounted && _current) {
      _setDay(isoBusinessDate(selected));
    }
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

  /// 每天花了多少，日历上的字重用。隐藏金额时不给。
  Map<String, double> _spentByDay(LedgerView view) {
    if (_preferences.hideAmounts) return const {};
    if (identical(_spentView, view)) return _spent;
    _spentView = view;
    final sums = <String, double>{};
    for (final bill in view.bills) {
      if (bill.brief.billType != 'expense') continue;
      final p = bill.payload;
      final money = Money.fromJson(p['money']);
      if (money.currency != _bookCurrency) continue;
      sums.update(
        p['business_date'] as String,
        (sum) => sum + _plain(money),
        ifAbsent: () => _plain(money),
      );
    }
    return _spent = sums;
  }

  static double _plain(Money money) =>
      money.minor.toDouble() /
      BigInt.from(10).pow(money.currencyScale).toDouble();

  // ---------- 选择板和键盘 ----------

  void _open(String? board) {
    // A picture that is still being read belongs to its board.
    if (_busy || _attachmentBusy) return;
    _finishSide();
    FocusScope.of(context).unfocus();
    setState(() => _board = _board == board ? null : board);
  }

  /// 退一步：先收起选择板，再回到金额，最后才离开。
  void _stepBack() {
    if (_busy || _attachmentBusy) return;
    if (_board == null && _side == null) {
      _leave();
      return;
    }
    _finishSide();
    setState(() => _board = null);
  }

  /// 键盘除了金额还能填的数。
  ({TextEditingController field, String label, String currency, bool rate})
  _sideOf(String side) => switch (side) {
    'discount' => (
      field: _discount,
      label: '优惠了多少',
      currency: _currency,
      rate: false,
    ),
    'fee' => (field: _fee, label: '手续费多少', currency: _feeCurrency, rate: false),
    'target' => (
      field: _target,
      label: '到账多少',
      currency: _accountCurrency(_to) ?? _currency,
      rate: false,
    ),
    'transferRate' => (
      field: _transferRate,
      label: '1 $_currency 合多少 ${_accountCurrency(_to) ?? ''}',
      currency: _currency,
      rate: true,
    ),
    'feeRate' => (
      field: _feeRate,
      label: '1 $_feeCurrency 合多少 $_bookCurrency',
      currency: _feeCurrency,
      rate: true,
    ),
    _ => (
      field: _rate,
      label: '1 $_currency 合多少 $_bookCurrency',
      currency: _currency,
      rate: true,
    ),
  };

  ExactCalculator _sideCalculator(String side) {
    final target = _sideOf(side);
    return ExactCalculator(
      currency: target.currency,
      scale: target.rate ? 8 : currencyScales[target.currency]!,
      initial: target.field.text.trim(),
    );
  }

  void _openSide(String side) {
    if (_busy) return;
    _finishSide();
    FocusScope.of(context).unfocus();
    setState(() {
      _board = null;
      _side = side;
    });
  }

  /// 算式落成一个数，键盘回到金额。
  void _finishSide() {
    final side = _side;
    if (side == null) return;
    final target = _sideOf(side), calculator = _sideCalculator(side);
    if (!target.rate && calculator.expression.contains(RegExp('[+-]'))) {
      calculator.expression = calculator.expression.replaceFirst(
        RegExp(r'[+-]$'),
        '',
      );
      final sum = calculator.preview;
      if (sum != null) target.field.text = sum;
    }
    setState(() => _side = null);
  }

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
    if (_side != null) {
      _finishSide();
      return;
    }
    if (!_canSave) return;
    if (_type != 'balance_adjustment' && _amountIsZero) {
      setState(() {
        _board = null;
        _shakes++;
      });
      if (_wide) _amountFocus.requestFocus();
      return;
    }
    _save(again);
  }

  void _syncAmount() {
    if (_amountField.text == _calculator.expression) return;
    _amountField.value = TextEditingValue(
      text: _calculator.expression,
      selection: TextSelection.collapsed(offset: _calculator.expression.length),
    );
  }

  /// 桌面上直接在金额格里打字。
  void _typedAmount(String text) {
    final clean = text
        .replaceAll('−', '-')
        .replaceAll('＋', '+')
        .replaceAll('。', '.')
        .replaceAll(RegExp('[^0-9.+-]'), '');
    setState(() {
      _calculator.expression = clean;
      _changed();
    });
    if (clean != text) _syncAmount();
  }

  void _press(String key) {
    if (_busy || _attachmentBusy || _type == 'balance_adjustment') return;
    final side = _side;
    setState(() {
      if (!_wide) _board = null;
      if (side == null) {
        _calculator.input(key);
        _syncAmount();
        _changed();
      } else {
        final target = _sideOf(side), calculator = _sideCalculator(side);
        if (target.rate && (key == '+' || key == '-')) return;
        calculator.input(key);
        target.field.text = calculator.expression;
      }
    });
  }

  /// 桌面键盘：数字、`.`、`+`、`-`、退格、回车（完成）、Esc（退一步）。
  /// 光标在输入框里或上面盖着弹层时，只管 Esc。
  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (!mounted || !_current || _finished || _latest == null) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      // Esc first ends what an input method is still composing.
      if (_note.value.isComposingRangeValid) return false;
      if (event is KeyDownEvent) _stepBack();
      return true;
    }
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null &&
        (focus.widget is EditableText ||
            focus.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _submit(false);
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

  // ---------- 这笔会让这个月变成什么样 ----------

  /// 折成账本币种的最小单位；还折不了时是 0。
  BigInt _inBook(Money money, String rate) {
    final book = _bookCurrency!;
    if (money.currency == book) return money.minor;
    try {
      return convertMoney(
        money,
        rate.trim(),
        book,
        currencyScales[book]!,
      ).minor;
    } on DomainError {
      return BigInt.zero;
    }
  }

  static ({BigInt spent, BigInt budget}) _counted(
    Object? type,
    BigInt minor,
    BigInt fee,
    bool stats,
    bool budget,
  ) {
    final cost = type == 'expense'
        ? minor
        : twoAccountBillTypes.contains(type)
        ? fee
        : BigInt.zero;
    return (
      spent: stats ? BigInt.zero : cost,
      budget: budget ? BigInt.zero : cost,
    );
  }

  /// 看“我付的”时，这笔算不算进顶上那个数。
  bool _countsForMe(LedgerView view, Payer? payer) =>
      !_asksPayer || payer == _me || !_peopleOf(view).shared(_bookId);

  EntryPreview _draft(LedgerView view) {
    final scale = currencyScales[_currency]!;
    var money = Money(_currency, scale, BigInt.zero);
    try {
      final value = _calculator.evaluate();
      if (value.minor > BigInt.zero) money = value;
    } on DomainError {
      // An unfinished sum counts as nothing yet.
    }
    var fee = BigInt.zero;
    try {
      final paid = parseDisplay(
        _fee.text.trim(),
        _feeCurrency,
        currencyScales[_feeCurrency]!,
      );
      fee = _inBook(
        paid,
        _feeRate.text.trim().isEmpty && _feeCurrency == _currency
            ? _rate.text
            : _feeRate.text,
      );
    } on DomainError {
      // No fee.
    }
    final counted = _counted(
      _type,
      _inBook(money, _rate.text),
      fee,
      _excludeStats,
      _excludeBudget,
    );
    final chosen = _chosen;
    final category = chosen == null
        ? null
        : view.find('category', chosen)?.name;
    final note = noteLine(_note.text), kind = _typeLabels[_type] ?? '';
    final old = _isEditing ? _originalPayload : null;
    final mineOnly = widget.app.lens.of(view)?.who != null;
    ({String day, BigInt spent, BigInt budget})? before;
    if (old != null && old['money'] != null && old['business_date'] is String) {
      final flags = old['flags'] as Map? ?? const {};
      BigInt report(Object? money, Object? reporting) => _inBook(
        Money.fromJson(money),
        (reporting as Map?)?['rate'] as String? ?? '',
      );
      final oldFee = old['fee'] as Map?;
      final was = _counted(
        old['bill_type'],
        report(old['money'], old['reporting']),
        oldFee == null
            ? BigInt.zero
            : report(oldFee['money'], oldFee['reporting']),
        flags['exclude_from_statistics'] == true,
        flags['exclude_from_budget'] == true,
      );
      before = (
        day: old['business_date']! as String,
        spent: mineOnly && !_countsForMe(view, _payerWas)
            ? BigInt.zero
            : was.spent,
        budget: was.budget,
      );
    }
    return EntryPreview(
      book: _bookId,
      day: _day,
      spent: mineOnly && !_countsForMe(view, _payer)
          ? BigInt.zero
          : counted.spent,
      says: _toWhom(view),
      budget: counted.budget,
      type: _type,
      title: note.isNotEmpty ? note : category ?? kind,
      detail: note.isNotEmpty ? category : null,
      amount: MoneyFormat.listed(
        _preferences,
        money,
        _type,
        bookCurrency: _bookCurrency,
      ),
      yuan: _preferences.hideAmounts ? 0 : _plain(money),
      replaces: _isEditing ? _entityId : null,
      before: before,
    );
  }

  void _publish(EntryPreview draft) {
    final preview = widget.preview;
    if (preview == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _current && !_finished) preview.value = draft;
    });
  }

  // ---------- 金额 ----------

  Widget _shaking(Widget child) => TweenAnimationBuilder<double>(
    key: ValueKey('entry-shake-$_shakes'),
    tween: Tween(begin: _shakes == 0 ? 1.0 : 0.0, end: 1.0),
    duration: FlowMotion.of(context, FlowMotion.base),
    builder: (context, v, child) => Transform.translate(
      offset: Offset(math.sin(v * math.pi * 6) * 8 * (1 - v), 0),
      child: child,
    ),
    child: child,
  );

  Widget? _eye() => !_preferences.hideAmounts
      ? null
      : IconButton(
          key: const Key('entry-reveal-amounts'),
          tooltip: _revealAmounts ? '隐藏这次输入的金额' : '显示这次输入的金额',
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(() => _revealAmounts = !_revealAmounts),
          icon: Icon(
            _revealAmounts
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            size: 20,
            color: context.ft.ink2,
          ),
        );

  static String? _sumOf(ExactCalculator calculator) {
    final expression = calculator.expression;
    return calculator.preview ??
        (RegExp(r'[+-]$').hasMatch(expression)
            ? ExactCalculator(
                currency: calculator.currency,
                scale: calculator.scale,
                initial: expression.substring(0, expression.length - 1),
              ).preview
            : null);
  }

  /// 整数金额不写小数。
  static String _short(Money money) =>
      money.display().replaceFirst(RegExp(r'\.0+$'), '');

  static String _grouped(String number) => number.replaceFirstMapped(
    RegExp(r'^-?\d+'),
    (m) => MoneyFormat.whole(BigInt.parse(m[0]!)),
  );

  /// 金额旁边的小字：算式，或者折成账本币种是多少。
  String _besideAmount(ExactCalculator calculator, {bool sum = false}) {
    if (_concealAmounts) return '';
    final expression = calculator.expression;
    if (expression.contains(RegExp('[+-]'))) {
      return sum
          ? '= ${_grouped(_sumOf(calculator) ?? '…')}'
          : expression.replaceAll('-', '−');
    }
    if (_side != null && !sum) return '';
    if (_currency == _bookCurrency) return '';
    try {
      final book = _inBook(_calculator.evaluate(), _rate.text);
      if (book > BigInt.zero) {
        return '合 ${_words.money(book)} $_bookCurrency';
      }
    } on DomainError {
      // Nothing to convert yet.
    }
    return _currency;
  }

  PulseWords get _words =>
      PulseWords(_preferences, _bookCurrency!, currencyScales[_bookCurrency]!);

  /// 手机：左边写着正在填的是什么，右边是键盘正在填的那个数。
  Widget _figure(LedgerView view) {
    final t = context.ft;
    final side = _side;
    final calculator = side == null ? _calculator : _sideCalculator(side);
    final expression = calculator.expression;
    final sums = expression.contains(RegExp('[+-]'));
    final chosen = _chosen;
    final category = chosen == null ? null : view.find('category', chosen);
    final parent = category?.payload['parent_id'];
    final what = side != null
        ? _sideOf(side).label
        : _twoAccounts
        ? _typeLabels[_type]!
        : category == null
        ? '选个分类'
        : [
            if (parent is String) view.find('category', parent)?.name,
            category.name,
          ].nonNulls.join(' · ');
    final beside = _besideAmount(calculator);
    double heft = 0;
    if (!_concealAmounts && side == null) {
      try {
        heft = _plain(_calculator.evaluate());
      } on DomainError {
        // Unfinished.
      }
    }
    final weight = FlowHeft.amount(heft);
    return _shaking(
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    what,
                    key: const Key('entry-what'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FlowText.title.copyWith(
                      color: side != null || what == '选个分类' ? t.ink2 : t.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (beside.isNotEmpty)
                    Text(
                      beside,
                      key: sums ? const Key('entry-expression') : null,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.caption.copyWith(
                        color: t.ink2,
                        fontFeatures: FlowText.tabular,
                      ),
                    ),
                ],
              ),
            ),
            ?_eye(),
            const SizedBox(width: FlowSpace.x3),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .58,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  _concealAmounts
                      ? '••••'
                      : expression.isEmpty
                      ? '0'
                      : _grouped(sums ? _sumOf(calculator) ?? '…' : expression),
                  key: sums && beside.isNotEmpty
                      ? const Key('entry-sum')
                      : const Key('entry-expression'),
                  maxLines: 1,
                  style: FlowText.entry.copyWith(
                    color: expression.isEmpty ? t.ink3 : t.ink,
                    fontWeight: weight.value < FontWeight.w500.value
                        ? FontWeight.w500
                        : weight,
                    fontFeatures: FlowText.tabular,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 分类 ----------

  Widget _categories(LedgerView view) {
    final t = context.ft;
    final categories = [
      for (final c in view.categories)
        if (c.payload['kind'] == _type && !c.effectiveArchived) c,
    ];
    final roots = [
      for (final c in categories)
        if (c.payload['parent_id'] == null) c,
    ];
    if (roots.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '这个账本还没有分类。',
                style: FlowText.bodySmall.copyWith(color: t.ink2),
              ),
            ),
            FtTextAction('去添加', onPressed: _busy ? null : _manage),
          ],
        ),
      );
    }
    final chosen = _chosen;
    final selected = chosen == null ? null : view.find('category', chosen);
    final root = selected == null
        ? null
        : selected.payload['parent_id'] as String? ?? selected.id;
    final columns = !_wide
        ? 5
        : roots.length <= 10 && roots.every((c) => c.name.length <= 3)
        ? 10
        : 8;
    // Books brought over from other apps can have dozens of categories: two
    // rows with the usual ones, the rest behind “更多”.
    final many = roots.length > columns * 2;
    var shown = roots;
    if (many && !_allCategories) {
      final uses = _habit.uses;
      final order = [...roots]
        ..sort((a, b) {
          if (a.id == root || b.id == root) return a.id == root ? -1 : 1;
          final used = (uses[b.id] ?? 0).compareTo(uses[a.id] ?? 0);
          return used != 0 ? used : roots.indexOf(a) - roots.indexOf(b);
        });
      final top = {for (final c in order.take(columns * 2 - 1)) c.id};
      shown = [
        for (final c in roots)
          if (top.contains(c.id)) c,
      ];
    }
    final icons = _preferences.showCategoryIcons;
    Widget cell({
      required String label,
      required bool on,
      required VoidCallback tap,
      Widget? leading,
      Key? key,
      Color? color,
    }) => Semantics(
      selected: on,
      button: true,
      child: InkWell(
        key: key,
        overlayColor: FtDrop.overlay(context),
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(FlowRadius.pill),
        onTap: _busy ? null : tap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _wide ? 38 : 42),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (leading != null) ...[leading, const SizedBox(height: 4)],
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: FlowText.body.copyWith(
                    height: 1.2,
                    color: color ?? (on ? t.picked : t.ink),
                    fontWeight: on ? FontWeight.w500 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth / columns;
        return FtDrop(
          selected: root,
          onSelected: _busy
              ? null
              : (id) => _pickCategory(chosen == id ? null : id as String),
          height: icons ? null : 38,
          ground: _wide ? t.surface : null,
          child: Wrap(
            children: [
              for (final c in shown)
                SizedBox(
                  width: width,
                  child: FtDropSpot(
                    value: c.id,
                    child: cell(
                      key: ValueKey('entry-category-${c.id}'),
                      label: c.name,
                      on: c.id == root,
                      // A second tap takes the choice back.
                      tap: () => _pickCategory(chosen == c.id ? null : c.id),
                      leading: icons
                          ? FtGlyph.of(
                              c.name,
                              glyph: c.payload['glyph'] as String?,
                              size: FtGlyphSize.small,
                            )
                          : null,
                    ),
                  ),
                ),
              if (many)
                SizedBox(
                  width: width,
                  child: cell(
                    key: const Key('entry-category-more'),
                    label: _allCategories ? '收起' : '更多',
                    on: false,
                    color: t.ink2,
                    tap: () => setState(() => _allCategories = !_allCategories),
                    leading: icons
                        ? FtGlyph(
                            '',
                            icon: _allCategories
                                ? Icons.expand_less_rounded
                                : Icons.more_horiz_rounded,
                            size: FtGlyphSize.small,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 分类下面那一行：选了分类是它的小类；还空着时是常记的账，点一下整笔填好。
  Widget? _strip(LedgerView view) {
    final chosen = _chosen;
    final selected = chosen == null ? null : view.find('category', chosen);
    final root = selected == null
        ? null
        : selected.payload['parent_id'] as String? ?? selected.id;
    final List<Widget> items;
    if (root != null) {
      items = [
        for (final c in view.categories)
          if (c.payload['parent_id'] == root && !c.effectiveArchived)
            FtChoice(
              c.name,
              key: ValueKey('entry-category-${c.id}'),
              selected: c.id == chosen,
              onTap: _busy
                  ? null
                  : () => _pickCategory(c.id == chosen ? root : c.id),
            ),
      ];
    } else if (_type == 'expense' &&
        !_categoryPicked &&
        _calculator.expression.isEmpty &&
        _note.text.trim().isEmpty) {
      items = [
        for (final usual in _habit.usual.take(6))
          if (usual.money.currency == _currency)
            FtChoice(
              usual.note,
              key: ValueKey('entry-usual-${usual.note}'),
              detail: _preferences.hideAmounts
                  ? null
                  : _grouped(_short(usual.money)),
              onTap: _busy ? null : () => _pickUsual(usual),
            ),
      ];
      if (items.isNotEmpty) {
        items.insert(
          0,
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Text(
              '常记',
              style: FlowText.caption.copyWith(color: context.ft.ink2),
            ),
          ),
        );
      }
    } else {
      return null;
    }
    if (items.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: _wide
          ? Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: items,
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(spacing: 6, children: items),
            ),
    );
  }

  // ---------- 格子 ----------

  /// 一个数：手机上点开后用下面的键盘填，电脑上直接在格子里打。
  Widget _number(String side, String key, String label, {String hint = ''}) {
    final field = _sideOf(side).field;
    return _wide
        ? FtInputCell(
            label: label,
            fieldKey: Key(key),
            controller: field,
            hint: hint,
            number: true,
            obscure: _concealAmounts,
            onChanged: (_) => setState(() {}),
            onSubmit: _stepBack,
          )
        : FtCell(
            key: Key(key),
            label: label,
            value: field.text.isEmpty || !_concealAmounts ? field.text : '••••',
            empty: hint,
            active: _side == side,
            onTap: _busy ? null : () => _openSide(side),
          );
  }

  Widget _row(List<Widget> cells) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: cells[i]),
        ],
      ],
    ),
  );

  Widget _boardCell(
    String board,
    String key,
    String label,
    String? value, [
    String empty = '',
  ]) => FtCell(
    key: Key(key),
    label: label,
    value: value,
    empty: empty,
    active: _board == board,
    onTap: _busy ? null : () => _open(board),
  );

  List<Widget> _money(LedgerView view) {
    final far = _accountCurrency(_to);
    final cross = _twoAccounts && far != null && far != _currency;
    final original = _originalPayload['transfer_fx'] as Map?;
    final kept =
        cross &&
        original != null &&
        original['rate'] == _transferRate.text.trim();
    return [
      if (cross || _twoAccounts && _target.text.isNotEmpty)
        _row([
          _number(
            'target',
            'entry-target-money',
            '到账金额（${far ?? '转入币种'}）',
            hint: '到了多少',
          ),
          if (cross)
            _number(
              'transferRate',
              'entry-transfer-rate',
              '1 $_currency 合多少 $far',
              hint: '填汇率',
            ),
        ]),
      if (kept)
        _hint('沿用原汇率（${original['rate_date']} · ${original['rate_source']}）'),
      if (_currency != _bookCurrency && _type != 'balance_adjustment')
        _row([
          _number(
            'rate',
            'entry-rate',
            '1 $_currency 合多少 $_bookCurrency',
            hint: '填汇率，折成账本的币种',
          ),
        ]),
    ];
  }

  Widget _hint(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
    child: Text(
      text,
      style: FlowText.captionSmall.copyWith(color: context.ft.ink2),
    ),
  );

  Widget _accounts() {
    final swap = SizedBox(
      width: 44,
      child: _type != 'transfer'
          ? Icon(Icons.arrow_forward_rounded, size: 18, color: context.ft.ink2)
          : IconButton(
              key: const Key('entry-swap'),
              tooltip: '对调',
              onPressed: _busy ? null : () => setState(_swapAccounts),
              icon: const Icon(Icons.swap_horiz_rounded),
            ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: _boardCell(
              'from',
              'entry-from-account',
              '从',
              _accountName(_from),
              '选账户',
            ),
          ),
          swap,
          Expanded(
            child: _boardCell(
              'to',
              'entry-to-account',
              '到',
              _accountName(_to),
              '选账户',
            ),
          ),
        ],
      ),
    );
  }

  bool get _hasTime =>
      _showField('time', _preferences.billTimeEnabled, _time != null);
  bool get _hasCurrency => _showField(
    'currency',
    _preferences.multiCurrencyEnabled,
    _currency != _bookCurrency,
  );
  bool get _hasDiscount =>
      _type == 'expense' &&
      _showField(
        'discount',
        _preferences.discountEnabled,
        _discount.text.isNotEmpty,
      );
  bool get _hasFlags => _showField(
    'flags',
    _preferences.billFlagsEnabled,
    _excludeStats || _excludeBudget,
  );

  List<Widget> _cells(LedgerView view) {
    final names = [
      for (final id in _tags)
        view.find('tag', id)?.name ?? _createdTags[id]?.name ?? '原有标签',
    ];
    final filled = [
      if (_type == 'expense' && _discount.text.trim().isNotEmpty)
        _concealAmounts ? '优惠' : '优惠 ${_discount.text.trim()}',
      if (_twoAccounts && _fee.text.trim().isNotEmpty)
        _concealAmounts ? '手续费' : '手续费 ${_fee.text.trim()}',
      if (_bookCurrency != null && _currency != _bookCurrency) _currency,
      if (_time != null) _time!.format(context),
      if (_excludeStats) '不计入收支',
      if (_excludeBudget) '不计入预算',
    ];
    final offers = [
      if (_hasDiscount) '优惠',
      if (_twoAccounts) '手续费',
      if (_hasTime) '时间',
      if (_hasCurrency) '币种',
      if (_hasFlags) '不计入',
    ];
    final many = _booksFor(view).length > 1;
    final cells = [
      if (many)
        _boardCell(
          'book',
          'entry-book',
          '记到',
          view.find('book', _bookId)?.name,
        ),
      _boardCell('date', 'entry-date', '日期', _dayLabel()),
      if (_showAssets && !_twoAccounts) _accountCell(view),
      if (_showField('tags', _preferences.tagsEnabled, _tags.isNotEmpty))
        _boardCell(
          'tags',
          'entry-tags',
          '标签',
          names.isEmpty ? null : names.join('、'),
          '选标签',
        ),
      if (view.epoch != null &&
          _showField(
            'images',
            _preferences.billImagesEnabled,
            _attachments.isNotEmpty,
          ))
        _boardCell(
          'images',
          'entry-images',
          '图片',
          _attachments.isEmpty ? null : '${_attachments.length} 张',
          '加图片',
        ),
      _boardCell(
        'more',
        'entry-more',
        '更多',
        filled.isEmpty
            ? null
            : filled.length == 1
            ? filled.single
            : '已填 ${filled.length} 项',
        offers.isEmpty ? '其他' : offers.take(2).join('、'),
      ),
    ];
    final payer = switch (_payerCell(view)) {
      final cell? => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: cell,
      ),
      _ => null,
    };
    if (_wide || cells.length <= 3) return [?payer, _row(cells)];
    final first = many && cells.length > 5 ? 3 : 2;
    return [_row(cells.sublist(0, first)), ?payer, _row(cells.sublist(first))];
  }

  Widget _noteCell() => FtInputCell(
    label: '备注',
    fieldKey: const Key('entry-note'),
    controller: _note,
    focusNode: _noteFocus,
    hint: '买了什么、和谁一起，都可以写',
    lines: _wide ? 3 : 4,
    aside: !_wide,
    fill: _wide,
    maxLength: 2000,
    onChanged: (_) => setState(() {}),
    onSubmit: _canSave ? () => _submit(false) : null,
  );

  // ---------- 选择板 ----------

  Widget? _boardOf(LedgerView view) => switch (_board) {
    'book' => EntryBoard(
      onDone: () => _open(null),
      title: const Text('记到哪本账'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final book in _booksFor(view))
            EntryPickRow(
              book.name,
              key: ValueKey('entry-pick-book-${book.id}'),
              value: switch (book.payload['currency'] as String) {
                'CNY' => null,
                final currency => MoneyFormat.currencyName(currency),
              },
              selected: book.id == _bookId,
              onTap: () => _setBook(view, book.id),
            ),
        ],
      ),
    ),
    'date' => EntryBoard(
      onDone: () => _open(null),
      title: Row(
        spacing: 6,
        children: [
          for (final (i, word) in const ['今天', '昨天', '前天'].indexed)
            FtChoice(
              word,
              selected: _day == _back(i),
              onTap: () => _setDay(_back(i)),
            ),
        ],
      ),
      child: EntryDateBoard(
        day: _day,
        today: _today(),
        spent: _spentByDay(view),
        mondayFirst: _preferences.weekStartsMonday,
        onPick: _setDay,
        onFar: _date,
      ),
    ),
    'account' => _accountBoard(
      view,
      switch (_type) {
        'income' => '存到哪个账户',
        'balance_adjustment' => '调整哪个账户',
        _ => '从哪个账户付',
      },
      _account,
      (v) {
        _account = v;
        // Money from an account of mine is money I paid.
        if (v != null && _payer == null && _asksPayer) _payer = _me;
        if (_type != 'balance_adjustment' || v == null) return;
        final currency = Money.fromJson(
          view.find('account', v)!.payload['opening'],
        ).currency;
        if (_currency != currency) {
          _currency = currency;
          _adjustmentTarget.clear();
        }
      },
      none: _type == 'balance_adjustment' ? null : '不关联账户',
      matching: _type != 'balance_adjustment',
    ),
    'from' => _accountBoard(
      view,
      '从哪个账户转',
      _from,
      (v) => _from = v,
      kinds: _fromKinds,
    ),
    'to' => _accountBoard(
      view,
      '转到哪个账户',
      _to,
      (v) => _to = v,
      kinds: _toKinds,
      matching: false,
    ),
    'feeAccount' => _accountBoard(
      view,
      '手续费从哪个账户扣',
      _feeAccount,
      (v) {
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
      },
      none: '转出账户',
      matching: false,
      then: 'more',
    ),
    'payer' => EntryBoard(
      onDone: () => _open(null),
      title: Text(_type == 'income' ? '谁收的' : '谁付的'),
      child: EntryPayerBoard(
        controller: widget.app.people,
        people: _peopleOf(view),
        bookId: _bookId,
        selected: _payer,
        onPick: _pickPayer,
      ),
    ),
    'tags' => EntryBoard(
      onDone: () => _open(null),
      title: const Text('可以选几个'),
      child: EntryTagBoard(
        view: view,
        bookId: _bookId,
        selected: _tags,
        created: _createdTags,
        canCreate: view.canCreate('tag', _bookId),
        onToggle: _useTag,
        onCreate: _createTag,
      ),
    ),
    'images' => EntryBoard(
      onDone: () => _open(null),
      title: const Text('小票、实物都可以'),
      child: _images(view),
    ),
    'more' => EntryBoard(
      onDone: () => _open(null),
      title: const Text('不常用的都在这里'),
      child: _more(view),
    ),
    _ => null,
  };

  Widget _accountBoard(
    LedgerView view,
    String title,
    String? value,
    void Function(String?) change, {
    String? none,
    bool matching = true,
    Set<String>? kinds,
    String? then,
  }) => EntryBoard(
    onDone: () => setState(() => _board = then),
    title: Text(title),
    child: EntryAccountBoard(
      view: view,
      accounts: _accountChoices(value, matching: matching, kinds: kinds),
      selected: value,
      none: none,
      money: (money) => money.currency == _bookCurrency
          ? MoneyFormat.plain(_preferences, money)
          : '${money.currency} ${MoneyFormat.plain(_preferences, money)}',
      onPick: (id) => setState(() {
        change(id);
        _board = then;
        _changed();
      }),
      onManage: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => AssetsPage(app: widget.app, space: widget.space),
        ),
      ),
    ),
  );

  Widget _line({
    required String title,
    required Widget trailing,
    VoidCallback? onTap,
    Key? key,
  }) => InkWell(
    key: key,
    borderRadius: BorderRadius.circular(FlowRadius.control),
    onTap: _busy ? null : onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: FlowText.body.copyWith(color: context.ft.ink),
              ),
            ),
            trailing,
          ],
        ),
      ),
    ),
  );

  Widget _flag(
    String key,
    String title,
    bool value,
    void Function(bool) change,
  ) {
    void set(bool next) => setState(() {
      change(next);
      _changed();
    });
    return _line(
      key: Key(key),
      title: title,
      onTap: () => set(!value),
      trailing: Switch(value: value, onChanged: _busy ? null : set),
    );
  }

  Widget _more(LedgerView view) {
    final t = context.ft;
    final value = FlowText.body.copyWith(color: t.ink2);
    return Column(
      key: const Key('entry-more-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasDiscount)
          _row([
            _number('discount', 'entry-discount', '优惠', hint: '上面填实付，这里填省了多少'),
          ]),
        if (_twoAccounts) ...[
          _row([
            _number('fee', 'entry-fee', '手续费（$_feeCurrency）', hint: '没有'),
            FtCell(
              key: const Key('entry-fee-account'),
              label: '从哪个账户扣',
              value: _accountName(_feeAccount),
              empty: '转出账户',
              onTap: _busy ? null : () => _open('feeAccount'),
            ),
          ]),
          if (_feeCurrency != _bookCurrency)
            _row([
              _number(
                'feeRate',
                'entry-fee-rate',
                '手续费：1 $_feeCurrency 合多少 $_bookCurrency',
                hint: _feeCurrency == _currency ? '不填就用这笔的汇率' : '填汇率',
              ),
            ]),
          _hint('转账、还款和借贷本金不计入收支，手续费单独记为支出。'),
        ],
        const SizedBox(height: 4),
        if (_hasTime)
          _line(
            key: const Key('entry-time'),
            title: '时间',
            onTap: _pickTime,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_time?.format(context) ?? '不指定', style: value),
                if (_time != null)
                  IconButton(
                    tooltip: '清除时间',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _time = null;
                      _dateTimeEdited = true;
                      _changed();
                    }),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
          ),
        if (_hasCurrency)
          _line(
            title: '币种',
            trailing: DropdownButton<String>(
              key: const Key('entry-currency'),
              value: _currency,
              underline: const SizedBox.shrink(),
              style: FlowText.body.copyWith(color: t.ink),
              items: [
                for (final code in {
                  ..._preferredCurrencies,
                  ...currencyScales.keys,
                })
                  DropdownMenuItem(value: code, child: Text(code)),
              ],
              onChanged: _busy ? null : (v) => setState(() => _setCurrency(v!)),
            ),
          ),
        if (_hasFlags) ...[
          _flag(
            'entry-statistics-flag',
            '不计入收支',
            _excludeStats,
            (v) => _excludeStats = v,
          ),
          _flag(
            'entry-budget-flag',
            '不计入预算',
            _excludeBudget,
            (v) => _excludeBudget = v,
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FtTextAction(
              '管理分类和标签',
              key: const Key('entry-manage'),
              onPressed: _busy ? null : _manage,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _manage() async {
    if (!_current) return;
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
          initialBookId: _bookId,
          isCurrent: () => _current,
          sessionChanges: widget.app,
        ),
      ),
    );
  }

  Widget _images(LedgerView view) => FutureBuilder(
    future: widget.app.attachments(),
    builder: (context, snapshot) {
      final t = context.ft;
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
        scopeId: _bookId,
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
  );

  // ---------- 版面 ----------

  bool get _basic => const {'income', 'expense', 'transfer'}.contains(_type);

  Widget _kinds() => FtOptions<String>(
    options: [
      const FtOption('expense', '支出', key: Key('entry-type-expense')),
      const FtOption('income', '收入', key: Key('entry-type-income')),
      if (_showAssets || _preferences.assetsEnabled && _bookShowsAssets)
        const FtOption('transfer', '转账', key: Key('entry-type-transfer')),
    ],
    selected: _type,
    onSelected: _busy || _isEditing ? null : _changeType,
    height: _wide ? 40 : 44,
    inset: 13,
    ground: _wide ? context.ft.surface : null,
    style: FlowText.body,
  );

  bool get _bookShowsAssets =>
      _latest?.find('book', _bookId)?.payload['show_assets'] == true;

  List<Widget> _messages(LedgerView view) {
    final t = context.ft;
    return [
      if (!view.writable)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
          child: Text(
            '同步完成前只能存为草稿。',
            style: FlowText.caption.copyWith(color: t.ink2),
          ),
        ),
      if (_lost case final lost? when _error == null)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
          child: Semantics(
            liveRegion: true,
            child: Text(
              lost,
              key: const Key('entry-lost'),
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          ),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const Key('entry-error'),
              style: FlowText.caption.copyWith(color: t.danger),
            ),
          ),
        ),
    ];
  }

  Widget _adjustment() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FtInputCell(
          label: '现在实际有多少（$_currency）',
          fieldKey: const Key('entry-adjustment-target'),
          controller: _adjustmentTarget,
          hint: '欠款填负数',
          number: true,
          signed: true,
          big: true,
          obscure: _concealAmounts,
        ),
      ),
      _hint('保存时按现在的余额记一笔差额，不计入收支。'),
    ],
  );

  /// 手机：蓝色的顶、浮着的表、下面是键盘或选择板。
  Widget _phone(LedgerView view, EntryPreview draft) {
    final t = context.ft;
    final glass = context.glass != FtGlassMode.off;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 80;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final adjusting = _type == 'balance_adjustment';
    final board = typing && !const {'tags', 'more', 'payer'}.contains(_board)
        ? null
        : _boardOf(view);
    final hand = board != null
        ? SizedBox(
            key: const Key('entry-board'),
            height: typing ? 220 : EntryBoard.phoneHeight,
            child: board,
          )
        : adjusting
        ? Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
            child: FtButton(
              '保存余额调整',
              key: const Key('entry-key-保存'),
              expand: true,
              busy: _busy,
              onPressed: _canSave ? () => _submit(false) : null,
            ),
          )
        : typing
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: FtKeypad(
              onKey: _busy || _attachmentBusy ? null : _press,
              sums: _side == null || !_sideOf(_side!).rate,
              done: _side != null
                  ? '好了'
                  : _isEditing
                  ? '保存'
                  : '完成',
              onDone: _side != null || _canSave ? () => _submit(false) : null,
              again: _isEditing ? null : '再记',
              onAgain: _side == null && _canSave ? () => _submit(true) : null,
            ),
          );
    final sheet = Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!adjusting) _figure(view),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (adjusting)
                    _adjustment()
                  else if (_twoAccounts)
                    _accounts()
                  else ...[
                    _categories(view),
                    ?_strip(view),
                  ],
                  ..._money(view),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _noteCell(),
                  ),
                  ..._cells(view),
                ],
              ),
            ),
          ),
          ..._messages(view),
          if (hand != null) ...[
            Divider(height: 1, thickness: 1, color: t.line),
            hand,
          ],
        ],
      ),
    );
    return Column(
      children: [
        _header(view, draft, typing: typing),
        Expanded(
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: _overlap,
                child: ColoredBox(color: t.top),
              ),
              Positioned.fill(
                child: Padding(
                  padding: glass
                      ? EdgeInsets.fromLTRB(8, 0, 8, 8 + bottom)
                      : EdgeInsets.zero,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: glass ? t.surface : t.ground,
                      borderRadius: glass
                          ? BorderRadius.circular(FlowGlass.sheetRadius)
                          : const BorderRadius.vertical(
                              top: Radius.circular(FlowRadius.sheet),
                            ),
                      boxShadow: glass ? t.shadow : null,
                    ),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: glass ? 0 : bottom),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          glass ? FlowGlass.sheetRadius : FlowRadius.sheet,
                        ),
                        child: sheet,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static const _overlap = 24.0;

  Widget _header(LedgerView? view, EntryPreview? draft, {bool typing = false}) {
    final t = context.ft;
    final height = MediaQuery.sizeOf(context).height;
    final book = view?.find('book', _bookId);
    final figure = _preferences.showHomeSummary && height > 580 && !typing;
    final trace =
        _preferences.showHomeTrend &&
        !_preferences.hideAmounts &&
        height > 690 &&
        !typing;
    Widget? month;
    if (book != null && draft != null && (figure || trace)) {
      final looking = widget.app.lens.of(view!);
      final lens = looking != null && looking.adding.contains(_bookId)
          ? looking
          : LedgerLens.single(view, book);
      final (start, end) = periodBounds(_day, lens.monthStart);
      final before = businessDate(start).subtract(const Duration(days: 1));
      month = PulseBuilder(
        app: widget.app,
        space: widget.space,
        lens: lens,
        start: start,
        end: end,
        today: _today(),
        builder: (context, state) {
          final pulse = state.pulse == null ? null : draft.on(state.pulse!);
          return Column(
            verticalDirection: VerticalDirection.up,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (trace)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                  child: pulse == null
                      ? const SizedBox(height: 48)
                      : PulseTrace(
                          id: state.id ?? '',
                          pulse: pulse,
                          words: _words,
                          height: 48,
                          labels: false,
                          budget: _preferences.showHomeBudget && lens.plain,
                          before: '${before.month}月',
                          semanticLabel: '这个月的花销走势',
                        ),
                ),
              if (figure)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: FtTopFigure(
                    lead: '花了',
                    value: pulse == null ? '待核对' : _words.money(pulse.sum),
                    text: pulse == null
                        ? ' '
                        : _words.draft(pulse, draft, rooms: state.rooms),
                    size: 32,
                  ),
                ),
            ],
          );
        },
      );
    }
    return FtTopArea(
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    TextButton(
                      key: const Key('entry-cancel'),
                      onPressed: _busy ? null : _leave,
                      style: TextButton.styleFrom(
                        foregroundColor: t.onTop,
                        textStyle: FlowText.body,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('取消'),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: view == null
                            ? null
                            : _basic
                            ? _kinds()
                            : Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: Text(
                                  _typeLabels[_type] ?? '记一笔',
                                  style: FlowText.title.copyWith(
                                    color: t.onTop,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ?month,
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  /// 电脑：浮在流水右上角的一张卡片，选择板挂在它下面。
  Widget _desk(LedgerView view) {
    final adjusting = _type == 'balance_adjustment';
    final board = _boardOf(view);
    final cells = [
      if (_booksFor(view).length > 1) 'book',
      'date',
      if (_showAssets && !_twoAccounts) 'account',
      'tags',
      'images',
      'more',
    ];
    // The board hangs below the cell it belongs to.
    final spot = _board == 'feeAccount' || _board == 'payer'
        ? 'more'
        : _board == 'from'
        ? 'date'
        : _board;
    final at = cells.indexOf(spot ?? '') / (cells.length - 1);
    final done = _canSave ? () => _submit(false) : null;
    return _plates(
      card: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 18, 0),
            child: Row(
              children: [
                if (_basic)
                  _kinds()
                else
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      _typeLabels[_type] ?? '记一笔',
                      style: FlowText.title.copyWith(color: context.ft.ink),
                    ),
                  ),
                const Spacer(),
                _action('取消', const Key('entry-cancel'), _busy ? null : _leave),
                if (!_isEditing && !adjusting)
                  _action(
                    '再记',
                    const Key('entry-key-再记'),
                    _canSave ? () => _submit(true) : null,
                    tip: '记下这笔，接着记下一笔',
                  ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Ctrl+回车也可以',
                  child: FilledButton(
                    key: const Key('entry-key-保存'),
                    onPressed: done,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(70, 40),
                      textStyle: FlowText.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(_isEditing ? '保存' : '记下'),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (adjusting) ...[
                    _adjustment(),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _noteCell(),
                    ),
                  ] else ...[
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 37,
                            child: _shaking(
                              FtInputCell(
                                label: [
                                  '金额',
                                  _besideAmount(_calculator, sum: true),
                                ].where((s) => s.isNotEmpty).join('  '),
                                fieldKey: const Key('entry-expression'),
                                controller: _amountField,
                                focusNode: _amountFocus,
                                autofocus: !_isEditing,
                                hint: '0',
                                big: true,
                                fill: true,
                                number: true,
                                obscure: _concealAmounts,
                                trailing: _eye(),
                                onChanged: _typedAmount,
                                onSubmit: done,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(flex: 63, child: _noteCell()),
                        ],
                      ),
                    ),
                    if (_twoAccounts)
                      _accounts()
                    else ...[
                      const SizedBox(height: 6),
                      _categories(view),
                      ?_strip(view),
                    ],
                  ],
                  ..._money(view),
                  const SizedBox(height: 2),
                  ..._cells(view),
                ],
              ),
            ),
          ),
          ..._messages(view),
          if (_error != null || _lost != null || !view.writable)
            const SizedBox(height: 10),
        ],
      ),
      board: board,
      at: at.clamp(0, 1).toDouble(),
    );
  }

  Widget _action(String label, Key key, VoidCallback? onTap, {String? tip}) {
    final button = TextButton(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: context.ft.ink,
        textStyle: FlowText.body,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Text(label),
    );
    return tip == null ? button : Tooltip(message: tip, child: button);
  }

  Widget _plates({required Widget card, Widget? board, double at = 0}) => Align(
    alignment: Alignment.topRight,
    child: SafeArea(
      minimum: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      child: SizedBox(
        width: FlowLayout.form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              flex: 3,
              child: FtPlate(behind: widget.behind, child: card),
            ),
            if (board != null)
              Flexible(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment(at * 2 - 1, -1),
                    heightFactor: 1,
                    child: SizedBox(
                      key: const Key('entry-board'),
                      width: 380,
                      child: FtPlate(behind: widget.behind, child: board),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _message(String text) {
    final said = Padding(
      padding: const EdgeInsets.all(FlowSpace.x6),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: FlowText.body.copyWith(color: context.ft.ink2),
      ),
    );
    return _wide
        ? _plates(
            card: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                said,
                _action('关闭', const Key('entry-cancel'), _leave),
                const SizedBox(height: 12),
              ],
            ),
          )
        : Column(
            children: [
              _header(null, null),
              Expanded(child: Center(child: said)),
            ],
          );
  }

  Widget _body(BuildContext context, AsyncSnapshot<LedgerView> snapshot) {
    if (snapshot.hasError) return _message('账本没能打开，请返回后再试。');
    final view = snapshot.data;
    if (view == null) {
      return _wide
          ? const SizedBox.shrink()
          : Column(children: [_header(null, null), const Spacer()]);
    }
    _latest = view;
    _entryTimezone ??=
        view.find('book', _bookId)?.payload['timezone'] as String?;
    final book = view.find('book', _bookId);
    if (book == null) return _message('暂时打不开这个账本，没记完的内容已存为草稿。');
    if (_day.isEmpty) {
      _day = _today();
      if (widget.existing == null && widget.draft == null) {
        final source = _from ?? _account;
        _currency = source != null && view.find('account', source) != null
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
        _isEditing && view.find('bill', _entityId)?.editablePayload == null) {
      return _message('这笔账单关联了你无法查看的账户，或是暂不支持编辑的类型，请保留原记录。');
    }
    _readPayer(view);
    final draft = _draft(view);
    _publish(draft);
    return AbsorbPointer(
      absorbing: _busy,
      child: _wide ? _desk(view) : _phone(view, draft),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _stepBack();
    },
    child: AnimatedBuilder(
      animation: Listenable.merge([widget.app, widget.app.people]),
      builder: (context, _) {
        final body = _finished
            ? const SizedBox.shrink()
            : !_current
            ? _message('已切换到其他账号的数据，请关闭这个页面。')
            : StreamBuilder<LedgerView>(stream: _stream, builder: _body);
        // The card floats over the ledger; a phone gets a page of its own.
        return _wide
            ? Material(type: MaterialType.transparency, child: body)
            : Scaffold(backgroundColor: context.ft.ground, body: body);
      },
    ),
  );
}
