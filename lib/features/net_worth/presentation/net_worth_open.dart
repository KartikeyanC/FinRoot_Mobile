import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../accounts/application/accounts_providers.dart';
import '../../accounts/presentation/account_details_screen.dart';
import '../../investments/application/investments_providers.dart';
import '../../investments/presentation/holding_row.dart'
    show openHoldingDetails;
import '../domain/net_worth.dart';
import '../domain/net_worth_synced.dart';
import 'entry_form_sheet.dart';

/// R6 (Fold parity #44): tapping a net-worth row opens the item itself — an
/// account's details, a holding's sheet, the loan on Debts (scrolled to and
/// ringed) — the way their own screens open them. A row entered by hand opens
/// its edit sheet with its value over time ([canWrite] false: read-only).
/// When the item can't be found any more, the list it came from opens.
void openNetWorthRow(
  BuildContext context,
  WidgetRef ref,
  NetWorthEntry entry, {
  required bool canWrite,
}) {
  final source = entry.source;
  if (source == null) {
    unawaited(
      openNetWorthEntryForm(context, editing: entry, readOnly: !canWrite),
    );
    return;
  }
  final id = entry.sourceId;
  if (id != null) {
    switch (source) {
      case NetWorthSource.account:
        final account = ref.read(accountByIdProvider(id));
        if (account != null) {
          unawaited(openAccountDetails(context, account));
          return;
        }
      case NetWorthSource.investment:
        final records = ref.read(investmentsProvider).value ?? const [];
        final item = holdingItemFor(records, id);
        if (item != null) {
          unawaited(openHoldingDetails(context, ref, item, canWrite: canWrite));
          return;
        }
      case NetWorthSource.debt:
        unawaited(context.push(debtFocusRoute(id)));
        return;
    }
  }
  unawaited(context.push(source.route));
}
