import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../documents/presentation/pdf_doc_reader.dart';
import '../domain/epf_passbook.dart';
import '../domain/nps_statement.dart';
import '../domain/retirement_fields.dart';
import 'epfo_passbook_screen.dart';

final _day = DateFormat('d MMM yyyy');

String _dayText(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : _day.format(d);
}

/// The PF form's Kind picker, "Import passbook PDF" / "Import NPS statement
/// PDF" and, for EPF, "Open EPFO passbook" (R7). EPF: the passbook PDF from
/// passbook.epfindia.gov.in, or the page itself in an in-app browser. NPS:
/// the transaction or holding statement from the Protean or KFintech CRA
/// site. Read on the phone only. The web's RetirementImport.
///
/// [onFill] gets the form fields (`retirement_fields.dart`); `pf_kind` alone
/// when the kind changes.
class RetirementImportSection extends ConsumerStatefulWidget {
  const RetirementImportSection({
    super.key,
    required this.kind,
    required this.onFill,
    this.enabled = true,
  });

  final String kind;
  final ValueChanged<Map<String, String>> onFill;
  final bool enabled;

  @override
  ConsumerState<RetirementImportSection> createState() =>
      _RetirementImportSectionState();
}

class _RetirementImportSectionState
    extends ConsumerState<RetirementImportSection> {
  bool _busy = false;
  String? _note;

  String get _kind =>
      kPfKinds.any((k) => k.value == widget.kind) ? widget.kind : 'epf';
  bool get _nps => _kind == 'nps';
  bool get _epf => _kind == 'epf' || _kind == 'vpf';

  void _fillEpf(EpfRead r, {required String from}) {
    widget.onFill({...epfFields(r), 'pf_kind': _kind == 'vpf' ? 'vpf' : 'epf'});
    final pension = r.pension != 0
        ? ' Pension (EPS) of ${MoneyFormat.money(r.pension)} is kept as a '
              'note; it isn\'t counted in the balance.'
        : '';
    setState(
      () => _note =
          'Filled from the $from${r.asOf != null ? ' as at ${_dayText(r.asOf!)}' : ''}.'
          '$pension Check the figures before saving.',
    );
  }

  Future<void> _import() async {
    final file = await ref.read(documentPickerProvider)(const [
      'pdf',
    ], _nps ? 'Choose the NPS statement' : 'Choose the EPF passbook');
    if (file == null || !mounted) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final got = await readPdfDocumentLines(
        context,
        ref,
        file,
        passwordHint:
            'An NPS statement from Protean usually opens with your PRAN; an '
            'EPF passbook has no password.',
      );
      if (!mounted) return;
      switch (got) {
        case PdfLinesCancelled():
          break;
        case PdfLinesUnreadable():
          setState(() => _note = 'Couldn\'t open that PDF.');
        case PdfLinesRead(:final lines):
          if (_nps) {
            final r = readNpsStatement(lines);
            if (!npsUseful(r)) {
              setState(
                () => _note =
                    'Couldn\'t find a holding value in that file. Is it the '
                    'NPS transaction statement?',
              );
              return;
            }
            widget.onFill(npsFields(r));
            setState(
              () => _note =
                  'Filled from the statement'
                  '${r.asOf != null ? ' as on ${_dayText(r.asOf!)}' : ''}. '
                  'Check the figures before saving.',
            );
          } else {
            final r = readEpfPassbook(lines);
            if (!epfUseful(r)) {
              setState(
                () => _note =
                    'Couldn\'t find balances in that file. Is it the member '
                    'passbook PDF?',
              );
              return;
            }
            _fillEpf(r, from: 'passbook');
          }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openEpfo() async {
    final read = await openEpfoPassbook(context);
    if (read == null || !mounted) return;
    _fillEpf(read, from: 'EPFO passbook');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = widget.enabled && !_busy;
    final importable = _epf || _nps;
    final compact = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: 'Kind',
          child: DropdownButtonFormField<String>(
            key: const ValueKey('pf-kind'),
            initialValue: _kind,
            isExpanded: true,
            items: [
              for (final k in kPfKinds)
                DropdownMenuItem(
                  value: k.value,
                  child: Text(k.label, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: enabled
                ? (v) {
                    if (v == null) return;
                    setState(() => _note = null);
                    widget.onFill({'pf_kind': v});
                  }
                : null,
          ),
        ),
        if (importable)
          Container(
            key: const ValueKey('pf-import'),
            margin: const EdgeInsets.only(bottom: AppSpacing.lg),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('pf-import-pdf'),
                      style: compact,
                      onPressed: enabled ? _import : null,
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.upload_file_rounded, size: 18),
                      label: Text(
                        _nps
                            ? 'Import NPS statement PDF'
                            : 'Import EPF passbook PDF',
                      ),
                    ),
                    if (_epf)
                      OutlinedButton.icon(
                        key: const ValueKey('pf-open-epfo'),
                        style: compact,
                        onPressed: enabled ? _openEpfo : null,
                        icon: const Icon(Icons.public_outlined, size: 18),
                        label: const Text('Open EPFO passbook'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _note ??
                      (_nps
                          ? 'Download the transaction statement from the '
                                'Protean or KFintech CRA site, then pick it '
                                'here.'
                          : 'Download the passbook from '
                                'passbook.epfindia.gov.in and pick it here, '
                                'or open the passbook in FinRoot and sign in '
                                'yourself. It\'s read on your phone.'),
                  key: const ValueKey('pf-import-note'),
                  style: AppTypography.label.copyWith(color: palette.muted),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
