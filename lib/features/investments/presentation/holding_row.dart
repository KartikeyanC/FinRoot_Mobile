import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../price_alerts/application/price_alerts_providers.dart';
import '../../price_alerts/domain/price_alert.dart' show alertTargetFor;
import '../../price_alerts/presentation/price_alerts_screen.dart'
    show openHoldingAlerts;
import '../../privacy/investment_privacy.dart';
import '../application/investment_editor_controller.dart';
import '../application/investments_providers.dart';
import '../domain/bond.dart';
import '../domain/dividend_links.dart';
import '../domain/holding_figures.dart';
import '../domain/holding_returns.dart';
import '../domain/investment.dart';
import '../domain/maturity_due.dart';
import '../domain/returns.dart';
import '../domain/stock_lots.dart';
import 'account_shares.dart';
import 'dividend_history_sheet.dart';
import 'holding_sheet.dart';
import 'investment_form_sheet.dart';

/// A demat account a holding sits in, and how much of it.
typedef HeldIn = ({String label, Color color, double qty});

/// One holding in the list — flat, full width, three aligned rows with every
/// right-hand figure on one right edge:
///
///   Qty. 10 • Avg. 410.00                     LTP 438.00
///   ITC Limited [⏰ 400.00]           +280.00 (+6.83%)
///   Invested          Dividend                 Total
///   4,100.00           75.00                4,380.00
///
/// The figures line has a column each, labels above, so seven- and
/// eight-digit amounts fit in full. A share always shows Dividend ("—" until
/// one is linked); tapping it opens the history, where one can be added. No
/// ⋮ menu on the row (it pushed the right edge in): tap the row for the
/// detail sheet — the price alert, each purchase, Edit and Delete. Nothing is
/// ever cut off; a long name wraps, and a figure too wide for its column
/// shrinks to fit.
///
/// Long-press ticks it for a bulk delete ([onLongPress]); while its list is
/// [selecting], a check circle leads the row and a tap toggles it.
class HoldingRow extends ConsumerWidget {
  const HoldingRow({
    super.key,
    required this.item,
    required this.canWrite,
    this.selecting = false,
    this.selected = false,
    this.onToggle,
    this.onLongPress,
    this.heldIn = const [],
  });

  final PortfolioItem item;
  final bool canWrite;

  /// The demat accounts it sits in, shown as tags under the figures; empty
  /// when there is only one account, or one is picked.
  final List<HeldIn> heldIn;
  final bool selecting;
  final bool selected;
  final VoidCallback? onToggle;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prices = ref.watch(holdingPricesProvider).value ?? const {};
    final h = figuresFor(item, prices);
    final stock = stockKeyOf(h.record);
    final dividends = stock == null
        ? null
        : ref.watch(holdingDividendsProvider).value?[stock];
    final palette = context.palette;
    final m = amountMask(ref);
    final gainColor = h.up ? context.finance.income : context.finance.expense;
    const tabular = [FontFeature.tabularFigures()];
    final muted = AppTypography.label.copyWith(
      color: palette.muted,
      fontWeight: FontWeight.w500,
      fontSize: 13,
    );
    final strong = muted.copyWith(
      color: palette.ink,
      fontWeight: FontWeight.w600,
      fontFeatures: tabular,
    );

    final bond = h.record.bond;
    // An FD or RD with a start date: when it matures.
    final matures = h.record.asset == 'fd' || h.record.asset == 'rd'
        ? maturityDateOf(h.record)
        : null;
    final top = [
      if (bond != null) ...bondCardLine(bond, invested: h.invested),
      if (matures != null)
        'Matures ${DateFormat('d MMM yyyy').format(matures)}',
      if (h.qty > 0) 'Qty. ${m(qtyLabel(h.qty))}',
      if (h.avgPrice > 0) 'Avg. ${m(plainAmount(h.avgPrice, h.currency))}',
      if (h.isGroup) '${h.lots.length} buys',
      // R6: the yearly return, once the first buy is a year old.
      ?xirrLine(itemReturn(item, prices, todayInIndia())),
    ];
    void openDividends() => showDividendHistory(
      context,
      figures: h,
      dividends: dividends,
      canWrite: canWrite,
    );

    return Semantics(
      button: true,
      selected: selecting ? selected : null,
      child: Material(
        color: selected
            ? palette.accent.withValues(alpha: 0.10)
            : Colors.transparent,
        child: InkWell(
          onLongPress: onLongPress,
          onTap: selecting
              ? onToggle
              : () =>
                    openHoldingDetails(context, ref, item, canWrite: canWrite),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenGutter,
              AppSpacing.md,
              AppSpacing.screenGutter,
              0,
            ),
            child: Row(
              children: [
                if (selecting) ...[
                  SelectCheck(on: selected),
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Qty and average price | LTP: what was paid and what
                      // it trades at, on one line.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              top.isEmpty
                                  ? assetLabel(h.asset)
                                  : top.join('  •  '),
                              style: muted,
                            ),
                          ),
                          if (h.ltp case final ltp?) ...[
                            const SizedBox(width: AppSpacing.md),
                            Text.rich(
                              key: const Key('holding-ltp'),
                              TextSpan(
                                children: [
                                  TextSpan(text: 'LTP ', style: muted),
                                  TextSpan(
                                    text: m(plainAmount(ltp, h.currency)),
                                    style: strong,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      // Name (+ price alert) | profit (return on what was
                      // paid). The line is as tall as the alarm tag's target,
                      // which takes the place of the gaps around the name.
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: nameLineHeight,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: AppSpacing.xs,
                                children: [
                                  Text(
                                    h.name,
                                    style: AppTypography.bodyStrong.copyWith(
                                      color: palette.ink,
                                      fontSize: 16,
                                    ),
                                  ),
                                  if (h.canAlert)
                                    HoldingAlarmTag(
                                      symbol: h.symbol,
                                      name: h.name,
                                      currency: h.currency,
                                      canWrite: canWrite,
                                      onNeedTicker: () =>
                                          _needTicker(context, h.record),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  m(signedAmount(h.gain, h.currency)),
                                  key: const Key('holding-gain'),
                                  style: AppTypography.bodyStrong.copyWith(
                                    color: gainColor,
                                    fontSize: 16,
                                    fontFeatures: tabular,
                                  ),
                                ),
                                if (h.returnPct != null) ...[
                                  const SizedBox(width: AppSpacing.xs),
                                  Text(
                                    '(${signedPct(h.returnPct)})',
                                    key: const Key('holding-pct'),
                                    style: muted.copyWith(
                                      color: gainColor,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: tabular,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      // Invested | Dividend | Total — labels above, each
                      // figure its own column, so 1,05,89,600.00 fits in full.
                      // A share always has the Dividend column (tap it for the
                      // history, or to add one); anything else has two.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _FigureCell(
                              key: const Key('holding-invested'),
                              label: 'Invested',
                              value: m(plainAmount(h.invested, h.currency)),
                            ),
                          ),
                          if (stock != null)
                            Expanded(
                              child: _FigureCell(
                                key: const Key('holding-div'),
                                label: 'Dividend',
                                value: dividends == null
                                    ? '—'
                                    : m(plainAmount(dividends.total, 'INR')),
                                color: dividends == null
                                    ? palette.muted
                                    : context.finance.income,
                                align: CrossAxisAlignment.center,
                                onTap: openDividends,
                                semanticsHint: 'Show dividend history',
                              ),
                            ),
                          Expanded(
                            child: _FigureCell(
                              key: const Key('holding-total'),
                              label: 'Total',
                              value: m(plainAmount(h.current, h.currency)),
                              align: CrossAxisAlignment.end,
                            ),
                          ),
                        ],
                      ),
                      if (heldIn.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: Wrap(
                            spacing: AppSpacing.md,
                            runSpacing: AppSpacing.xxs,
                            children: [
                              for (final a in heldIn)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AccountDot(a.color),
                                    const SizedBox(width: 5),
                                    Text(
                                      heldIn.length > 1 && a.qty > 0
                                          ? '${a.label} ${m(qtyLabel(a.qty))}'
                                          : a.label,
                                      style: muted.copyWith(color: palette.ink),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                    ],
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

/// "XIRR +12.40% a year" for a holding held a year or more ("est." for a
/// SIP added by hand); null otherwise — under a year the row's own % is the
/// plain gain already.
String? xirrLine(HoldingReturn? r) {
  final f = r?.figure;
  if (f == null || f.kind != ReturnKind.xirr) return null;
  return 'XIRR ${f.text}${r!.estimated ? ' (est.)' : ''}';
}

/// Opens [item]'s detail sheet, as tapping its row does (the cards view
/// uses it too).
Future<void> openHoldingDetails(
  BuildContext context,
  WidgetRef ref,
  PortfolioItem item, {
  required bool canWrite,
}) {
  final prices = ref.read(holdingPricesProvider).value ?? const {};
  final h = figuresFor(item, prices);
  final stock = stockKeyOf(h.record);
  final dividends = stock == null
      ? null
      : ref.read(holdingDividendsProvider).value?[stock];
  return showHoldingSheet(
    context,
    item: item,
    canWrite: canWrite,
    onEdit: (r) => openInvestmentForm(context, editing: r),
    onDelete: (r, what) => deleteHolding(context, ref, r, what),
    onNeedTicker: () => _needTicker(context, h.record),
    onDividends: stock == null
        ? null
        : () => showDividendHistory(
            context,
            figures: h,
            dividends: dividends,
            canWrite: canWrite,
          ),
  );
}

void _needTicker(BuildContext context, InvestmentRecord record) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Add the ticker first to set a price alert')),
  );
  openInvestmentForm(context, editing: record);
}

/// Confirms, then deletes one holding record. [what] names it in the
/// question ("ITC", "the purchase on 28 Oct 2026").
Future<void> deleteHolding(
  BuildContext context,
  WidgetRef ref,
  InvestmentRecord record,
  String what,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(investmentEditorControllerProvider);
  final ok = await confirmDestructive(context, title: 'Delete $what?');
  if (!ok) return;
  try {
    await controller.delete(record.id);
    messenger.showSnackBar(const SnackBar(content: Text('Deleted')));
  } on Failure catch (f) {
    messenger.showSnackBar(SnackBar(content: Text(f.message)));
  }
}

/// The name line's height: the alarm tag's tap target, which stands in for
/// the gaps above and below the name, so the tag costs the row no height.
const nameLineHeight = 40.0;

/// One column of the figures line: a small label over the figure, which
/// shrinks rather than wraps when it is very long. With [onTap] it is a
/// button whose target spans the row's bottom padding (48dp).
class _FigureCell extends StatelessWidget {
  const _FigureCell({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.align = CrossAxisAlignment.start,
    this.onTap,
    this.semanticsHint,
  });

  final String label;
  final String value;
  final Color? color;
  final CrossAxisAlignment align;
  final VoidCallback? onTap;
  final String? semanticsHint;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fit = switch (align) {
      CrossAxisAlignment.center => Alignment.center,
      CrossAxisAlignment.end => Alignment.centerRight,
      _ => Alignment.centerLeft,
    };
    final body = Padding(
      padding: const EdgeInsets.only(top: 2, bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: align,
        children: [
          Text(
            label,
            style: AppTypography.label.copyWith(
              color: palette.muted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: fit,
            child: Text(
              value,
              maxLines: 1,
              style: AppTypography.label.copyWith(
                color: color ?? palette.ink,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
    final cell = MergeSemantics(
      child: Semantics(button: onTap != null, hint: semanticsHint, child: body),
    );
    if (onTap == null) return cell;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: cell,
      ),
    );
  }
}

/// The price alert on a holding: an alarm and the amount ("⏰ 400.00") once
/// one is set — accent while watching, green once it fired — and a quiet
/// alarm-plus icon to set one. Without a ticker it asks for one first.
class HoldingAlarmTag extends ConsumerWidget {
  const HoldingAlarmTag({
    super.key,
    required this.symbol,
    required this.name,
    required this.currency,
    required this.canWrite,
    required this.onNeedTicker,
  });

  final String? symbol;
  final String name;
  final String currency;
  final bool canWrite;
  final VoidCallback onNeedTicker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sym = symbol;
    final alerts = ref.watch(priceAlertsProvider).value ?? const [];
    final t = sym == null ? null : alertTargetFor(sym, alerts);
    if (t == null && !canWrite) return const SizedBox.shrink();

    final palette = context.palette;
    final m = amountMask(ref);
    final tone = t == null
        ? null
        : (t.triggered ? Tones.mint(context) : Tones.accent(context));
    final onTap = sym == null
        ? onNeedTicker
        : () => openHoldingAlerts(context, ref, symbol: sym, name: name);

    // A [nameLineHeight] × 48dp target around a small visual, right after the
    // name and centred on its line at any text size; the target is the name
    // line itself, so it adds no height to the row.
    return Tooltip(
      message: t == null ? 'Set a price alert' : 'Price alerts',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: t == null ? 'Set a price alert' : null,
        child: InkResponse(
          key: const Key('holding-alarm'),
          onTap: onTap,
          radius: 24,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: nameLineHeight,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              child: t == null
                  ? Icon(
                      Icons.alarm_add_outlined,
                      size: 16,
                      color: palette.faint,
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tone!.bg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            t.triggered
                                ? Icons.alarm_on_rounded
                                : Icons.alarm_rounded,
                            size: 13,
                            color: tone.fg,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${m(plainAmount(t.price, currency))}'
                            '${t.more > 0 ? ' +${t.more}' : ''}',
                            style: AppTypography.label.copyWith(
                              color: tone.fg,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bond facts on a holding card's top line: maturity, then the next
/// payout while one is still to come.
List<String> bondCardLine(
  BondTerms bond, {
  required double invested,
  DateTime? asOf,
}) {
  final today = asOf ?? DateTime.now();
  final end = bond.maturityDate;
  if (end == null) return const [];
  final fmt = DateFormat('d MMM yyyy');
  final f = BondFigures.of(bond, invested: invested, asOf: today);
  final next = f.nextPayout;
  final matured = !end.isAfter(DateTime(today.year, today.month, today.day));
  return [
    matured ? 'Matured ${fmt.format(end)}' : 'Matures ${fmt.format(end)}',
    if (next != null && next != end) 'Next payout ${fmt.format(next)}',
  ];
}
