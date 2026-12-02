import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money_format.dart';
import '../../../core/providers/providers.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/freedom_providers.dart';
import '../data/freedom_plan_gateway.dart';
import '../domain/freedom.dart';

Future<void> openFreedomPlanSheet(
  BuildContext context, {
  required FreedomPlan plan,
  required SpendAverage average,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _FreedomPlanSheet(plan: plan, average: average),
);

class _FreedomPlanSheet extends ConsumerStatefulWidget {
  const _FreedomPlanSheet({required this.plan, required this.average});
  final FreedomPlan plan;
  final SpendAverage average;

  @override
  ConsumerState<_FreedomPlanSheet> createState() => _FreedomPlanSheetState();
}

class _FreedomPlanSheetState extends ConsumerState<_FreedomPlanSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _spend = TextEditingController(
    text: widget.plan.monthlySpend > 0
        ? _plain(widget.plan.monthlySpend)
        : '',
  );
  late num _multiple = widget.plan.multiple;
  late num _months = widget.plan.emergencyMonths;
  late bool _property = widget.plan.countProperty;
  bool _busy = false;
  String? _error;

  static String _plain(num n) =>
      n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();

  /// Empty means "use my average"; null means not a usable amount.
  static double? _amount(String text) {
    final t = text.replaceAll(RegExp(r'[,\s₹]'), '');
    if (t.isEmpty) return 0;
    final n = double.tryParse(t);
    return n != null && n.isFinite && n >= 0 && n <= 1e12 ? n : null;
  }

  List<num> _withCurrent(List<int> choices, num current) =>
      <num>{...choices, current}.toList()..sort();

  @override
  void dispose() {
    _spend.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(freedomPlanGatewayProvider)
          .save(
            tenantId,
            ref.read(currentUserProvider)?.id,
            FreedomPlan(
              multiple: _multiple,
              emergencyMonths: _months,
              monthlySpend: _amount(_spend.text) ?? 0,
              countProperty: _property,
            ),
          );
      ref.invalidate(freedomPlanProvider);
      navigator.pop();
      messenger.showSnackBar(const SnackBar(content: Text('Plan saved')));
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final average = widget.average;
    return SheetFrame(
      formKey: _form,
      pinActions: true,
      title: 'Your plan',
      subtitle: 'Shared by everyone in this workspace, on the phone and web.',
      primaryLabel: 'Save plan',
      onPrimary: _save,
      busy: _busy,
      error: _error,
      children: [
        LabeledField(
          label: 'Monthly spending',
          child: TextFormField(
            key: const Key('freedom-spend'),
            controller: _spend,
            enabled: !_busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              prefixText: '₹ ',
              hintText: average.monthly > 0
                  ? MoneyFormat.compact(average.monthly).substring(1)
                  : '50,000',
              helperText: average.monthly > 0
                  ? 'Leave it empty to use your recorded average.'
                  : 'FinRoot needs one full month of expenses for an average.',
              helperMaxLines: 3,
            ),
            validator: (v) =>
                _amount(v ?? '') == null ? 'Enter an amount in rupees' : null,
          ),
        ),
        LabeledField(
          label: 'Freedom number',
          child: DropdownButtonFormField<num>(
            key: const Key('freedom-multiple'),
            initialValue: _multiple,
            isExpanded: true,
            decoration: const InputDecoration(
              helperText:
                  'A higher number is safer, above all if you stop working '
                  'young.',
              helperMaxLines: 3,
            ),
            items: [
              for (final n in _withCurrent(FreedomPlan.multiples, _multiple))
                DropdownMenuItem(
                  value: n,
                  child: Text('${_plain(n)} years of spending'),
                ),
            ],
            onChanged: _busy
                ? null
                : (v) => setState(() => _multiple = v ?? _multiple),
          ),
        ),
        LabeledField(
          label: 'Emergency fund',
          child: DropdownButtonFormField<num>(
            key: const Key('freedom-emergency'),
            initialValue: _months,
            isExpanded: true,
            items: [
              for (final n in _withCurrent(
                FreedomPlan.emergencyChoices,
                _months,
              ))
                DropdownMenuItem(
                  value: n,
                  child: Text(
                    '${_plain(n)} ${n == 1 ? 'month' : 'months'} of spending',
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (v) => setState(() => _months = v ?? _months),
          ),
        ),
        SwitchListTile(
          key: const Key('freedom-property'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Count property and other assets'),
          subtitle: const Text(
            'Off by default: you can’t pay bills with the home you live in. '
            'When on, home loans are taken off too.',
          ),
          value: _property,
          onChanged: _busy ? null : (v) => setState(() => _property = v),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }
}
