import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/local/app_database.dart';
import '../../ui/ui.dart';

/// 随手备注：不登录也能用的本机草稿。未登录时这是应用的首页。
class DraftsPage extends StatelessWidget {
  const DraftsPage({required this.controller, super.key});
  final AppController controller;

  Future<void> _edit(BuildContext context, [StoredDraft? draft]) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _DraftEditor(controller: controller, draft: draft),
    );
  }

  Future<void> _delete(BuildContext context, StoredDraft draft) async {
    final confirmed = await showFtConfirm(
      context,
      title: '删除这条备注？',
      message: '它还没有记入账本，删除后不能恢复。',
      confirm: '删除',
    );
    if (!confirmed) return;
    try {
      await controller.deleteDraft(draft.id);
    } catch (_) {
      if (context.mounted) showFtToast(context, '没能删除，备注仍保留。');
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => _scaffold(context),
  );

  Widget _scaffold(BuildContext context) {
    final t = context.ft;
    final identity = controller.identity;
    final status = identity == null
        ? null
        : controller.switchingSpace
        ? '正在打开你的账号…'
        : identity.online
        ? '已登录'
        : identity.account != null
        ? '离线，联网后需要重新登录'
        : '还没登录，备注只保存在这台设备上';
    return Scaffold(
      appBar: FtTopBar(
        title: '随手备注',
        actions: [
          IconButton(
            tooltip: '设置',
            key: const Key('open-settings'),
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          FtReadable(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (identity != null)
                  FtBanner(
                    message: '${identity.account?.username ?? '未登录'} · $status',
                    action: identity.online ? '管理账号' : '登录',
                    onAction: () => Navigator.pushNamed(context, '/account'),
                  ),
                Padding(
                  padding: ftPagePadding(context, top: 12, bottom: 4),
                  child: Text(
                    '想到就记，金额和分类以后再补。离线也能用。',
                    style: FlowText.caption.copyWith(color: t.ink2),
                  ),
                ),
                if (controller.drafts.isEmpty)
                  FtEmpty(
                    title: '还没有草稿',
                    message: '点下方“写一条”，先记下来。',
                    action: '写一条',
                    onAction: () => _edit(context),
                  )
                else ...[
                  FtSectionHeader(
                    '本机备注',
                    caption: '${controller.drafts.length} 条',
                  ),
                  for (final draft in controller.drafts)
                    FtLedgerRow(
                      key: ValueKey('draft-${draft.id}'),
                      title: draft.body.split('\n').first,
                      subtitle: '保存在这台设备上 · 还没记入账本',
                      onTap: () => _edit(context, draft),
                      trailing: IconButton(
                        tooltip: '删除草稿',
                        icon: Icon(Icons.delete_outline_rounded, color: t.ink2),
                        onPressed: () => _delete(context, draft),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('new-draft'),
        tooltip: '新建草稿',
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('写一条'),
      ),
    );
  }
}

class _DraftEditor extends StatefulWidget {
  const _DraftEditor({required this.controller, this.draft});
  final AppController controller;
  final StoredDraft? draft;

  @override
  State<_DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<_DraftEditor> {
  late final TextEditingController _text;
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;
  String? _savedId;
  String? _savedBody;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.draft?.body);
    _savedId = widget.draft?.id;
    _savedBody = widget.draft?.body;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.controller.registerUpdateParticipant(
      this,
      route: ModalRoute.of(context),
      prepare: _prepareUpdate,
    );
  }

  Future<bool> _prepareUpdate() async {
    if (_saving || !mounted) return false;
    final body = _text.text.trim();
    if (body == _savedBody || (body.isEmpty && (_savedBody ?? '').isEmpty)) {
      return true;
    }
    if (body.isEmpty || body.length > 2000) return false;
    final space = widget.controller.space;
    if (space == null) return false;
    _savedId = await widget.controller.repository.saveDraft(
      space,
      body,
      draftId: _savedId,
    );
    _savedBody = body;
    await widget.controller.reloadDrafts();
    return mounted &&
        widget.controller.space?.id == space.id &&
        _text.text.trim() == body;
  }

  @override
  void dispose() {
    widget.controller.unregisterUpdateParticipant(this);
    // The route's pop future completes before its exit animation. Keep the
    // editing controller alive until the actual sheet widget is unmounted.
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.saveDraft(_text.text, draftId: _savedId);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '没能保存，内容还在，请再试一次。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        x,
        0,
        x,
        MediaQuery.viewInsetsOf(context).bottom + FlowSpace.x6,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.draft == null ? '写一条备注' : '修改备注',
              style: FlowText.title.copyWith(color: t.ink),
            ),
            const SizedBox(height: FlowSpace.x2),
            Text(
              '只保存在这台设备上，不会记入账本。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
            const SizedBox(height: FlowSpace.x4),
            TextFormField(
              key: const Key('draft-body'),
              controller: _text,
              autofocus: true,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(hintText: '例如：午餐，稍后补金额和分类'),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? '先写一点内容' : null,
            ),
            if (_error != null) ...[
              Text(_error!, style: FlowText.caption.copyWith(color: t.danger)),
              const SizedBox(height: FlowSpace.x3),
            ],
            const SizedBox(height: FlowSpace.x2),
            FtButton(
              '保存',
              key: const Key('save-draft'),
              expand: true,
              busy: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
