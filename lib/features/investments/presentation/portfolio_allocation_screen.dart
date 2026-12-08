import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../privacy/investment_privacy.dart';
import '../application/investments_providers.dart';
import '../domain/portfolio_allocation.dart';
import '../domain/portfolio_layout.dart';

/// Portfolio Allocation (R11, the web's Investments → Portfolio Allocation):
///  - Account: a donut of the split by type, and each type's value, what went
///    in and the return.
///  - Holdings: each type → its biggest holdings, the rest folded into
///    "N other …", so the chart keeps one size however many there are.
///  - Share of every holding: search, type, sort, grouped by type.
/// Tapping a type or a holding in a chart finds it in the list.
class PortfolioAllocationScreen extends ConsumerStatefulWidget {
  const PortfolioAllocationScreen({super.key});

  static const route = '/portfolio-allocation';

  @override
  ConsumerState<PortfolioAllocationScreen> createState() =>
      _PortfolioAllocationScreenState();
}

/// A request from a chart: show this type, or find this holding.
typedef AllocationFocus = ({String? asset, String? key, int n});

class _PortfolioAllocationScreenState
    extends ConsumerState<PortfolioAllocationScreen> {
  AllocationFocus? _focus;
  var _n = 0;

  void _find({String? asset, String? key}) =>
      setState(() => _focus = (asset: asset, key: key, n: ++_n));

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(investmentsProvider);
    final prices = ref.watch(holdingPricesProvider).value ?? const {};
    return AppPage(
      title: 'Portfolio Allocation',
      subtitle: 'How your money is split, and every holding’s share.',
      padBody: false,
      body: records.when(
        skipLoadingOnReload: true,
        loading: () => const LoadingView(),
        error: (e, _) =>
            ErrorView(e, onRetry: () => ref.invalidate(allInvestmentsProvider)),
        data: (list) {
          final alloc = buildAllocation(list, prices);
          if (alloc.holdings.isEmpty) {
            return const EmptyView(
              icon: Icons.donut_large_outlined,
              title: 'No holdings yet',
              message: 'Add a holding to see how your money is split.',
            );
          }
          final colors = typeColors(context, alloc);
          return ListView(
            key: const Key('allocation-list'),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenGutter,
              0,
              AppSpacing.screenGutter,
              96,
            ),
            children: [
              AccountCard(
                alloc: alloc,
                colors: colors,
                onType: (a) => _find(asset: a),
              ),
              const SizedBox(height: AppSpacing.lg),
              HoldingsFlow(
                alloc: alloc,
                colors: colors,
                onHolding: (k) => _find(key: k),
                onType: (a) => _find(asset: a),
              ),
              const SizedBox(height: AppSpacing.lg),
              HoldingShares(alloc: alloc, colors: colors, focus: _focus),
            ],
          );
        },
      ),
    );
  }
}

/// One chart colour per type, biggest first — the web's deck, so a type has
/// the same colour in both apps.
Map<String, Color> typeColors(BuildContext context, Allocation alloc) {
  final deck = context.palette.isDark
      ? AppColors.chartDark
      : AppColors.chartLight;
  return {
    for (final (i, t) in alloc.types.indexed) t.asset: deck[i % deck.length],
  };
}

String _pct1(double v) => '${v.toStringAsFixed(1)}%';
String _signedPct(double v) =>
    '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}%';

Color _tone(BuildContext context, double v) =>
    v >= 0 ? context.finance.income : context.finance.expense;

const _tabular = [FontFeature.tabularFigures()];

// ─────────────────────────── the two charts ───────────────────────────

class _FlowCard extends StatelessWidget {
  const _FlowCard({
    required this.title,
    required this.hint,
    required this.child,
  });
  final String title;
  final String hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title.toUpperCase(),
            style: AppTypography.label.copyWith(
              color: palette.ink,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            hint,
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }
}

/// A band from the left bar (y0..y0+h0) to the right bar (y1..y1+h1).
typedef _Band = ({
  double y0,
  double h0,
  double y1,
  double h1,
  Color color,
  double opacity,
  Color right,
});

class _BandsPainter extends CustomPainter {
  _BandsPainter({
    required this.bands,
    required this.xl,
    required this.xr,
    required this.bw,
    required this.left,
  });

  final List<_Band> bands;
  final double xl;
  final double xr;
  final double bw;

  /// The left bars, drawn once each (several bands may leave one bar).
  final List<({double y, double h, Color color})> left;

  @override
  void paint(Canvas canvas, Size size) {
    final x0 = xl + bw;
    final m = (x0 + xr) / 2;
    for (final b in bands) {
      final path = Path()
        ..moveTo(x0, b.y0)
        ..cubicTo(m, b.y0, m, b.y1, xr, b.y1)
        ..lineTo(xr, b.y1 + b.h1)
        ..cubicTo(m, b.y1 + b.h1, m, b.y0 + b.h0, x0, b.y0 + b.h0)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = b.color.withValues(alpha: b.opacity),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(xr, b.y1, bw, math.max(b.h1, 1.5)),
          const Radius.circular(3),
        ),
        Paint()..color = b.right,
      );
    }
    for (final l in left) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(xl, l.y, bw, math.max(l.h, 2)),
          const Radius.circular(3),
        ),
        Paint()..color = l.color,
      );
    }
  }

  @override
  bool shouldRepaint(_BandsPainter old) => true;
}

/// Account: a donut of how the money is split by type, total in the middle,
/// beside (or, on a phone, above) a row per type with its value, what went in,
/// and the return in rupees and percent. Tapping a type finds it in the list.
class AccountCard extends ConsumerWidget {
  const AccountCard({
    super.key,
    required this.alloc,
    required this.colors,
    required this.onType,
  });

  final Allocation alloc;
  final Map<String, Color> colors;
  final ValueChanged<String> onType;

  static const _donut = 190.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final m = amountMask(ref);
    String signedAmt(double v) =>
        '${v >= 0 ? '+' : '−'}${m(MoneyFormat.compact(v.abs()))}';

    final donut = Semantics(
      container: true,
      excludeSemantics: true,
      label:
          'Worth today ${m(MoneyFormat.compact(alloc.current))}, '
          '${_signedPct(alloc.returnPct)}: '
          '${alloc.types.map((t) => '${t.type} ${_pct1(t.share)}').join(', ')}',
      child: SizedBox.square(
        dimension: _donut,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              key: const Key('account-donut'),
              size: const Size.square(_donut),
              painter: _DonutPainter(
                slices: donutSlices([for (final t in alloc.types) t.current]),
                colors: [for (final t in alloc.types) colors[t.asset]!],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 34),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'WORTH TODAY',
                    style: AppTypography.micro.copyWith(
                      color: palette.muted,
                      letterSpacing: 0.6,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      m(MoneyFormat.compact(alloc.current)),
                      style: AppTypography.title.copyWith(
                        color: palette.ink,
                        fontWeight: FontWeight.w800,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                  Text(
                    _signedPct(alloc.returnPct),
                    style: AppTypography.label.copyWith(
                      color: _tone(context, alloc.gain),
                      fontFeatures: _tabular,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    Widget box(String label, String value, {Color? color}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTypography.micro.copyWith(
              color: palette.muted,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.label.copyWith(
              color: color ?? palette.ink,
              fontSize: 13,
              fontFeatures: _tabular,
            ),
          ),
        ],
      ),
    );

    Widget row(AllocationType t, {required bool wide}) {
      final value = box('Value', m(MoneyFormat.compact(t.current)));
      final invested = box('Invested', m(MoneyFormat.compact(t.invested)));
      final ret = box(
        'Return',
        '${signedAmt(t.gain)} · ${_signedPct(t.returnPct)}',
        color: _tone(context, t.gain),
      );
      const gap = SizedBox(width: AppSpacing.sm, height: AppSpacing.sm);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Tap(
              label:
                  '${t.type}: ${_pct1(t.share)} of the portfolio, '
                  '${m(MoneyFormat.compact(t.current))} today, '
                  '${m(MoneyFormat.compact(t.invested))} invested, '
                  '${signedAmt(t.gain)} (${_signedPct(t.returnPct)})',
              onTap: () => onType(t.asset),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: colors[t.asset],
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            t.type,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyStrong.copyWith(
                              color: palette.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          '· ${t.count} ${t.count == 1 ? 'holding' : 'holdings'}',
                          style: AppTypography.caption.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _pct1(t.share),
                    style: AppTypography.title.copyWith(
                      color: palette.ink,
                      fontWeight: FontWeight.w800,
                      fontFeatures: _tabular,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (wide)
              Row(
                children: [
                  Expanded(flex: 10, child: value),
                  gap,
                  Expanded(flex: 10, child: invested),
                  gap,
                  Expanded(flex: 14, child: ret),
                ],
              )
            else ...[
              Row(
                children: [
                  Expanded(child: value),
                  gap,
                  Expanded(child: invested),
                ],
              ),
              gap,
              ret,
            ],
          ],
        ),
      );
    }

    return _FlowCard(
      title: 'Account',
      hint: 'How your money is split by type of investment.',
      child: LayoutBuilder(
        builder: (context, c) {
          final side = c.maxWidth >= 520;
          // Three boxes in a row need about 400; narrower, Return gets a line.
          final wide = (side ? c.maxWidth - _donut - 24 : c.maxWidth) >= 400;
          final rows = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in alloc.types.indexed) ...[
                if (i > 0) Divider(height: 1, color: palette.line),
                row(t, wide: wide),
              ],
            ],
          );
          return side
              ? Row(
                  children: [
                    donut,
                    const SizedBox(width: 24),
                    Expanded(child: rows),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: donut),
                    const SizedBox(height: AppSpacing.sm),
                    rows,
                  ],
                );
        },
      ),
    );
  }
}

/// The Account donut: one ring segment per type, 0 at the top, clockwise.
class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.slices, required this.colors});

  final List<Slice> slices;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    // The web's 220 viewBox: ring from 72 to 102.
    final scale = size.width / 220;
    final r0 = 72 * scale, r1 = 102 * scale;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (r0 + r1) / 2,
    );
    for (final (i, s) in slices.indexed) {
      final sweep = math.min(s.a1 - s.a0, math.pi * 2 - 1e-4);
      if (sweep <= 0) continue;
      canvas.drawArc(
        rect,
        s.a0 - math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r1 - r0
          ..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.slices != slices || old.colors != colors;
}

/// Each type (left) → its biggest holdings (right), the rest as "N other …".
class HoldingsFlow extends ConsumerWidget {
  const HoldingsFlow({
    super.key,
    required this.alloc,
    required this.colors,
    required this.onHolding,
    required this.onType,
  });

  final Allocation alloc;
  final Map<String, Color> colors;
  final ValueChanged<String> onHolding;
  final ValueChanged<String> onType;

  /// The bar beside a holding: stronger green or red the further from 0.
  static Color returnColor(BuildContext context, double r) {
    final t = (r / 20).clamp(-1.0, 1.0);
    final dark = context.palette.isDark;
    if (t.abs() < 0.04) return context.palette.faint;
    return t > 0
        ? HSLColor.fromAHSL(
            1,
            152,
            0.45 + 0.25 * t,
            dark ? 0.30 + 0.16 * t : 0.46 - 0.08 * t,
          ).toColor()
        : HSLColor.fromAHSL(
            1,
            6,
            0.50 + 0.25 * -t,
            dark ? 0.36 + 0.12 * -t : 0.54 - 0.08 * -t,
          ).toColor();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final m = amountMask(ref);
    final nodes = flowNodes(alloc, 10);
    final caption = AppTypography.caption.copyWith(
      color: palette.muted,
      fontFeatures: _tabular,
    );
    return _FlowCard(
      title: 'Holdings',
      hint: 'Each type flows into its biggest holdings. Tap one, or an “other” band, to find it in the list.',
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          const top = 4.0, gapR = 4.0, bw = 10.0;
          final xl = w * 0.27, xr = w * 0.45;
          final h = math.max(200.0, nodes.length * 37.0 + 8);
          final sc =
              (h - top * 2 - gapR * math.max(0, nodes.length - 1)) /
              math.max(alloc.current, 1);
          final gapL = alloc.types.length > 1
              ? (h - top * 2 - alloc.current * sc) / (alloc.types.length - 1)
              : 0.0;
          final leftY = <String, double>{};
          final left = <({double y, double h, Color color})>[];
          final typeLabels = <Widget>[];
          var yl = top;
          for (final t in alloc.types) {
            final hh = t.current * sc;
            leftY[t.asset] = yl;
            left.add((y: yl, h: hh, color: colors[t.asset]!));
            typeLabels.add(
              Positioned(
                left: 0,
                width: xl - 6,
                top: yl + math.max(hh / 2, 6) - 15,
                child: _Tap(
                  label: '${t.type}: ${_pct1(t.share)} of the portfolio',
                  onTap: () => onType(t.asset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        t.type,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(color: palette.ink),
                      ),
                      Text(_pct1(t.share), style: caption),
                    ],
                  ),
                ),
              ),
            );
            yl += hh + gapL;
          }

          final bands = <_Band>[];
          final nodeLabels = <Widget>[];
          var yr = top, last = -99.0;
          for (final nd in nodes) {
            final hh = nd.value * sc;
            final y0 = leftY[nd.asset]!;
            leftY[nd.asset] = y0 + hh;
            final hd = nd.holding;
            bands.add((
              y0: y0,
              h0: hh,
              y1: yr,
              h1: hh,
              color: colors[nd.asset]!,
              opacity: hd == null ? 0.14 : 0.28,
              right: hd == null
                  ? palette.muted.withValues(alpha: 0.5)
                  : returnColor(context, hd.returnPct),
            ));
            final ly = math.max(yr + hh / 2 - 15, last + 35);
            last = ly;
            final share = _pct1(nd.value / math.max(alloc.current, 1) * 100);
            nodeLabels.add(
              Positioned(
                left: xr + bw + 6,
                right: 0,
                top: ly,
                child: _Tap(
                  label: hd == null
                      ? '${nd.label}: $share of the portfolio. Show them in the list'
                      : '${hd.name}: $share of the portfolio, ${_signedPct(hd.returnPct)}',
                  onTap: () =>
                      hd == null ? onType(nd.asset) : onHolding(hd.key),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nd.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          color: hd == null ? palette.muted : palette.ink,
                          decoration: hd == null
                              ? TextDecoration.underline
                              : null,
                        ),
                      ),
                      Text.rich(
                        TextSpan(
                          text: '$share · ${m(MoneyFormat.compact(nd.value))}',
                          children: [
                            if (hd != null)
                              TextSpan(
                                text: '  ${_signedPct(hd.returnPct)}',
                                style: TextStyle(
                                  color: _tone(context, hd.gain),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: caption,
                      ),
                    ],
                  ),
                ),
              ),
            );
            yr += hh + gapR;
          }
          return SizedBox(
            height: math.max(h, last + 38),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    key: const Key('holdings-flow'),
                    painter: _BandsPainter(
                      bands: bands,
                      xl: xl,
                      xr: xr,
                      bw: bw,
                      left: left,
                    ),
                  ),
                ),
                ...typeLabels,
                ...nodeLabels,
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: child,
      ),
    ),
  );
}

// ─────────────────────────── every holding ───────────────────────────

const _sortLabels = {
  AllocationSort.share: 'Share of portfolio',
  AllocationSort.shareOfType: 'Share of its type',
  AllocationSort.returnPct: 'Return',
  AllocationSort.gain: 'Profit / loss',
  AllocationSort.current: 'Current value',
  AllocationSort.invested: 'Invested',
  AllocationSort.name: 'Name',
};

/// Every holding with its share of the portfolio and of its type, current
/// value and return. Search, filter by type, sort, group by type.
class HoldingShares extends ConsumerStatefulWidget {
  const HoldingShares({
    super.key,
    required this.alloc,
    required this.colors,
    this.focus,
  });

  final Allocation alloc;
  final Map<String, Color> colors;
  final AllocationFocus? focus;

  @override
  ConsumerState<HoldingShares> createState() => _HoldingSharesState();
}

class _HoldingSharesState extends ConsumerState<HoldingShares> {
  final _search = TextEditingController();
  final _top = GlobalKey();
  final _rows = <String, GlobalKey>{};
  String? _asset;
  var _sort = AllocationSort.share;
  var _asc = false;
  var _group = true;
  String? _lit;

  @override
  void didUpdateWidget(HoldingShares old) {
    super.didUpdateWidget(old);
    final f = widget.focus;
    if (f == null || f.n == old.focus?.n) return;
    _search.clear();
    setState(() {
      _asset = f.asset;
      _lit = f.key;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target =
          (f.key == null ? null : _rows[f.key]?.currentContext) ??
          _top.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          alignment: f.key == null ? 0 : 0.3,
        );
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final m = amountMask(ref);
    final alloc = widget.alloc;
    final list = filterHoldings(
      alloc.holdings,
      query: _search.text,
      asset: _asset,
      sort: _sort,
      asc: _asc,
    );
    final grouped = _group && _asset == null && alloc.types.length > 1;

    Widget chip(String label, String? asset, {Color? dot}) {
      final on = _asset == asset;
      return Padding(
        padding: const EdgeInsets.only(right: AppSpacing.xs),
        child: ChoiceChip(
          key: Key('allocation-type-${asset ?? 'all'}'),
          selected: on,
          onSelected: (_) => setState(() => _asset = asset),
          avatar: dot == null
              ? null
              : CircleAvatar(radius: 5, backgroundColor: dot),
          label: Text(label),
        ),
      );
    }

    Widget row(AllocationHolding h) {
      final key = _rows.putIfAbsent(h.key, GlobalKey.new);
      final lit = _lit == h.key;
      return Container(
        key: key,
        decoration: BoxDecoration(
          color: lit ? palette.tint : null,
          borderRadius: AppRadius.card,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        child: Semantics(
          container: true,
          label:
              '${h.name}, ${h.type}: ${_pct1(h.share)} of the portfolio, '
              '${_pct1(h.shareOfType)} of ${h.type}, ${m(MoneyFormat.compact(h.current))}, '
              '${_signedPct(h.returnPct)}',
          excludeSemantics: true,
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '${h.rank}',
                  style: AppTypography.caption.copyWith(
                    color: palette.muted,
                    fontFeatures: _tabular,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: widget.colors[h.asset],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            h.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyStrong.copyWith(
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value:
                            (h.share / math.max(alloc.holdings.first.share, 1))
                                .clamp(0.0, 1.0),
                        minHeight: 5,
                        color: widget.colors[h.asset],
                        backgroundColor: palette.line,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_pct1(h.share)} of portfolio · ${_pct1(h.shareOfType)} of ${h.type}',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    m(MoneyFormat.compact(h.current)),
                    style: AppTypography.bodyStrong.copyWith(
                      color: palette.ink,
                      fontFeatures: _tabular,
                    ),
                  ),
                  Text(
                    _signedPct(h.returnPct),
                    style: AppTypography.caption.copyWith(
                      color: _tone(context, h.gain),
                      fontWeight: FontWeight.w700,
                      fontFeatures: _tabular,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    Widget subtotal(
      String label,
      Iterable<AllocationHolding> l, {
      bool strong = false,
    }) {
      final cur = l.fold(0.0, (s, h) => s + h.current);
      final inv = l.fold(0.0, (s, h) => s + h.invested);
      final share = l.fold(0.0, (s, h) => s + h.share);
      final ret = inv > 0 ? (cur - inv) / inv * 100 : 0.0;
      final style = (strong ? AppTypography.bodyStrong : AppTypography.label)
          .copyWith(color: palette.ink, fontFeatures: _tabular);
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Expanded(child: Text('$label · ${_pct1(share)}', style: style)),
            Text(m(MoneyFormat.compact(cur)), style: style),
            const SizedBox(width: AppSpacing.sm),
            Text(
              _signedPct(ret),
              style: style.copyWith(color: _tone(context, cur - inv)),
            ),
          ],
        ),
      );
    }

    final divider = Divider(height: 1, color: palette.line);
    return AppCard(
      key: _top,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'SHARE OF EVERY HOLDING',
            style: AppTypography.label.copyWith(
              color: palette.ink,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const Key('allocation-search'),
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search_outlined, size: 20),
              hintText: 'Search holdings',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip('All ${alloc.holdings.length}', null),
                for (final t in alloc.types)
                  chip(
                    '${t.type} ${t.count}',
                    t.asset,
                    dot: widget.colors[t.asset],
                  ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: PopupMenuButton<AllocationSort>(
                    key: const Key('allocation-sort'),
                    tooltip: 'Sort',
                    initialValue: _sort,
                    onSelected: (s) => setState(() {
                      _sort = s;
                      _asc = s == AllocationSort.name;
                    }),
                    itemBuilder: (_) => [
                      for (final e in _sortLabels.entries)
                        PopupMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sort_rounded, size: 18, color: palette.muted),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(
                              _sortLabels[_sort]!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.label.copyWith(
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: _asc ? 'Smallest first' : 'Biggest first',
                onPressed: () => setState(() => _asc = !_asc),
                icon: Icon(
                  _asc ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 18,
                ),
              ),
              if (_asset == null && alloc.types.length > 1)
                FilterChip(
                  key: const Key('allocation-group'),
                  label: const Text('By type'),
                  selected: _group,
                  onSelected: (v) => setState(() => _group = v),
                ),
            ],
          ),
          divider,
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Text(
                'No holding matches “${_search.text.trim()}”.',
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: palette.muted),
              ),
            )
          else if (grouped)
            for (final t in alloc.types) ...[
              Builder(
                builder: (_) {
                  final rows = [
                    for (final h in list)
                      if (h.asset == t.asset) h,
                  ];
                  if (rows.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      subtotal('${t.type} · ${rows.length}', rows),
                      for (final h in rows) row(h),
                      divider,
                    ],
                  );
                },
              ),
            ]
          else ...[for (final h in list) row(h), divider],
          if (list.isNotEmpty)
            subtotal(
              'Total · ${list.length} ${list.length == 1 ? 'holding' : 'holdings'}',
              list,
              strong: true,
            ),
        ],
      ),
    );
  }
}

/// The way in, on the holdings list: the types as one bar, tap for the rest.
class AllocationEntryCard extends ConsumerWidget {
  const AllocationEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(investmentsProvider).value ?? const [];
    final prices = ref.watch(holdingPricesProvider).value ?? const {};
    final alloc = buildAllocation(records, prices);
    if (alloc.holdings.length < 2) return const SizedBox.shrink();
    final palette = context.palette;
    final colors = typeColors(context, alloc);
    return AppCard(
      key: const Key('allocation-entry'),
      onTap: () => context.push(PortfolioAllocationScreen.route),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Portfolio Allocation',
                  style: AppTypography.bodyStrong.copyWith(color: palette.ink),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: palette.muted),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  for (final t in alloc.types)
                    Expanded(
                      flex: math.max(1, (t.share * 10).round()),
                      child: ColoredBox(color: colors[t.asset]!),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xxs,
            children: [
              for (final t in alloc.types.take(4))
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(radius: 4, backgroundColor: colors[t.asset]),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      '${t.type} ${_pct1(t.share)}',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Split by type and the share of every holding',
            style: AppTypography.caption.copyWith(color: palette.accentText),
          ),
        ],
      ),
    );
  }
}
