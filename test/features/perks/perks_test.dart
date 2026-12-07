import 'package:finroot_mobile/features/perks/domain/perks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizePerks keeps good offers and cleans the rest', () {
    final offers = normalizePerks({
      'offers': [
        {
          'title': '  20% off  ',
          'body': 'On a tax filing',
          'code': 'FIN20',
          'url': 'https://example.com/x',
          'until': '2026-12-31',
        },
        {'title': 'Plain link', 'url': 'http://insecure.example', 'until': 'soon'},
        {'body': 'no title'},
        'junk',
      ],
    });
    expect(offers, hasLength(2));
    expect(offers[0].title, '20% off');
    expect(offers[0].code, 'FIN20');
    expect(offers[0].url, 'https://example.com/x');
    expect(offers[1].url, '');
    expect(offers[1].until, '');
  });

  test('normalizePerks: anything odd is no offers', () {
    expect(normalizePerks(null), isEmpty);
    expect(normalizePerks({'offers': 'x'}), isEmpty);
  });

  test('liveOffers drops ended offers', () {
    const offers = [
      PerkOffer(title: 'Old', until: '2026-12-06'),
      PerkOffer(title: 'Today', until: '2026-12-07'),
      PerkOffer(title: 'Always'),
    ];
    expect(liveOffers(offers, '2026-12-07').map((o) => o.title), ['Today', 'Always']);
  });
}
