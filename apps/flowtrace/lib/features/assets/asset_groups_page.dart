import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../domain/assets/asset_config.dart';
import '../../ui/ui.dart';
import 'asset_configuration_controller.dart';

class AssetGroupsPage extends StatefulWidget {
  const AssetGroupsPage({required this.app, required this.space, super.key});
  final AppController app;
  final DataSpace space;
  @override
  State<AssetGroupsPage> createState() => _AssetGroupsPageState();
}

class _AssetGroupsPageState extends State<AssetGroupsPage> {
  late final _controller = AssetConfigurationController(
    widget.app,
    widget.space,
  );
  @override
  void initState() {
    super.initState();
    _controller.load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _edit([AssetGroup? group]) async {
    final name = TextEditingController(text: group?.name ?? '');
    final order = TextEditingController(text: '${group?.sortOrder ?? 0}');
    final form = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => !_controller.current
            ? const AlertDialog(content: Text('已切换到其他账号，请关闭这个窗口。'))
            : AlertDialog(
                scrollable: true,
                title: Text(group == null ? '添加分组' : '编辑分组'),
                content: SizedBox(
                  width: 440,
                  child: Form(
                    key: form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextFormField(
                          controller: name,
                          maxLength: 80,
                          decoration: const InputDecoration(labelText: '分组名称'),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? '请输入名称'
                              : null,
                        ),
                        TextFormField(
                          controller: order,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '排序'),
                          validator: (value) {
                            final n = int.tryParse(value ?? '');
                            return n == null || n < 0 || n > 2147483647
                                ? '请输入有效的非负整数'
                                : null;
                          },
                        ),
                        if (_controller.message != null)
                          Text(_controller.message!),
                        PendingAssetOperations(_controller),
                      ],
                    ),
                  ),
                ),
                actions: [
                  FtButton.text(
                    '返回',
                    onPressed: _controller.busy
                        ? null
                        : () => Navigator.pop(context),
                  ),
                  FtButton(
                    '保存并确认',
                    busy: _controller.busy,
                    onPressed: _controller.busy
                        ? null
                        : () async {
                            if (!form.currentState!.validate()) return;
                            final saved = await _controller.perform((
                              lease,
                            ) async {
                              if (group == null) {
                                await _controller.repository.createGroup(
                                  lease,
                                  name: name.text.trim(),
                                  sortOrder: int.parse(order.text),
                                );
                              } else {
                                await _controller.repository.updateGroup(
                                  lease,
                                  group,
                                  name: name.text.trim(),
                                  sortOrder: int.parse(order.text),
                                );
                              }
                            });
                            if (saved &&
                                context.mounted &&
                                _controller.current) {
                              Navigator.pop(context);
                            }
                          },
                  ),
                ],
              ),
      ),
    );
    // Route transition finishes before disposing controllers used by TextFields.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    name.dispose();
    order.dispose();
  }

  Future<void> _delete(AssetGroup group) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AssetConfigConfirmation(
        controller: _controller,
        title: '删除空分组？',
        content: group.name,
      ),
    );
    if (remove == true) {
      await _controller.perform((lease) async {
        await _controller.repository.deleteGroup(lease, group.id);
      });
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final t = context.ft;
      final groups =
          _controller.sections[AssetConfigSection.groups]?.groups ??
          <AssetGroup>[];
      return FtPage(
        title: '账户分组',
        actions: [
          IconButton(
            tooltip: '联网刷新',
            onPressed: _controller.busy ? null : _controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        children: !_controller.current
            ? const [FtEmpty(title: '已切换到其他账号', message: '请返回当前账本。')]
            : _controller.loading
            ? const []
            : [
                Padding(
                  padding: ftPagePadding(context, top: 4, bottom: 16),
                  child: Text(
                    '分组只属于你。联网保存后就能把账户放进去；空分组会保留，还有账户的分组不能删。',
                    style: FlowText.caption.copyWith(color: t.ink2),
                  ),
                ),
                if (_controller.message != null)
                  Padding(
                    padding: ftPagePadding(context, bottom: 12),
                    child: Text(
                      _controller.message!,
                      style: FlowText.caption.copyWith(color: t.ink),
                    ),
                  ),
                if (_controller.busy)
                  Padding(
                    padding: ftPagePadding(context, bottom: 8),
                    child: const LinearProgressIndicator(minHeight: 3),
                  ),
                PendingAssetOperations(_controller),
                if (groups.isNotEmpty)
                  FtGroup(
                    children: [
                      for (final group in groups)
                        FtListItem(
                          key: ValueKey('asset-group-${group.id}'),
                          leading: FtGlyph.of(
                            group.name,
                            size: FtGlyphSize.small,
                          ),
                          title: group.name,
                          subtitle: '排序 ${group.sortOrder}',
                          onTap: _controller.busy ? null : () => _edit(group),
                          trailing: IconButton(
                            tooltip: '删除空分组',
                            onPressed: _controller.busy
                                ? null
                                : () => _delete(group),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: t.ink2,
                            ),
                          ),
                        ),
                    ],
                  ),
                Padding(
                  padding: ftPagePadding(context, top: 20),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FtButton.quiet(
                      '添加分组',
                      icon: Icons.add_rounded,
                      onPressed: _controller.busy ? null : _edit,
                    ),
                  ),
                ),
              ],
      );
    },
  );
}
