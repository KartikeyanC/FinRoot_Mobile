import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';

/// R10 (0.1.53): paying bills through BBPS (the `bbps` edge function).
/// Switched off until it answers its ping with ok and ready.

/// The biller categories, as the server names them.
const kBillerCategories = <String>[
  'Credit Card',
  'Electricity',
  'Mobile Postpaid',
  'Broadband',
  'Piped Gas',
  'LPG',
  'Water',
  'DTH',
  'Insurance',
  'Loan Repayment',
  'FASTag',
];

/// A refusal from bbps in its own words.
class BbpsRefused implements Exception {
  const BbpsRefused(this.message);
  final String message;
  @override
  String toString() => message;
}

const _kUnreachable =
    "The bill pay service couldn't be reached. Try again in a moment.";

/// One thing a biller needs to find the bill (consumer number, mobile…).
class BillerParam {
  const BillerParam({required this.name, required this.label, this.pattern});
  final String name;
  final String label;

  /// A regular expression the value must match, when the biller gives one.
  final String? pattern;

  /// Whether [value] fits [pattern] (a pattern that won't compile is ignored).
  bool accepts(String value) {
    final p = pattern;
    if (p == null || p.isEmpty) return value.trim().isNotEmpty;
    try {
      return RegExp(p).hasMatch(value.trim());
    } on FormatException {
      return value.trim().isNotEmpty;
    }
  }
}

class Biller {
  const Biller({
    required this.id,
    required this.name,
    required this.category,
    required this.params,
  });
  final String id;
  final String name;
  final String category;
  final List<BillerParam> params;
}

/// A fetched bill.
class BillPayment {
  const BillPayment({
    required this.id,
    required this.amount,
    this.dueDate,
    this.customerName,
    this.billNumber,
  });
  final String id;
  final double amount;
  final String? dueDate;
  final String? customerName;
  final String? billNumber;
}

String? _s(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

List<Biller> parseBillers(Object? data) => [
  if (data is Map && data['billers'] is List)
    for (final b in data['billers'] as List)
      if (b is Map && _s(b['id']) != null && _s(b['name']) != null)
        Biller(
          id: _s(b['id'])!,
          name: _s(b['name'])!,
          category: _s(b['category']) ?? '',
          params: [
            if (b['params'] is List)
              for (final p in b['params'] as List)
                if (p is Map && _s(p['name']) != null)
                  BillerParam(
                    name: _s(p['name'])!,
                    label: _s(p['label']) ?? _s(p['name'])!,
                    pattern: _s(p['pattern']),
                  ),
          ],
        ),
];

BillPayment? parseFetched(Object? data) {
  if (data is! Map || data['payment'] is! Map) return null;
  final p = data['payment'] as Map;
  final id = _s(p['id']);
  final amount = p['amount'];
  if (id == null || amount is! num) return null;
  return BillPayment(
    id: id,
    amount: amount.toDouble(),
    dueDate: _s(p['due_date']),
    customerName: _s(p['customer_name']),
    billNumber: _s(p['bill_number']),
  );
}

abstract interface class BbpsGateway {
  Future<bool> available();
  Future<List<Biller>> billers(String category);
  Future<BillPayment> fetch({
    required String tenantId,
    required Biller biller,
    required Map<String, String> params,
  });

  /// The upi:// link to pay [paymentId] with.
  Future<String> pay(String paymentId, double amount);

  /// "pending", "paid" or "failed".
  Future<String> status(String paymentId);
  Future<void> link(String paymentId, String transactionId);
}

final bbpsGatewayProvider = Provider<BbpsGateway>(
  (ref) => SupabaseBbpsGateway(ref.watch(supabaseClientProvider)),
  name: 'bbpsGateway',
);

class SupabaseBbpsGateway implements BbpsGateway {
  SupabaseBbpsGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<bool> available() async {
    try {
      final res = await _client.functions
          .invoke(
            'bbps',
            method: HttpMethod.get,
            queryParameters: const {'ping': '1'},
          )
          .timeout(const Duration(seconds: 10));
      final d = res.data;
      return res.status == 200 &&
          d is Map &&
          d['ok'] == true &&
          d['ready'] == true;
    } on Object {
      // Offline, not deployed or no partner keys: stays hidden.
      return false;
    }
  }

  Future<Object?> _post(Map<String, Object?> body) async {
    try {
      final res = await _client.functions.invoke('bbps', body: body);
      return res.data;
    } on FunctionException catch (e) {
      if (e is FunctionsFetchException) throw NetworkFailure(cause: e);
      final d = e.details;
      if (e.status == 401) throw const BbpsRefused('Sign in again.');
      throw BbpsRefused(
        d is Map && d['error'] is String ? d['error'] as String : _kUnreachable,
      );
    }
  }

  @override
  Future<List<Biller>> billers(String category) async =>
      parseBillers(await _post({'action': 'billers', 'category': category}));

  @override
  Future<BillPayment> fetch({
    required String tenantId,
    required Biller biller,
    required Map<String, String> params,
  }) async {
    final p = parseFetched(
      await _post({
        'action': 'fetch',
        'tenant_id': tenantId,
        'biller_id': biller.id,
        'biller_name': biller.name,
        'category': biller.category,
        'params': params,
      }),
    );
    if (p == null) throw const BbpsRefused(_kUnreachable);
    return p;
  }

  @override
  Future<String> pay(String paymentId, double amount) async {
    final d = await _post({
      'action': 'pay',
      'payment_id': paymentId,
      'amount': amount,
    });
    final link = d is Map ? _s(d['upi_link']) : null;
    if (link == null || !link.startsWith('upi://')) {
      throw const BbpsRefused(_kUnreachable);
    }
    return link;
  }

  @override
  Future<String> status(String paymentId) async {
    final d = await _post({'action': 'status', 'payment_id': paymentId});
    final s = d is Map ? d['status'] : null;
    return s == 'paid' || s == 'failed' ? s as String : 'pending';
  }

  @override
  Future<void> link(String paymentId, String transactionId) async {
    await _post({
      'action': 'link',
      'payment_id': paymentId,
      'transaction_id': transactionId,
    });
  }
}
