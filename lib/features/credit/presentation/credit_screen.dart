import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../cards/domain/card_cycle.dart' show shortDay;
import '../../debts/debt_editor.dart';
import '../../debts/debt_plan.dart';
import '../../debts/debts.dart';
import '../../documents/presentation/pdf_doc_reader.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/credit_providers.dart';
import '../data/credit_gateway.dart';
import '../domain/credit_loans.dart';
import '../domain/credit_report.dart';
import '../domain/credit_store.dart';

/// R10 (0.1.53), Fold parity #35–37: the credit score. The person picks the
/// free report they downloaded from CIBIL, Experian, Equifax or CRIF; it is
/// read on this phone and only what it says (score, accounts) is saved. Loans
/// on it go into Debts in a tap. "Get my score" through a bureau partner shows
/// only once credit-bureau answers its ping.
class CreditScreen extends ConsumerStatefulWidget {
  const CreditScreen({super.key, this.now = DateTime.now});

  static const route = '/credit-score';

  /// "Today", for loan schedules; tests fix it.
  final DateTime Function() now;

  @override
  ConsumerState<CreditScreen> createState() => _CreditScreenState();
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

String _failText(Object e) => switch (e) {
  CreditRefused(:final message) => message,
  Failure(:final message) => message,
  _ => "That didn't work. Try again.",
};

/// "2 Dec 2026".
String _day(String iso) => shortDay(iso, thisYear: 0);

class _CreditScreenState extends ConsumerState<CreditScreen> {
  bool _reading = false;

  Future<void> _upload() async {
    final file = await ref.read(documentPickerProvider)(const [
      'pdf',
    ], 'Choose your credit report PDF');
    if (file == null || !mounted) return;
    if (!file.name.toLowerCase().endsWith('.pdf')) {
      _say(context, 'Pick the credit report PDF.');
      return;
    }
    setState(() => _reading = true);
    try {
      final got = await readPdfDocumentLines(
        context,
        ref,
        file,
        passwordHint:
            'Bureaus often use your date of birth (DDMMYYYY), or the first '
            'four letters of your name with the last four digits of your '
            'mobile.',
      );
      if (!mounted) return;
      switch (got) {
        case PdfLinesCancelled():
          break;
        case PdfLinesUnreadable():
          _say(context, "Couldn't open that PDF.");
        case PdfLinesRead(:final lines):
          final read = readCreditReport(lines);
          if (!creditReadUseful(read)) {
            _say(
              context,
              "Couldn't find a score or any accounts in that file. Pick the "
              'credit report PDF from the bureau (not a scan).',
            );
            return;
          }
          await ref.read(creditWriterProvider).save(read, 'upload');
          if (!mounted) return;
          _say(
            context,
            read.score != null
                ? 'Score ${read.score} saved, with ${read.accounts.length} '
                      'accounts.'
                : 'Saved ${read.accounts.length} accounts. The report had no '
                      'score.',
          );
      }
    } on Object catch (e) {
      if (mounted) _say(context, _failText(e));
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _getScore() async {
    final read = await showModalBottomSheet<CreditReportRead>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _GetScoreSheet(),
    );
    if (read == null || !mounted) return;
    try {
      await ref.read(creditWriterProvider).save(read, 'partner');
      ref.invalidate(creditQuotaProvider);
      if (mounted) {
        _say(
          context,
          read.score != null ? 'Your score: ${read.score}.' : 'Report saved.',
        );
      }
    } on Object catch (e) {
      if (mounted) _say(context, _failText(e));
    }
  }

  Future<void> _addLoans(List<CreditAccount> candidates) async {
    final added = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddLoansSheet(accounts: candidates, now: widget.now),
    );
    if (added != null && added > 0 && mounted) {
      _say(
        context,
        added == 1 ? '1 loan added to Debts.' : '$added loans added to Debts.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(creditReportProvider);
    final partnerOn = ref.watch(creditBureauAvailableProvider).value == true;
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final debts = ref.watch(debtsProvider).value ?? const <Debt>[];
    final tracked = [for (final d in debts) (lender: d.lender, notes: d.notes)];
    final candidates = report == null
        ? const <CreditAccount>[]
        : [
            for (final a in report.accounts)
              if (isLoan(a) && !alreadyTracked(a, tracked)) a,
          ];

    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const ValueKey('credit-upload'),
          onPressed: _reading || !canWrite ? null : _upload,
          icon: _reading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.upload_file_outlined),
          label: Text(
            report == null ? 'Upload credit report' : 'Upload a newer report',
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Read on this phone; the file is not uploaded.',
          textAlign: TextAlign.center,
          style: AppTypography.caption.copyWith(color: context.palette.muted),
        ),
        if (partnerOn && canWrite) ...[
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            key: const ValueKey('credit-get-score'),
            onPressed: _getScore,
            icon: const Icon(Icons.speed_outlined),
            label: const Text('Get my score'),
          ),
        ],
      ],
    );

    return AppPage(
      title: 'Credit score',
      subtitle: report?.reportDate == null
          ? 'From your CIBIL, Experian, Equifax or CRIF report'
          : '${kBureauNames[report!.bureau] ?? 'Report'} · '
                '${_day(report.reportDate!)}',
      body: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 96),
        children: [
          if (report == null) ...[
            const CardEmpty(
              icon: Icons.speed_outlined,
              title: 'See your credit score',
              message:
                  'Download your free credit report from CIBIL, Experian, '
                  'Equifax or CRIF High Mark, then pick the PDF here. You '
                  'will see your score, every loan and card on it, and what '
                  'is overdue.',
            ),
            const SizedBox(height: AppSpacing.lg),
            actions,
          ] else ...[
            _ScoreCard(report: report),
            if (report.history.length >= 2) ...[
              const SectionTitle('Score over time'),
              _HistoryCard(points: report.history),
            ],
            const SectionTitle('Totals'),
            _Totals(accounts: report.accounts),
            if (candidates.isNotEmpty && canWrite) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton.tonalIcon(
                key: const ValueKey('credit-add-loans'),
                onPressed: () => _addLoans(candidates),
                icon: const Icon(Icons.playlist_add_outlined),
                label: Text(
                  candidates.length == 1
                      ? 'Add 1 loan to Debts'
                      : 'Add ${candidates.length} loans to Debts',
                ),
              ),
            ],
            const SectionTitle('Accounts'),
            if (report.accounts.isEmpty)
              Text(
                'No accounts were found on this report.',
                style: AppTypography.body.copyWith(
                  color: context.palette.muted,
                ),
              ),
            for (final a in [
              ...report.accounts.where((a) => a.open),
              ...report.accounts.where((a) => !a.open),
            ])
              _AccountRow(account: a),
            const SizedBox(height: AppSpacing.xl),
            actions,
          ],
        ],
      ),
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.report});
  final CreditReportSetting report;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final score = report.score;
    final band = score == null ? null : scoreBand(score);
    final change = scoreChange(report);
    final bandColor = switch (band?.key) {
      'excellent' || 'good' => finance.success,
      'fair' => finance.warning,
      'poor' => finance.expense,
      _ => palette.muted,
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your score',
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                score == null ? '—' : '$score',
                key: const ValueKey('credit-score-value'),
                style: AppTypography.display.copyWith(color: palette.ink),
              ),
              const SizedBox(width: AppSpacing.md),
              if (band != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    band.label,
                    style: AppTypography.bodyStrong.copyWith(color: bandColor),
                  ),
                ),
              const Spacer(),
              if (change != null && change != 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    change > 0 ? '+$change' : '$change',
                    style: AppTypography.bodyStrong.copyWith(
                      color: change > 0 ? finance.success : finance.expense,
                    ),
                  ),
                ),
            ],
          ),
          if (score == null)
            Text(
              'The report had no score yet (too little credit history).',
              style: AppTypography.caption.copyWith(color: palette.muted),
            )
          else ...[
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ((score - 300) / 600).clamp(0, 1).toDouble(),
                minHeight: 6,
                color: bandColor,
                backgroundColor: palette.line,
                semanticsLabel: 'Score from 300 to 900',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Scores run from 300 to 900. Lenders like 750 and above.',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            [
              kBureauNames[report.bureau] ?? 'Credit report',
              if (report.reportDate != null) _day(report.reportDate!),
              if (report.source == 'partner') 'fetched for you',
            ].join(' · '),
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.points});
  final List<ScorePoint> points;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 96,
            child: CustomPaint(
              painter: _LinePainter(
                [for (final p in points) p.score.toDouble()],
                color: palette.accent,
                grid: palette.line,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${points.first.score} · ${_day(points.first.date)}',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
              Text(
                '${points.last.score} · ${_day(points.last.date)}',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values, {required this.color, required this.grid});
  final List<double> values;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce((a, b) => a < b ? a : b) - 10;
    final hi = values.reduce((a, b) => a > b ? a : b) + 10;
    Offset at(int i) => Offset(
      size.width * i / (values.length - 1),
      size.height - size.height * (values[i] - lo) / (hi - lo),
    );
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()..color = grid,
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(at(i), 3.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.color != color;
}

class _Totals extends StatelessWidget {
  const _Totals({required this.accounts});
  final List<CreditAccount> accounts;

  @override
  Widget build(BuildContext context) {
    final t = reportTotals(accounts);
    final finance = context.finance;
    final use = t.cardUse;
    return StatStrip([
      Stat('${t.openAccounts}', 'Open'),
      Stat(MoneyFormat.money(t.loanBalance), 'Loans left'),
      Stat(
        MoneyFormat.money(t.overdue),
        'Overdue',
        color: t.overdue > 0 ? finance.expense : null,
      ),
      if (use != null)
        Stat(
          '${(use * 100).round()}%',
          'Card limit used',
          color: use > 0.3 ? finance.warning : null,
        ),
    ]);
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account});
  final CreditAccount account;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final finance = context.finance;
    final overdue = (a.overdue ?? 0) > 0;
    final card = a.kind == 'credit-card';
    final parts = [
      a.typeLabel ?? creditKindLabel(a.kind),
      if (a.last4 != null) '••${a.last4}',
      if (!a.open) 'closed${a.closed != null ? ' ${_day(a.closed!)}' : ''}',
      if (a.open && a.balance != null)
        '${MoneyFormat.money(a.balance!)} ${card ? 'used' : 'left'}',
      if (a.open && card && a.sanctioned != null)
        'limit ${MoneyFormat.money(a.sanctioned!)}',
      if (a.open && a.emi != null) 'EMI ${MoneyFormat.money(a.emi!)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListRow(
        leading: IconTile(
          icon: card
              ? Icons.credit_card_rounded
              : Icons.account_balance_outlined,
        ),
        title: a.lender,
        subtitle: overdue
            ? '${MoneyFormat.money(a.overdue!)} overdue · ${parts.join(' · ')}'
            : parts.join(' · '),
        subtitleColor: overdue ? finance.expense : null,
      ),
    );
  }
}

/// Ticks each loan to add; a loan the report gives no EMI for asks for one.
class _AddLoansSheet extends ConsumerStatefulWidget {
  const _AddLoansSheet({required this.accounts, required this.now});
  final List<CreditAccount> accounts;
  final DateTime Function() now;

  @override
  ConsumerState<_AddLoansSheet> createState() => _AddLoansSheetState();
}

class _AddLoansSheetState extends ConsumerState<_AddLoansSheet> {
  late final List<bool> _ticked = [
    for (final a in widget.accounts) a.emi != null && a.emi! > 0,
  ];
  late final List<TextEditingController> _emi = [
    for (final _ in widget.accounts) TextEditingController(),
  ];
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    for (final c in _emi) {
      c.dispose();
    }
    super.dispose();
  }

  String get _today => isoDay(widget.now());

  double? _typedEmi(int i) {
    final n = double.tryParse(_emi[i].text.replaceAll(',', '').trim());
    return n != null && n.isFinite && n > 0 ? n : null;
  }

  LoanPlan? _plan(int i) {
    final a = widget.accounts[i];
    final typed = a.emi != null && a.emi! > 0 ? null : _typedEmi(i);
    return loanPlan(a, _today, typed);
  }

  Future<void> _add() async {
    final plans = <LoanPlan>[];
    for (var i = 0; i < widget.accounts.length; i++) {
      if (!_ticked[i]) continue;
      final p = _plan(i);
      if (p == null) {
        setState(
          () => _problem =
              'Type the EMI for ${widget.accounts[i].lender}, or untick it.',
        );
        return;
      }
      plans.add(p);
    }
    if (plans.isEmpty) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final editor = ref.read(debtEditorProvider);
    var added = 0;
    try {
      for (final p in plans) {
        final first = p.firstDueDate.split('-').map(int.parse).toList();
        await editor.add(
          DebtDraft(
            lender: p.lender,
            category: p.category,
            total: p.totalAmount,
            months: p.duration.toInt(),
            firstDue: DateTime(first[0], first[1], first[2]),
            notes: p.notes,
            paidBefore: p.paidBefore,
          ),
        );
        added++;
      }
      if (mounted) Navigator.of(context).pop(added);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _problem = added > 0
            ? '$added added, then: ${_failText(e)}'
            : _failText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final count = _ticked.where((t) => t).length;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add loans to Debts',
                style: AppTypography.title.copyWith(color: palette.ink),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Each loan gets its EMIs and reminders. EMIs already due are '
                'marked paid. Without the loan length, the EMIs left are '
                'worked out from the balance.',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
              const SizedBox(height: AppSpacing.md),
              for (var i = 0; i < widget.accounts.length; i++)
                _loanRow(context, i),
              if (_problem != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _problem!,
                  style: AppTypography.body.copyWith(
                    color: context.finance.expense,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const ValueKey('credit-add-loans-save'),
                onPressed: _saving || count == 0 ? null : _add,
                child: Text(
                  _saving
                      ? 'Adding…'
                      : count == 1
                      ? 'Add 1 loan'
                      : 'Add $count loans',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loanRow(BuildContext context, int i) {
    final a = widget.accounts[i];
    final hasEmi = a.emi != null && a.emi! > 0;
    final plan = _ticked[i] ? _plan(i) : null;
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckboxListTile(
          key: ValueKey('credit-loan-$i'),
          contentPadding: EdgeInsets.zero,
          value: _ticked[i],
          onChanged: _saving
              ? null
              : (v) => setState(() => _ticked[i] = v ?? false),
          title: Text(a.lender),
          subtitle: Text(
            [
              a.typeLabel ?? creditKindLabel(a.kind),
              '${MoneyFormat.money(a.balance ?? 0)} left',
              if (hasEmi) 'EMI ${MoneyFormat.money(a.emi!)}',
            ].join(' · '),
          ),
        ),
        if (!hasEmi && _ticked[i])
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: TextField(
              key: ValueKey('credit-loan-emi-$i'),
              controller: _emi[i],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Monthly EMI',
                prefixText: '₹ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        if (plan != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              plan.basis == 'full'
                  ? '${plan.duration} EMIs from ${_day(plan.firstDueDate)}, '
                        '${plan.paidBefore} already paid'
                  : 'About ${plan.duration} EMIs left, next on '
                        '${_day(plan.firstDueDate)}',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          ),
      ],
    );
  }
}

final _panRe = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$');
final _mobileRe = RegExp(r'^[6-9][0-9]{9}$');

/// "Get my score": name, PAN, mobile and consent go to credit-bureau once and
/// are not kept on this phone. Pops the report read.
class _GetScoreSheet extends ConsumerStatefulWidget {
  const _GetScoreSheet();

  @override
  ConsumerState<_GetScoreSheet> createState() => _GetScoreSheetState();
}

class _GetScoreSheetState extends ConsumerState<_GetScoreSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _pan = TextEditingController();
  final _mobile = TextEditingController();
  String _kind = 'score';
  bool _consent = false;
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _pan.dispose();
    _mobile.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false) || !_consent) {
      if (!_consent) {
        setState(() => _problem = 'Tick the box to agree first.');
      }
      return;
    }
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final read = await ref
          .read(creditGatewayProvider)
          .pull(
            tenantId: tenantId,
            kind: _kind,
            pan: _pan.text.trim().toUpperCase(),
            mobile: _mobile.text.trim(),
            name: _name.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(read);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = _failText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final quota = ref.watch(creditQuotaProvider).value;
    String? left(int used, int cap) => cap < 0
        ? null
        : cap == 0
        ? 'Not on your plan'
        : '$used of $cap used this month';
    final quotaText = quota == null
        ? null
        : _kind == 'score'
        ? left(quota.scoreUsed, quota.scoreCap)
        : left(quota.reportUsed, quota.reportCap);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Get my score',
                  style: AppTypography.title.copyWith(color: palette.ink),
                ),
                const SizedBox(height: AppSpacing.md),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'score', label: Text('Monthly score')),
                    ButtonSegment(
                      value: 'report',
                      label: Text('Full CIBIL report'),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: _busy
                      ? null
                      : (s) => setState(() => _kind = s.first),
                ),
                if (quotaText != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    quotaText,
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const ValueKey('credit-name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Name as on your PAN',
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Add your name' : null,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  key: const ValueKey('credit-pan'),
                  controller: _pan,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  maxLength: 10,
                  decoration: const InputDecoration(labelText: 'PAN'),
                  validator: (v) =>
                      _panRe.hasMatch((v ?? '').trim().toUpperCase())
                      ? null
                      : 'A PAN looks like ABCDE1234F',
                ),
                TextFormField(
                  key: const ValueKey('credit-mobile'),
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    prefixText: '+91 ',
                  ),
                  validator: (v) => _mobileRe.hasMatch((v ?? '').trim())
                      ? null
                      : 'Enter your 10-digit mobile number',
                ),
                CheckboxListTile(
                  key: const ValueKey('credit-consent'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _consent,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _consent = v ?? false),
                  title: const Text(
                    'I agree that FinRoot may get my credit report from the '
                    'bureau for me.',
                  ),
                ),
                Text(
                  'Your PAN and mobile are sent once to get the report and '
                  'are not saved.',
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
                if (_problem != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _problem!,
                    style: AppTypography.body.copyWith(
                      color: context.finance.expense,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                FilledButton(
                  key: const ValueKey('credit-get-score-submit'),
                  onPressed: _busy ? null : _submit,
                  child: Text(_busy ? 'Getting it…' : 'Get it'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Cards screen's "Credit score" row: the saved score, or an invitation
/// to upload the report. Opens [CreditScreen].
class CreditScoreRow extends ConsumerWidget {
  const CreditScoreRow({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(creditReportProvider);
    final score = report?.score;
    final overdue = report == null
        ? 0.0
        : reportTotals(report.accounts).overdue;
    final subtitle = report == null
        ? 'Upload your free credit report to see your score and loans.'
        : [
            if (score != null) '$score · ${scoreBand(score).label}',
            kBureauNames[report.bureau] ?? 'Credit report',
            if (report.reportDate != null) _day(report.reportDate!),
            if (overdue > 0) '${MoneyFormat.money(overdue)} overdue',
          ].join(' · ');
    return ListRow(
      key: const ValueKey('cards-credit-score'),
      onTap: onOpen,
      leading: const IconTile(icon: Icons.speed_outlined),
      title: score == null ? 'Credit score' : 'Credit score $score',
      subtitle: subtitle,
      subtitleColor: overdue > 0 ? context.finance.expense : null,
      chevron: true,
    );
  }
}
