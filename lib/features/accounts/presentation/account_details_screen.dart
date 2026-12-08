import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/providers/providers.dart';
import '../../../design/design.dart';
import '../../statements/presentation/statement_sheet.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/account_settings.dart';
import '../application/accounts_providers.dart';
import '../domain/account.dart';
import '../domain/bank_details.dart';
import 'account_closed_section.dart';
import 'wealth_kit.dart';

/// The web-only columns of an account the bank-details text uses: holder,
/// bank (or the custom bank name) and branch. The phone cache doesn't keep
/// them, so they are read online, best effort; empty offline.
typedef AccountBankMeta = ({String holder, String bank, String branch});

const AccountBankMeta _noMeta = (holder: '', bank: '', branch: '');

final accountBankMetaProvider = FutureProvider.autoDispose
    .family<AccountBankMeta, String>((ref, id) async {
      final tenantId = ref.watch(currentTenantIdProvider);
      if (tenantId == null || !ref.watch(isOnlineProvider)) return _noMeta;
      try {
        final row = await ref
            .watch(supabaseClientProvider)
            .from('accounts')
            .select('holder, bank, bank_custom, branch')
            .eq('id', id)
            .eq('tenant_id', tenantId)
            .maybeSingle();
        String s(String k) => (row?[k] as String?)?.trim() ?? '';
        final bank = s('bank') == 'Other' && s('bank_custom').isNotEmpty
            ? s('bank_custom')
            : s('bank');
        return (holder: s('holder'), bank: bank, branch: s('branch'));
      } on Object {
        return _noMeta;
      }
    }, name: 'accountBankMeta');

/// Hands text to the system share sheet. A provider so tests can record it.
typedef TextSharer = Future<void> Function(String text, String subject);

final textSharerProvider = Provider<TextSharer>(
  (ref) => (text, subject) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  },
  name: 'textSharer',
);

/// Opens one account: its balance and its bank details.
Future<void> openAccountDetails(BuildContext context, AccountEntity account) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AccountDetailsScreen(accountId: account.id),
      ),
    );

/// One account (R1 spec §4): the balance, any "Warn me below" amount, and a
/// "Bank details" section — account number, IFSC, SWIFT and UPI — with Copy
/// and Share. Editors can change the details.
class AccountDetailsScreen extends ConsumerWidget {
  const AccountDetailsScreen({super.key, required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountByIdProvider(accountId));
    if (account == null) {
      return const AppPage(
        title: 'Account',
        body: EmptyView(
          icon: Icons.account_balance_outlined,
          title: 'Account not found',
          message: 'It may have been deleted.',
        ),
      );
    }
    final balance =
        ref.watch(accountBalancesProvider)[account.id] ??
        account.openingBalance ??
        Money.zero();
    final warn = ref.watch(lowBalanceAlertsProvider)[account.id];
    final palette = context.palette;
    final low = warn != null && balance.amount.toDouble() < warn;

    return AppPage(
      title: account.name,
      subtitle: account.typeLabel,
      padBody: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          MetricCard(
            eyebrow: 'Balance',
            figure: balance.format(),
            status: warn == null
                ? null
                : (low
                      ? 'Below ${MoneyFormat.compact(warn)}'
                      : 'Warn me below ${MoneyFormat.compact(warn)}'),
            statusColor: low ? context.finance.expense : palette.muted,
          ),
          const SizedBox(height: AppSpacing.md),
          // R7: a statement of this account's payments, as a PDF or a link.
          OutlinedButton.icon(
            key: const ValueKey('account-statement'),
            onPressed: () => openStatementSheet(context, account),
            icon: const Icon(Icons.receipt_long_outlined, size: 18),
            label: const Text('Statement'),
          ),
          const SectionTitle('Bank details'),
          BankDetailsSection(account: account),
          const SectionTitle('Closed'),
          AccountClosedSection(
            account: account,
            balance: balance.amount.toDouble(),
          ),
        ],
      ),
    );
  }
}

/// The "Bank details" card: the text block, Copy and Share, and Edit for
/// those who can write.
class BankDetailsSection extends ConsumerWidget {
  const BankDetailsSection({super.key, required this.account});

  final AccountEntity account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final details =
        ref.watch(accountDetailsProvider)[account.id] ?? const BankDetails();
    final meta =
        ref.watch(accountBankMetaProvider(account.id)).value ?? _noMeta;
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    final text = bankDetailsText(
      accountName: account.name,
      holder: meta.holder,
      bank: meta.bank,
      branch: meta.branch,
      details: details,
    );

    return AppCard(
      key: const ValueKey('bank-details'),
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (details.isEmpty)
            Text(
              'No bank details yet. Add the account number, IFSC, SWIFT or '
              'UPI ID to copy or share them in one tap.',
              style: AppTypography.body.copyWith(color: palette.muted),
            )
          else
            SelectableText(
              text,
              key: const ValueKey('bank-details-text'),
              style: AppTypography.body.copyWith(
                color: palette.ink,
                height: 1.5,
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              if (!details.isEmpty) ...[
                OutlinedButton.icon(
                  key: const ValueKey('bank-details-copy'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(content: Text('Bank details copied')),
                      );
                  },
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: const Text('Copy'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('bank-details-share'),
                  onPressed: () => ref.read(textSharerProvider)(
                    text,
                    '${account.name} bank details',
                  ),
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share'),
                ),
              ],
              if (canWrite)
                FilledButton.tonalIcon(
                  key: const ValueKey('bank-details-edit'),
                  onPressed: () => _edit(context, account, details),
                  icon: Icon(
                    details.isEmpty ? Icons.add_rounded : Icons.edit_outlined,
                    size: 18,
                  ),
                  label: Text(details.isEmpty ? 'Add details' : 'Edit'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    AccountEntity account,
    BankDetails details,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _BankDetailsSheet(account: account, initial: details),
  );
}

class _BankDetailsSheet extends ConsumerStatefulWidget {
  const _BankDetailsSheet({required this.account, required this.initial});

  final AccountEntity account;
  final BankDetails initial;

  @override
  ConsumerState<_BankDetailsSheet> createState() => _BankDetailsSheetState();
}

class _BankDetailsSheetState extends ConsumerState<_BankDetailsSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _number = TextEditingController(
    text: widget.initial.accountNumber,
  );
  late final _ifsc = TextEditingController(text: widget.initial.ifsc);
  late final _swift = TextEditingController(text: widget.initial.swift);
  late final _upi = TextEditingController(text: widget.initial.upi);
  bool _busy = false;
  Failure? _error;

  @override
  void dispose() {
    _number.dispose();
    _ifsc.dispose();
    _swift.dispose();
    _upi.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final next = BankDetails.of(
      accountNumber: _number.text,
      ifsc: _ifsc.text,
      swift: _swift.text,
      upi: _upi.text,
    );
    setState(() => _busy = true);
    try {
      await ref
          .read(accountSettingsWriterProvider)
          .setBankDetails(widget.account.id, next);
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Bank details saved')),
      );
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      formKey: _formKey,
      title: 'Bank details',
      subtitle: widget.account.name,
      primaryLabel: 'Save',
      onPrimary: _save,
      busy: _busy,
      error: _error?.message,
      children: [
        LabeledField(
          label: 'Account number (optional)',
          child: TextFormField(
            key: const ValueKey('bank-account-number'),
            controller: _number,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.numbers_outlined),
            ),
          ),
        ),
        LabeledField(
          label: 'IFSC (optional)',
          child: TextFormField(
            key: const ValueKey('bank-ifsc'),
            controller: _ifsc,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: 'HDFC0001234',
              prefixIcon: Icon(Icons.account_balance_outlined),
            ),
            validator: BankDetailsValidators.ifsc,
          ),
        ),
        LabeledField(
          label: 'SWIFT (optional)',
          child: TextFormField(
            key: const ValueKey('bank-swift'),
            controller: _swift,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: 'HDFCINBB',
              prefixIcon: Icon(Icons.public_outlined),
            ),
            validator: BankDetailsValidators.swift,
          ),
        ),
        LabeledField(
          label: 'UPI ID (optional)',
          child: TextFormField(
            key: const ValueKey('bank-upi'),
            controller: _upi,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: 'name@bank',
              prefixIcon: Icon(Icons.alternate_email_outlined),
            ),
          ),
        ),
      ],
    );
  }
}
