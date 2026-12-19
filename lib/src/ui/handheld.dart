import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:qr/qr.dart';

import 'theme.dart';

/// Zero-blur D-pad focus card tuned for Gizlet Mali-G31 handhelds.
///
/// Uses a crisp 2 px high-contrast border and a solid surface brightness step
/// instead of `InkWell` splashes, `AnimatedContainer`, or Gaussian `BoxShadow`.
class HandheldFocusCard extends StatefulWidget {
  const HandheldFocusCard({
    super.key,
    required this.child,
    required this.onActivate,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
    this.padding = const EdgeInsets.all(8),
    this.height,
    this.width,
    this.radius = 10,
    this.color = XmPalette.card,
    this.focusColor = XmPalette.cardFocus,
    this.borderColor = XmPalette.coral,
    this.unfocusedBorderColor = XmPalette.outline,
    this.borderWidth = 2,
    this.unfocusedBorderWidth = 1,
    this.gradient,
    this.ensureVisibleOnFocus = true,
  });

  final Widget child;
  final VoidCallback onActivate;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;
  final EdgeInsetsGeometry padding;
  final double? height;
  final double? width;
  final double radius;
  final Color color;
  final Color focusColor;
  final Color borderColor;
  final Color unfocusedBorderColor;
  final double borderWidth;
  final double unfocusedBorderWidth;
  final Gradient? gradient;
  final bool ensureVisibleOnFocus;

  @override
  State<HandheldFocusCard> createState() => _HandheldFocusCardState();
}

class _HandheldFocusCardState extends State<HandheldFocusCard> {
  bool _focused = false;

  void _onFocus(bool value) {
    if (_focused != value) {
      setState(() => _focused = value);
    }
    if (value && widget.ensureVisibleOnFocus && mounted) {
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: Duration.zero,
      );
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        duration: Duration.zero,
      );
    }
    widget.onFocusChange?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate();
            return null;
          },
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) {
            widget.onActivate();
            return null;
          },
        ),
      },
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onFocusChange: _onFocus,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivate,
          child: Container(
            width: widget.width,
            height: widget.height,
            padding: widget.padding,
            decoration: BoxDecoration(
              color: widget.gradient == null
                  ? (_focused ? widget.focusColor : widget.color)
                  : null,
              gradient: widget.gradient,
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(
                color: _focused
                    ? widget.borderColor
                    : widget.unfocusedBorderColor,
                width: _focused
                    ? widget.borderWidth
                    : widget.unfocusedBorderWidth,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Decorative animation wrapper isolated in a [RepaintBoundary] and throttled
/// to [fps] (default 20 FPS) so static sibling lists never repaint on vblank.
class HandheldThrottledAnimation extends StatefulWidget {
  const HandheldThrottledAnimation({
    super.key,
    required this.period,
    required this.builder,
    this.active = true,
    this.fps = 20,
    this.child,
  });

  final Duration period;
  final bool active;
  final int fps;
  final Widget? child;
  final Widget Function(BuildContext context, double phase, Widget? child)
  builder;

  @override
  State<HandheldThrottledAnimation> createState() =>
      _HandheldThrottledAnimationState();
}

class _HandheldThrottledAnimationState extends State<HandheldThrottledAnimation>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  Duration _lastEmit = Duration.zero;
  Duration _accumulated = Duration.zero;

  Duration get _frameInterval =>
      Duration(microseconds: (1000000 / widget.fps.clamp(1, 30)).round());

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (widget.active) _ticker.start();
  }

  @override
  void didUpdateWidget(HandheldThrottledAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_ticker.isActive) {
      _lastEmit = Duration.zero;
      _ticker.start();
    } else if (!widget.active && _ticker.isActive) {
      _accumulated += _lastEmit;
      _lastEmit = Duration.zero;
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (elapsed - _lastEmit < _frameInterval) return;
    _lastEmit = elapsed;
    final periodUs = widget.period.inMicroseconds;
    if (periodUs <= 0) return;
    final totalUs = (_accumulated + elapsed).inMicroseconds;
    _phase.value = (totalUs % periodUs) / periodUs;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: _phase,
        builder: widget.builder,
        child: widget.child,
      ),
    );
  }
}

/// 4-bar studio audio visualizer throttled to 20 FPS inside a RepaintBoundary.
class EqualizerBars extends StatelessWidget {
  const EqualizerBars({
    super.key,
    required this.active,
    this.height = 14,
    this.barWidth = 3,
    this.color = XmPalette.coral,
  });

  final bool active;
  final double height;
  final double barWidth;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return HandheldThrottledAnimation(
      period: const Duration(milliseconds: 1100),
      active: active,
      fps: 20,
      builder: (context, phase, _) {
        final values = active
            ? [
                0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 2 * math.pi)),
                0.30 + 0.70 * (0.5 + 0.5 * math.sin(phase * 2 * math.pi + 1.5)),
                0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 2 * math.pi + 3.1)),
                0.28 + 0.72 * (0.5 + 0.5 * math.sin(phase * 2 * math.pi + 4.4)),
              ]
            : const [0.3, 0.55, 0.4, 0.25];
        return SizedBox(
          height: height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < values.length; i++) ...[
                if (i > 0) const SizedBox(width: 2),
                Container(
                  width: barWidth,
                  height: (height * values[i]).clamp(3.0, height),
                  decoration: BoxDecoration(
                    color: i == 1 && active ? XmPalette.amber : color,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Rectangular framed cover artwork with zero `ClipRRect` overhead on Mali-G31.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.url,
    required this.title,
    this.size = 56,
    this.accent = XmPalette.coral,
  });

  final String url;
  final String title;
  final double size;
  final Color accent;

  /// Supplies covers without the network; the Store screenshot tool sets it
  /// to real covers downloaded beforehand. Null in the app.
  static ImageProvider? Function(String url)? debugImageOverride;

  static const _fallbackPalettes = [
    [Color(0xFF4D231D), Color(0xFF211214)],
    [Color(0xFF1D3549), Color(0xFF111A26)],
    [Color(0xFF3E2D1A), Color(0xFF1E1711)],
    [Color(0xFF1C3A33), Color(0xFF101F1D)],
    [Color(0xFF352245), Color(0xFF1A1224)],
  ];

  Widget _placeholder() {
    final hash = title.codeUnits.fold<int>(0, (a, b) => a + b);
    final colors = _fallbackPalettes[hash % _fallbackPalettes.length];
    final letter = title.trim().isEmpty ? '喜' : title.trim().substring(0, 1);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              height: size >= 120 ? 4 : 2.5,
              color: accent.withValues(alpha: 0.75),
            ),
          ),
          Container(
            width: size * 0.76,
            height: size * 0.76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: size >= 120 ? 1.5 : 1,
              ),
            ),
          ),
          Text(
            letter,
            style: TextStyle(
              color: XmPalette.ink.withValues(alpha: 0.92),
              fontSize: size * 0.36,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final decodePx = (size * 2).round().clamp(96, 320);
    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: XmPalette.rail,
          border: Border.all(color: XmPalette.outlineBright, width: 1),
        ),
        child: debugImageOverride?.call(url) != null
            ? Image(
                image: debugImageOverride!(url)!,
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => _placeholder(),
              )
            : url.startsWith('http')
            ? Image.network(
                url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: decodePx,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => _placeholder(),
                frameBuilder: (context, child, frame, wasSync) {
                  if (wasSync || frame != null) return child;
                  return _placeholder();
                },
              )
            : _placeholder(),
      ),
    );
  }
}

/// Compact badge tag (`VIP`, `128k M4A`, `1.25×`, etc.).
class StatusTag extends StatelessWidget {
  const StatusTag(
    this.text, {
    super.key,
    this.color = XmPalette.amber,
    this.background = XmPalette.amberTint,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: color.withValues(alpha: 0.55), width: 1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          height: 1.15,
        ),
      ),
    );
  }
}

/// Crisp button glyph for bottom control hint strips.
class ButtonPill extends StatelessWidget {
  const ButtonPill(this.label, {super.key, this.color = XmPalette.coral});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 16,
      constraints: const BoxConstraints(minWidth: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        border: Border.all(color: color.withValues(alpha: 0.75), width: 1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
    );
  }
}

class HintItem extends StatelessWidget {
  const HintItem(this.button, this.label, {super.key, this.color = XmPalette.coral});

  final String button;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ButtonPill(button, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(color: XmPalette.inkSub, fontSize: 10.5),
        ),
      ],
    );
  }
}

/// Pure-vector crisp QR matrix widget (used for Phone LAN Search companion).
class QrMatrixView extends StatelessWidget {
  const QrMatrixView({super.key, required this.data, this.size = 160});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final qr = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final image = QrImage(qr);
    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        color: Colors.white,
        child: CustomPaint(
          painter: _QrPainter(image),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount;
    if (count <= 0) return;
    final cell = size.width / count;
    final paint = Paint()..color = const Color(0xFF0D0E12);
    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (image.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell + 0.25, cell + 0.25),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.image != image;
}
