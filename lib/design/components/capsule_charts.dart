import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens/app_colors.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_typography.dart';

/// The graphs' shared pieces (design v2, `design-system/FinRoot-Graphs.html`):
/// capsule columns with one selected bar (the theme's gradient, a soft glow
/// and a value bubble above it) and progress rings. One colour, the theme's
/// accent: everything not selected is a pale step of it. Red means over.

/// One column. [track] draws a pale capsule behind it (cash flow: income),
/// and the part of [value] above the track pokes out of its top in red.
@immutable
class CapsuleColumn {
  const CapsuleColumn({
    required this.label,
    required this.value,
    this.track,
    this.faded = false,
  });

  final String label;
  final double value;
  final double? track;

  /// Drawn a little lighter (a month still in progress).
  final bool faded;
}

/// Where every capsule sits for a given size. Shared by the painter, the
/// bubble and the tap handler so they always agree.
class CapsuleLayout {
  CapsuleLayout._({
    required this.band,
    required this.barWidth,
    required this.zeroY,
    required this.fills,
    required this.tracks,
    required this.overs,
  });

  final double band;
  final double barWidth;

  /// The baseline: the bottom of the plot, or the ₹0 line when bars can hang
  /// below zero.
  final double zeroY;
  final List<Rect?> fills;
  final List<Rect?> tracks;
  final List<Rect?> overs;

  int get length => fills.length;

  double centerOf(int i) => band * i + band / 2;

  /// The highest point of column [i] (where its bubble points).
  double topOf(int i) {
    var top = zeroY;
    for (final r in [fills[i], tracks[i], overs[i]]) {
      if (r != null) top = math.min(top, r.top);
    }
    return top;
  }

  int indexAt(double dx) =>
      length == 0 ? 0 : (dx / band).floor().clamp(0, length - 1);

  static CapsuleLayout of(
    Size size,
    List<CapsuleColumn> columns, {
    required double maxBarWidth,
    bool zeroLine = false,
    double padTop = 50,
    double padBottom = 22,
    double fraction = 0.56,
  }) {
    final n = columns.length;
    final band = size.width / math.max(1, n);
    final bw = math.min(maxBarWidth, band * fraction);
    final bottom = size.height - padBottom;
    final fills = <Rect?>[], tracks = <Rect?>[], overs = <Rect?>[];
    double left(int i) => band * i + (band - bw) / 2;

    if (zeroLine) {
      final values = [for (final c in columns) c.value];
      final lo = values.fold<double>(0, math.min);
      final hi = values.fold<double>(0, math.max);
      final span = hi - lo == 0 ? 1.0 : hi - lo;
      double y(double v) => padTop + (bottom - padTop) * (1 - (v - lo) / span);
      final zeroY = y(0);
      for (var i = 0; i < n; i++) {
        final v = columns[i].value;
        tracks.add(null);
        overs.add(null);
        if (v == 0) {
          fills.add(null);
          continue;
        }
        final len = math.max(bw, (y(v) - zeroY).abs());
        fills.add(
          v < 0
              ? Rect.fromLTWH(left(i), zeroY, bw, len)
              : Rect.fromLTWH(left(i), zeroY - len, bw, len),
        );
      }
      return CapsuleLayout._(
        band: band,
        barWidth: bw,
        zeroY: zeroY,
        fills: fills,
        tracks: tracks,
        overs: overs,
      );
    }

    var max = 0.0;
    for (final c in columns) {
      max = math.max(max, math.max(c.value, c.track ?? 0));
    }
    if (max <= 0) max = 1;
    double y(double v) => bottom - v / max * (bottom - padTop);
    Rect up(int i, double v) => Rect.fromLTRB(
      left(i),
      math.min(y(v), bottom - bw),
      left(i) + bw,
      bottom,
    );
    for (var i = 0; i < n; i++) {
      final c = columns[i];
      final t = c.track;
      tracks.add(t != null && t > 0 ? up(i, t) : null);
      final shown = t == null ? c.value : math.min(c.value, t);
      fills.add(shown > 0 ? up(i, shown) : null);
      overs.add(
        t != null && c.value > t
            ? Rect.fromLTRB(left(i), y(c.value), left(i) + bw, y(t) + bw)
            : null,
      );
    }
    return CapsuleLayout._(
      band: band,
      barWidth: bw,
      zeroY: bottom,
      fills: fills,
      tracks: tracks,
      overs: overs,
    );
  }
}

/// Chart colours from the palette: the selected gradient, the pale step for
/// everything else, and red for "over".
class ChartTones {
  ChartTones.of(BuildContext context)
    : palette = context.palette,
      over = context.palette.isDark
          ? AppColors.coralFgDark
          : AppColors.coralFgLight,
      fast = context.palette.isDark
          ? AppColors.butterFgDark
          : AppColors.butterFgLight;

  final AppPalette palette;
  final Color over;
  final Color fast;

  bool get _dark => palette.isDark;
  Color get top => _dark ? palette.accent : palette.brandA;
  Color get bottom => palette.brandB;
  Color get pale => palette.accent.withValues(alpha: _dark ? 0.26 : 0.2);

  /// A solid half-step between card and accent: a bar drawn over a red cap
  /// must not let it show through.
  Color get muted => Color.lerp(palette.card, palette.accent, 0.55)!;
  Color get glow => palette.accent.withValues(alpha: _dark ? 0.5 : 0.38);

  Shader gradient(Rect r, {bool horizontal = false}) => LinearGradient(
    begin: horizontal ? Alignment.centerLeft : Alignment.topCenter,
    end: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
    colors: [top, bottom],
  ).createShader(r);
}

/// Capsule columns with one selected. The parent owns [selected]; a tap,
/// a drag, the arrow keys or a screen reader's swipe up/down change it.
class CapsuleColumns extends StatelessWidget {
  const CapsuleColumns({
    super.key,
    required this.columns,
    required this.selected,
    required this.onSelect,
    required this.bubble,
    required this.semanticsLabel,
    this.height = 176,
    this.maxBarWidth = 24,
    this.fraction = 0.56,
    this.zeroLine = false,
    this.zeroLabel = '₹0',
    this.labelStep = 1,
  });

  final List<CapsuleColumn> columns;
  final int selected;
  final ValueChanged<int> onSelect;

  /// The bubble's value and optional second line for column i.
  final (String, String?) Function(int i) bubble;

  /// Every value, for screen readers (the bubble shows only one).
  final String semanticsLabel;
  final double height;
  final double maxBarWidth;
  final double fraction;
  final bool zeroLine;
  final String zeroLabel;

  /// Show every Nth label under the bars (the selected and the last always).
  final int labelStep;

  String _said(int i) {
    final (v, c) = bubble(i);
    return c == null
        ? '${columns[i].label}: $v'
        : '${columns[i].label}: $v, $c';
  }

  @override
  Widget build(BuildContext context) {
    if (columns.isEmpty) return SizedBox(height: height);
    final tones = ChartTones.of(context);
    final sel = selected.clamp(0, columns.length - 1);
    final last = columns.length - 1;
    void go(int i) {
      final next = i.clamp(0, last);
      if (next != sel) onSelect(next);
    }

    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, height);
        final layout = CapsuleLayout.of(
          size,
          columns,
          maxBarWidth: maxBarWidth,
          zeroLine: zeroLine,
          fraction: fraction,
        );
        final (value, caption) = bubble(sel);
        final cx = layout.centerOf(sel), top = layout.topOf(sel) - 10;
        return Semantics(
          label: semanticsLabel,
          value: _said(sel),
          increasedValue: sel < last ? _said(sel + 1) : null,
          decreasedValue: sel > 0 ? _said(sel - 1) : null,
          onIncrease: sel < last ? () => go(sel + 1) : null,
          onDecrease: sel > 0 ? () => go(sel - 1) : null,
          child: Focus(
            onKeyEvent: (node, e) {
              if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
                go(sel - 1);
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
                go(sel + 1);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => go(layout.indexAt(d.localPosition.dx)),
              onHorizontalDragUpdate: (d) =>
                  go(layout.indexAt(d.localPosition.dx)),
              child: SizedBox(
                width: size.width,
                height: height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _CapsulePainter(
                          layout: layout,
                          columns: columns,
                          selected: sel,
                          tones: tones,
                          labelStep: labelStep,
                          zeroLine: zeroLine,
                          zeroLabel: zeroLabel,
                          textScaler: MediaQuery.textScalerOf(context),
                        ),
                      ),
                    ),
                    Positioned(
                      left: cx - 4,
                      top: top - 6,
                      child: Transform.rotate(
                        angle: math.pi / 4,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tones.palette.ink,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomSingleChildLayout(
                          delegate: _BubbleDelegate(cx, top - 2),
                          child: ChartBubble(value: value, caption: caption),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The dark value bubble: the number, and a quieter second line.
class ChartBubble extends StatelessWidget {
  const ChartBubble({super.key, required this.value, this.caption});

  final String value;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: palette.ink,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: AppTypography.label.copyWith(
                color: palette.card,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (caption != null)
              Text(
                caption!,
                style: AppTypography.caption.copyWith(
                  color: palette.card.withValues(alpha: 0.7),
                  height: 1.2,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BubbleDelegate extends SingleChildLayoutDelegate {
  _BubbleDelegate(this.cx, this.bottom);

  final double cx;
  final double bottom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (cx - child.width / 2).clamp(0, math.max(0, size.width - child.width)),
    bottom - child.height,
  );

  @override
  bool shouldRelayout(_BubbleDelegate old) =>
      old.cx != cx || old.bottom != bottom;
}

class _CapsulePainter extends CustomPainter {
  _CapsulePainter({
    required this.layout,
    required this.columns,
    required this.selected,
    required this.tones,
    required this.labelStep,
    required this.zeroLine,
    required this.zeroLabel,
    required this.textScaler,
  });

  final CapsuleLayout layout;
  final List<CapsuleColumn> columns;
  final int selected;
  final ChartTones tones;
  final int labelStep;
  final bool zeroLine;
  final String zeroLabel;
  final TextScaler textScaler;

  RRect _round(Rect r) => RRect.fromRectAndRadius(
    r,
    Radius.circular(math.min(r.width, r.height) / 2),
  );

  void _glow(Canvas canvas, Rect r, Color c) => canvas.drawRRect(
    _round(r).shift(const Offset(0, 6)),
    Paint()
      ..color = c
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
  );

  void _text(
    Canvas canvas,
    String s,
    Offset at,
    TextStyle style, {
    bool center = true,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, center ? at - Offset(tp.width / 2, 0) : at);
  }

  bool _labelled(int i) {
    final last = columns.length - 1;
    return i == selected ||
        i == last ||
        (i % labelStep == 0 && last - i >= labelStep);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = tones.palette;
    if (zeroLine) {
      canvas.drawLine(
        Offset(0, layout.zeroY),
        Offset(size.width, layout.zeroY),
        Paint()
          ..color = p.line
          ..strokeWidth = 1,
      );
      _text(
        canvas,
        zeroLabel,
        Offset(0, layout.zeroY - 20),
        AppTypography.caption.copyWith(color: p.faint),
        center: false,
      );
    }
    for (var i = 0; i < columns.length; i++) {
      final on = i == selected;
      final track = layout.tracks[i],
          over = layout.overs[i],
          fill = layout.fills[i];
      if (track != null) {
        canvas.drawRRect(_round(track), Paint()..color = tones.pale);
      }
      if (over != null) {
        if (on) _glow(canvas, over, tones.over.withValues(alpha: 0.45));
        canvas.drawRRect(_round(over), Paint()..color = tones.over);
      }
      if (fill != null) {
        if (on && over == null) _glow(canvas, fill, tones.glow);
        final paint = Paint();
        if (on) {
          paint
            ..shader = tones.gradient(fill)
            ..color = Colors.black.withValues(
              alpha: columns[i].faded ? 0.8 : 1,
            );
        } else {
          final base = track != null ? tones.muted : tones.pale;
          paint.color = columns[i].faded
              ? Color.lerp(p.card, base, 0.8)!
              : base;
        }
        canvas.drawRRect(_round(fill), paint);
      }
      if (_labelled(i)) {
        _text(
          canvas,
          columns[i].label,
          Offset(layout.centerOf(i), size.height - 17),
          AppTypography.caption.copyWith(
            color: on ? p.ink : p.faint,
            fontWeight: on ? FontWeight.w600 : FontWeight.w500,
          ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CapsulePainter old) =>
      old.selected != selected ||
      old.columns != columns ||
      old.tones.palette != tones.palette ||
      old.layout.band != layout.band ||
      old.labelStep != labelStep ||
      old.textScaler != textScaler;
}

/// A progress ring, full or half (a gauge). [color] null draws the theme's
/// gradient with a soft glow; pass a status colour for fast / over.
class RingGauge extends StatelessWidget {
  const RingGauge({
    super.key,
    required this.fraction,
    required this.size,
    required this.stroke,
    this.half = false,
    this.color,
    this.track,
    this.child,
  });

  final double fraction;
  final double size;
  final double stroke;
  final bool half;
  final Color? color;

  /// The unfilled ring; null is the theme's pale accent.
  final Color? track;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final tones = ChartTones.of(context);
    return SizedBox(
      width: size,
      height: half ? size / 2 + stroke / 2 : size,
      child: CustomPaint(
        painter: _RingPainter(
          fraction: fraction.isFinite ? fraction.clamp(0, 1).toDouble() : 0,
          stroke: stroke,
          half: half,
          color: color,
          track: track,
          tones: tones,
        ),
        child: child,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.stroke,
    required this.half,
    required this.color,
    required this.tones,
    this.track,
  });

  final double fraction;
  final double stroke;
  final bool half;
  final Color? color;
  final Color? track;
  final ChartTones tones;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.width - stroke) / 2;
    final center = Offset(
      size.width / 2,
      half ? size.width / 2 : size.height / 2,
    );
    final rect = Rect.fromCircle(center: center, radius: r);
    final start = half ? math.pi : -math.pi / 2;
    final total = half ? math.pi : 2 * math.pi;
    Paint line(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = c;
    canvas.drawArc(rect, start, total, false, line(track ?? tones.pale));
    if (fraction <= 0) return;
    final sweep = total * fraction;
    if (color == null) {
      canvas.drawArc(
        rect.shift(const Offset(0, 4)),
        start,
        sweep,
        false,
        line(tones.glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    final fill = line(color ?? tones.top);
    if (color == null) fill.shader = tones.gradient(rect, horizontal: true);
    canvas.drawArc(rect, start, sweep, false, fill);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.tones.palette != tones.palette;
}
