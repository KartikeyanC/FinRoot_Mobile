import 'package:finroot_mobile/features/accounts/domain/bank_details.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validators', () {
    test('IFSC: 4 letters, 0, 6 letters or digits; upper-cased first', () {
      expect(BankDetailsValidators.ifsc(''), isNull);
      expect(BankDetailsValidators.ifsc('HDFC0001234'), isNull);
      expect(BankDetailsValidators.ifsc(' hdfc0001234 '), isNull);
      expect(BankDetailsValidators.ifsc('SBIN0ABC123'), isNull);
      expect(BankDetailsValidators.ifsc('HDFC1001234'), isNotNull);
      expect(BankDetailsValidators.ifsc('HDF0001234'), isNotNull);
      expect(BankDetailsValidators.ifsc('HDFC00012345'), isNotNull);
    });

    test('SWIFT: 8 or 11', () {
      expect(BankDetailsValidators.swift(''), isNull);
      expect(BankDetailsValidators.swift('HDFCINBB'), isNull);
      expect(BankDetailsValidators.swift('hdfcinbbxxx'), isNull);
      expect(BankDetailsValidators.swift('HDFCINB'), isNotNull);
      expect(BankDetailsValidators.swift('HDFCINBBXX'), isNotNull);
      expect(BankDetailsValidators.swift('HDF1INBB'), isNotNull);
    });
  });

  test('of() trims and upper-cases IFSC and SWIFT', () {
    final d = BankDetails.of(
      accountNumber: ' 001234 ',
      ifsc: 'hdfc0001234',
      swift: 'hdfcinbb',
      upi: ' me@okhdfc ',
    );
    expect(d.accountNumber, '001234');
    expect(d.ifsc, 'HDFC0001234');
    expect(d.swift, 'HDFCINBB');
    expect(d.upi, 'me@okhdfc');
  });

  test('stored JSON round trip; empty entries dropped and removed', () {
    final all = parseAccountDetails({
      'a': {'accountNumber': '123', 'ifsc': 'hdfc0001234'},
      'b': {'upi': ''},
      'c': 'junk',
    });
    expect(all.keys, ['a']);
    expect(all['a']!.ifsc, 'HDFC0001234');

    final saved = withAccountDetails(all, 'd', const BankDetails(upi: 'x@y'));
    expect(saved, {
      'a': {'accountNumber': '123', 'ifsc': 'HDFC0001234'},
      'd': {'upi': 'x@y'},
    });
    expect(withAccountDetails(all, 'a', const BankDetails()), isEmpty);
  });

  test('text block leaves out lines with no value', () {
    expect(
      bankDetailsText(
        accountName: 'Salary account',
        holder: 'A Kumar',
        bank: 'HDFC Bank',
        branch: 'Anna Nagar',
        details: const BankDetails(
          accountNumber: '50100123456789',
          ifsc: 'HDFC0001234',
          swift: 'HDFCINBB',
          upi: 'akumar@okhdfc',
        ),
      ),
      'A Kumar\n'
      'HDFC Bank · Anna Nagar\n'
      'A/c 50100123456789\n'
      'IFSC HDFC0001234\n'
      'SWIFT HDFCINBB\n'
      'UPI akumar@okhdfc',
    );
    expect(
      bankDetailsText(
        accountName: 'Savings',
        bank: 'SBI',
        details: const BankDetails(ifsc: 'SBIN0001234'),
      ),
      'Savings\nSBI\nIFSC SBIN0001234',
    );
  });
}
