import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/import/domain/import_merchant.dart';
import 'package:finroot_mobile/features/import/domain/import_rows.dart';
import 'package:finroot_mobile/features/merchants/domain/merchant_engine.dart';
import 'package:finroot_mobile/features/merchants/domain/phone_categories.dart';
import 'package:finroot_mobile/features/merchants/presentation/learn_rule_prompt.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

MerchantRule _rule(
  String id,
  MerchantRuleKind kind,
  List<String> patterns,
  String category, {
  String? sub,
  TxnType? type,
  String? name,
}) => MerchantRule(
  id: id,
  kind: kind,
  patterns: patterns,
  category: category,
  subcategory: sub,
  type: type,
  name: name,
  updatedAt: '2026-12-01T00:00:00.000Z',
);

HistoryTxn _h(
  String description,
  String date,
  String category, {
  String? sub,
  TxnType type = TxnType.expense,
  double amount = 100,
}) => HistoryTxn(
  description: description,
  type: type,
  amount: amount,
  date: date,
  category: category,
  subcategory: sub,
);

void main() {
  group('rules precedence', () {
    const upi = 'UPI/DR/412345678901/SWIGGY/YESB/swiggy@icici/Payment';

    test('UPI ID, then exact payee, then the longest contains, then seeds', () {
      final rules = [
        _rule('c1', MerchantRuleKind.contains, ['swiggy'], 'A'),
        _rule('p1', MerchantRuleKind.payee, ['swiggy'], 'B'),
        _rule('v1', MerchantRuleKind.vpa, ['swiggy@icici'], 'C'),
      ];
      expect(
        suggest(description: upi, type: TxnType.expense, rules: rules)?.ruleId,
        'v1',
      );
      expect(
        suggest(
          description: upi,
          type: TxnType.expense,
          rules: rules.take(2).toList(),
        )?.ruleId,
        'p1',
      );
      expect(
        suggest(
          description: upi,
          type: TxnType.expense,
          rules: rules.take(1).toList(),
        )?.ruleId,
        'c1',
      );
      final seed = suggest(description: upi, type: TxnType.expense);
      expect(seed?.source, SuggestionSource.seed);
      expect(seed?.category, 'Food & Dining');
    });

    test('the longest contains pattern wins; a typed rule fits its type', () {
      final rules = [
        _rule('short', MerchantRuleKind.contains, ['sai'], 'A'),
        _rule('long', MerchantRuleKind.contains, ['sai stores'], 'B'),
        _rule(
          'inc',
          MerchantRuleKind.contains,
          ['sri sai stores'],
          'C',
          type: TxnType.income,
        ),
      ];
      expect(
        suggest(
          description: 'Sri Sai Stores',
          type: TxnType.expense,
          rules: rules,
        )?.ruleId,
        'long',
      );
      expect(
        suggest(
          description: 'Sri Sai Stores',
          type: TxnType.income,
          rules: rules,
        )?.ruleId,
        'inc',
      );
    });

    test('a rule beats the salary/interest/charges words', () {
      final s = suggest(
        description: 'SMS CHG FOR QTR',
        type: TxnType.expense,
        rules: [
          _rule('sms', MerchantRuleKind.contains, ['sms chg'], 'Utilities'),
        ],
      );
      expect(s?.source, SuggestionSource.rule);
    });

    test('an income rule keeps no subcategory', () {
      final s = suggest(
        description: 'ACME',
        type: TxnType.income,
        rules: [
          _rule('a', MerchantRuleKind.payee, ['acme'], 'Salary', sub: 'X'),
        ],
      );
      expect(s?.subcategory, isNull);
    });

    test('salary by history: the same payee in each of two months, ±15%', () {
      final history = [
        _h(
          'ACME PAYOUT',
          '2026-10-31',
          'Salary',
          type: TxnType.income,
          amount: 50000,
        ),
        _h(
          'ACME PAYOUT',
          '2026-09-30',
          'Salary',
          type: TxnType.income,
          amount: 47000,
        ),
      ];
      final s = suggest(
        description: 'ACME PAYOUT',
        type: TxnType.income,
        amount: 52000,
        date: '2026-11-30',
        history: history,
      );
      expect(s?.special, SpecialKind.salary);
      expect(
        suggest(
          description: 'ACME PAYOUT',
          type: TxnType.income,
          amount: 80000,
          date: '2026-11-30',
          history: history,
        ),
        isNull,
      );
    });
  });

  group('learning', () {
    test('shouldOfferRule', () {
      const s = Suggestion(
        payee: 'Swiggy',
        category: 'Food & Dining',
        subcategory: 'Outside Food',
        source: SuggestionSource.seed,
      );
      expect(
        shouldOfferRule(
          'Swiggy',
          s,
          category: 'Food & Dining',
          subcategory: 'Outside Food',
        ),
        isFalse,
      );
      expect(
        shouldOfferRule(
          'Swiggy',
          s,
          category: 'Food & Dining',
          subcategory: 'Snacks',
        ),
        isTrue,
      );
      expect(
        shouldOfferRule(
          'Sri Sai',
          null,
          category: 'Food & Dining',
          subcategory: null,
        ),
        isTrue,
      );
      expect(
        shouldOfferRule(
          '  ',
          null,
          category: 'Food & Dining',
          subcategory: null,
        ),
        isFalse,
      );
    });

    test('withLearnedRule adds a payee rule, or a vpa one, and updates', () {
      final now = DateTime.utc(2026, 12, 4);
      var rules = withLearnedRule(
        const [],
        payee: 'Sri Sai Stores',
        type: TxnType.expense,
        category: 'Food & Dining',
        subcategory: 'Snacks',
        now: now,
        newId: () => 'n1',
      );
      expect(rules.single.kind, MerchantRuleKind.payee);
      expect(rules.single.patterns, ['sri sai stores']);
      expect(rules.single.name, 'Sri Sai Stores');
      expect(rules.single.updatedAt, '2026-12-04T00:00:00.000Z');

      rules = withLearnedRule(
        [
          ...rules,
          _rule('other', MerchantRuleKind.vpa, [
            'x@ybl',
          ], 'Shopping & Personal'),
        ],
        payee: 'Sri Sai Stores',
        type: TxnType.expense,
        category: 'Food & Dining',
        subcategory: 'Room Cooking / Groceries',
        now: now,
      );
      // Updated in place of a new one, and moved to the end (newest last).
      expect(rules.map((r) => r.id), ['other', 'n1']);
      expect(rules.last.subcategory, 'Room Cooking / Groceries');

      rules = withLearnedRule(
        rules,
        payee: 'Sai',
        vpa: 'Sai@OKAXIS',
        type: TxnType.income,
        category: 'Business',
        subcategory: 'ignored',
        now: now,
        newId: () => 'n2',
      );
      expect(rules.last.kind, MerchantRuleKind.vpa);
      expect(rules.last.patterns, ['sai@okaxis']);
      expect(rules.last.subcategory, isNull);
    });

    test('at most 500 rules: the oldest go', () {
      final many = [
        for (var i = 0; i < 501; i++)
          _rule('r$i', MerchantRuleKind.payee, ['p$i'], 'X'),
      ];
      final trimmed = trimRules(many);
      expect(trimmed, hasLength(kMaxMerchantRules));
      expect(trimmed.first.id, 'r1');
    });

    test('learnOfferFor: suggestion kept, changed, or none', () {
      const seed = Suggestion(
        payee: 'Swiggy',
        category: 'Food & Dining',
        subcategory: 'Outside Food',
        source: SuggestionSource.seed,
      );
      LearnOffer? offer(
        String text,
        String category,
        String? sub,
        Suggestion? s, {
        List<HistoryTxn> history = const [],
        bool canWrite = true,
      }) => learnOfferFor(
        description: text,
        type: TxnType.expense,
        phoneCategory: category,
        sub: sub,
        suggestion: s,
        canWrite: canWrite,
        history: history,
      );

      expect(offer('Swiggy', 'Food & Dining', 'Outside Food', seed), isNull);
      final changed = offer('Swiggy', 'Food & Dining', 'Snacks', seed)!;
      expect(changed.payee, 'Swiggy');
      expect(changed.label, 'Food & Dining › Snacks');
      expect(
        offer('Swiggy', 'Food & Dining', 'Snacks', seed, canWrite: false),
        isNull,
      );
      // No suggestion: a one-off note never asks…
      expect(offer('Lunch with team', 'Food & Dining', null, null), isNull);
      // …a payee filed the same way before does, in the stored names.
      final seen = offer(
        'Ravi tea stall',
        'Transport',
        null,
        null,
        history: [_h('Ravi tea stall', '2026-11-01', 'Travel & Transport')],
      )!;
      expect(seen.category, 'Travel & Transport');
    });
  });

  test('topCategoriesFor: most used first, ties to the most recent', () {
    final history = [
      _h('Swiggy', '2026-11-01', 'Food & Dining', sub: 'Outside Food'),
      _h('SWIGGY', '2026-11-02', 'Food & Dining', sub: 'Outside Food'),
      _h('swiggy', '2026-11-05', 'Food & Dining', sub: 'Snacks'),
      _h('Swiggy', '2026-11-04', 'Shopping & Personal'),
      _h('Zomato', '2026-11-06', 'Entertainment & Leisure'),
      _h('Swiggy', '2026-11-03', 'Entertainment & Leisure'),
    ];
    final top = topCategoriesFor('Swiggy', history);
    expect(top.map((p) => (p.category, p.subcategory, p.count)), [
      ('Food & Dining', 'Outside Food', 2),
      ('Food & Dining', 'Snacks', 1),
      ('Shopping & Personal', null, 1),
    ]);
    expect(topCategoriesFor('', history), isEmpty);
  });

  group('own transfers', () {
    TransferCandidate c(
      String id,
      TxnType type,
      double amount,
      String? account,
      String date, {
      bool transfer = false,
    }) => TransferCandidate(
      id: id,
      type: type,
      amount: amount,
      accountId: account,
      date: date,
      isTransfer: transfer,
    );

    test('same amount, other account, within three days; closest first', () {
      final pairs = findOwnTransfers([
        c('out1', TxnType.expense, 5000, 'hdfc', '2026-11-01'),
        c('in_far', TxnType.income, 5000, 'sbi', '2026-11-04'),
        c('in_near', TxnType.income, 5000, 'sbi', '2026-11-02'),
        c('out2', TxnType.expense, 5000, 'hdfc', '2026-11-05'),
        c('same_acc', TxnType.income, 700, 'hdfc', '2026-11-01'),
        c('out3', TxnType.expense, 700, 'hdfc', '2026-11-01'),
        c('late', TxnType.income, 900, 'sbi', '2026-11-10'),
        c('out4', TxnType.expense, 900, 'hdfc', '2026-11-01'),
        c('noacc', TxnType.income, 900, null, '2026-11-01'),
      ]);
      expect(pairs.map((p) => (p.outId, p.inId)), [
        ('out1', 'in_near'),
        ('out2', 'in_far'),
      ]);
    });

    test('skips transfers and dismissed rows', () {
      final rows = [
        c('o', TxnType.expense, 10, 'a', '2026-11-01'),
        c('i', TxnType.income, 10, 'b', '2026-11-01'),
      ];
      expect(findOwnTransfers(rows), hasLength(1));
      expect(findOwnTransfers(rows, skip: {'i'}), isEmpty);
      expect(
        findOwnTransfers([
          rows.first,
          c('i', TxnType.income, 10, 'b', '2026-11-01', transfer: true),
        ]),
        isEmpty,
      );
    });
  });

  test('importFrom keeps rows on or after the date', () {
    final rows = ['2026-09-30', '2026-10-01', '2026-10-02T10:00:00Z'];
    final r = importFrom(rows, '2026-10-01', (d) => d);
    expect(r.kept, ['2026-10-01', '2026-10-02T10:00:00Z']);
    expect(r.skipped, 1);
    expect(importFrom(rows, null, (d) => d).skipped, 0);
  });

  test('parsePatterns: lower-case, trimmed, no blanks or repeats', () {
    expect(parsePatterns(' Sai Stores, sai stores ,\nGanesh,, '), [
      'sai stores',
      'ganesh',
    ]);
  });

  group('phone categories', () {
    test('stored and phone names', () {
      expect(
        storedCategoryFor(TxnType.expense, 'Transport'),
        'Travel & Transport',
      );
      expect(
        storedCategoryFor(TxnType.expense, 'Food & Dining'),
        'Food & Dining',
      );
      expect(storedCategoryFor(TxnType.income, 'Salary'), 'Salary');
      expect(
        phoneCategoryFor(
          TxnType.expense,
          'Travel & Transport',
          kExpenseCategories,
        ),
        'Transport',
      );
      expect(
        phoneCategoryFor(
          TxnType.expense,
          'Debt & Shared Tabs',
          kExpenseCategories,
        ),
        'Debt & Shared Tabs',
      );
      expect(
        phoneCategoryFor(TxnType.expense, 'Travel & Transport', [
          ...kExpenseCategories,
          'Travel & Transport',
        ]),
        'Travel & Transport',
      );
    });

    TransactionEntity t(
      String category,
      String? note, {
      TxnType type = TxnType.expense,
    }) => TransactionEntity(
      id: 'x',
      type: type,
      amount: Money(Decimal.fromInt(120)),
      category: category,
      occurredAt: DateTime(2026, 12, 2),
      description: note,
    );

    test('payee letter, history and bank charges', () {
      expect(payeeLetter(t('Food & Dining', 'UPI/DR/1/SWIGGY/YESB')), 'S');
      expect(payeeLetter(t('Food & Dining', null)), isNull);
      expect(payeeLetter(t('Food & Dining', '[HDFC|a1] zomato')), 'Z');

      final h = historyFrom([t('Transport', 'Commute (Home to Office) · Uber')])
          .single;
      expect(h.category, 'Travel & Transport');
      expect(h.subcategory, 'Commute (Home to Office)');
      expect(h.description, 'Uber');
      expect(h.date, '2026-12-02');

      expect(isBankCharge(t('Debt & Shared Tabs', 'Bank Charges')), isTrue);
      expect(isBankCharge(t('Other', 'SMS CHG FOR QTR')), isTrue);
      expect(isBankCharge(t('Other', 'Lunch')), isFalse);
      expect(
        isBankCharge(t('Other', 'SMS CHG', type: TxnType.income)),
        isFalse,
      );
    });
  });

  group('statement import', () {
    ImportRow row(
      String date,
      String description, {
      String category = 'Uncategorized',
      String type = 'expense',
    }) => ImportRow(
      date: DateTime.parse('${date}T00:00:00Z'),
      type: type,
      amount: Decimal.fromInt(250),
      category: category,
      description: description,
    );

    test('fills unfiled rows and cleans names; a filed row keeps its '
        'category', () {
      final out = enrichImportRows([
        row('2026-11-01', 'UPI/DR/412345678901/SWIGGY/YESB/swiggy@icici'),
        row(
          '2026-11-02',
          'POS 512345XXXXXX1234 AMAZON PAY INDIA PVT',
          category: 'Travel',
        ),
        row('2026-11-03', 'Lunch with team'),
      ]);
      expect(out[0].row.category, 'Food & Dining');
      expect(out[0].subcategory, 'Outside Food');
      expect(out[0].row.description, 'Swiggy');
      expect(out[0].raw, startsWith('UPI/DR'));
      expect(out[1].row.category, 'Travel');
      expect(out[1].row.description, 'Amazon');
      expect(out[2].row.category, 'Uncategorized');
      expect(out[2].row.description, 'Lunch With Team');

      final saved = importRowsToSave(out, from: '2026-11-02');
      expect(saved.skipped, 1);
      expect(saved.rows.map((r) => r.description), [
        'Amazon',
        'Lunch With Team',
      ]);
      final all = importRowsToSave(out, cleanNames: false);
      expect(
        all.rows.first.description,
        'Outside Food · UPI/DR/412345678901/SWIGGY/YESB/swiggy@icici',
      );
    });
  });
}
