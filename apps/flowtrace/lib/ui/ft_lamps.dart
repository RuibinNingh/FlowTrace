import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_band.dart';
import 'ft_drop.dart';

/// 一盏灯：亮着就是可以。
@immutable
final class FtLamp {
  const FtLamp(
    this.value,
    this.tag, {
    required this.on,
    required this.says,
    this.fixed = false,
  });
  final Object value;

  /// 灯下面的两个字。
  final String tag;
  final bool on;

  /// 读屏念的全名。
  final String says;

  /// 现在不能改。
  final bool fixed;
}

/// 一排灯，哪些能做一眼看出来。放在 [FtTopArea] 里。
///
/// 给出 [onToggle] 后点一盏就开或关；也可以按住沿着这排滑，松开才改。
class FtLamps extends StatelessWidget {
  const FtLamps({required this.lamps, this.onToggle, super.key});
  final List<FtLamp> lamps;
  final ValueChanged<Object>? onToggle;

  static const _gap = 2.0;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final height = FtBand.heightOf(context);
    final duration = FlowMotion.of(context, FlowMotion.base);
    const end = Radius.circular(FlowRadius.band), inner = Radius.circular(3);
    void toggle(Object value) {
      if (lamps.any((lamp) => lamp.value == value && !lamp.fixed)) {
        onToggle!(value);
      }
    }

    final style = FlowText.caption.copyWith(height: 16 / 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FtDrop(
          selected: null,
          onSelected: onToggle == null ? null : toggle,
          outset: 5,
          radius: FlowRadius.band + 4,
          picture: true,
          child: SizedBox(
            height: height,
            child: Row(
              children: [
                for (final (i, lamp) in lamps.indexed) ...[
                  if (i > 0) const SizedBox(width: _gap),
                  Expanded(
                    child: FtDropSpot(
                      key: ValueKey(lamp.value),
                      value: lamp.value,
                      child: Semantics(
                        button: onToggle != null,
                        toggled: lamp.on,
                        enabled: onToggle != null && !lamp.fixed,
                        label: lamp.says,
                        child: InkWell(
                          overlayColor: FtDrop.overlay(context),
                          splashFactory: NoSplash.splashFactory,
                          onTap: onToggle == null || lamp.fixed
                              ? null
                              : () => toggle(lamp.value),
                          child: AnimatedContainer(
                            duration: duration,
                            curve: FlowMotion.ease,
                            height: height,
                            decoration: BoxDecoration(
                              color: t.onTop.withValues(
                                alpha: lamp.on ? 1 : .2,
                              ),
                              borderRadius: BorderRadius.horizontal(
                                left: i == 0 ? end : inner,
                                right: i == lamps.length - 1 ? end : inner,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: FlowSpace.x3),
        ExcludeSemantics(
          child: Row(
            children: [
              for (final (i, lamp) in lamps.indexed) ...[
                if (i > 0) const SizedBox(width: _gap),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      lamp.tag,
                      maxLines: 1,
                      style: style.copyWith(
                        color: lamp.on ? t.onTop : t.onTop2,
                        fontWeight: lamp.on ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
