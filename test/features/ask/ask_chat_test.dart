import 'package:finroot_mobile/features/ask/domain/ask_chart_format.dart';
import 'package:finroot_mobile/features/ask/domain/ask_chat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('isAskLive needs ok and ready', () {
    expect(isAskLive({'ok': true, 'ready': true}), isTrue);
    expect(isAskLive({'ok': true, 'ready': false}), isFalse);
    expect(isAskLive(null), isFalse);
  });

  test('parseReply reads text and chart blocks, drops bad ones', () {
    final r = parseReply({
      'blocks': [
        {'type': 'text', 'text': 'You spent ₹4,000 on food.'},
        {
          'type': 'chart',
          'chart': {
            'kind': 'bar',
            'title': 'Food by month',
            'unit': 'INR',
            'points': [
              {'label': '2026-11', 'value': 3000},
              {'label': '2026-12', 'value': '4000'},
              {'label': '', 'value': 1},
            ],
          },
        },
        {'type': 'chart', 'chart': {'kind': 'radar', 'points': <Object>[]}},
      ],
      'used': 3,
      'cap': 100,
    });
    expect(r, isNotNull);
    expect(r!.blocks, hasLength(2));
    expect(r.blocks[0].text, startsWith('You spent'));
    expect(r.blocks[1].chart!.points, hasLength(2));
    expect(r.quota!.used, 3);
    expect(parseReply({'blocks': <Object>[]}), isNull);
    expect(parseReply('x'), isNull);
  });

  test('toMessages sends text, names charts and skips empties', () {
    final entries = [
      AskEntry(fromMe: true, blocks: const [AskBlock.text('Food?')], at: DateTime(2026)),
      AskEntry(
        fromMe: false,
        blocks: const [
          AskBlock.text('Here.'),
          AskBlock.chart(
            AskChart(
              kind: AskChartKind.bar,
              title: 'Food',
              unit: AskChartUnit.inr,
              points: [AskPoint('Nov', 1)],
            ),
          ),
        ],
        at: DateTime(2026),
      ),
      AskEntry(fromMe: true, blocks: const [AskBlock.text('  ')], at: DateTime(2026)),
    ];
    expect(toMessages(entries), [
      {'role': 'user', 'content': 'Food?'},
      {'role': 'assistant', 'content': 'Here.\n[Chart: Food]'},
    ]);
  });

  test('history survives a round trip', () {
    final entries = [
      AskEntry(fromMe: true, blocks: const [AskBlock.text('Hi')], at: DateTime(2026, 12, 7)),
    ];
    final back = decodeHistory(encodeHistory(entries));
    expect(back, hasLength(1));
    expect(back.first.fromMe, isTrue);
    expect(back.first.blocks.first.text, 'Hi');
    expect(decodeHistory('not json'), isEmpty);
    expect(decodeHistory(null), isEmpty);
  });

  test('quotaText', () {
    expect(quotaText(null), isNull);
    expect(quotaText(const AskQuota(0, 0)), isNull);
    expect(quotaText(const AskQuota(4, 100)), '4 of 100 this month');
    expect(quotaText(const AskQuota(120, 100)), '100 of 100 this month');
    expect(quotaText(const AskQuota(9, -1)), '9 asked this month');
  });

  test('chart labels and values', () {
    expect(shortLabel('2026-11'), 'Nov');
    expect(shortLabel('Groceries'), 'Grocer');
    expect(chartValue(12.34, AskChartUnit.percent, (v) => ''), '12.3%');
    expect(chartValue(3.6, AskChartUnit.count, (v) => ''), '4');
    expect(chartValue(5, AskChartUnit.inr, (v) => 'INR $v'), 'INR 5.0');
  });
}
