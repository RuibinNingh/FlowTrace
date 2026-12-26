import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/people/people_models.dart';
import '../../ui/ui.dart';
import '../attachments/image_attachment_selector.dart';
import '../people/people_shell.dart';

typedef PhotoPicker = Future<Uint8List?> Function();

Future<Uint8List?> _pickPhoto() async =>
    (await const ImageAttachmentSelector().pick())?.bytes;

Widget _hint(BuildContext context, String text, {bool bad = false}) => Padding(
  padding: const EdgeInsets.only(top: FlowSpace.x2),
  child: Text(
    text,
    style: FlowText.caption.copyWith(
      color: bad ? context.ft.danger : context.ft.ink2,
      height: 1.5,
    ),
  ),
);

/// 改昵称。
class NameBoard extends StatefulWidget {
  const NameBoard({
    required this.app,
    required this.profile,
    required this.onDone,
    super.key,
  });
  final AppController app;
  final MyProfile profile;
  final VoidCallback onDone;
  @override
  State<NameBoard> createState() => _NameBoardState();
}

class _NameBoardState extends State<NameBoard> with PeopleDoing {
  late final _name = TextEditingController(text: widget.profile.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (await perform(() => widget.app.people.rename(name), done: '改好了')) {
      widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) => FtBoard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: FlowSpace.x2),
        FtInputCell(
          label: '昵称',
          controller: _name,
          fieldKey: const Key('profile-name'),
          maxLength: 20,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          onSubmit: _save,
        ),
        _hint(context, '一起记的人看到的是这个名字，登录名不变。'),
        const SizedBox(height: FlowSpace.x3),
        Align(
          alignment: Alignment.centerLeft,
          child: FtButton.quiet(
            '改好',
            key: const Key('profile-name-done'),
            busy: busy,
            onPressed: busy || _name.text.trim().isEmpty ? null : _save,
          ),
        ),
      ],
    ),
  );
}

/// 换头像：选一张照片，圈住要的部分。
class PhotoBoard extends StatefulWidget {
  const PhotoBoard({
    required this.app,
    required this.profile,
    required this.onDone,
    this.pick = _pickPhoto,
    super.key,
  });
  final AppController app;
  final MyProfile profile;
  final VoidCallback onDone;
  final PhotoPicker pick;
  @override
  State<PhotoBoard> createState() => _PhotoBoardState();
}

class _PhotoBoardState extends State<PhotoBoard> with PeopleDoing {
  final _crop = FtCropController();
  ui.Image? _image;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _choose() => perform(() async {
    final bytes = await widget.pick();
    if (bytes == null) return;
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      // Enough to zoom in on; a photo from a camera would fill the memory.
      getTargetSize: (width, height) {
        final most = math.max(width, height), part = math.min(1, 1600 / most);
        return ui.TargetImageSize(
          width: math.max(1, (width * part).round()),
          height: math.max(1, (height * part).round()),
        );
      },
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    if (!mounted) return frame.image.dispose();
    final before = _image;
    setState(() => _image = frame.image);
    before?.dispose();
  });

  Future<void> _save() async {
    final done = await perform(() async {
      final cut = await _crop.cut();
      if (cut == null) throw StateError('nothing to cut');
      await widget.app.people.setAvatar(cut);
    }, done: '头像换好了');
    if (done) widget.onDone();
  }

  Future<void> _remove() async {
    if (await perform(widget.app.people.removeAvatar, done: '用回笔迹了')) {
      widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image, me = widget.profile;
    final has = me.avatarVersion != null;
    return FtBoard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: FlowSpace.x3),
          if (image == null)
            Row(
              children: [
                faceOf(widget.app, me.userId, size: 76),
                const SizedBox(width: FlowSpace.x4),
                Expanded(
                  child: Text(
                    has ? '一起记的人看到的是这张照片。' : '没放照片时，按你的账号画一笔。每个人的都不一样，也不会变。',
                    style: FlowText.caption.copyWith(
                      color: context.ft.ink2,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            )
          else ...[
            Center(
              child: FtCrop(image: image, controller: _crop),
            ),
            Center(child: _hint(context, '拖动、放大，圈住要的部分')),
          ],
          const SizedBox(height: FlowSpace.x3),
          Wrap(
            spacing: FlowSpace.x2,
            runSpacing: FlowSpace.x2,
            children: [
              if (image != null)
                FtButton(
                  '用这张',
                  key: const Key('profile-photo-use'),
                  busy: busy,
                  onPressed: busy ? null : _save,
                ),
              FtButton.quiet(
                has || image != null ? '换一张照片' : '选一张照片',
                key: const Key('profile-photo-pick'),
                onPressed: busy ? null : _choose,
              ),
              if (has && image == null)
                FtButton.quiet(
                  '用回笔迹',
                  key: const Key('profile-photo-remove'),
                  onPressed: busy ? null : _remove,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 改密码。改好以后别的设备都要重新登录。
class PasswordBoard extends StatefulWidget {
  const PasswordBoard({required this.app, required this.onDone, super.key});
  final AppController app;
  final VoidCallback onDone;
  @override
  State<PasswordBoard> createState() => _PasswordBoardState();
}

class _PasswordBoardState extends State<PasswordBoard> with PeopleDoing {
  final _now = TextEditingController(), _next = TextEditingController();
  final _again = TextEditingController();
  bool _stop = false;
  String? _why;

  /// 改好以后还有几个 AI 能用；还没改时为 null。
  int? _left;

  @override
  void dispose() {
    _now.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final why = _now.text.isEmpty
        ? '先输现在的密码'
        : _next.text.length < 12
        ? '新密码至少 12 个字符'
        : _next.text != _again.text
        ? '两次输的不一样'
        : null;
    setState(() => _why = why);
    if (why != null) return;
    int? left;
    final done = await perform(() async {
      left = await widget.app.people.source!.changePassword(
        now: _now.text,
        next: _next.text,
        stopAi: _stop,
      );
    });
    if (!done || !mounted) return;
    _now.clear();
    _next.clear();
    _again.clear();
    setState(() => _left = left);
    try {
      await widget.app.identity?.loadOverview();
    } catch (_) {
      // Only the list of devices; it comes with the next visit.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_left case final left?) {
      return FtBoard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _hint(
              context,
              '改好了，其他设备都已经退出，要重新登录。'
              '${left > 0
                  ? '连着的 AI 还有 $left 个能用。'
                  : _stop
                  ? '连着的 AI 也都停了。'
                  : ''}',
            ),
            const SizedBox(height: FlowSpace.x3),
            Wrap(
              spacing: FlowSpace.x2,
              children: [
                FtButton.quiet(
                  '知道了',
                  key: const Key('password-seen'),
                  onPressed: widget.onDone,
                ),
                if (left > 0)
                  FtButton.quiet(
                    '去看看连着的 AI',
                    onPressed: () => Navigator.pushNamed(context, '/ai-access'),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    Widget field(String label, TextEditingController text, Key key) => Padding(
      padding: const EdgeInsets.only(top: FlowSpace.x2),
      child: FtInputCell(
        label: label,
        controller: text,
        fieldKey: key,
        obscure: true,
        onSubmit: busy ? null : _save,
      ),
    );
    return FtBoard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field('现在的密码', _now, const Key('password-now')),
          field('新密码，至少 12 个字符', _next, const Key('password-next')),
          field('再输一次新密码', _again, const Key('password-again')),
          FtSwitchItem(
            key: const Key('password-stop-ai'),
            title: '同时停掉连着的 AI',
            value: _stop,
            onChanged: busy ? null : (on) => setState(() => _stop = on),
          ),
          _hint(context, _why ?? '改好后，其他设备要重新登录，这台不用。', bad: _why != null),
          const SizedBox(height: FlowSpace.x3),
          Align(
            alignment: Alignment.centerLeft,
            child: FtButton.quiet(
              '改密码',
              key: const Key('password-done'),
              busy: busy,
              onPressed: busy ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}
