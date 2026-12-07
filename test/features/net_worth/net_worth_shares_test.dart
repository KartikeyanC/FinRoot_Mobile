import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/features/net_worth/data/net_worth_gateway.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth_shares.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

// R6 (Fold parity #42): an item owned in part, and its value over time — the
// web's countedAmount / isOwnershipMissing / isValuesMissing.
Decimal d(String v) => Decimal.parse(v);
Money inr(String v) => Money.parse(v);

NetWorthEntry entry(String kind, String amount, [String? share]) =>
    NetWorthEntry(
      id: '$kind$amount',
      kind: kind,
      group: kind == 'asset' ? 'other_asset' : 'home_loan',
      name: 'x',
      amount: inr(amount),
      ownershipPct: share == null ? null : d(share),
    );

void main() {
  group('counted amount', () {
    test('value × share, to the paisa', () {
      expect(countedAmount(inr('8000000'), d('50')), inr('4000000'));
      expect(countedAmount(inr('100'), d('33.33')), inr('33.33'));
      // 1,000.01 × 12.5 % = 125.00125 → 125.00
      expect(countedAmount(inr('1000.01'), d('12.5')), inr('125'));
      // half a paisa rounds up, like the web's Math.round
      expect(countedAmount(inr('0.01'), d('50')), inr('0.01'));
    });

    test('an entry counts its share; a whole one its amount', () {
      expect(entry('asset', '8000000', '50').counted, inr('4000000'));
      expect(entry('asset', '8000000', '50').partlyOwned, isTrue);
      expect(entry('asset', '8000000').counted, inr('8000000'));
      expect(entry('asset', '8000000').partlyOwned, isFalse);
    });

    test('totals add what is counted', () {
      final t = NetWorthTotals.of([
        entry('asset', '8000000', '50'),
        entry('asset', '100000'),
        entry('liability', '3000000', '50'),
      ]);
      expect(t.assets, inr('4100000'));
      expect(t.liabilities, inr('1500000'));
      expect(t.netWorth, inr('2600000'));
    });
  });

  group('reading and typing a share', () {
    test('a missing, null or junk column reads as 100', () {
      final base = {
        'id': 'r1',
        'kind': 'asset',
        'grp': 'other_asset',
        'name': 'Flat',
        'amount': '8000000',
      };
      expect(NetWorthEntry.fromRow(base).share, kFullShare);
      expect(
        NetWorthEntry.fromRow({...base, 'ownership_pct': null}).share,
        kFullShare,
      );
      expect(
        NetWorthEntry.fromRow({...base, 'ownership_pct': '50.00'}).share,
        d('50'),
      );
      expect(
        NetWorthEntry.fromRow({...base, 'ownership_pct': 33.33}).counted,
        inr('2666400'),
      );
      expect(shareFromRow(0), kFullShare);
      expect(shareFromRow('abc'), kFullShare);
      expect(shareFromRow(150), kFullShare);
    });

    test('the form field: empty is 100, more than 0, at most 100', () {
      expect(parseShare(''), kFullShare);
      expect(parseShare(' 50 % '), d('50'));
      expect(parseShare('33.333'), d('33.33'));
      expect(parseShare('half'), isNull);
      expect(validateShare(''), isNull);
      expect(validateShare('50'), isNull);
      expect(validateShare('100'), isNull);
      expect(validateShare('0'), 'Your share must be more than 0%');
      expect(validateShare('-5'), 'Your share must be more than 0%');
      expect(validateShare('100.5'), "Your share can't be more than 100%");
      expect(validateShare('x'), isNotNull);
    });

    test('labels drop trailing zeros', () {
      expect(shareLabel(d('50.00')), '50');
      expect(shareLabel(d('33.33')), '33.33');
      expect(shareLabel(d('12.50')), '12.5');
    });
  });

  group('an older database', () {
    test('no ownership_pct column', () {
      expect(
        isOwnershipMissing(
          code: 'PGRST204',
          message:
              "Could not find the 'ownership_pct' column of "
              "'net_worth_entries' in the schema cache",
        ),
        isTrue,
      );
      expect(
        isOwnershipMissing(
          code: '42703',
          message: 'column "ownership_pct" does not exist',
        ),
        isTrue,
      );
      // Another missing column is a real error.
      expect(
        isOwnershipMissing(code: 'PGRST204', message: "the 'grp' column"),
        isFalse,
      );
      expect(
        isOwnershipMissing(code: '23514', message: 'ownership_pct'),
        isFalse,
      );
    });

    test('no value history table', () {
      expect(isValuesMissing(code: '42P01'), isTrue);
      expect(isValuesMissing(code: 'PGRST205'), isTrue);
      expect(
        isValuesMissing(
          message:
              "Could not find the table 'public.net_worth_entry_values' in "
              'the schema cache',
        ),
        isTrue,
      );
      expect(isValuesMissing(code: '42501', message: 'denied'), isFalse);
    });

    Future<(NetWorthSaved, List<bool>)> save(
      String share, {
      required bool withShare,
      String code = 'PGRST204',
    }) async {
      final tries = <bool>[];
      final draft = NetWorthDraft(
        kind: 'asset',
        group: 'other_asset',
        name: 'Flat',
        amount: inr('8000000'),
        ownershipPct: d(share),
      );
      final saved = await saveWithShareFallback(draft, (w) async {
        tries.add(w);
        if (w) {
          throw PostgrestException(
            code: code,
            message: "Could not find the 'ownership_pct' column",
          );
        }
        return null;
      }, withShare: withShare);
      return (saved, tries);
    }

    test('a save retries without the share, and says so', () async {
      var (saved, tries) = await save('50', withShare: true);
      expect(saved, NetWorthSaved.savedAtFullShare);
      expect(tries, [true, false]);
      // At 100 nothing was lost: no warning.
      (saved, tries) = await save('100', withShare: true);
      expect(saved, NetWorthSaved.saved);
      expect(tries, [true, false]);
      // An add at 100 leaves the column out from the start.
      (saved, tries) = await save('100', withShare: false);
      expect(saved, NetWorthSaved.saved);
      expect(tries, [false]);
    });

    test('any other error is not retried', () async {
      await expectLater(
        save('50', withShare: true, code: '42501'),
        throwsA(isA<PostgrestException>()),
      );
    });
  });

  group('value over time', () {
    EntryValue v(String id, String value, DateTime on) =>
        EntryValue(id: id, value: inr(value), asOf: on);

    test('newest first, each with the change from the one before', () {
      final rows = valuesWithChanges([
        v('a', '5000000', DateTime(2023)),
        v('c', '6200000', DateTime(2026, 12, 7)),
        v('b', '6500000', DateTime(2024, 3, 31)),
      ]);
      expect([for (final r in rows) r.value.id], ['c', 'b', 'a']);
      expect(rows[0].change, inr('-300000'));
      expect(rows[1].change, inr('1500000'));
      expect(rows[2].change, isNull);
    });

    test('a row from the server', () {
      final e = EntryValue.fromRow({
        'id': 'v1',
        'value': '6200000.50',
        'as_of': '2024-03-31',
      });
      expect(e.value, inr('6200000.50'));
      expect(e.asOf, DateTime(2024, 3, 31));
    });

    test('today is the date in India', () {
      // 20:00 UTC on 6 Dec is 01:30 on 7 Dec in India.
      expect(indiaToday(DateTime.utc(2026, 12, 6, 20)), DateTime(2026, 12, 7));
      expect(indiaToday(DateTime.utc(2026, 12, 6, 18)), DateTime(2026, 12, 6));
      expect(isoDate(DateTime(2024, 3, 5)), '2024-03-05');
    });

    test('a past value: a date up to today and a value of zero or more', () {
      final today = DateTime(2026, 12, 7);
      expect(pastValueError(null, '100', today), 'Pick a date up to today');
      expect(
        pastValueError(DateTime(2026, 12, 8), '100', today),
        'Pick a date up to today',
      );
      expect(
        pastValueError(DateTime(2026, 12, 7), '', today),
        'Enter the value on that date',
      );
      expect(
        pastValueError(DateTime(2026, 12, 7), '-1', today),
        'Enter the value on that date',
      );
      expect(pastValueError(DateTime(2026, 12, 7), '0', today), isNull);
      expect(pastValueError(DateTime(2024, 3, 31), '62,00,000', today), isNull);
    });
  });
}
