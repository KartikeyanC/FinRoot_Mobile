import 'package:finroot_mobile/features/insurance/policy_terms.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a missing extracted column is recognised', () {
    expect(isMissingExtractedColumn(code: '42703'), isTrue);
    expect(isMissingExtractedColumn(code: 'PGRST204'), isTrue);
    expect(
      isMissingExtractedColumn(
        message: "Could not find the 'extracted' column of 'insurance'",
      ),
      isTrue,
    );
    expect(isMissingExtractedColumn(code: '42501', message: 'denied'), isFalse);
  });
}
