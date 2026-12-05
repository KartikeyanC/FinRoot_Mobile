import 'package:finroot_mobile/features/accounts/domain/account_closed.dart';
import 'package:finroot_mobile/features/transactions/domain/bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';

/// Same cases as the web's accountClosed.test.ts and bookmarks.test.ts.
void main() {
  group('closed accounts', () {
    test('keeps only well-formed days', () {
      expect(
        parseClosedAccounts({'a': '2026-12-01', 'b': 'yesterday', 'c': 3}),
        {'a': '2026-12-01'},
      );
      expect(parseClosedAccounts(['a']), isEmpty);
    });
    test('closes and reopens', () {
      final c = withClosed({}, 'a', '2026-12-05');
      expect(c, {'a': '2026-12-05'});
      expect(withClosed(c, 'a', null), isEmpty);
    });
    test('warns while money is left', () {
      expect(closingWarning('credit', 0), isNull);
      expect(closingWarning('credit', -500), contains('still owes'));
      expect(closingWarning('bank', 12), contains('still holds'));
      expect(closingWarning('bank', 0.001), isNull);
    });
    test('leaves pickers unless already chosen', () {
      final closed = {'b': '2026-12-01'};
      expect(openForPicking(['a', 'b'], (s) => s, closed), ['a']);
      expect(openForPicking(['a', 'b'], (s) => s, closed, keep: ['b']), ['a', 'b']);
    });
  });

  group('bookmarks', () {
    test('reads a clean list', () {
      expect(parseBookmarks(['a', 'a', 3, '', 'b']), ['a', 'b']);
      expect(parseBookmarks({}), isEmpty);
    });
    test('adds new ones first and removes', () {
      expect(withBookmarks(['a', 'b'], ['c'], true), ['c', 'a', 'b']);
      expect(withBookmarks(['a', 'b'], ['a'], true), ['a', 'b']);
      expect(withBookmarks(['a', 'b', 'c'], ['a', 'c'], false), ['b']);
    });
  });
}
