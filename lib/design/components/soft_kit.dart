import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/finance_colors.dart';
import '../tokens/app_palette.dart';
import '../tokens/app_radius.dart';
import '../tokens/app_shadows.dart';
import '../tokens/app_spacing.dart';
import '../tokens/app_typography.dart';
import '../tokens/category_look.dart';
import 'ledger_kit.dart' show SelectCheck;

/// FinRoot Soft's signature pieces (design system "BalanceHero", "BudgetBars"):
///
///   [SignDot]      the round + / − that says which way money moved
///   [BalanceHero]  a verdict line, the month's figure as the screen's one big
///                  number, and a pill of what went out and came in
///   [BudgetBars]   one tall pastel bar per budget, with its emoji, amount and
///                  percent, and a dashed outline at the limit

/// The 18dp (22dp when [large]) income or expense disc with a + or − glyph.
class SignDot extends StatelessWidget {
  const SignDot({super.key, required this.income, this.large = false});

  final bool income;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final size = large ? 22.0 : 18.0;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: income ? finance.income : finance.expense,
        ),
        child: Icon(
          income ? Icons.add_rounded : Icons.remove_rounded,
          size: size * 0.72,
          color: palette.isDark ? palette.page : Colors.white,
        ),
      ),
    );
  }
}

/// The top of Home: a small verdict line ("Saved in December · ₹4,400 over
/// budget"), the figure as the screen's one `figure-hero` with a sign dot and
/// a smaller muted ₹, and a white pill holding what went out and came in.
///
/// Money arrives already formatted (and already masked when income is hidden),
/// so this widget never decides what may be shown. Pass [negative] null to
/// leave out the sign dot (for example while the figure is masked).
class BalanceHero extends StatelessWidget {
  const BalanceHero({
    super.key,
    required this.label,
    required this.figure,
    this.negative,
    this.verdict,
    this.verdictColor,
    this.spent,
    this.income,
    this.caption,
    this.footer,
    this.semanticLabel,
  });

  /// What the figure is ("Saved in December").
  final String label;

  /// The big number, e.g. "₹42,640" or "₹ ••••".
  final String figure;
  final bool? negative;

  /// An optional second part of the verdict line, in [verdictColor].
  final String? verdict;
  final Color? verdictColor;

  /// The pill's two halves; either may be left out.
  final String? spent;
  final String? income;

  /// A muted line under the figure ("About ₹103 a day for 31 days").
  final String? caption;

  /// Drawn under the caption, above the pill — Home's [MonthPaceBar].
  final Widget? footer;

  /// Read instead of the visible text; defaults to the visible text.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (cur, digits) = _split(figure);
    final figureStyle = AppTypography.moneyHero.copyWith(
      fontSize: 48,
      color: palette.ink,
    );
    final spoken =
        semanticLabel ??
        [
          '$label: $figure',
          ?verdict,
          ?caption,
          if (spent != null) 'Spent $spent',
          if (income != null) 'Income $income',
        ].join('. ');

    // Not a container: the label joins the node around it (Home's long-press
    // card), so that node is never an unlabelled tap target.
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Column(
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: label),
                  if (verdict != null) ...[
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: verdict,
                      style: TextStyle(
                        color: verdictColor ?? palette.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
              textAlign: TextAlign.center,
              style: AppTypography.bodyStrong.copyWith(
                color: palette.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (negative != null) ...[
                    SignDot(income: !negative!, large: true),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Text.rich(
                    TextSpan(
                      children: [
                        if (cur.isNotEmpty)
                          TextSpan(
                            text: cur,
                            style: figureStyle.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: palette.muted,
                              letterSpacing: 0,
                            ),
                          ),
                        TextSpan(text: digits),
                      ],
                    ),
                    maxLines: 1,
                    style: figureStyle,
                  ),
                ],
              ),
            ),
            if (caption != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                caption!,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(
                  color: palette.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            if (footer != null) ...[
              const SizedBox(height: AppSpacing.lg),
              footer!,
            ],
            if (spent != null || income != null) ...[
              const SizedBox(height: AppSpacing.lg),
              _SplitPill(spent: spent, income: income),
            ],
          ],
        ),
      ),
    );
  }

  /// "₹42,640" → ("₹", "42,640"); "₹ ••••" → ("₹", "••••").
  static (String, String) _split(String s) {
    if (s.startsWith('₹')) return ('₹', s.substring(1).trimLeft());
    return ('', s);
  }
}

class _SplitPill extends StatelessWidget {
  const _SplitPill({this.spent, this.income});

  final String? spent;
  final String? income;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget half(bool isIncome, String text, {Color? fill}) => Container(
      height: 32,
      padding: const EdgeInsets.only(left: AppSpacing.sm, right: AppSpacing.md),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: fill),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SignDot(income: isIncome),
          const SizedBox(width: 6),
          Text(
            text,
            style: AppTypography.bodyStrong.copyWith(
              color: palette.ink,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: palette.card,
          shadows: AppShadows.lift(palette.shadow),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (spent != null) half(false, spent!, fill: palette.subtle),
              if (spent != null && income != null)
                const SizedBox(width: AppSpacing.xs),
              if (income != null) half(true, income!),
            ],
          ),
        ),
      ),
    );
  }
}

/// One budget for [BudgetBars].
@immutable
class BudgetBar {
  const BudgetBar({
    required this.label,
    required this.look,
    required this.spent,
    required this.limit,
    required this.spentText,
    this.limitText,
  });

  final String label;
  final CategoryLook look;
  final double spent;
  final double limit;

  /// The amount under the emoji ("₹6,420").
  final String spentText;

  /// For the spoken label ("of ₹7,000"); defaults to nothing.
  final String? limitText;

  int get percent => limit > 0 ? (spent / limit * 100).round() : 0;
  bool get isOver => limit > 0 && spent > limit;
}

/// A horizontal strip of tall pastel bars, one per budget, on one shared
/// scale. Each shows its emoji, amount and percent; a dashed outline marks the
/// limit. A bar that rises past its outline is over budget: its percent turns
/// bold and an expense dot sits on the limit line. The figure and percent
/// carry the meaning, so the soft pastel only reinforces it.
class BudgetBars extends StatelessWidget {
  const BudgetBars({
    super.key,
    required this.bars,
    this.height = 188,
    this.onTap,
  });

  final List<BudgetBar> bars;

  /// The tallest bar or outline.
  final double height;
  final ValueChanged<BudgetBar>? onTap;

  static const double barWidth = 72;
  static const double _minFill = 88;

  @override
  Widget build(BuildContext context) {
    final top = bars.fold<double>(
      1,
      (m, b) => math.max(m, math.max(b.spent, b.limit)),
    );
    double scaled(double v) => math.max(_minFill, v / top * height);
    return SizedBox(
      height: height + AppSpacing.sm,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.zero,
        itemCount: bars.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (context, i) {
          final b = bars[i];
          return _BarColumn(
            bar: b,
            height: height,
            fill: scaled(b.spent),
            limit: b.limit > 0 ? scaled(b.limit) : null,
            onTap: onTap == null ? null : () => onTap!(b),
          );
        },
      ),
    );
  }
}

class _BarColumn extends StatelessWidget {
  const _BarColumn({
    required this.bar,
    required this.height,
    required this.fill,
    required this.limit,
    this.onTap,
  });

  final BudgetBar bar;
  final double height;
  final double fill;
  final double? limit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final still = MediaQuery.disableAnimationsOf(context);
    final pct = bar.percent;
    final spoken = [
      '${bar.label}: ${bar.spentText}',
      if (bar.limitText != null) 'of ${bar.limitText}',
      '$pct percent',
      if (bar.isOver) 'over budget',
    ].join(', ');

    final body = Container(
      height: fill,
      width: BudgetBars.barWidth,
      decoration: BoxDecoration(
        color: bar.look.pastel.of(context),
        borderRadius: AppRadius.tile,
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.md,
      ),
      // Large text on a short bar shrinks rather than spilling out of it.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(bar.look.emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(height: AppSpacing.xs),
            Text(
              bar.spentText,
              maxLines: 1,
              style: AppTypography.bodyStrong.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: palette.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              '$pct%',
              style: AppTypography.caption.copyWith(
                color: bar.isOver ? palette.ink : palette.inkSoft,
                fontWeight: bar.isOver ? FontWeight.w900 : FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );

    final column = SizedBox(
      width: BudgetBars.barWidth,
      height: height,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          // Grows up from the baseline on first show (not with reduced motion).
          if (still)
            body
          else
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.2, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: const Cubic(0.22, 1, 0.36, 1),
              child: body,
              builder: (context, g, child) => Transform.scale(
                scaleY: g,
                alignment: Alignment.bottomCenter,
                child: child,
              ),
            ),
          if (limit != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: limit,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _DashedRRect(
                    color: palette.controlLine,
                    radius: AppRadius.md,
                  ),
                ),
              ),
            ),
          if (limit != null && bar.isOver)
            Positioned(
              bottom: limit! - 5,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: finance.expense,
                  border: Border.all(color: palette.page, width: 2),
                ),
              ),
            ),
        ],
      ),
    );

    return Semantics(
      button: onTap != null,
      label: spoken,
      excludeSemantics: true,
      child: onTap == null
          ? column
          : InkWell(onTap: onTap, borderRadius: AppRadius.tile, child: column),
    );
  }
}

/// A 1.5dp dashed rounded rectangle: the budget limit.
class _DashedRRect extends CustomPainter {
  const _DashedRRect({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rect = (Offset.zero & size).deflate(0.75);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    const dash = 6.0, gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + dash, metric.length)),
          paint,
        );
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect old) =>
      old.color != color || old.radius != radius;
}

/// FinRoot Soft "PaceBar": how much of a budget is spent, with a tick where an
/// even pace would be today. Spending past the tick is going fast (amber);
/// past the end is over (red). Decorative: the hero or row it sits in says the
/// same in words.
class MonthPaceBar extends StatelessWidget {
  const MonthPaceBar({
    super.key,
    required this.spent,
    required this.today,
    this.over = false,
    this.start,
    this.end,
    this.height = 10,
  });

  /// Share of the budget spent, 0–1.
  final double spent;

  /// Share of the month gone, 0–1: where the tick sits.
  final double today;
  final bool over;

  /// Optional captions under the bar, left and right.
  final String? start;
  final String? end;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final fill = over
        ? finance.expense
        : spent > today + 0.03
        ? finance.warning
        : palette.accent;
    final caption = AppTypography.caption.copyWith(
      color: palette.muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth;
                final tick = (today.clamp(0.0, 1.0) * w).clamp(1.0, w - 1);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: palette.subtle,
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: (spent.clamp(0.0, 1.0) * w).clamp(height, w),
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: fill,
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                    Positioned(
                      left: tick - 1,
                      top: -4,
                      bottom: -4,
                      width: 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.ink.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (start != null || end != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                if (start != null)
                  Expanded(
                    child: Text(
                      start!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: caption,
                    ),
                  ),
                if (end != null) Text(end!, style: caption),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One budget as a row (FinRoot Soft, after Vossa's budget rows): the
/// category's emoji tile, its name and limit, what is left (or over) on the
/// right, and a [MonthPaceBar] under it. The words carry the meaning; the
/// colours only repeat it.
class SoftBudgetRow extends StatelessWidget {
  const SoftBudgetRow({
    super.key,
    required this.look,
    required this.name,
    required this.limitText,
    required this.leftText,
    required this.over,
    required this.spent,
    required this.today,
    this.onTap,
  });

  final CategoryLook look;
  final String name;

  /// "₹24,600 of ₹22,000".
  final String limitText;

  /// "₹3,400 left" or "₹2,600 over".
  final String leftText;
  final bool over;

  /// Share spent, 0–1, and share of the month gone, 0–1.
  final double spent;
  final double today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: onTap != null,
      label: '$name: $leftText. Spent $limitText',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.chip,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              EmojiTile(look),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyStrong.copyWith(
                              color: palette.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          leftText,
                          style: AppTypography.bodyStrong.copyWith(
                            color: over ? context.finance.expense : palette.ink,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      limitText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    MonthPaceBar(
                      spent: spent,
                      today: today,
                      over: over,
                      height: 6,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pastel rounded square holding a category's emoji (FinRoot Soft
/// "EmojiTile"). Decorative: the row it sits in names the category.
class EmojiTile extends StatelessWidget {
  const EmojiTile(this.look, {super.key, this.size = 44});

  final CategoryLook look;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: look.pastel.of(context),
        borderRadius: BorderRadius.circular(
          size >= 40 ? AppRadius.md : AppRadius.sm,
        ),
      ),
      child: Text(
        look.emoji,
        style: TextStyle(fontSize: size * 0.5, height: 1),
      ),
    ),
  );
}

/// The label over a day's transactions (FinRoot Soft "DayHeader"): a forest
/// weekday badge and the date in a white pill on the left, the day's net in a
/// pill on the right.
class SoftDayHeader extends StatelessWidget {
  const SoftDayHeader({
    super.key,
    required this.weekday,
    required this.label,
    this.total,
  });

  /// "SAT".
  final String weekday;

  /// "Today", "Yesterday", "29 Nov".
  final String label;

  /// The day's net, already formatted ("−₹1,846", "+₹85,000", "₹ ••••").
  final String? total;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final pill = ShapeDecoration(
      shape: const StadiumBorder(),
      color: palette.card,
      shadows: AppShadows.pill(palette.shadow),
    );
    return Semantics(
      header: true,
      label: total == null ? label : '$label, net $total',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Container(
              height: 28,
              padding: const EdgeInsets.fromLTRB(4, 0, AppSpacing.md, 0),
              decoration: pill,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      shape: const StadiumBorder(),
                      color: palette.forest,
                    ),
                    child: Text(
                      weekday,
                      style: AppTypography.micro.copyWith(
                        fontSize: 10,
                        letterSpacing: 0.6,
                        color: palette.onForest,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label.copyWith(color: palette.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (total != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                decoration: pill,
                // Sized to the total; a long one scales down rather than being cut.
                child: Center(
                  widthFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      total!,
                      style: AppTypography.label.copyWith(
                        color: palette.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One transaction on the page (FinRoot Soft "TransactionRow"): the
/// category's emoji tile, a muted caption above the bold title, an optional
/// tag under it, and the amount in a white pill. No card around it; rows sit
/// straight on the page under a [SoftDayHeader].
class SoftTransactionRow extends StatelessWidget {
  const SoftTransactionRow({
    super.key,
    required this.look,
    required this.title,
    required this.amount,
    this.caption,
    this.tag,
    this.amountColor,
    this.amountLabel,
    this.selecting = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  final CategoryLook look;
  final String title;

  /// "Food & Dining · 7:30 pm".
  final String? caption;

  /// A status pill under the title (pending, not synced).
  final Widget? tag;

  /// Already signed and formatted ("−₹1,250", "+₹85,000").
  final String amount;
  final Color? amountColor;

  /// What a screen reader says for the amount ("Expense ₹1,250").
  final String? amountLabel;

  /// The list is ticking rows: a check leads each row.
  final bool selecting;

  /// Ticked while [selecting]; otherwise open in a detail pane.
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      selected: selecting ? selected : null,
      child: Material(
        color: selected ? palette.tint : Colors.transparent,
        borderRadius: AppRadius.tile,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: AppRadius.tile,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Row(
              children: [
                if (selecting) ...[
                  SelectCheck(on: selected),
                  const SizedBox(width: AppSpacing.md),
                ],
                EmojiTile(look),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (caption != null && caption!.isNotEmpty)
                        Text(
                          caption!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(
                          fontSize: 16,
                          height: 22 / 16,
                          color: palette.ink,
                        ),
                      ),
                      if (tag != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        // Shrinks in a narrow column rather than overflowing it.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: tag,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Container(
                  constraints: BoxConstraints(
                    minHeight: 32,
                    maxWidth: math.max(
                      96,
                      MediaQuery.sizeOf(context).width * 0.4,
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 6,
                  ),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: palette.card,
                    shadows: AppShadows.pill(palette.shadow),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      amount,
                      semanticsLabel: amountLabel,
                      style: AppTypography.bodyStrong.copyWith(
                        fontWeight: FontWeight.w800,
                        color: amountColor ?? palette.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
