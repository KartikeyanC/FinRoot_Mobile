import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/time/relative_time.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart' show confirmDestructive;
import '../application/card_alerts_providers.dart';
import '../data/card_alerts_gateway.dart';
import '../domain/card_alerts.dart';

/// R5 (0.1.48), Fold-parity #2, #3: "Card alerts by email", the phone's
/// twin of the web's Connect card alerts dialog. Four steps, read from the
/// person's newest forwarding address ([cardAlertStep]):
///   address  make a private FinRoot address
///   confirm  add it in Gmail; Gmail mails a code to it
///   code     type the code into Gmail, then add the filter
///   working  mail is arriving; change the filter, or stop
/// While the screen waits for Gmail (confirm, code) it reads the status again
/// every [kCardAlertsPollEvery].
///
/// A full-screen route rather than a bottom sheet: the guide is long, and
/// the Copy buttons' SnackBars would show behind a modal sheet.

const kCardAlertsPollEvery = Duration(seconds: 10);

const kCardMailMissingMessage =
    "Card alerts aren't switched on yet. Ask the workspace owner to run the "
    'database update (migration 20261205150000_card_mail.sql).';

/// "5m ago" for an ISO time, or null.
String? cardAlertsLastMail(String? iso, {DateTime? now}) {
  final at = iso == null ? null : DateTime.tryParse(iso);
  return at == null ? null : RelativeTime.short(at, now: now);
}

/// Runs a change and says how it went. True when it worked.
Future<bool> runCardAlertsChange(
  BuildContext context,
  Future<void> Function() change, {
  String? done,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await change();
    if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    return true;
  } on CardMailMissing {
    messenger.showSnackBar(
      const SnackBar(content: Text(kCardMailMissingMessage)),
    );
  } on Failure catch (f) {
    messenger.showSnackBar(SnackBar(content: Text(f.message)));
  }
  return false;
}

Future<void> openCardAlerts(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const CardAlertsScreen()));

class CardAlertsScreen extends ConsumerStatefulWidget {
  const CardAlertsScreen({super.key});

  @override
  ConsumerState<CardAlertsScreen> createState() => _CardAlertsScreenState();
}

class _CardAlertsScreenState extends ConsumerState<CardAlertsScreen> {
  Timer? _poll;
  bool _busy = false;
  final _issuers = <String>{};

  /// Polls only while waiting on Gmail; idempotent, so build may call it.
  /// The timer dies with the screen.
  void _polling(bool on) {
    if (on && _poll == null) {
      _poll = Timer.periodic(kCardAlertsPollEvery, (_) {
        if (mounted) ref.read(cardAlertsControllerProvider).refresh();
      });
    } else if (!on && _poll != null) {
      _poll!.cancel();
      _poll = null;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _poll = null;
    super.dispose();
  }

  Future<void> _run(Future<void> Function() change, {String? done}) async {
    setState(() => _busy = true);
    await runCardAlertsChange(context, change, done: done);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _stop(List<EmailRouteStatus> routes) async {
    final ok = await confirmDestructive(
      context,
      title: 'Stop card alerts?',
      message:
          'FinRoot stops taking mail at this address, and mail sent to it '
          'bounces. In Gmail, delete the filter that forwards to it too.',
      confirmLabel: 'Stop forwarding',
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref.read(cardAlertsControllerProvider).stop([
        for (final r in routes) r.routeId,
      ]),
      done: 'Stopped. Card mails no longer come to FinRoot.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final domain = ref.watch(cardAlertsDomainProvider).value;
    final routesAsync = ref.watch(cardAlertRoutesProvider);
    final routes = routesAsync.value;
    final route = routes == null ? null : currentRoute(routes);
    final step = cardAlertStep(
      hasRoute: route != null,
      forwardCode: route?.forwardCode,
      lastMailAt: route?.lastMailAt,
    );
    _polling(
      routes != null &&
          (step == CardAlertStep.confirm || step == CardAlertStep.code),
    );
    final address = route == null || domain == null
        ? null
        : forwardingAddress(route.routeKey, domain);

    final List<Widget> body;
    if (domain == null ||
        (routes == null && routesAsync.error is CardMailMissing)) {
      body = [
        Text(
          domain == null
              ? "Card alerts aren't switched on yet."
              : kCardMailMissingMessage,
          style: AppTypography.body.copyWith(color: palette.muted),
        ),
      ];
    } else if (routes == null && routesAsync.hasError) {
      body = [
        Text(
          "Couldn't check your card alerts. Check the connection and try "
          'again.',
          style: AppTypography.body.copyWith(color: palette.muted),
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton(
          onPressed: () => ref.read(cardAlertsControllerProvider).refresh(),
          child: const Text('Try again'),
        ),
      ];
    } else if (routes == null) {
      body = const [
        Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else {
      body = switch (step) {
        CardAlertStep.address => _addressStep(palette),
        CardAlertStep.confirm => _confirmStep(palette, address),
        CardAlertStep.code => _codeStep(palette, address, route!),
        CardAlertStep.working => _workingStep(palette, address, route!, routes),
      };
    }

    return AppPage(
      title: 'Card alerts by email',
      subtitle: switch (routes == null ? null : step) {
        CardAlertStep.working => 'Working',
        CardAlertStep.confirm || CardAlertStep.code => 'Almost there',
        _ => 'Spends and statements from your bank mails',
      },
      body: RefreshIndicator(
        onRefresh: () async {
          ref.read(cardAlertsControllerProvider).refresh();
          try {
            await ref.read(cardAlertRoutesProvider.future);
          } on Object {
            // Shown in the page.
          }
        },
        child: ListView(
          padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 96),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ the steps

  List<Widget> _addressStep(AppPalette palette) => [
    Text(
      "Forward your card issuers' alert and statement mails from Gmail to "
      'your own private FinRoot address.',
      style: AppTypography.body.copyWith(color: palette.ink),
    ),
    const SizedBox(height: AppSpacing.sm),
    Text(
      'Spends land in To review for you to confirm, and statements show '
      'on Cards.',
      style: AppTypography.body.copyWith(color: palette.muted),
    ),
    const SizedBox(height: AppSpacing.lg),
    FilledButton.icon(
      key: const ValueKey('card-alerts-get-address'),
      onPressed: _busy
          ? null
          : () => _run(() => ref.read(cardAlertsControllerProvider).connect()),
      icon: const Icon(Icons.alternate_email_outlined),
      label: const Text('Get my forwarding address'),
    ),
  ];

  List<Widget> _confirmStep(AppPalette palette, String? address) => [
    _AddressBox(address: address),
    const SizedBox(height: AppSpacing.lg),
    const _Heading('Add it in Gmail'),
    Text(
      "Use Gmail in a web browser: the Gmail app doesn't have these "
      'settings.',
      style: AppTypography.caption.copyWith(color: palette.muted),
    ),
    const SizedBox(height: AppSpacing.sm),
    const _Steps([
      'Open Settings (the gear), then See all settings.',
      'Go to Forwarding and POP/IMAP.',
      'Choose Add a forwarding address and paste your FinRoot address.',
      'Choose Next, then Proceed.',
    ]),
    const SizedBox(height: AppSpacing.md),
    _Waiting(
      text:
          'Gmail emails a confirmation code to this address. It appears '
          'here in a few seconds.',
      onCheck: () => ref.read(cardAlertsControllerProvider).refresh(),
    ),
  ];

  List<Widget> _codeStep(
    AppPalette palette,
    String? address,
    EmailRouteStatus route,
  ) => [
    const _Heading('Your confirmation code'),
    _CopyBox(
      key: const ValueKey('card-alerts-code'),
      value: route.forwardCode!,
      copied: 'Code copied',
      large: true,
    ),
    const SizedBox(height: AppSpacing.sm),
    Text(
      "Type it into Gmail's confirmation box (Settings → Forwarding and "
      'POP/IMAP), then choose Verify. Leave “Disable forwarding” as it '
      'is: the filter below sends only your card mails.',
      style: AppTypography.body.copyWith(color: palette.muted),
    ),
    const SizedBox(height: AppSpacing.lg),
    _FilterSection(
      title: 'Then add a filter',
      address: address,
      selected: _issuers,
      onToggle: _toggle,
    ),
  ];

  List<Widget> _workingStep(
    AppPalette palette,
    String? address,
    EmailRouteStatus route,
    List<EmailRouteStatus> routes,
  ) {
    final finance = context.finance;
    final last = cardAlertsLastMail(route.lastMailAt);
    return [
      Row(
        children: [
          StatusPill(
            'Working',
            background: finance.positiveContainer,
            foreground: finance.success,
            dot: true,
          ),
          const SizedBox(width: AppSpacing.sm),
          if (last != null)
            Expanded(
              child: Text(
                'Last mail $last',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        'Card spends land in To review for you to confirm, and statements '
        'show on Cards.',
        style: AppTypography.body.copyWith(color: palette.muted),
      ),
      const SizedBox(height: AppSpacing.md),
      _AddressBox(address: address),
      const SizedBox(height: AppSpacing.lg),
      _FilterSection(
        title: 'Your Gmail filter',
        address: address,
        selected: _issuers,
        onToggle: _toggle,
      ),
      const SizedBox(height: AppSpacing.lg),
      TextButton(
        key: const ValueKey('card-alerts-stop'),
        onPressed: _busy ? null : () => _stop(routes),
        style: TextButton.styleFrom(foregroundColor: finance.danger),
        child: const Text('Stop forwarding to FinRoot'),
      ),
    ];
  }

  void _toggle(String issuer) => setState(() {
    if (!_issuers.remove(issuer)) _issuers.add(issuer);
  });
}

// ------------------------------------------------------------ pieces

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AppTypography.bodyStrong.copyWith(color: context.palette.ink),
      ),
    ),
  );
}

/// "Your FinRoot address" and the address, with Copy.
class _AddressBox extends StatelessWidget {
  const _AddressBox({required this.address});
  final String? address;

  @override
  Widget build(BuildContext context) {
    final a = address;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading('Your FinRoot address'),
        if (a == null)
          Text(
            "This address can't be shown. Stop it and make a new one.",
            style: AppTypography.body.copyWith(color: context.finance.danger),
          )
        else
          _CopyBox(
            key: const ValueKey('card-alerts-address'),
            value: a,
            copied: 'Address copied',
          ),
      ],
    );
  }
}

/// A value in a box with a Copy button that puts it on the clipboard.
class _CopyBox extends StatelessWidget {
  const _CopyBox({
    super.key,
    required this.value,
    required this.copied,
    this.large = false,
  });

  final String value;
  final String copied;
  final bool large;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    messenger.showSnackBar(SnackBar(content: Text(copied)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              value,
              style: large
                  ? AppTypography.title.copyWith(
                      color: palette.ink,
                      fontSize: 26,
                      letterSpacing: 2,
                    )
                  : AppTypography.bodyStrong.copyWith(color: palette.ink),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          TextButton.icon(
            onPressed: () => _copy(context),
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: const Text('Copy'),
          ),
        ],
      ),
    );
  }
}

/// Numbered steps.
class _Steps extends StatelessWidget {
  const _Steps(this.steps);
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.tint,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: AppTypography.label.copyWith(
                      color: palette.accentText,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    steps[i],
                    style: AppTypography.body.copyWith(color: palette.ink),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Waiting for Gmail" with a Check now button. No spinner: the screen reads
/// the status again on its own.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.text, required this.onCheck});
  final String text;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: palette.tint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.mark_email_unread_outlined,
                size: 20,
                color: palette.accentText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: AppTypography.body.copyWith(color: palette.ink),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onCheck,
              child: const Text('Check now'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Gmail filter: pick the banks (none = all), copy the search, and the
/// steps to make it forward to the FinRoot address.
class _FilterSection extends StatelessWidget {
  const _FilterSection({
    required this.title,
    required this.address,
    required this.selected,
    required this.onToggle,
  });

  final String title;
  final String? address;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(title),
        Text(
          "Pick your cards' banks, or none for all of them.",
          style: AppTypography.caption.copyWith(color: palette.muted),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final i in kCardAlertIssuers)
              FilterChip(
                label: Text(i.name),
                selected: selected.contains(i.name),
                onSelected: (_) => onToggle(i.name),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _CopyBox(
          key: const ValueKey('card-alerts-filter'),
          value: gmailFilterQuery(selected),
          copied: 'Filter copied',
        ),
        const SizedBox(height: AppSpacing.md),
        _Steps([
          "Paste it into Gmail's search box.",
          'Open Show search options (at the right of the box), then Create '
              'filter.',
          'Tick Forward it to and choose '
              '${address ?? 'your FinRoot address'}.',
          'Choose Create filter.',
        ]),
        Text(
          "Forwarding an old alert by hand doesn't work: FinRoot accepts only "
          'mail your bank itself sent.',
          style: AppTypography.caption.copyWith(color: palette.muted),
        ),
      ],
    );
  }
}
