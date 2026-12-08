import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../../upi_pay/application/upi_providers.dart';
import '../../upi_pay/data/upi_gateway.dart';
import '../data/qr_login_gateway.dart';
import '../domain/qr_login.dart';

/// More → Sign in on a computer (R4, #59): scan the QR code the FinRoot
/// website shows, check which computer is asking, then Approve or Deny. The
/// scanner is the one Scan & pay uses (Google's code scanner).
class QrLoginScreen extends ConsumerStatefulWidget {
  const QrLoginScreen({super.key, this.now = DateTime.now});

  static const route = '/sign-in-on-computer';
  static const title = 'Sign in on a computer';

  /// The clock "Asked N seconds ago" reads; tests fix it.
  final DateTime Function() now;

  @override
  ConsumerState<QrLoginScreen> createState() => _QrLoginScreenState();
}

enum _Phase { intro, scanning, unavailable, waiting, confirm, done }

class _QrLoginScreenState extends ConsumerState<QrLoginScreen> {
  var _phase = _Phase.intro;
  var _downloading = false;
  QrLoginCode? _code;
  QrLoginRequest? _request;

  /// What the last step came to: a problem, or Approved / Denied.
  String? _message;
  var _ok = false;

  Future<void> _scan() async {
    setState(() {
      _phase = _Phase.scanning;
      _message = null;
    });
    final result = await ref.read(upiGatewayProvider).scanQr();
    if (!mounted) return;
    switch (result) {
      case QrCancelled():
        setState(() => _phase = _Phase.intro);
      case QrUnavailable(:final downloading):
        setState(() {
          _phase = _Phase.unavailable;
          _downloading = downloading;
        });
      case QrScanned(:final code):
        await _look(code);
    }
  }

  /// Reads the scanned text and asks the server which computer it is.
  Future<void> _look(String text) async {
    final code = parseQrLoginText(text);
    if (code == null) {
      _finish(qrNotACode, ok: false);
      return;
    }
    setState(() {
      _code = code;
      _phase = _Phase.waiting;
    });
    try {
      final request = await ref.read(qrLoginServiceProvider).look(code);
      if (!mounted) return;
      setState(() {
        _request = request;
        _phase = _Phase.confirm;
      });
    } on QrLoginProblem catch (p) {
      _finish(p.message, ok: false);
    }
  }

  Future<void> _decide({required bool approve}) async {
    final code = _code;
    if (code == null) return;
    setState(() => _phase = _Phase.waiting);
    try {
      await ref.read(qrLoginServiceProvider).decide(code, approve: approve);
      _finish(approve ? qrApproved : qrDenied, ok: true);
    } on QrLoginProblem catch (p) {
      _finish(p.message, ok: false);
    }
  }

  void _finish(String message, {required bool ok}) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.done;
      _message = message;
      _ok = ok;
      _code = null;
      _request = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: QrLoginScreen.title,
      subtitle: 'Scan the code on the FinRoot website',
      body: switch (_phase) {
        _Phase.intro => _intro(context),
        _Phase.scanning => const LoadingView(label: 'Opening the scanner…'),
        _Phase.waiting => const LoadingView(label: 'Checking the code…'),
        _Phase.unavailable => EmptyView(
          icon: Icons.qr_code_scanner_outlined,
          title: _downloading
              ? 'The scanner is still downloading'
              : "The scanner couldn't open",
          message: _downloading
              ? 'Google Play services is fetching the QR scanner for this '
                    'phone. Try again in a minute.'
              : 'The QR scanner comes from Google Play services. Check it '
                    'is up to date, then try again.',
          action: PillButton(label: 'Try again', onPressed: _scan),
        ),
        _Phase.confirm => _confirm(context, _request!),
        _Phase.done => EmptyView(
          icon: _ok ? Icons.check_circle_outline_rounded : Icons.qr_code_2,
          title: _message ?? '',
          action: PillButton(
            label: _ok ? 'Scan another code' : 'Scan again',
            onPressed: _scan,
          ),
        ),
      },
    );
  }

  Widget _intro(BuildContext context) {
    final palette = context.palette;
    final tt = Theme.of(context).textTheme;
    Widget step(String n, String text) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.accent.withValues(alpha: 0.12),
            ),
            child: Text(
              n,
              style: tt.labelMedium?.copyWith(color: palette.accentText),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              text,
              style: tt.bodyMedium?.copyWith(color: palette.ink),
            ),
          ),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: 96),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              step('1', 'On the computer, open the FinRoot website.'),
              step('2', 'On the sign-in page, choose Sign in with your phone.'),
              step('3', 'Scan the code it shows, then approve it here.'),
              const SizedBox(height: AppSpacing.sm),
              PillButton(
                key: const ValueKey('qr-login-scan'),
                label: 'Scan the code',
                icon: Icons.qr_code_scanner_outlined,
                expand: true,
                onPressed: _scan,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Approving signs that computer in as you, without typing your '
          'password there.',
          style: tt.bodySmall?.copyWith(color: palette.muted),
        ),
      ],
    );
  }

  Widget _confirm(BuildContext context, QrLoginRequest request) {
    final palette = context.palette;
    final tt = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: 96),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const IconTile(icon: Icons.computer_outlined),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          request.device,
                          style: tt.titleMedium?.copyWith(
                            color: palette.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          askedAgo(request.createdAt, widget.now()),
                          style: tt.bodySmall?.copyWith(color: palette.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                qrWarning,
                style: tt.bodyMedium?.copyWith(color: palette.ink),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('qr-login-deny'),
                      onPressed: () => _decide(approve: false),
                      child: const Text('Deny'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('qr-login-approve'),
                      onPressed: () => _decide(approve: true),
                      child: const Text('Approve'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
