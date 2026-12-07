/// R8 (0.1.51) — Ask FinRoot, the pure part. The phone's twin of the web's
/// `src/lib/aiChat.ts`. The `ai-chat` edge function does the asking; this
/// checks what comes back and shapes the conversation that is sent.
///
/// The conversation is kept on this device only (shared_preferences, per
/// workspace): nothing about it is stored on the server except a count.
library;

import 'dart:convert';

const kAskMaxKept = 40;

/// What the function reads (handler.ts MAX_TURNS).
const kAskMaxSent = 12;
const kAskMaxChars = 2000;
const kAskHistoryPrefix = 'finroot.ask.';

const kAskSuggestions = [
  'How much did I spend this month, and on what?',
  'Which category grew the most compared with last month?',
  'What are my account balances?',
  'How are my budgets doing?',
  'Show my spending for the last 6 months as a chart',
];

enum AskChartKind { bar, line, pie }

enum AskChartUnit { inr, count, percent }

class AskPoint {
  const AskPoint(this.label, this.value);
  final String label;
  final double value;
}

class AskChart {
  const AskChart({
    required this.kind,
    required this.title,
    required this.unit,
    required this.points,
  });

  final AskChartKind kind;
  final String title;
  final AskChartUnit unit;
  final List<AskPoint> points;

  static AskChart? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = switch (raw['kind']) {
      'bar' => AskChartKind.bar,
      'line' => AskChartKind.line,
      'pie' => AskChartKind.pie,
      _ => null,
    };
    if (kind == null || raw['points'] is! List) return null;
    final points = <AskPoint>[];
    for (final p in (raw['points'] as List).take(24)) {
      if (p is! Map) continue;
      final label = '${p['label'] ?? ''}'.trim();
      final v = p['value'];
      final value = v is num ? v.toDouble() : double.tryParse('$v');
      if (label.isEmpty || value == null || !value.isFinite) continue;
      points.add(AskPoint(label, value));
    }
    if (points.isEmpty) return null;
    final unit = switch (raw['unit']) {
      'count' => AskChartUnit.count,
      'percent' => AskChartUnit.percent,
      _ => AskChartUnit.inr,
    };
    final title = '${raw['title'] ?? 'Chart'}';
    return AskChart(
      kind: kind,
      title: title.length > 80 ? title.substring(0, 80) : title,
      unit: unit,
      points: points,
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'title': title,
    'unit': switch (unit) {
      AskChartUnit.inr => 'INR',
      AskChartUnit.count => 'count',
      AskChartUnit.percent => 'percent',
    },
    'points': [
      for (final p in points) {'label': p.label, 'value': p.value},
    ],
  };
}

/// A text block when [chart] is null.
class AskBlock {
  const AskBlock.text(String this.text) : chart = null;
  const AskBlock.chart(AskChart this.chart) : text = null;

  final String? text;
  final AskChart? chart;

  static AskBlock? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['type'] == 'text') {
      final t = raw['text'];
      return t is String && t.trim().isNotEmpty ? AskBlock.text(t) : null;
    }
    if (raw['type'] == 'chart') {
      final c = AskChart.fromJson(raw['chart']);
      return c == null ? null : AskBlock.chart(c);
    }
    return null;
  }

  Map<String, dynamic> toJson() => chart != null
      ? {'type': 'chart', 'chart': chart!.toJson()}
      : {'type': 'text', 'text': text};
}

class AskEntry {
  const AskEntry({required this.fromMe, required this.blocks, required this.at});

  final bool fromMe;
  final List<AskBlock> blocks;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'role': fromMe ? 'user' : 'assistant',
    'blocks': [for (final b in blocks) b.toJson()],
    'at': at.millisecondsSinceEpoch,
  };

  static AskEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final role = raw['role'];
    if (role != 'user' && role != 'assistant') return null;
    final blocks = [
      for (final b in (raw['blocks'] is List ? raw['blocks'] as List : const []))
        ?AskBlock.fromJson(b),
    ];
    final at = raw['at'];
    if (blocks.isEmpty || at is! int) return null;
    return AskEntry(
      fromMe: role == 'user',
      blocks: blocks,
      at: DateTime.fromMillisecondsSinceEpoch(at),
    );
  }
}

class AskQuota {
  const AskQuota(this.used, this.cap);
  final int used;

  /// 0: not on this plan; negative: no limit.
  final int cap;
}

/// `GET ai-chat?ping=1`: shown only when deployed with a key AND migrated.
bool isAskLive(Object? data) =>
    data is Map && data['ok'] == true && data['ready'] == true;

AskQuota? quotaFrom(Object? data) {
  if (data is! Map) return null;
  final used = data['used'];
  final cap = data['cap'];
  return used is num && cap is num ? AskQuota(used.toInt(), cap.toInt()) : null;
}

/// The reply's blocks, or null when it can't be read.
({List<AskBlock> blocks, AskQuota? quota})? parseReply(Object? data) {
  if (data is! Map || data['blocks'] is! List) return null;
  final blocks = [
    for (final b in data['blocks'] as List) ?AskBlock.fromJson(b),
  ];
  if (blocks.isEmpty) return null;
  return (blocks: blocks, quota: quotaFrom(data));
}

/// The conversation as the function wants it: text only, charts named.
List<Map<String, String>> toMessages(List<AskEntry> entries) {
  final out = <Map<String, String>>[];
  for (final e in entries) {
    var content = [
      for (final b in e.blocks) b.chart != null ? '[Chart: ${b.chart!.title}]' : b.text!,
    ].join('\n');
    if (content.length > kAskMaxChars) content = content.substring(0, kAskMaxChars);
    if (content.trim().isEmpty) continue;
    out.add({'role': e.fromMe ? 'user' : 'assistant', 'content': content});
  }
  return out.length > kAskMaxSent ? out.sublist(out.length - kAskMaxSent) : out;
}

String? quotaText(AskQuota? q) {
  if (q == null || q.cap == 0) return null;
  if (q.cap < 0) return '${q.used} asked this month';
  return '${q.used > q.cap ? q.cap : q.used} of ${q.cap} this month';
}

String encodeHistory(List<AskEntry> entries) {
  final kept = entries.length > kAskMaxKept
      ? entries.sublist(entries.length - kAskMaxKept)
      : entries;
  return jsonEncode([for (final e in kept) e.toJson()]);
}

List<AskEntry> decodeHistory(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw);
    if (list is! List) return const [];
    final out = [for (final e in list) ?AskEntry.fromJson(e)];
    return out.length > kAskMaxKept ? out.sublist(out.length - kAskMaxKept) : out;
  } on FormatException {
    return const [];
  }
}

/// A value on a chart label.
String chartValue(double v, AskChartUnit unit, String Function(double) inr) =>
    switch (unit) {
      AskChartUnit.percent => '${(v * 10).round() / 10}%',
      AskChartUnit.count => v.round().toString(),
      AskChartUnit.inr => inr(v),
    };
