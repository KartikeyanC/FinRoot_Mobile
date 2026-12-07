import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../design/design.dart';
import '../domain/epf_passbook.dart';
import '../domain/retirement_fields.dart';

/// EPFO's member passbook site. The person signs in there themselves.
const kEpfoPassbookUrl =
    'https://passbook.epfindia.gov.in/MemberPassBook/login';

/// Opens EPFO's passbook site full screen. Pops the [EpfRead] of the page
/// the person had open when they tapped "Read this page", or null.
Future<EpfRead?> openEpfoPassbook(BuildContext context) =>
    Navigator.of(context).push<EpfRead>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const EpfoPassbookScreen(),
      ),
    );

/// The EPFO passbook in an in-app browser (R7). The person signs in on
/// EPFO's own page — UAN, password, captcha and OTP are typed into EPFO's
/// form by them. FinRoot never reads or keeps form fields, cookies or
/// passwords: "Read this page" takes only the visible text of the page that
/// is open (`document.body.innerText`) and reads it on the phone. The
/// browser's cookies, cache and storage are cleared when this screen closes.
class EpfoPassbookScreen extends StatefulWidget {
  const EpfoPassbookScreen({super.key, this.controller});

  /// For tests; otherwise one is made for [kEpfoPassbookUrl].
  final WebViewController? controller;

  @override
  State<EpfoPassbookScreen> createState() => _EpfoPassbookScreenState();
}

class _EpfoPassbookScreenState extends State<EpfoPassbookScreen> {
  late final WebViewController _web;
  int _progress = 0;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    _web =
        widget.controller ??
        (WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setNavigationDelegate(
            NavigationDelegate(
              onProgress: (p) {
                if (mounted) setState(() => _progress = p);
              },
            ),
          )
          ..loadRequest(Uri.parse(kEpfoPassbookUrl)));
  }

  @override
  void dispose() {
    // Sign-in state stays with EPFO, not on this phone.
    WebViewCookieManager().clearCookies().ignore();
    _web.clearCache().ignore();
    _web.clearLocalStorage().ignore();
    super.dispose();
  }

  /// The page's visible text. Asked for as JSON so the platforms return it
  /// the same way; decoded until it is plain text.
  Future<String> _pageText() async {
    final raw = await _web.runJavaScriptReturningResult(
      'JSON.stringify(document.body ? document.body.innerText : "")',
    );
    Object? v = raw;
    for (var i = 0; i < 3 && v is String; i++) {
      final s = v.trim();
      if (!s.startsWith('"')) break;
      try {
        v = jsonDecode(s);
      } on FormatException {
        break;
      }
    }
    return v is String ? v : '$v';
  }

  Future<void> _read() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _reading = true);
    try {
      final text = await _pageText();
      final read = readEpfPassbook(text);
      if (epfUseful(read)) {
        navigator.pop(read);
        return;
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Open your passbook page first')),
        );
    } on Object {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Open your passbook page first')),
        );
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('EPFO passbook'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        bottom: _progress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress / 100),
              )
            : null,
      ),
      body: WebViewWidget(controller: _web),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenGutter,
            AppSpacing.sm,
            AppSpacing.screenGutter,
            AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Sign in on EPFO\'s page and open your passbook. FinRoot reads '
                'only the passbook text you see, on this phone; it never sees '
                'your password.',
                style: AppTypography.label.copyWith(color: palette.muted),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton.icon(
                key: const ValueKey('epfo-read-page'),
                onPressed: _reading ? null : _read,
                icon: _reading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_done_rounded),
                label: const Text('Read this page'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
