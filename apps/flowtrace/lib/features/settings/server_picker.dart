import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/server_address.dart';
import '../../ui/ui.dart';

/// Used in settings and before login. Editing a URL never changes the active
/// server until the user saves it.
class ServerPicker extends StatefulWidget {
  const ServerPicker({
    super.key,
    required this.controller,
    this.inSettings = false,
  });

  final AppController controller;
  final bool inSettings;

  @override
  State<ServerPicker> createState() => _ServerPickerState();
}

class _ServerPickerState extends State<ServerPicker> {
  AppController get app => widget.controller;
  String get active =>
      app.space?.server.toString() ?? ServerAddress.officialUrl;
  late String _lastActive;
  late bool _custom;
  late final TextEditingController _address;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Capture before a change even when we're built behind another route.
    _lastActive = active;
    _custom = active != ServerAddress.officialUrl;
    _address = TextEditingController(
      text: _custom ? active : app.lastCustomServer,
    );
    app.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Settings has one unsaved input. An uncommitted server address must
    // veto an update, including one requested from a different browser tab.
    if (widget.inSettings) {
      app.registerUpdateParticipant(
        this,
        route: ModalRoute.of(context),
        prepare: () async =>
            !_saving && (!_custom || _address.text.trim() == active),
      );
    }
  }

  void _sync() {
    if (active != _lastActive) {
      _lastActive = active;
      _custom = active != ServerAddress.officialUrl;
      _address.text = _custom ? active : app.lastCustomServer ?? '';
      _error = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    if (widget.inSettings) app.unregisterUpdateParticipant(this);
    app.removeListener(_sync);
    _address.dispose();
    super.dispose();
  }

  Future<void> _save(String url) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await app.setServerAddress(url);
      if (!mounted) return;
      final official = active == ServerAddress.officialUrl;
      setState(() {
        _custom = !official;
        _address.text = _custom ? active : app.lastCustomServer ?? '';
      });
      showFtToast(context, official ? '已切换到官方服务器。' : '地址已保存，已切换到这个服务器。');
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '保存失败，请稍后重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _choose(bool custom) {
    if (_custom == custom) return;
    if (!custom && active != ServerAddress.officialUrl) {
      _save(ServerAddress.officialUrl);
      return;
    }
    setState(() {
      _custom = custom;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pending = _custom && _address.text.trim() != active;
    final t = context.ft;
    return Padding(
      padding: ftPagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: FtSegmented<bool>(
              segments: const [(false, '官方服务器'), (true, '自建服务器')],
              selected: _custom,
              onChanged: _saving ? null : _choose,
            ),
          ),
          const SizedBox(height: FlowSpace.x3),
          if (_custom) ...[
            TextField(
              key: const Key('server-address'),
              controller: _address,
              enabled: !_saving,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _save(_address.text),
              decoration: InputDecoration(
                labelText: '服务器地址',
                hintText: 'https://your-server.example',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: FlowSpace.x2),
          ],
          if (!_custom || pending)
            Text(
              '当前使用 $_lastActive',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          if (_custom)
            Text(
              '不同服务器的账号和账单分开保存。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          const SizedBox(height: FlowSpace.x3),
          Align(
            alignment: Alignment.centerLeft,
            child: pending || _saving
                ? FtButton(
                    '保存地址',
                    key: const Key('save-server'),
                    busy: _saving,
                    onPressed: () => _save(_address.text),
                  )
                : FtButton.quiet(
                    app.checkingConnection ? '正在检查…' : '检查连接',
                    onPressed: app.checkingConnection
                        ? null
                        : app.checkConnection,
                  ),
          ),
          if (!pending && app.connectionMessage != null)
            Text(
              app.connectionMessage!,
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
        ],
      ),
    );
  }
}
