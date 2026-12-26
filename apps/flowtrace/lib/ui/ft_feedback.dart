import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';
import 'ft_glass.dart';
import 'ft_top.dart';

/// 空状态：一句标题、一句说明、最多一个主按钮（加一个文字按钮）。
class FtEmpty extends StatelessWidget {
  const FtEmpty({
    required this.title,
    this.label,
    this.message,
    this.action,
    this.onAction,
    this.secondary,
    this.onSecondary,
    this.actionKey,
    this.secondaryKey,
    super.key,
  });
  final String title;
  final String? label, message, action, secondary;
  final VoidCallback? onAction, onSecondary;
  final Key? actionKey, secondaryKey;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(x, 48, x, 64),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null) ...[
            Text(label!, style: FlowText.label.copyWith(color: t.ink2)),
            const SizedBox(height: FlowSpace.x3),
          ],
          Text(title, style: FlowText.leadSmall.copyWith(color: t.ink)),
          if (message != null) ...[
            const SizedBox(height: FlowSpace.x3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Text(
                message!,
                style: FlowText.body.copyWith(fontSize: 14, color: t.ink2),
              ),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: FlowSpace.x5),
            FtButton(action!, key: actionKey, onPressed: onAction),
          ],
          if (secondary != null) ...[
            const SizedBox(height: FlowSpace.x2),
            FtButton.text(
              secondary!,
              key: secondaryKey,
              onPressed: onSecondary,
            ),
          ],
        ],
      ),
    );
  }
}

/// 一页最后的说明小字：规则、去哪儿改。
class FtFoot extends StatelessWidget {
  const FtFoot(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      FlowSpace.page(context),
      FlowSpace.x5,
      FlowSpace.page(context),
      0,
    ),
    child: Text(
      text,
      style: FlowText.captionSmall.copyWith(color: context.ft.ink2),
    ),
  );
}

/// 页面顶部的提示横幅：“刚从钱迹导入 105 笔账单 · 撤销 · ×”。
class FtBanner extends StatelessWidget {
  const FtBanner({
    required this.message,
    this.action,
    this.onAction,
    this.onClose,
    this.danger = false,
    super.key,
  });
  final String message;
  final String? action;
  final VoidCallback? onAction, onClose;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(x, FlowSpace.x3, x, FlowSpace.x1),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: danger ? t.dangerWash(.1) : t.accentWash(.09),
          borderRadius: BorderRadius.circular(FlowRadius.control),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: FlowText.caption.copyWith(color: t.ink),
              ),
            ),
            if (action != null) FtTextAction(action!, onPressed: onAction),
            if (onClose != null)
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

/// 三段式步骤条：“1 选择文件 · 2 核对分类 · 3 确认导入”。
class FtStepBar extends StatelessWidget {
  const FtStepBar({required this.steps, required this.current, super.key});
  final List<String> steps;

  /// 当前步骤下标；等于 `steps.length` 表示全部完成。
  final int current;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: AnimatedContainer(
                    duration: FlowMotion.of(context, FlowMotion.base),
                    height: 3,
                    color: i < current
                        ? t.ink
                        : i == current
                        ? t.accent
                        : t.line,
                  ),
                ),
                const SizedBox(height: FlowSpace.x2),
                Text(
                  '${i + 1}　${steps[i]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.captionSmall.copyWith(
                    fontSize: 12,
                    color: i == current
                        ? t.ink
                        : i < current
                        ? t.ink2
                        : t.ink3,
                    fontWeight: i == current ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

enum FtProgressState { waiting, running, done }

/// 后台处理的逐项清单 + 细进度条（导入读取中）。
class FtProgressList extends StatelessWidget {
  const FtProgressList({required this.items, this.progress, super.key});
  final List<(String, FtProgressState)> items;

  /// 0–1；为 null 时显示不确定进度。
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: progress == null
              ? const LinearProgressIndicator()
              : TweenAnimationBuilder<double>(
                  tween: Tween(end: progress),
                  duration: FlowMotion.of(
                    context,
                    const Duration(milliseconds: 360),
                  ),
                  builder: (context, v, _) => LinearProgressIndicator(value: v),
                ),
        ),
        const SizedBox(height: FlowSpace.x4),
        for (final (label, state) in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  child: state == FtProgressState.done
                      ? Icon(Icons.check_rounded, size: 16, color: t.ink2)
                      : Center(
                          child: _Dot(
                            color: state == FtProgressState.running
                                ? t.ink
                                : t.ink3,
                            pulse: state == FtProgressState.running,
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Text(
                  label,
                  style: FlowText.body.copyWith(
                    fontSize: 14,
                    color: switch (state) {
                      FtProgressState.done => t.ink2,
                      FtProgressState.running => t.ink,
                      FtProgressState.waiting => t.ink3,
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Dot extends StatefulWidget {
  const _Dot({required this.color, required this.pulse});
  final Color color;
  final bool pulse;
  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Dot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final animate =
        widget.pulse && MediaQuery.maybeDisableAnimationsOf(context) != true;
    if (animate && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!animate) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 1.0, end: .3).animate(_c),
    child: Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    ),
  );
}

enum FtSyncState { synced, pending, syncing, offline, attention }

/// 同步状态：一个圆点 + 文字。只放在顶栏或侧栏，不在每行重复。
class FtSyncBadge extends StatelessWidget {
  const FtSyncBadge({
    required this.state,
    required this.text,
    this.brief = false,
    this.onTap,
    super.key,
  });
  final FtSyncState state;
  final String text;

  /// 地方小时只留圆点；要用户处理的才写“待处理”。完整的话照样读得出来。
  final bool brief;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final top = FtTopArea.covers(context);
    final color = switch (state) {
      _ when top => t.onTop.withValues(
        alpha: state == FtSyncState.offline ? .5 : 1,
      ),
      FtSyncState.synced => t.income,
      FtSyncState.pending || FtSyncState.syncing => t.ink3,
      FtSyncState.offline => t.ink3,
      FtSyncState.attention => t.danger,
    };
    return Semantics(
      button: onTap != null,
      label: '同步状态：$text',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(FlowRadius.pill),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: brief ? 10 : 6,
            vertical: 6,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Dot(
                color: color,
                pulse:
                    state == FtSyncState.syncing ||
                    state == FtSyncState.pending,
              ),
              if (!brief || state == FtSyncState.attention) ...[
                const SizedBox(width: 6),
                Text(
                  brief ? '待处理' : text,
                  style: FlowText.captionSmall.copyWith(
                    color: top
                        ? (state == FtSyncState.attention ? t.onTop : t.onTop2)
                        : state == FtSyncState.attention
                        ? t.danger
                        : t.ink2,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 轻提示（深色胶囊，3.2 秒）。可逆操作都带“撤销”。
void showFtToast(
  BuildContext context,
  String message, {
  String? action,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final wide = FlowLayout.isWide(context);
  final t = context.ft;
  // Only phones: on wide windows a toast stays paper, like dialogs.
  final glass = !wide && context.glass != FtGlassMode.off;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        persist: false,
        duration: const Duration(milliseconds: 3200),
        width: wide ? 420 : null,
        backgroundColor: glass ? t.ink.withValues(alpha: .86) : null,
        shape: glass ? const StadiumBorder() : null,
        action: action == null
            ? null
            : SnackBarAction(label: action, onPressed: onAction ?? () {}),
      ),
    );
}
