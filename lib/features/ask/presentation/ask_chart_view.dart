import 'package:flutter/material.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../domain/ask_chart_format.dart';
import '../domain/ask_chat.dart';

/// A chart from an Ask FinRoot answer (R8), drawn with the app's own chart
/// pieces: capsule columns for bars and trends (tap one for its value), and
/// share bars for a pie. Spaces uses it for its history too.
class AskChartView extends StatefulWidget {
  const AskChartView({super.key, required this.chart});

  final AskChart chart;

  @override
  State<AskChartView> createState() => _AskChartViewState();
}

class _AskChartViewState extends State<AskChartView> {
  late int _selected = widget.chart.points.length - 1;

  String _v(double v) => chartValue(v, widget.chart.unit, (x) => MoneyFormat.compact(x));

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final c = widget.chart;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          c.title,
          style: AppTypography.label.copyWith(color: palette.ink),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (c.kind == AskChartKind.pie)
          _Shares(chart: c, format: _v)
        else
          CapsuleColumns(
            columns: [
              for (final p in c.points)
                CapsuleColumn(label: shortLabel(p.label), value: p.value < 0 ? 0 : p.value),
            ],
            selected: _selected.clamp(0, c.points.length - 1),
            onSelect: (i) => setState(() => _selected = i),
            bubble: (i) => (_v(c.points[i].value), c.points[i].label),
            semanticsLabel: [
              for (final p in c.points) '${p.label}: ${_v(p.value)}',
            ].join(', '),
            height: 160,
            labelStep: c.points.length > 8 ? 2 : 1,
          ),
      ],
    );
  }
}

class _Shares extends StatelessWidget {
  const _Shares({required this.chart, required this.format});

  final AskChart chart;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final total = chart.points.fold<double>(0, (a, p) => a + p.value);
    return Column(
      children: [
        for (final p in chart.points)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Semantics(
              label: '${p.label}: ${format(p.value)}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          p.label,
                          style: AppTypography.caption.copyWith(color: palette.ink),
                        ),
                      ),
                      Text(
                        format(p.value),
                        style: AppTypography.caption.copyWith(color: palette.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: total > 0 ? (p.value / total).clamp(0.0, 1.0) : 0,
                      minHeight: 8,
                      backgroundColor: palette.line,
                      color: palette.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
