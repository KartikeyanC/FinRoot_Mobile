import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../../navigation/quick_add_entry.dart';
import '../../cards/domain/card_cycle.dart' show shortDay;
import '../../quick_add/domain/quick_add_draft.dart';
import '../../quick_add/presentation/quick_add_sheet.dart';
import '../../upi_pay/application/upi_providers.dart';
import '../../upi_pay/data/upi_gateway.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/bill_pay_providers.dart';
import '../data/bbps_gateway.dart';

/// R10 (0.1.53), switched off: pay electricity, mobile, card and other bills
/// through BBPS. Pick a category, then the biller, type what it needs to find
/// the bill, and pay it by UPI. Once paid, the payment can be recorded and is
/// linked to the entry. Listed in More only once `bbps` answers its ping.
class PayBillsScreen extends ConsumerWidget {
  const PayBillsScreen({super.key});

  static const route = '/pay-bills';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      title: 'Pay bills',
      subtitle: 'Electricity, mobile, gas, cards and more',
      body: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 96),
        children: [
          for (final c in kBillerCategories)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ListRow(
                key: ValueKey('bill-category-$c'),
                leading: IconTile(icon: _iconFor(c)),
                title: c,
                chevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _BillersPage(category: c),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

IconData _iconFor(String category) => switch (category) {
  'Credit Card' => Icons.credit_card_outlined,
  'Electricity' => Icons.bolt_outlined,
  'Mobile Postpaid' => Icons.smartphone_outlined,
  'Broadband' => Icons.wifi_outlined,
  'Piped Gas' || 'LPG' => Icons.local_fire_department_outlined,
  'Water' => Icons.water_drop_outlined,
  'DTH' => Icons.satellite_alt_outlined,
  'Insurance' => Icons.health_and_safety_outlined,
  'Loan Repayment' => Icons.account_balance_outlined,
  'FASTag' => Icons.toll_outlined,
  _ => Icons.receipt_long_outlined,
};

String _failText(Object e) => switch (e) {
  BbpsRefused(:final message) => message,
  Failure(:final message) => message,
  _ => "That didn't work. Try again.",
};

class _BillersPage extends ConsumerStatefulWidget {
  const _BillersPage({required this.category});
  final String category;

  @override
  ConsumerState<_BillersPage> createState() => _BillersPageState();
}

class _BillersPageState extends ConsumerState<_BillersPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final billers = ref.watch(billersProvider(widget.category));
    return AppPage(
      title: widget.category,
      subtitle: 'Pick your biller',
      header: TextField(
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search_outlined),
          hintText: 'Search billers',
        ),
        onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
      ),
      body: billers.when(
        loading: () => const LoadingView(),
        error: (e, _) => Center(child: Text(_failText(e))),
        data: (list) {
          final shown = [
            for (final b in list)
              if (_query.isEmpty || b.name.toLowerCase().contains(_query)) b,
          ];
          if (shown.isEmpty) {
            return const Center(child: Text('No billers found.'));
          }
          return ListView(
            padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 96),
            children: [
              for (final b in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: ListRow(
                    title: b.name,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _BillPage(biller: b),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

enum _Stage { enter, fetched, paying, checking, paid, failed }

class _BillPage extends ConsumerStatefulWidget {
  const _BillPage({required this.biller});
  final Biller biller;

  @override
  ConsumerState<_BillPage> createState() => _BillPageState();
}

class _BillPageState extends ConsumerState<_BillPage> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields = {
    for (final p in widget.biller.params) p.name: TextEditingController(),
  };
  _Stage _stage = _Stage.enter;
  BillPayment? _bill;
  bool _busy = false;
  bool _recorded = false;
  String? _problem;
  Timer? _poll;
  int _polls = 0;

  @override
  void dispose() {
    _poll?.cancel();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _fetch() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final bill = await ref
          .read(bbpsGatewayProvider)
          .fetch(
            tenantId: tenantId,
            biller: widget.biller,
            params: {
              for (final e in _fields.entries) e.key: e.value.text.trim(),
            },
          );
      if (!mounted) return;
      setState(() {
        _bill = bill;
        _stage = _Stage.fetched;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _problem = _failText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay() async {
    final bill = _bill;
    if (bill == null) return;
    setState(() {
      _busy = true;
      _problem = null;
      _stage = _Stage.paying;
    });
    try {
      final link = await ref
          .read(bbpsGatewayProvider)
          .pay(bill.id, bill.amount);
      final result = await ref.read(upiGatewayProvider).pay(Uri.parse(link));
      if (!mounted) return;
      if (result is NoUpiApp) {
        setState(() {
          _stage = _Stage.fetched;
          _problem = 'No UPI app on this phone can take the payment.';
        });
        return;
      }
      _startChecking();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.fetched;
          _problem = _failText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startChecking() {
    _poll?.cancel();
    _polls = 0;
    setState(() => _stage = _Stage.checking);
    unawaited(_check());
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  Future<void> _check() async {
    final bill = _bill;
    if (bill == null) return;
    _polls++;
    try {
      final s = await ref.read(bbpsGatewayProvider).status(bill.id);
      if (!mounted) return;
      if (s == 'paid' || s == 'failed') {
        _poll?.cancel();
        setState(() => _stage = s == 'paid' ? _Stage.paid : _Stage.failed);
        return;
      }
    } on Object catch (e) {
      if (mounted) setState(() => _problem = _failText(e));
    }
    // About a minute, then the person checks again when they like.
    if (_polls >= 20) _poll?.cancel();
  }

  Future<void> _record() async {
    final bill = _bill;
    if (bill == null) return;
    final card = widget.biller.category == 'Credit Card';
    String? savedId;
    final saved = await openQuickAdd(
      context,
      kind: card ? QuickAddKind.transfer : QuickAddKind.expense,
      prefill: QuickAddPrefill(
        amount: Money.parse(bill.amount.toStringAsFixed(2)),
        note: '${widget.biller.name} bill',
        paymentMode: 'UPI',
      ),
      onSaved: (id) => savedId = id,
    );
    final id = savedId;
    if (saved != true || id == null) return;
    try {
      await ref.read(bbpsGatewayProvider).link(bill.id, id);
    } on Object {
      // The entry is saved; the link only ties the two together.
    }
    if (mounted) setState(() => _recorded = true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final bill = _bill;
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    return AppPage(
      title: widget.biller.name,
      subtitle: widget.biller.category,
      body: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 96),
        children: [
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in widget.biller.params)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: TextFormField(
                      controller: _fields[p.name],
                      enabled: _stage == _Stage.enter,
                      decoration: InputDecoration(labelText: p.label),
                      validator: (v) =>
                          p.accepts(v ?? '') ? null : 'Check the ${p.label}',
                    ),
                  ),
              ],
            ),
          ),
          if (_stage == _Stage.enter)
            FilledButton(
              key: const ValueKey('bill-fetch'),
              onPressed: _busy ? null : _fetch,
              child: Text(_busy ? 'Getting the bill…' : 'Get the bill'),
            ),
          if (bill != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    MoneyFormat.money(bill.amount),
                    style: AppTypography.display.copyWith(color: palette.ink),
                  ),
                  Text(
                    [
                      ?bill.customerName,
                      if (bill.billNumber != null) 'Bill ${bill.billNumber}',
                      if (bill.dueDate != null)
                        'due ${shortDay(bill.dueDate!, thisYear: 0)}',
                    ].join(' · '),
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            switch (_stage) {
              _Stage.fetched || _Stage.paying => FilledButton(
                key: const ValueKey('bill-pay-upi'),
                onPressed: _busy || bill.amount <= 0 ? null : _pay,
                child: Text(
                  _busy
                      ? 'Opening your UPI app…'
                      : 'Pay ${MoneyFormat.money(bill.amount)} by UPI',
                ),
              ),
              _Stage.checking => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Checking with the biller…',
                    textAlign: TextAlign.center,
                    style: AppTypography.body.copyWith(color: palette.muted),
                  ),
                  TextButton(
                    onPressed: _startChecking,
                    child: const Text('Check again'),
                  ),
                ],
              ),
              _Stage.paid => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Paid. The biller has it.',
                    style: AppTypography.bodyStrong.copyWith(
                      color: finance.success,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_recorded)
                    Text(
                      'Recorded.',
                      style: AppTypography.body.copyWith(color: palette.muted),
                    )
                  else if (canWrite)
                    FilledButton.tonal(
                      key: const ValueKey('bill-record'),
                      onPressed: _record,
                      child: const Text('Record this payment'),
                    ),
                ],
              ),
              _Stage.failed => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    "The payment didn't go through.",
                    style: AppTypography.body.copyWith(color: finance.expense),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _stage = _Stage.fetched),
                    child: const Text('Try again'),
                  ),
                ],
              ),
              _Stage.enter => const SizedBox.shrink(),
            },
          ],
          if (_problem != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _problem!,
              style: AppTypography.body.copyWith(color: finance.expense),
            ),
          ],
        ],
      ),
    );
  }
}
