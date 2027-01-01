import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../core/network/api_failure.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/local/app_database.dart';
import '../../data/local/local_repository.dart';
import '../../data/sync/snapshot_protocol.dart';
import '../../data/sync/sync_engine.dart';
import '../../data/sync/sync_store.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/note_text.dart';
import '../../ui/ui.dart';
import '../shared/bill_line.dart';
import '../shared/day_slots.dart';

class SyncPage extends StatefulWidget {
  const SyncPage({required this.app, required this.engine, super.key});
  final AppController app;
  final SyncEngine engine;
  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  SyncStore get store => widget.engine.store;
  DataSpace? _space;
  SpaceSyncState? _state;
  List<StoredConflict> _conflicts = [];
  List<RecoveryBackup> _backups = [];
  Set<String> _moveConflicts = {};

  /// 还没传上去的，每样东西一条，最近改的在前。
  List<StoredOperation> _waiting = [];

  /// 有冲突的修改各是哪样东西。
  Map<String, StoredOperation> _operations = {};
  Stream<LedgerView>? _ledger;
  StreamSubscription<dynamic>? _databaseChanges;
  String? _watchedSpace;
  int _pending = 0;
  bool _busy = false;
  String? _message;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_identityChanged);
    _observeDatabase();
    _reload();
  }

  @override
  void dispose() {
    ++_generation;
    widget.app.removeListener(_identityChanged);
    unawaited(_databaseChanges?.cancel());
    super.dispose();
  }

  void _identityChanged() {
    _observeDatabase();
    if (widget.app.space?.id != _space?.id) {
      _reload();
    } else if (mounted) {
      setState(() {});
    }
  }

  void _observeDatabase() {
    final id = widget.app.space?.id;
    if (id == _watchedSpace) return;
    _watchedSpace = id;
    unawaited(_databaseChanges?.cancel());
    _databaseChanges = null;
    _ledger = id == null || !widget.app.space!.verified
        ? null
        : widget.app.ledger.watch(
            widget.app.space!,
            query: const LedgerQuery(includeArchived: true),
          );
    if (id == null) return;
    final db = store.db;
    _databaseChanges = db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            db.syncStates,
            db.syncConflicts,
            db.pendingOperations,
            db.syncRecoveryBackups,
          },
        )
        .watch()
        .listen(
          (_) {
            if (!mounted || _watchedSpace != id || widget.app.space?.id != id) {
              return;
            }
            // Drop cached server text immediately, before asynchronous rereads. Local
            // unsent input remains in the journal and the refreshed conflict list.
            setState(() => _conflicts = []);
            unawaited(
              _reload().catchError((Object _) {
                if (mounted && _watchedSpace == id) {
                  setState(() {
                    _conflicts = [];
                    _state = null;
                    _message = '同步资料读取失败，请重新打开后重试。';
                  });
                }
              }),
            );
          },
          onError: (Object _) {
            if (mounted && _watchedSpace == id) {
              setState(() {
                _conflicts = [];
                _state = null;
              });
            }
          },
        );
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    final space = widget.app.space;
    if (space?.id != _space?.id && mounted) {
      setState(() {
        _space = null;
        _state = null;
        _conflicts = [];
        _backups = [];
        _waiting = [];
        _operations = {};
        _pending = 0;
        _message = null;
      });
    }
    if (space == null || !space.verified) {
      if (mounted) {
        setState(() {
          _space = null;
          _state = null;
          _conflicts = [];
          _backups = [];
          _waiting = [];
          _operations = {};
          _pending = 0;
        });
      }
      return;
    }
    final state = await store.state(space);
    final conflicts = await store.conflicts(space);
    final backups = await store.recoveryBackups(space);
    final pending = await store.repository.pending(space);
    if (!mounted ||
        generation != _generation ||
        widget.app.space?.id != space.id) {
      return;
    }
    final chains = <(String, String), List<StoredOperation>>{};
    for (final operation in pending) {
      chains
          .putIfAbsent((operation.entityType, operation.entityId), () => [])
          .add(operation);
    }
    final moveOperations = {
      for (final chain in chains.values)
        if (_requiresMoveReview(chain))
          for (final operation in chain) operation.operationId,
    };
    final sending = pending
        .where((op) => {'queued', 'sending', 'retry'}.contains(op.state))
        .toList();
    setState(() {
      _space = space;
      _state = state;
      _conflicts = conflicts;
      _backups = backups;
      _moveConflicts = moveOperations;
      _pending = sending.length;
      _operations = {for (final op in pending) op.operationId: op};
      _waiting = {
        for (final op in sending) (op.entityType, op.entityId): op,
      }.values.toList().reversed.toList();
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _message = '同步尚未完成，本机内容已保留。请核对网络、登录状态或恢复提示后重试。');
      }
    } finally {
      if (mounted) {
        await _reload();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<bool> _confirm(String title, String body) => showFtConfirm(
    context,
    title: title,
    message: body,
    confirm: '确认',
    danger: false,
  );

  Future<void> _synchronize() => _perform(() async {
    final report = await widget.engine.synchronize(
      SyncLease.capture(widget.app.identity!),
    );
    if (mounted) {
      setState(
        () => _message = report.conflicts > 0
            ? '同步已完成，${report.conflicts} 项修改需要你处理。'
            : report.pending > 0
            ? '已同步 ${report.applied} 项，剩余 ${report.pending} 项待继续。'
            : '已与服务器同步。',
      );
    }
  });

  Future<void> _startRecovery() async {
    final space = _space;
    final identity = widget.app.identity;
    if (space == null || identity == null) return;
    final generation = identity.sessionGeneration;
    if (!await _confirm(
      '准备恢复资料',
      '本机完整备份会保留。接下来退出当前设备并重新登录，再下载服务器资料；原有账单不会自动重复提交。',
    )) {
      return;
    }
    await _perform(() async {
      await store.requireRebuild(space, 'user_requested');
      await identity.rotateClientForRecovery(
        expectedSpaceId: space.id,
        expectedGeneration: generation,
      );
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _finishRecovery() async {
    final lease = SyncLease.capture(widget.app.identity!);
    if (!await _confirm(
      '从服务器恢复',
      '校验完整快照后替换当前资料，原来的本机备份和草稿继续保留。恢复完成后请核对备份中的差异记录。',
    )) {
      return;
    }
    await _perform(() async {
      lease.check();
      await widget.engine.rebuildFromServer(lease);
      if (mounted) {
        setState(() => _message = '资料已恢复。请打开下方恢复备份，核对服务器缺少或内容不同的记录。');
      }
    });
  }

  Future<void> _resolve(StoredConflict conflict, bool keepMine) async {
    final lease = SyncLease.capture(widget.app.identity!);
    await _perform(() async {
      final operations = await store.repository.pending(lease.space);
      final operation = operations
          .where((op) => op.operationId == conflict.operationId)
          .firstOrNull;
      if (operation == null || operation.state != 'rejected') {
        throw const ApiFailure('not_found', '这项修改已隔离保留或已处理，可复制内容后重新录入。');
      }
      final chain = operations
          .where(
            (op) =>
                op.entityType == operation.entityType &&
                op.entityId == operation.entityId,
          )
          .toList();
      final command = syncObject(jsonDecode(chain.last.operationJson));
      if (keepMine &&
          (_requiresMoveReview(chain) || conflict.code == 'entity_moved')) {
        throw const ApiFailure(
          'move_repreview_required',
          '账本移动需要重新选择目标并预览，不能直接重新提交旧移动。请先核对当前服务器记录，本机输入可复制保留。',
        );
      }
      final response = await widget.engine.currentForConflict(lease, operation);
      final event = decodeSyncEvent(response['event']);
      if (event.entityType != operation.entityType ||
          event.entityId != operation.entityId) {
        throw const FormatException('Conflict entity changed');
      }
      if (keepMine &&
          (response['editable_payload'] == null ||
              event.deleted ||
              event.scopeId != conflict.scopeId ||
              command['action'] == 'create')) {
        throw const ApiFailure(
          'not_editable',
          '此记录已删除、不可完整编辑或与新增记录重名。请复制本机内容，在账单编辑中核对后另存。',
        );
      }
      if (!mounted) return;
      if (!await _confirm(
        keepMine ? '保留我的修改' : '使用服务器版本',
        keepMine
            ? '将以刚刚读取的服务器版本为基准重新提交本机修改；如果再次发生冲突，会继续保留并提示。'
            : '将放弃这项记录尚未提交的本机修改，使用刚刚读取的服务器版本。',
      )) {
        return;
      }
      lease.check();
      if (keepMine) {
        await store.resolveWithNewCommand(
          lease.space,
          conflict.operationId,
          QueuedCommand(
            operationId: const Uuid().v4(),
            scopeId: conflict.scopeId,
            entityType: operation.entityType,
            entityId: operation.entityId,
            action: command['action'] as String,
            baseRevision: event.revision,
            payload: syncObject(jsonDecode(conflict.localJson)),
          ),
        );
        await widget.engine.synchronize(lease);
      } else {
        await store.acceptServerVersion(
          lease.space,
          conflict.operationId,
          event,
        );
      }
    });
  }

  Future<void> _reviewBackup(RecoveryBackup backup) => _perform(() async {
    final space = _space!;
    final differences = await store.recoveryDifferences(space, backup);
    if (!mounted || widget.app.space?.id != space.id) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => RecoveryReviewPage(
          app: widget.app,
          spaceId: space.id,
          differences: differences,
        ),
      ),
    );
  });

  Widget _conflict(StoredConflict conflict, bool online, bool recovery) {
    final t = context.ft;
    final open = online && !recovery;
    // Not mine to change: the only way on is to take what the server has.
    final refused =
        conflict.code == 'bill_not_yours' || conflict.code.startsWith('payer.');
    final leaving = conflict.code == 'book_leaving';
    final choice =
        refused ||
        leaving ||
        {
          'revision_conflict',
          'entity_moved',
          'entity_deleted',
        }.contains(conflict.code);
    final moved =
        _moveConflicts.contains(conflict.operationId) ||
        conflict.code == 'entity_moved';
    final keep = (conflict.code == 'revision_conflict' || leaving) && !moved;
    final mine = _record(syncObject(jsonDecode(conflict.localJson)));
    final theirs = conflict.serverJson == null
        ? null
        : _record(syncObject(jsonDecode(conflict.serverJson!)));
    return Column(
      key: ValueKey('conflict-${conflict.operationId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtPad(
          top: FlowSpace.x3,
          child: Text(
            conflict.code == 'scope_revoked'
                ? '这个账本你已经没有权限，内容保留在本机'
                : conflict.code == 'revision_conflict'
                ? '两台设备都改过它，点一边就留那一边'
                : conflict.code == 'entity_deleted'
                ? '别的设备上已经删掉了它'
                : conflict.code == 'bill_not_yours'
                ? '这笔归别人管，你的修改没有生效'
                : refused
                ? '付款人写得不对，你的修改没有生效'
                : leaving
                ? '有人正在退出这本账，等搬完再试一次'
                : moved
                ? '它在别的设备上移到了别的账本'
                : '这项修改服务器没有接受',
            style: FlowText.bodySmall.copyWith(color: t.ink2),
          ),
        ),
        FtVersus(
          sides: [
            _side(
              '这台设备上',
              mine,
              keep ? '留这个' : '',
              keep && open ? () => _resolve(conflict, true) : null,
              ValueKey('keep-mine-${conflict.operationId}'),
            ),
            if (choice)
              _side(
                '服务器上',
                theirs ??
                    _Record(refused ? '原来的样子' : '别的设备改过的', note: '点了会先去读最新的'),
                refused ? '放弃我的修改' : '留这个',
                open ? () => _resolve(conflict, false) : null,
                ValueKey('keep-server-${conflict.operationId}'),
              ),
          ],
        ),
        if (moved)
          FtPad(
            child: Text(
              '请先看看服务器上的版本，再重新移动或编辑；本机内容可以复制保留。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          ),
        FtPad(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FtTextAction(
              '查看与复制',
              onPressed: () => _showCopy(
                context,
                '本机内容',
                conflict.localJson,
                app: widget.app,
                spaceId: _space!.id,
              ),
            ),
          ),
        ),
      ],
    );
  }

  FtVersusSide _side(
    String who,
    _Record record,
    String action,
    VoidCallback? onTap,
    Key key,
  ) {
    final preferences = widget.app.preferences.value;
    return FtVersusSide(
      key: key,
      who: who,
      title: record.title,
      note: record.note,
      amount: record.money == null
          ? ''
          : preferences.formatMoney(record.money!),
      yuan: preferences.hideAmounts || record.money == null
          ? 0
          : yuanOf(record.money!),
      action: action,
      onTap: onTap,
    );
  }

  // ---------- 界面 ----------

  bool get _recovery => _state?.status == 'recovery_required';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.app.autoSync, widget.app.preferences]),
    builder: (context, _) => _space == null
        ? FtTopPage(
            title: '同步',
            figure: const FtTopFigure(lead: '登录后自动同步', text: '记的账会出现在你的其他设备上'),
            bottom: FtActionBar(
              button: FtButton(
                '登录',
                expand: true,
                onPressed: () => Navigator.pushNamed(context, '/account'),
              ),
            ),
            children: [if (_message != null) _said()],
          )
        : StreamBuilder<LedgerView>(
            stream: _ledger,
            builder: (context, snapshot) => _page(snapshot.data),
          ),
  );

  Widget _said() =>
      FtBanner(message: _message!, key: const Key('sync-message'));

  Widget _page(LedgerView? view) {
    final online = widget.app.canSync && !_busy;
    final newClient =
        _state != null && _state!.clientId != widget.app.identity?.clientId;
    return FtTopPage(
      title: '同步',
      figure: _figure(),
      picture: view == null ? null : _stems(view),
      bottom: !_recovery
          ? null
          : FtActionBar(
              button: newClient
                  ? FtButton(
                      '从服务器恢复',
                      expand: true,
                      busy: _busy,
                      onPressed: online ? _finishRecovery : null,
                    )
                  : FtButton(
                      '保留备份并重新登录',
                      expand: true,
                      busy: _busy,
                      onPressed: !_busy ? _startRecovery : null,
                    ),
            ),
      children: [
        if (_message != null) _said(),
        if (widget.app.autoSync.failing && !_recovery)
          FtBanner(
            key: const Key('sync-why'),
            message: '上次同步没有完成',
            action: '看看原因',
            onAction: () => Navigator.pushNamed(context, '/diagnostics'),
          ),
        FtSplit(
          columns: [
            [
              if (_conflicts.isNotEmpty)
                FtBlock(
                  '留哪一个',
                  note: '${_conflicts.length} 项',
                  children: [
                    for (final conflict in _conflicts)
                      _conflict(conflict, online, _recovery),
                  ],
                ),
              if (_waiting.isNotEmpty || _conflicts.isEmpty) _list(view),
              if (!_recovery)
                FtDoing(
                  children: [
                    FtButton.quiet(
                      '现在同步一次',
                      key: const Key('sync-now'),
                      busy: _busy,
                      onPressed: online ? _synchronize : null,
                    ),
                  ],
                ),
            ],
            [
              FtBlock(
                _recovery ? '接下来会怎样' : '什么时候同步',
                children: [
                  _say(
                    _recovery
                        ? '这台设备的账已经留了一份备份。${newClient ? '接着从服务器换成完整的账' : '先重新登录，再从服务器换成完整的账'}，换好以后在下面核对备份里有没有少的。恢复完成前账单不能修改，没记完的内容仍会保存。'
                        : '记的账会在几秒内自动传上去；回到应用时和每隔一分钟也会检查一次。没有网络时照样能记，联网后再传。',
                  ),
                ],
              ),
              if (_backups.isNotEmpty)
                FtBlock(
                  '恢复前的备份',
                  note: '不会自动记回账本',
                  children: [
                    for (final backup in _backups)
                      FtLine(
                        title: _localDate(backup.createdAt),
                        amount: '看看少了什么',
                        onTap: !_busy ? () => _reviewBackup(backup) : null,
                      ),
                  ],
                ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _say(String text) => FtPad(
    top: FlowSpace.x1,
    child: Text(
      text,
      style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
    ),
  );

  Widget _figure() {
    final last = widget.app.autoSync.lastSynced;
    final offline = !widget.app.canSync;
    final unit = _waiting.every((op) => op.entityType == 'bill') ? '笔' : '项';
    if (_recovery) {
      return const FtTopFigure(lead: '需要恢复', text: '这台设备的账已经备份好了');
    }
    if (_conflicts.isNotEmpty) {
      return FtTopFigure(
        lead: '要你选',
        value: '${_conflicts.length}',
        unit: '项',
        text: _pending == 0 ? '其他的都同步好了' : '还有 $_pending 项等着同步',
      );
    }
    if (_busy) {
      return FtTopFigure(
        lead: '正在同步',
        value: _pending == 0 ? '' : '$_pending',
        unit: _pending == 0 ? null : unit,
        text: '几秒钟就好',
      );
    }
    if (_pending > 0) {
      return FtTopFigure(
        lead: '等着同步',
        value: '$_pending',
        unit: unit,
        text: offline ? '先存在这台设备上，联网后自动传' : '马上就会自动传上去',
      );
    }
    if (offline) {
      return const FtTopFigure(lead: '现在离线', text: '照样可以记账，联网后自动同步');
    }
    return FtTopFigure(
      lead: '都同步好了',
      text: last == null ? '之后记的账也会自动传上去' : '上次同步 ${_localDate(last)}，之后也会自动来',
    );
  }

  /// 最近二十五天的账，还没传上去的是空心的，要选的那几笔突出来。
  Widget _stems(LedgerView view) {
    const days = 25;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final first = today.subtract(const Duration(days: days - 1));
    final hidden = widget.app.preferences.value.hideAmounts;
    final late = {
      for (final op in _waiting)
        if (op.entityType == 'bill') op.entityId,
    };
    final clash = {
      for (final conflict in _conflicts)
        if (_operations[conflict.operationId] case final op?
            when op.entityType == 'bill')
          op.entityId,
    };
    final marked = clash.isNotEmpty ? clash : late;
    return FtStems(
      slots: days,
      ticks: {
        for (var i = 0; i < days; i += 6)
          i: _dayName(first.add(Duration(days: i)), i == 0),
      },
      hollow: marked.isNotEmpty && clash.isEmpty,
      label: marked.isEmpty
          ? '最近二十五天的账，都同步好了'
          : '最近二十五天的账，突出的${marked.length}笔${clash.isEmpty ? '还没同步' : '要你选'}',
      stems: [
        for (final bill in view.bills)
          if (_slot(bill, first, days) case final slot?)
            (
              slot: slot,
              size: DaySlots.sizeOf(
                yuanOf(Money.fromJson(bill.payload['money'])),
                flat: hidden,
              ),
              strong: marked.isEmpty || marked.contains(bill.id),
            ),
      ],
    );
  }

  static int? _slot(LedgerEntity bill, DateTime first, int days) {
    final day = bill.brief.day;
    if (day == null) return null;
    final slot = businessDate(day).difference(first).inDays;
    return slot < 0 || slot >= days ? null : slot;
  }

  static String _dayName(DateTime day, bool first) =>
      first || day.day <= 6 ? '${day.month}月${day.day}日' : '${day.day}日';

  static const _shown = 20;

  Widget _list(LedgerView? view) {
    final late = _waiting.isNotEmpty;
    final synced = late || view == null
        ? const <LedgerEntity>[]
        : ([...view.bills.where((bill) => bill.brief.day != null)]
                ..sort((a, b) => b.brief.day!.compareTo(a.brief.day!)))
              .take(5)
              .toList();
    return FtBlock(
      late ? '还没传上去的' : '最近的账',
      note: late
          ? _waiting.length > _shown
                ? '先列 $_shown 项'
                : null
          : synced.isEmpty
          ? null
          : '都在服务器上了',
      children: [
        if (late)
          for (final op in _waiting.take(_shown)) _late(view, op)
        else if (synced.isEmpty)
          _say(view == null ? '正在读取…' : '还没有账')
        else
          for (final bill in synced) _bill(view!, bill),
      ],
    );
  }

  Widget _bill(LedgerView view, LedgerEntity bill) => BillLine(
    view: view,
    bill: bill,
    preferences: widget.app.preferences.value,
    currency:
        view.find('book', bill.scopeId)?.payload['currency'] as String? ??
        'CNY',
    dense: FlowLayout.isWide(context),
  );

  Widget _late(LedgerView? view, StoredOperation op) {
    final entity = view?.find(op.entityType, op.entityId);
    if (view != null &&
        entity != null &&
        op.entityType == 'bill' &&
        !entity.deleted) {
      return _bill(view, entity);
    }
    final kind = switch (op.entityType) {
      'bill' => '账单',
      'book' => '账本',
      'category' => '分类',
      'tag' => '标签',
      'account' => '账户',
      'budget' => '预算',
      _ => '记录',
    };
    final gone =
        entity?.deleted ??
        syncObject(jsonDecode(op.operationJson))['action'] == 'delete';
    final name = entity?.name ?? '';
    return FtLine(
      title: name.isEmpty ? kind : name,
      note: name.isEmpty ? '' : kind,
      amount: gone ? '已删除' : '',
    );
  }
}

bool _requiresMoveReview(List<StoredOperation> chain) {
  final scopes = <Object?>{};
  for (final operation in chain) {
    final command = syncObject(jsonDecode(operation.operationJson));
    if (command['move'] != null) return true;
    scopes.add(command['scope_id']);
  }
  return scopes.length > 1;
}

class RecoveryReviewPage extends StatelessWidget {
  const RecoveryReviewPage({
    required this.app,
    required this.spaceId,
    required this.differences,
    super.key,
  });
  final AppController app;
  final String spaceId;
  final List<Map<String, Object?>> differences;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: app,
    builder: (context, _) {
      final current = app.space?.id == spaceId;
      return FtTopPage(
        title: '核对恢复备份',
        maxWidth: FlowLayout.readable,
        figure: !current
            ? null
            : differences.isEmpty
            ? const FtTopFigure(lead: '没有少', text: '备份和现在的账一致')
            : FtTopFigure(
                lead: '不一样的',
                value: '${differences.length}',
                unit: '项',
                text: '点开可以复制原来的内容',
              ),
        children: [
          if (!current)
            const FtEmpty(title: '账号已切换，请返回当前账号。')
          else if (differences.isEmpty)
            const FtEmpty(title: '备份中的记录与当前资料一致。')
          else
            FtBlock(
              '恢复前的记录',
              children: [
                for (final row in differences)
                  FtListItem(
                    title: _recordLabel(
                      syncObject(row['local']),
                      hidden: app.preferences.value.hideAmounts,
                    ),
                    subtitle: switch (row['difference']) {
                      'missing' => '服务器中缺少此记录',
                      'deleted' => '服务器已删除此记录',
                      _ => '内容与服务器不同',
                    },
                    onTap: () => _showCopy(
                      context,
                      '恢复前的记录',
                      const JsonEncoder.withIndent('  ').convert(row),
                      app: app,
                      spaceId: spaceId,
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// 一条记录的样子：名字、日期、金额，能读出多少算多少。
final class _Record {
  _Record(this.title, {this.note = '', this.money});
  final String title, note;
  final Money? money;
}

_Record _record(Map<String, Object?> raw) {
  final event = raw['event'];
  if (event is Map<String, Object?>) {
    return event['data'] == null
        ? _Record('服务器已删除此记录')
        : _record(syncObject(event['data']));
  }
  final payload = raw['payload'];
  final data = payload is Map<String, Object?> ? payload : raw;
  final words = [
    data['name'],
    if (data['note'] is String) noteLine(data['note']! as String),
  ].whereType<String>().where((v) => v.isNotEmpty).toList();
  final day = data['business_date'];
  Money? money;
  try {
    if (data['money'] != null) money = Money.fromJson(data['money']);
  } on Object {
    // An unreadable amount is left out; 查看与复制 still has all of it.
  }
  final date = day is String && day.isNotEmpty ? day : '';
  return _Record(
    words.isNotEmpty
        ? words.join(' · ')
        : money != null || date.isNotEmpty
        ? '账单'
        : '已保留记录，可查看完整内容',
    note: date,
    money: money,
  );
}

String _recordLabel(Map<String, Object?> raw, {required bool hidden}) {
  final record = _record(raw), money = record.money;
  return [
    record.title,
    if (record.note.isNotEmpty) record.note,
    if (money != null) hidden ? '••••' : '${money.currency} ${money.display()}',
  ].join(' · ');
}

String _localDate(DateTime value) {
  final d = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

Future<void> _showCopy(
  BuildContext context,
  String title,
  String content, {
  required AppController app,
  required String spaceId,
}) => showDialog<void>(
  context: context,
  builder: (context) => AnimatedBuilder(
    animation: app,
    builder: (context, _) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 600,
        child: app.space?.id == spaceId
            ? SingleChildScrollView(child: SelectableText(content))
            : const Text('账号已切换，此内容已隐藏。'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: app.space?.id != spaceId
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: content));
                  if (context.mounted) Navigator.pop(context);
                },
          child: const Text('复制内容'),
        ),
      ],
    ),
  ),
);
