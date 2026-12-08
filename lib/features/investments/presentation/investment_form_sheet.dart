import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../import/domain/holdings_import.dart' show kHoldingBrokers;
import '../../price_alerts/domain/price_alert.dart' show formatPrice;
import '../../privacy/investment_privacy.dart';
import '../../retirement/presentation/retirement_import.dart';
import '../application/investment_editor_controller.dart';
import '../application/investments_providers.dart';
import '../data/live_price_gateway.dart';
import '../data/symbol_search_gateway.dart';
import '../domain/bond.dart';
import '../domain/holding_fields.dart';
import '../domain/investment.dart';
import '../domain/live_price.dart';
import '../domain/maturity_due.dart';
import '../domain/symbol_search.dart';
import 'bond_form.dart';

Future<void> openInvestmentForm(
  BuildContext context, {
  InvestmentRecord? editing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ClosesWhenPrivateLocks(
      child: _InvestmentFormSheet(editing: editing),
    ),
  );
}

class _InvestmentFormSheet extends ConsumerStatefulWidget {
  const _InvestmentFormSheet({this.editing});
  final InvestmentRecord? editing;

  @override
  ConsumerState<_InvestmentFormSheet> createState() =>
      _InvestmentFormSheetState();
}

class _InvestmentFormSheetState extends ConsumerState<_InvestmentFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _invested = TextEditingController();
  final _current = TextEditingController();
  final _ticker = TextEditingController();
  final _quantity = TextEditingController();

  /// FD tenure in years / RD duration in months (the web's `tenure` and
  /// `months` keys), and the day the deposit started (`start_date`): together
  /// they give the maturity date the reminders use.
  final _tenure = TextEditingController();
  final _months = TextEditingController();
  DateTime? _startDate;
  late final BondFormState _bond;

  /// Whether the user typed a current value themselves. Until then it
  /// mirrors the amount invested (bonds: invested + accrued interest).
  bool _currentTouched = false;

  /// Whether the user typed the amount invested. Until then a bond with a
  /// price fills it with the cost to client.
  bool _investedTouched = false;
  late String _asset;
  Timer? _searchTimer;
  int _searchId = 0;
  List<SymbolHit> _hits = const [];
  bool _searching = false;
  String? _goal;

  /// The demat account (broker) it is filed under; null until one is known
  /// or picked.
  String? _broker;
  bool _busy = false;
  Failure? _error;

  /// Provident fund keys set by the Kind picker or an import (R7): pf_kind,
  /// employee, employer, balance, uan, pran… Saved over the record's fields.
  final Map<String, String> _pf = {};

  String get _pfKind =>
      _pf['pf_kind'] ?? _fieldText(widget.editing?.fields['pf_kind']);

  /// Fills the form from a passbook or statement: the name, what was paid
  /// in (employee + employer, as the web's "Contributions Total") and the
  /// balance as the current value.
  void _fillPf(Map<String, String> f) {
    setState(() {
      _pf.addAll(f);
      final name = f['name'];
      if (name != null && name.isNotEmpty) _name.text = name;
      if (f.containsKey('employee') || f.containsKey('employer')) {
        final paid =
            (double.tryParse(f['employee'] ?? '') ?? 0) +
            (double.tryParse(f['employer'] ?? '') ?? 0);
        _investedTouched = true;
        _invested.text = _fieldText(double.parse(paid.toStringAsFixed(2)));
      }
      final balance = f['balance'];
      if (balance != null && balance.isNotEmpty) {
        _currentTouched = true;
        _current.text = balance;
      }
    });
  }

  bool get _isEditing => widget.editing != null;

  double get _qty => double.tryParse(_quantity.text.trim()) ?? 0;

  /// Priceable asset with a ticker and a quantity: the current value comes
  /// from the live price, not from the user.
  bool get _autoValue =>
      isPriceableAsset(_asset) && _ticker.text.trim().isNotEmpty && _qty > 0;

  /// A throwaway record for the typed ticker/quantity, so the same symbol
  /// resolution as the holding rows is used.
  InvestmentRecord _probe() => InvestmentRecord(
    id: '',
    asset: _asset,
    currency: 'INR',
    fields: {
      'ticker': _ticker.text.trim(),
      if (_asset == 'mutual_funds')
        'units': _quantity.text.trim()
      else
        'quantity': _quantity.text.trim(),
    },
    derived: const {},
  );

  LiveHolding? _liveNow() {
    final prices = <String, double>{
      ...(ref.read(holdingPricesProvider).value ?? const {}),
      ..._fetched,
    };
    return liveFor(_probe(), prices);
  }

  /// Prices fetched for the typed ticker (it may not be a saved holding yet).
  Map<String, double> _fetched = const {};
  Timer? _priceTimer;
  int _priceId = 0;

  Future<Map<String, double>> _lookup() async {
    final want = resolveLiveSymbol(_probe());
    if (want == null) return const {};
    try {
      return await ref.read(livePriceGatewayProvider).fetch([want]);
    } catch (_) {
      return const {};
    }
  }

  void _schedulePrice() {
    _priceTimer?.cancel();
    if (!_autoValue) return;
    final id = ++_priceId;
    _priceTimer = Timer(const Duration(milliseconds: 500), () async {
      final got = await _lookup();
      if (!mounted || id != _priceId || got.isEmpty) return;
      setState(() => _fetched = got);
    });
  }

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _asset = e?.asset ?? 'stocks';
    if (e != null) {
      _name.text = e.name;
      _invested.text = e.invested.amount.toString();
      _current.text = e.current.amount.toString();
      _goal = e.goal;
      _broker = e.broker;
      _ticker.text = tickerTextOf(e);
      _quantity.text = quantityTextOf(e);
      _startDate = depositStartDate(e);
      _tenure.text = _fieldText(e.fields[fdTenureKey]);
      _months.text = _fieldText(e.fields[rdMonthsKey]);
      _currentTouched = true;
      _investedTouched = true;
    }
    _bond = BondFormState(initial: e?.bond)..addListener(_onBondChanged);
    _invested.addListener(_syncCurrent);
  }

  void _onBondChanged() {
    _syncInvested();
    _syncCurrent();
  }

  /// Fills Amount invested with the cost to client while untouched.
  void _syncInvested() {
    if (!_isBond || _investedTouched) return;
    final cost = _bondFigures().costToClient;
    if (cost == null) return;
    final next = cost.toStringAsFixed(2);
    if (_invested.text != next) _invested.text = next;
  }

  void _useCostToClient() {
    setState(() => _investedTouched = false);
    _syncInvested();
  }

  bool get _isBond => _asset == 'bonds';

  DateTime get _today => DateTime.now();

  BondTerms _bondTerms() => _bond.terms();

  double get _investedValue => double.tryParse(_invested.text.trim()) ?? 0;

  BondFigures _bondFigures() =>
      BondFigures.of(_bondTerms(), invested: _investedValue, asOf: _today);

  /// What the Current value box shows while the user hasn't typed one.
  String _suggestedCurrent() {
    if (_invested.text.trim().isEmpty) return '';
    if (!_isBond) return _invested.text.trim();
    return _bondFigures().estimatedValue.toStringAsFixed(2);
  }

  void _syncCurrent() {
    if (_currentTouched) return;
    final next = _suggestedCurrent();
    if (_current.text != next) _current.text = next;
    if (mounted) setState(() {});
  }

  void _useCalculated() {
    _currentTouched = false;
    _syncCurrent();
  }

  void _onTickerChanged(String v) {
    _searchTimer?.cancel();
    _schedulePrice();
    setState(() {});
    final id = ++_searchId;
    if (v.trim().length < minSymbolQuery) {
      setState(() {
        _hits = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _searchTimer = Timer(const Duration(milliseconds: 300), () async {
      final found = await ref
          .read(symbolSearchGatewayProvider)
          .search(asset: _asset, query: v);
      if (!mounted || id != _searchId) return;
      setState(() {
        _hits = found;
        _searching = false;
      });
    });
  }

  void _pick(SymbolHit hit) {
    _clearSearch();
    _ticker.text = hit.ticker;
    if (_name.text.trim().isEmpty) _name.text = hit.name;
    _schedulePrice();
    setState(() {});
  }

  void _clearSearch() {
    _searchId++;
    _searchTimer?.cancel();
    _hits = const [];
    _searching = false;
  }

  @override
  void dispose() {
    _name.dispose();
    _invested.dispose();
    _current.dispose();
    _ticker.dispose();
    _quantity.dispose();
    _tenure.dispose();
    _months.dispose();
    _bond.dispose();
    _searchTimer?.cancel();
    _priceTimer?.cancel();
    super.dispose();
  }

  /// Best-effort fresh live value for the typed ticker (null when the price
  /// is not known yet); never throws.
  Future<double?> _fetchLiveValue() async {
    final known = _liveNow()?.value;
    if (known != null) return known;
    return liveFor(_probe(), await _lookup())?.value;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final Money current;
    if (_autoValue) {
      final live = (await _fetchLiveValue()) ?? _liveNow()?.value;
      current = live != null
          ? Money(Decimal.parse(live.toStringAsFixed(2)))
          : (_isEditing
                ? widget.editing!.current
                : Money.tryParse(_invested.text)!);
    } else {
      current = Money.tryParse(_current.text)!;
    }
    final draft = InvestmentDraft(
      asset: _asset,
      name: _name.text,
      invested: Money.tryParse(_invested.text)!,
      current: current,
      goal: _goal,
      ticker: isPriceableAsset(_asset) ? _ticker.text : '',
      quantity: isPriceableAsset(_asset) ? _quantity.text : '',
      baseFields: {
        ..._depositFields(widget.editing?.fields ?? const {}),
        if (_asset == 'pf') ..._pf,
      },
      bond: _isBond ? _bondTerms() : null,
      broker: _broker,
    );

    setState(() => _busy = true);
    try {
      final c = ref.read(investmentEditorControllerProvider);
      if (_isEditing) {
        await c.update(widget.editing!.id, draft);
      } else {
        await c.create(draft);
      }
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(_isEditing ? 'Holding updated' : 'Holding added'),
        ),
      );
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f;
      });
    }
  }

  bool get _isDeposit => _asset == 'fd' || _asset == 'rd';

  static String _fieldText(Object? v) {
    if (v == null) return '';
    if (v is num) {
      return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
    }
    return '$v'.trim();
  }

  /// [base] with the deposit keys set from the form (FD / RD only); a
  /// cleared box removes its key.
  Map<String, dynamic> _depositFields(Map<String, dynamic> base) {
    if (!_isDeposit) return base;
    final out = {...base};
    void put(String key, String value) {
      final t = value.trim();
      if (t.isEmpty) {
        out.remove(key);
      } else {
        out[key] = t;
      }
    }

    put(fdStartDateKey, _startDate == null ? '' : isoDate(_startDate!));
    if (_asset == 'fd') put(fdTenureKey, _tenure.text);
    if (_asset == 'rd') put(rdMonthsKey, _months.text);
    return out;
  }

  static String? _positive(String? v, String what) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final n = double.tryParse(t);
    if (n == null || !n.isFinite || n <= 0) return 'Enter $what above 0';
    return null;
  }

  List<Widget> _depositFieldsUi(BuildContext context) {
    final fd = _asset == 'fd';
    return [
      DatePickField(
        key: const ValueKey('deposit-start-date'),
        label: 'Start date (optional)',
        value: _startDate,
        firstDate: DateTime(1970),
        lastDate: DateTime(_today.year + 1, 12, 31),
        helper: 'With a start date we remind you 30 and 7 days before it '
            'matures, and on the day.',
        enabled: !_busy,
        onChanged: (d) => setState(() => _startDate = d),
      ),
      if (_startDate != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy ? null : () => setState(() => _startDate = null),
            child: const Text('Clear start date'),
          ),
        ),
      if (fd)
        LabeledField(
          label: 'Tenure in years (optional)',
          child: TextFormField(
            key: const ValueKey('deposit-tenure'),
            controller: _tenure,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              hintText: '$kDefaultFdTenureYears',
              prefixIcon: Icon(Icons.hourglass_bottom_outlined),
            ),
            validator: (v) => _positive(v, 'a tenure'),
          ),
        )
      else
        LabeledField(
          label: 'Duration in months (optional)',
          child: TextFormField(
            key: const ValueKey('deposit-months'),
            controller: _months,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              hintText: '$kDefaultRdMonths',
              prefixIcon: Icon(Icons.hourglass_bottom_outlined),
            ),
            validator: (v) => _positive(v, 'a duration'),
          ),
        ),
    ];
  }

  List<Widget> _liveFields(BuildContext context) {
    final palette = context.palette;
    final fund = _asset == 'mutual_funds';
    final crypto = _asset == 'crypto';
    final helper = fund
        ? 'Type a fund name to search, or enter the scheme code.'
        : crypto
        ? 'Type a coin to search, or enter its code, e.g. BTC.'
        : 'Type a company to search, or enter e.g. NSE:RELIANCE or ITC.NS.';
    return [
      LabeledField(
        label: fund
            ? 'Scheme code (optional)'
            : crypto
            ? 'Coin (optional)'
            : 'Ticker (optional)',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _ticker,
              textCapitalization: fund
                  ? TextCapitalization.none
                  : TextCapitalization.characters,
              autocorrect: false,
              onChanged: _onTickerChanged,
              decoration: InputDecoration(
                hintText: fund ? '119551' : (crypto ? 'BTC' : 'NSE:RELIANCE'),
                prefixIcon: const Icon(Icons.search_outlined),
                helperText: helper,
                helperMaxLines: 2,
              ),
              validator: (v) => InvestmentValidators.ticker(v, asset: _asset),
            ),
            if (_searching && _hits.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Searching...',
                  style: AppTypography.label.copyWith(color: palette.muted),
                ),
              ),
            for (final hit in _hits)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pick(hit),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hit.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        hit.exchange.isEmpty
                            ? hit.ticker
                            : '${hit.ticker} · ${hit.exchange}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      LabeledField(
        label: fund ? 'Units (optional)' : 'Quantity (optional)',
        child: TextFormField(
          controller: _quantity,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            hintText: '0',
            prefixIcon: Icon(Icons.numbers_outlined),
            helperText:
                'With a ticker and quantity, the current value follows the '
                'live price automatically.',
            helperMaxLines: 3,
          ),
          onChanged: (_) {
            _schedulePrice();
            setState(() {});
          },
          validator: InvestmentValidators.quantity,
        ),
      ),
    ];
  }

  Widget _autoValueRow(BuildContext context) {
    final palette = context.palette;
    ref.watch(holdingPricesProvider);
    final value = _liveNow()?.value;
    final symbol = resolveLiveSymbol(_probe())?.symbol ?? '';
    return LabeledField(
      label: 'Current value',
      child: Container(
        key: const ValueKey('auto-current-value'),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.line),
        ),
        child: Row(
          children: [
            Icon(Icons.sync_rounded, size: 18, color: palette.muted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value != null
                        ? formatPrice(symbol, value)
                        : 'Calculated once the live price loads',
                    style: AppTypography.bodyStrong.copyWith(
                      color: palette.ink,
                    ),
                  ),
                  Text(
                    'Updates automatically from the live price',
                    style: AppTypography.label.copyWith(color: palette.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      formKey: _formKey,
      title: _isEditing ? 'Edit holding' : 'Add holding',
      subtitle: _isBond
          ? 'Enter the terms from your deal sheet. Cost, yield, payouts '
                'and maturity are worked out for you.'
          : 'Invested and current value. For stocks, crypto and funds add a '
                'ticker and quantity to see the live price. The web app has '
                'the detailed per-asset calculators.',
      primaryLabel: _isEditing ? 'Save changes' : 'Add holding',
      onPrimary: _submit,
      busy: _busy,
      pinActions: true,
      error: _error?.message,
      children: [
        LabeledField(
          label: 'Asset type',
          child: DropdownButtonFormField<String>(
            initialValue: _asset,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: [
              for (final a in kAssetTypes)
                DropdownMenuItem(
                  value: a,
                  child: Row(
                    children: [
                      Icon(assetIcon(a), size: 18),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          assetLabel(a),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            onChanged: (v) {
              setState(() {
                _asset = v ?? _asset;
                _clearSearch();
              });
              _syncInvested();
              _syncCurrent();
            },
          ),
        ),
        if (_asset == 'pf')
          RetirementImportSection(
            kind: _pfKind,
            onFill: _fillPf,
            enabled: !_busy,
          ),
        LabeledField(
          label: 'Name',
          child: TextFormField(
            controller: _name,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: _isBond
                  ? 'e.g. NHAI 7.35% 2031'
                  : 'ITC, Nifty 50 fund…',
              prefixIcon: const Icon(Icons.label_outline),
            ),
            validator: InvestmentValidators.name,
          ),
        ),
        if (isPriceableAsset(_asset)) ..._liveFields(context),
        if (_isDeposit) ..._depositFieldsUi(context),
        if (_isBond) ...[
          ...bondPurchaseFields(context, _bond, today: _today),
          BondPurchaseCard(
            figures: _bondFigures(),
            onUse: _investedTouched ? _useCostToClient : null,
          ),
        ],
        LabeledField(
          label: 'Amount invested',
          child: TextFormField(
            key: const ValueKey('amount-invested'),
            controller: _invested,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => _investedTouched = true),
            decoration: InputDecoration(
              hintText: '0',
              prefixIcon: const Icon(Icons.south_west_rounded),
              helperText:
                  _isBond &&
                      !_investedTouched &&
                      _bondFigures().costToClient != null
                  ? 'Cost to client, from the purchase above'
                  : null,
            ),
            validator: (v) {
              final e = InvestmentValidators.amount(
                v,
                label: 'the amount invested',
              );
              if (e != null) return e;
              if (_isBond && _investedValue <= 0) {
                return 'Enter an amount above 0';
              }
              return null;
            },
          ),
        ),
        if (_isBond) ...[
          ...bondInterestFields(context, _bond, today: _today),
          ...bondDetailFields(_bond),
        ],
        if (_autoValue)
          _autoValueRow(context)
        else
          LabeledField(
            label: 'Current value',
            child: TextFormField(
              key: const ValueKey('current-value'),
              controller: _current,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _currentTouched = true),
              decoration: InputDecoration(
                hintText: 'Same as amount invested',
                prefixIcon: const Icon(Icons.trending_up_rounded),
                helperText: _isBond
                    ? (_currentTouched
                          ? 'Entered by you'
                          : 'What you paid (at the purchase price) + interest '
                                'accrued since the last payout. Type to '
                                'override.')
                    : null,
                helperMaxLines: 2,
                suffixIcon: _isBond && _currentTouched
                    ? IconButton(
                        tooltip: 'Use the calculated value',
                        icon: const Icon(Icons.calculate_outlined),
                        onPressed: _useCalculated,
                      )
                    : null,
              ),
              validator: (v) =>
                  InvestmentValidators.amount(v, label: 'the current value'),
            ),
          ),
        if (_isBond) BondSummaryCard(figures: _bondFigures()),
        LabeledField(
          label: 'Demat account or broker (optional)',
          child: DropdownButtonFormField<String>(
            key: const ValueKey('holding-broker'),
            initialValue: _broker,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.account_balance_outlined),
            ),
            items: [
              for (final b in {...kHoldingBrokers, ?_broker})
                DropdownMenuItem(value: b, child: Text(b)),
            ],
            onChanged: (v) => setState(() => _broker = v),
          ),
        ),
        LabeledField(
          label: 'Goal link (optional)',
          child: DropdownButtonFormField<String>(
            initialValue: _goal,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.flag_outlined),
            ),
            items: [
              const DropdownMenuItem<String>(child: Text('Not set')),
              for (final g in kInvestmentGoals)
                DropdownMenuItem(value: g, child: Text(g)),
            ],
            onChanged: (v) => setState(() => _goal = v),
          ),
        ),
      ],
    );
  }
}
