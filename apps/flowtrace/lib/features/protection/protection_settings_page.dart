import 'package:flutter/material.dart';

import '../../ui/ui.dart';

import 'protection_controller.dart';

class ProtectionSettingsPage extends StatefulWidget {
  const ProtectionSettingsPage({required this.controller, super.key});
  final ProtectionController controller;
  @override
  State<ProtectionSettingsPage> createState() => _ProtectionSettingsPageState();
}

class _ProtectionSettingsPageState extends State<ProtectionSettingsPage> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _validation;
  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save({bool disable = false}) async {
    if (!disable && _next.text != _confirm.text) {
      setState(() => _validation = '两次输入的保护密码不一致。');
      return;
    }
    setState(() => _validation = null);
    final current = _current.text, next = _next.text;
    _current.clear();
    _next.clear();
    _confirm.clear();
    final saved = disable
        ? await widget.controller.disable(current)
        : await widget.controller.setPassword(next, currentPassword: current);
    if (!mounted) return;
    if (saved) {
      showFtToast(context, disable ? '已关闭本机保护。' : '本机保护密码已保存。');
    }
  }

  Widget _field(String key, String label, TextEditingController editor) =>
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TextField(
          key: Key(key),
          controller: editor,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 128,
          enabled: !widget.controller.busy,
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      final enabled = controller.enabled;
      return FtPage(
        title: '打开时要密码',
        maxWidth: 540,
        figure: FtTopFigure(
          lead: !controller.supported
              ? '这台设备用不了'
              : enabled
              ? '开着'
              : '没开',
          text: controller.supported ? '打开和切回来时先遮住账单，没记完的都还在' : '当前设备暂不支持应用保护。',
          inline: false,
        ),
        actions: [
          if (controller.supported && enabled)
            IconButton(
              key: const Key('protection-lock-now'),
              tooltip: '立即锁定',
              onPressed: controller.busy ? null : controller.lock,
              icon: const Icon(Icons.lock_outline_rounded),
            ),
        ],
        children: [
          if (controller.supported) ...[
            FtSectionHeader(enabled ? '更改密码' : '设置保护密码'),
            FtPad(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (enabled)
                    _field('protection-current-password', '当前本机保护密码', _current),
                  _field('protection-new-password', '新保护密码（8–128个字符）', _next),
                  _field('protection-confirm-password', '再次输入新保护密码', _confirm),
                  if (_validation != null || controller.error != null)
                    FtBanner(
                      message: _validation ?? controller.error!,
                      danger: true,
                    ),
                  const SizedBox(height: FlowSpace.x5),
                  FtButton(
                    enabled ? '更改保护密码' : '开启本机保护',
                    key: const Key('protection-save-password'),
                    busy: controller.busy,
                    onPressed: controller.busy || !controller.ready
                        ? null
                        : () => _save(),
                  ),
                  if (enabled)
                    FtButton.danger(
                      '验证当前密码并关闭保护',
                      key: const Key('protection-disable'),
                      onPressed: controller.busy
                          ? null
                          : () => _save(disable: true),
                    ),
                ],
              ),
            ),
          ],
          FtPad(
            top: FlowSpace.x6,
            child: Text(
              '只对这台设备生效，只挡住屏幕，不会加密账单。能读到这台设备上文件或浏览器资料的人，仍然可能看到账单。',
              style: FlowText.caption.copyWith(color: context.ft.ink2),
            ),
          ),
        ],
      );
    },
  );
}
