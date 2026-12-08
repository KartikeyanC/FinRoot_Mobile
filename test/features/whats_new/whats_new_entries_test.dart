import 'package:finroot_mobile/features/whats_new/domain/whats_new_entries.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('newest first, 0.1.53 on top with three points', () {
    expect(kWhatsNew.first.version, '0.1.53');
    expect(kWhatsNew.first.points, hasLength(3));
    expect(kWhatsNew[1].points, hasLength(2));
    expect(latestWhatsNewVersion, '0.1.53');
    expect(kWhatsNew.map((e) => e.version), [
      '0.1.53',
      '0.1.52',
      '0.1.51',
      '0.1.50',
      '0.1.49',
      '0.1.48',
      '0.1.47',
      '0.1.46',
      '0.1.45',
      '0.1.44',
      '0.1.43',
      '0.1.42',
      '0.1.41',
      '0.1.40',
      '0.1.39',
      '0.1.38',
      '0.1.37',
    ]);
  });

  test('first install stores silently; an older version shows', () {
    expect(whatsNewActionFor(null), WhatsNewAction.storeSilently);
    expect(whatsNewActionFor(''), WhatsNewAction.storeSilently);
    expect(whatsNewActionFor('0.1.53'), WhatsNewAction.none);
    expect(whatsNewActionFor('0.1.52'), WhatsNewAction.show);
  });
}
