import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/design.dart';
import '../documents/domain/insurers.dart';
import '../documents/domain/policy_form.dart';
import '../documents/domain/policy_text.dart' show PolicyTerm;
import 'insurance.dart';
import 'policy_terms.dart';

final _day = DateFormat('d MMM yyyy');

/// "2025-04-12" → "12 Apr 2025"; the text as it is when it isn't a date.
String _dayText(String iso) {
  final d = DateTime.tryParse(iso.length >= 10 ? iso.substring(0, 10) : iso);
  return d == null ? iso : _day.format(d);
}

/// Opens a link (tel:, mailto:, a web page) outside the app. Overridden in
/// tests.
final policyLinkOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
  name: 'policyLinkOpener',
);

/// "Terms and how to claim" (R7): what the policy's document says in plain
/// words, and how to claim with its insurer. The insurer comes from what was
/// read, else from the insurer name typed in. The web's PolicyTermsDialog.
Future<void> openPolicyTerms(BuildContext context, InsurancePolicy policy) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => PolicyTermsSheet(policy: policy),
    );

class PolicyTermsSheet extends ConsumerWidget {
  const PolicyTermsSheet({super.key, required this.policy});
  final InsurancePolicy policy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final catalog = ref.watch(insurersProvider).value ?? InsurerCatalog.empty;
    final terms = ref.watch(policyTermsProvider).value;
    final PolicyExtracted? extracted = terms?.map[policy.id];
    final columnMissing = terms?.columnMissing ?? false;
    final insurer =
        catalog.byId(extracted?.insurerId) ??
        catalog.insurerFor(policy.provider);
    final steps = catalog.stepsFor(policy.category);
    final open = ref.read(policyLinkOpenerProvider);

    final facts = <(String, String)>[
      if (extracted?.holder?.isNotEmpty == true)
        ('Policyholder', extracted!.holder!),
      if (extracted?.nominee?.isNotEmpty == true)
        ('Nominee', extracted!.nominee!),
      if (extracted?.startDate != null && extracted?.endDate != null)
        (
          'Cover',
          '${_dayText(extracted!.startDate!)} to ${_dayText(extracted.endDate!)}',
        ),
      for (final t in extracted?.terms ?? const <PolicyTerm>[])
        (t.label, t.value),
    ];
    final muted = AppTypography.label.copyWith(color: palette.muted);
    final heading = AppTypography.bodyStrong.copyWith(color: palette.ink);

    Widget link(IconData icon, String label, Uri uri, Key key) =>
        OutlinedButton.icon(
          key: key,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: () => open(uri),
          icon: Icon(icon, size: 18),
          label: Text(label, overflow: TextOverflow.ellipsis),
        );

    final ratio = insurer?.claimSettlementRatio;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              policy.name,
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: 2),
            Text(
              'Plain terms and how to claim',
              style: AppTypography.body.copyWith(color: palette.muted),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text('Plain terms', style: heading),
            const SizedBox(height: AppSpacing.sm),
            if (extracted != null && facts.isNotEmpty)
              Container(
                key: const ValueKey('policy-terms-list'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.line),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < facts.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: palette.line),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                facts[i].$1,
                                style: AppTypography.body.copyWith(
                                  color: palette.muted,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Text(
                                facts[i].$2,
                                textAlign: TextAlign.right,
                                style: AppTypography.bodyStrong.copyWith(
                                  color: palette.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              )
            else
              Text(
                columnMissing
                    ? 'Plain terms can be kept once this week\'s database '
                          'update is applied.'
                    : 'Edit the policy and use Fill from policy document to '
                          'read its terms.',
                style: AppTypography.body.copyWith(color: palette.muted),
              ),
            if (extracted != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Read ${extracted.source == 'gemini' ? 'by AI' : 'on your device'}'
                ' on ${_dayText(extracted.readAt)}. The policy wording '
                'decides; check it before you rely on a term.',
                style: muted,
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            Text(
              insurer != null
                  ? 'Claiming with ${insurer.name}'
                  : 'How to claim',
              style: heading,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (insurer != null)
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  if (insurer.helpline != null)
                    link(
                      Icons.call_outlined,
                      insurer.helpline!,
                      Uri(
                        scheme: 'tel',
                        path: insurer.helpline!.replaceAll(
                          RegExp(r'[^\d+]'),
                          '',
                        ),
                      ),
                      const ValueKey('policy-helpline'),
                    ),
                  if (insurer.claimEmail != null)
                    link(
                      Icons.mail_outline_rounded,
                      insurer.claimEmail!,
                      Uri(scheme: 'mailto', path: insurer.claimEmail),
                      const ValueKey('policy-claim-email'),
                    ),
                  if (insurer.hospitalSearchUrl != null &&
                      (policy.category == 'health' ||
                          policy.category == 'other'))
                    link(
                      Icons.local_hospital_outlined,
                      'Find a network hospital',
                      Uri.parse(insurer.hospitalSearchUrl!),
                      const ValueKey('policy-hospitals'),
                    ),
                  if (insurer.claimPage != null)
                    link(
                      Icons.open_in_new_rounded,
                      'Claims page',
                      Uri.parse(insurer.claimPage!),
                      const ValueKey('policy-claim-page'),
                    ),
                ],
              ),
            if (ratio != null) ...[
              const SizedBox(height: AppSpacing.md),
              Tooltip(
                message: ratio.source,
                triggerMode: TooltipTriggerMode.tap,
                child: Text.rich(
                  key: const ValueKey('policy-claim-ratio'),
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Claims paid: ',
                        style: AppTypography.body.copyWith(color: palette.ink),
                      ),
                      TextSpan(
                        text: '${_ratioText(ratio.value)}%',
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                        ),
                      ),
                      TextSpan(
                        text:
                            ' (by ${ratio.basis}, ${ratio.year}, from IRDAI\'s '
                            'published figures)',
                        style: AppTypography.body.copyWith(
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            for (final way in steps) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                way.title,
                style: AppTypography.body.copyWith(
                  color: palette.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              for (var i = 0; i < way.steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          '${i + 1}.',
                          style: AppTypography.body.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          way.steps[i],
                          style: AppTypography.body.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (insurer == null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'FinRoot doesn\'t know this insurer\'s details. Use the '
                'number on your policy document or the insurer\'s website.',
                style: muted,
              ),
            ],
            if (catalog.asOf.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'Insurer details checked on ${_dayText(catalog.asOf)}; they '
                'can change.',
                style: muted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 88.62 → "88.62", 90 → "90" (as the web prints a number).
String _ratioText(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();
