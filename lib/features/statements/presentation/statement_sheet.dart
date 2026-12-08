import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../accounts/domain/account.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../application/statements_controller.dart';
import '../data/statements_gateway.dart';
import '../domain/share_crypto.dart';
import '../domain/share_links.dart';
import '../domain/statement_pdf.dart';

/// Hands a finished PDF to the system share sheet. A provider so tests can
/// record it.
typedef PdfSharer = Future<void> Function(String fileName, Uint8List pdf);

final statementPdfSharerProvider = Provider<PdfSharer>((ref) {
  return (fileName, pdf) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(pdf, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf')],
        subject: fileName,
      ),
    );
  };
}, name: 'statementPdfSharer');

/// Statement for one account (R7): pick a period, share it as a PDF made
/// from FinRoot's own records, or make a link that expires and needs a
/// password. The PDF is locked on the phone, before upload. The web's
/// StatementDialog.
Future<void> openStatementSheet(BuildContext context, AccountEntity account) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => StatementSheet(account: account),
    );

final _endsAt = DateFormat('d MMM yyyy, h:mm a');

class StatementSheet extends ConsumerStatefulWidget {
  const StatementSheet({super.key, required this.account});
  final AccountEntity account;

  @override
  ConsumerState<StatementSheet> createState() => _StatementSheetState();
}

class _StatementSheetState extends ConsumerState<StatementSheet> {
  PeriodKey _period = PeriodKey.lastMonth;
  late String _from;
  late String _to;
  int _days = 7;

  /// 'pdf' or 'link' while one runs.
  String? _busy;
  ({String link, String password})? _made;
  String? _error;

  static String _today() => isoDay(DateTime.now());

  @override
  void initState() {
    super.initState();
    final r = periodRange(PeriodKey.lastMonth, _today());
    _from = r.from;
    _to = r.to;
  }

  void _pickPeriod(PeriodKey k) {
    setState(() {
      _period = k;
      _made = null;
      if (k != PeriodKey.custom) {
        final r = periodRange(k, _today());
        _from = r.from;
        _to = r.to;
      }
    });
  }

  bool get _valid =>
      _from.isNotEmpty &&
      _to.isNotEmpty &&
      _from.compareTo(_to) <= 0 &&
      _to.compareTo(_today()) <= 0;

  StatementsService get _service => ref.read(statementsServiceProvider);

  Future<void> _sharePdf() async {
    setState(() {
      _busy = 'pdf';
      _error = null;
    });
    try {
      final pdf = await _service.makePdf(widget.account, _from, _to);
      await ref.read(statementPdfSharerProvider)(
        statementFileName(widget.account.name, _from, _to),
        pdf,
      );
    } on Failure catch (f) {
      if (mounted) setState(() => _error = f.message);
    } on Object {
      if (mounted) setState(() => _error = 'Couldn\'t make the statement.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _makeLink() async {
    setState(() {
      _busy = 'link';
      _error = null;
    });
    try {
      final pdf = await _service.makePdf(widget.account, _from, _to);
      final password = makeSharePassword();
      final link = await _service.share(
        pdf: pdf,
        password: password,
        days: _days,
        account: widget.account,
        from: _from,
        to: _to,
      );
      if (mounted) setState(() => _made = (link: link, password: password));
    } on Failure catch (f) {
      if (mounted) setState(() => _error = f.message);
    } on Object {
      if (mounted) setState(() => _error = 'Couldn\'t make the link.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _copy(String text, String what) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$what copied')));
  }

  Future<void> _revoke(StatementShare s) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.revoke(s);
      messenger.showSnackBar(const SnackBar(content: Text('Link ended')));
    } on Failure catch (f) {
      if (mounted) {
        setState(() => _error = 'Couldn\'t end the link. ${f.message}');
      }
    } on Object {
      if (mounted) setState(() => _error = 'Couldn\'t end the link.');
    }
  }

  Future<void> _pickDay({required bool start}) async {
    final today = DateTime.now();
    final current = DateTime.tryParse(start ? _from : _to) ?? today;
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isAfter(today) ? today : current,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _made = null;
      if (start) {
        _from = isoDay(picked);
      } else {
        _to = isoDay(picked);
      }
    });
  }

  Widget _spinner() => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  Widget _copyRow(String label, String value, String what, Key key) {
    final palette = context.palette;
    return LabeledField(
      label: label,
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.line),
              ),
              child: SelectableText(
                value,
                maxLines: 3,
                style: AppTypography.body.copyWith(
                  color: palette.ink,
                  fontFamily: what == 'Password' ? 'monospace' : null,
                ),
              ),
            ),
          ),
          IconButton(
            key: key,
            tooltip: 'Copy ${what.toLowerCase()}',
            onPressed: () => _copy(value, what),
            icon: const Icon(Icons.copy_outlined),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final muted = AppTypography.label.copyWith(color: palette.muted);
    final shares = ref.watch(statementSharesProvider(widget.account.id)).value;
    final available = shares?.available ?? false;
    final busy = _busy != null;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Statement',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: 2),
            Text(
              '${widget.account.name} · made from your FinRoot records',
              style: AppTypography.body.copyWith(color: palette.muted),
            ),
            const SizedBox(height: AppSpacing.xl),
            LabeledField(
              label: 'Period',
              child: DropdownButtonFormField<PeriodKey>(
                key: const ValueKey('statement-period'),
                initialValue: _period,
                isExpanded: true,
                items: [
                  for (final p in PeriodKey.values)
                    DropdownMenuItem(value: p, child: Text(p.label)),
                ],
                onChanged: busy ? null : (v) => _pickPeriod(v ?? _period),
              ),
            ),
            if (_period == PeriodKey.custom)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('statement-from'),
                      onPressed: busy ? null : () => _pickDay(start: true),
                      child: Text('From ${dayText(_from)}'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('statement-to'),
                      onPressed: busy ? null : () => _pickDay(start: false),
                      child: Text('To ${dayText(_to)}'),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              _valid
                  ? '${dayText(_from)} to ${dayText(_to)}'
                  : 'Pick a start day on or before the end day, not in the '
                        'future.',
              key: const ValueKey('statement-period-text'),
              style: muted,
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              key: const ValueKey('statement-share-pdf'),
              onPressed: !_valid || busy ? null : _sharePdf,
              icon: _busy == 'pdf'
                  ? _spinner()
                  : const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Share PDF'),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                style: AppTypography.body.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            if (available) ...[
              const SizedBox(height: AppSpacing.lg),
              Divider(color: palette.line),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Share a link',
                style: AppTypography.bodyStrong.copyWith(color: palette.ink),
              ),
              const SizedBox(height: 2),
              Text(
                'The PDF is locked with a password on this phone before '
                'it\'s uploaded. Whoever opens the link needs the password '
                'too.',
                style: muted,
              ),
              const SizedBox(height: AppSpacing.md),
              if (_made == null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: LabeledField(
                        label: 'Link works for',
                        child: DropdownButtonFormField<int>(
                          key: const ValueKey('statement-days'),
                          initialValue: _days,
                          isExpanded: true,
                          items: [
                            for (final d in kExpiryDays)
                              DropdownMenuItem(
                                value: d,
                                child: Text(d == 1 ? '1 day' : '$d days'),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) => setState(() => _days = v ?? _days),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                      child: OutlinedButton.icon(
                        key: const ValueKey('statement-make-link'),
                        onPressed: !_valid || busy ? null : _makeLink,
                        icon: _busy == 'link'
                            ? _spinner()
                            : const Icon(Icons.link_rounded),
                        label: const Text('Make link'),
                      ),
                    ),
                  ],
                )
              else ...[
                _copyRow(
                  'Link',
                  _made!.link,
                  'Link',
                  const ValueKey('statement-copy-link'),
                ),
                _copyRow(
                  'Password',
                  _made!.password,
                  'Password',
                  const ValueKey('statement-copy-password'),
                ),
                Text(
                  'Send the password a different way from the link (say, the '
                  'link by email and the password by phone). FinRoot doesn\'t '
                  'keep it, so copy it now.',
                  style: muted,
                ),
              ],
              if (shares!.shares.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Links still working',
                  style: AppTypography.label.copyWith(
                    color: palette.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final s in shares.shares)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${dayText(s.periodFrom)} to '
                                '${dayText(s.periodTo)}',
                                style: AppTypography.body.copyWith(
                                  color: palette.ink,
                                ),
                              ),
                              Text(
                                'Ends ${_endsAt.format(s.expiresAt.toLocal())}',
                                style: muted,
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          key: ValueKey('statement-end-${s.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .error,
                          ),
                          onPressed: busy ? null : () => _revoke(s),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                          ),
                          label: const Text('End now'),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
