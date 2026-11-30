import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/features/payment_capture/domain/bank_sms.dart';
import 'package:finroot_mobile/features/payment_capture/domain/dividend_sms.dart';
import 'package:finroot_mobile/features/payment_capture/domain/ingest_hash.dart';
import 'package:finroot_mobile/features/payment_capture/domain/shared_text.dart';
import 'package:finroot_mobile/features/payment_capture/domain/sms_fields.dart';
import 'package:flutter_test/flutter_test.dart';

// A real dividend alert's wording (account number masked as the bank sent it).
const pfc =
    'Your A/c No: XXXXXXXXX316789 has been Credited with Rs.73.80 on '
    '30/11/2026 under NACH-ECS-POWER FINANCE CORPO - TMB';

final now = DateTime(2026, 11, 30, 18, 20);

void main() {
  group('a pasted NACH dividend alert', () {
    test('company, bank, account, date and amount', () {
      final e = extractBankSms(pfc, receivedAt: now)!;
      expect(e.type, IngestType.income);
      expect(e.amount, Decimal.parse('73.80'));
      expect(e.dividend, isTrue);
      expect(e.merchant, 'Power Finance Corporation');
      expect(e.bank, 'Tamilnad Mercantile Bank');
      expect(e.accountLast4, '6789');
      expect(messageDateIn(pfc, now: now), DateTime(2026, 11, 30));
    });

    test('is saved as company · bank …account', () {
      final e = extractBankSms(pfc, receivedAt: now)!;
      expect(
        dividendNote(
          company: e.merchant,
          bank: e.bank,
          accountLast4: e.accountLast4,
        ),
        'Power Finance Corporation · Tamilnad Mercantile Bank …6789',
      );
    });

    test('shared to FinRoot it reads "Dividend from …"', () {
      final p = paymentFromSharedText(pfc, now: now)!;
      expect(p.dividend, isTrue);
      expect(p.headline, 'Dividend from Power Finance Corporation');
      expect(p.occurredAt, DateTime(2026, 11, 30, 18, 20));
    });
  });

  group('achPayerIn', () {
    const cases = {
      'credited by ACH C- ITC LIMITED-INT DIV 2025': 'ITC Limited',
      'Rs 45 credited by ACH CR-NHPC LTD. Avl Bal Rs 900': 'NHPC Ltd',
      'credited on 21-08-26 by NACH-CR-COAL INDIA LTD on 21-08-26':
          'Coal India Ltd',
      'Info- NACH-DIV-STATE BANK OF INDIA': 'State Bank of India',
      'NACH CREDIT HDFC BANK LIMITED FINAL DIV': 'HDFC Bank Limited',
      'credited via NACH on 30/11/2026': null,
      'credited with Rs 500 from RAVI KUMAR': null,
    };
    cases.forEach((text, want) {
      test('$text → $want', () => expect(achPayerIn(text), want));
    });
  });

  group('looksLikeDividend', () {
    test('a NACH credit from a company', () {
      expect(looksLikeDividend(pfc, payer: achPayerIn(pfc)), isTrue);
    });

    test('a message that says dividend', () {
      final e = extractBankSms(
        'INR 120.00 credited to A/c XX1234 on 12-08-26. Info: TCS DIVIDEND',
        receivedAt: now,
      )!;
      expect(e.dividend, isTrue);
    });

    test('not a salary credit', () {
      final e = extractBankSms(
        'Rs.85,000.00 credited to A/c XX1234 on 01-11-26 by NEFT from '
        'ACME SOFTWARE salary',
        receivedAt: now,
      )!;
      expect(e.dividend, isFalse);
    });

    test('not a NACH debit (a SIP or an EMI)', () {
      final e = extractBankSms(
        'Rs.5,000 debited from A/c XX1234 on 05-11-26 towards NACH-DR-ZERODHA '
        'BROKING LTD',
        receivedAt: now,
      )!;
      expect(e.type, IngestType.expense);
      expect(e.dividend, isFalse);
    });
  });

  group('the bank', () {
    test('from the sign-off at the end of the message', () {
      expect(bankSignOffIn(pfc), 'Tamilnad Mercantile Bank');
      expect(
        bankSignOffIn('Avl bal Rs 10. Not you? call 1800111109. -SBI'),
        'SBI',
      );
      expect(bankSignOffIn('credited by RAVI - thanks'), isNull);
    });

    test('from sender ids, Paytm Payments Bank unchanged', () {
      expect(bankFromSender('VM-TMBANK'), 'Tamilnad Mercantile Bank');
      expect(bankFromSender('AD-PAYTMB'), 'Paytm Payments Bank');
      expect(bankFromSender('JD-KVBANK'), 'Karur Vysya Bank');
    });
  });

  test('a masked account number longer than four digits', () {
    expect(accountLast4In('A/c No: XXXXXXXXX316789'), '6789');
    expect(accountLast4In('A/c XX5678 credited'), '5678');
  });

  group('tidyCompany', () {
    const cases = {
      'POWER FINANCE CORPO': 'Power Finance Corporation',
      'ITC LIMITED': 'ITC Limited',
      'NHPC LTD': 'NHPC Ltd',
      'TATA STEEL LIMITED': 'Tata Steel Limited',
      'Infosys Ltd': 'Infosys Ltd',
    };
    cases.forEach((raw, want) {
      test('$raw → $want', () => expect(tidyCompany(raw), want));
    });
  });
}
