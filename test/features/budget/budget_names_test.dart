import 'package:finroot_mobile/features/budget/domain/budget_names.dart';
import 'package:finroot_mobile/features/budget/domain/custom_budgets.dart';
import 'package:flutter_test/flutter_test.dart';

// The same cases as the web's src/lib/budgetNames.test.ts.
void main() {
  test(
    "shows the workspace's name for a built-in budget, else the usual one",
    () {
      expect(budgetLabel('Needs', {'Needs': 'Food'}), 'Food');
      expect(budgetLabel('Play'), 'Wants (Play)');
      expect(
        budgetLabel('Responsibility', {'Needs': 'Food'}),
        'Responsibility',
      );
    },
  );

  test('forgets the name when the usual one is given back', () {
    expect(withBudgetName({}, 'Needs', 'Food'), {'Needs': 'Food'});
    expect(withBudgetName({'Needs': 'Food'}, 'Needs', 'needs'), isEmpty);
    expect(withBudgetName({'Needs': 'Food', 'Play': 'Fun'}, 'Play', null), {
      'Needs': 'Food',
    });
    expect(withBudgetName({}, 'Play', 'Wants'), isEmpty);
  });

  test("refuses another budget's name, stored or shown", () {
    expect(builtInNameProblem('Needs', 'Food', {}, []), isNull);
    expect(builtInNameProblem('Needs', 'Needs', {'Needs': 'Food'}, []), isNull);
    expect(builtInNameProblem('Play', 'wants', {}, []), isNull);
    expect(builtInNameProblem('Needs', 'Wants', {}, []), contains('already'));
    expect(builtInNameProblem('Needs', 'giving', {}, []), contains('already'));
    expect(
      builtInNameProblem('Needs', 'Fun', {'Play': 'Fun'}, []),
      contains('already'),
    );
    expect(
      builtInNameProblem('Needs', 'responsibility', {}, ['Responsibility']),
      contains('already'),
    );
    expect(builtInNameProblem('Needs', ' ', {}, []), contains('Type a name'));
    expect(
      builtInNameProblem('Needs', 'x' * 41, {}, []),
      contains('40 letters'),
    );
  });

  test("a new budget cannot take a built-in budget's new name", () {
    expect(
      budgetNameProblem('Food', [], {'Needs': 'Food'}),
      contains('already'),
    );
    expect(budgetNameProblem('Food', []), isNull);
  });

  test('reads a stored value defensively', () {
    expect(parseBudgetNames(null), isEmpty);
    expect(parseBudgetNames(['Food']), isEmpty);
    expect(
      parseBudgetNames({
        'Needs': ' Food ',
        'Play': 'food',
        'Giving': 'Needs',
        'Mine': 'X',
        'Education': 4,
        'Agri': 'Agri',
      }),
      {'Needs': 'Food'},
    );
  });

  test('finds the budget a typed name stands for', () {
    const names = {'Needs': 'Food'};
    expect(bucketFromName('food', names, []), 'Needs');
    expect(bucketFromName('Needs', names, []), 'Needs');
    expect(bucketFromName('Wants', names, []), 'Play');
    expect(
      bucketFromName('responsibility', names, ['Responsibility']),
      'Responsibility',
    );
    expect(bucketFromName('Petrol', names, []), isNull);
  });
}
