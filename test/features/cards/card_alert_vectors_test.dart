import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/cards/domain/card_alerts.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared card-alert cases: byte-identical with the web's
/// src/lib/cardAlertVectors.json.
void main() {
  final json =
      jsonDecode(
            File('test/fixtures/card_alert_vectors.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  List<Map<String, dynamic>> list(String k) =>
      (json[k] as List).cast<Map<String, dynamic>>();

  group('card_alert_vectors.json (shared with the web)', () {
    test('lists the issuers', () {
      expect(
        [
          for (final i in kCardAlertIssuers)
            {'name': i.name, 'domains': i.domains},
        ],
        list('issuers'),
      );
    });
    for (final v in list('ping')) {
      test('ping: ${v['why']}', () {
        expect(inboundDomainFromPing(v['data']), v['domain']);
      });
    }
    for (final v in list('address')) {
      test('address ${v['key']} @ ${v['domain']}', () {
        expect(
          forwardingAddress(v['key'] as String, v['domain'] as String),
          v['address'],
        );
      });
    }
    for (final v in list('filter')) {
      test('Gmail filter: ${v['why']}', () {
        expect(
          gmailFilterQuery((v['issuers'] as List).cast<String>()),
          v['query'],
        );
      });
    }
    for (final v in list('step')) {
      test('step: ${v['why']}', () {
        final r = v['route'] as Map<String, dynamic>?;
        expect(
          cardAlertStep(
            hasRoute: r != null,
            forwardCode: r?['forward_code'] as String?,
            lastMailAt: r?['last_mail_at'] as String?,
          ).name,
          v['step'],
        );
      });
    }
    test('current route: newest, ties by id', () {
      final routes = [for (final r in list('routes')) EmailRouteStatus.fromRow(r)];
      expect(currentRoute(routes)?.routeId, json['currentRoute']);
      expect(currentRoute(const []), isNull);
    });
    test('latest statement per card, soonest due first', () {
      final r = latestStatements([
        for (final s in list('statements')) CardStatement.fromRow(s),
      ]);
      final want = json['latestStatements'] as Map<String, dynamic>;
      expect([for (final s in r.latest) s.id], want['ids']);
      expect(r.unseen, want['unseen']);
    });
    for (final v in list('labels')) {
      test('label ${v['label']}', () {
        expect(
          statementCardLabel(v['issuer'] as String, v['card_last4'] as String?),
          v['label'],
        );
      });
    }
    for (final v in list('missing')) {
      test('missing ${v['code']}', () {
        expect(
          isCardMailMissing(
            code: v['code'] as String?,
            message: v['message'] as String?,
          ),
          v['missing'],
        );
      });
    }
  });
}
