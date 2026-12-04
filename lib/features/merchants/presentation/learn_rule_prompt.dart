import 'package:flutter/material.dart';

import '../../../core/error/failure.dart';
import '../../../domain/constants.dart';
import '../application/merchant_providers.dart';
import '../domain/merchant_engine.dart';
import '../domain/phone_categories.dart';

/// "Always put Swiggy in Food & Dining › Outside Food?" (§5): what to ask
/// after a save whose category differs from the suggestion (or had none).
class LearnOffer {
  const LearnOffer({
    required this.payee,
    required this.type,
    required this.category,
    required this.subcategory,
    this.vpa,
  });

  /// The cleaned payee the rule matches.
  final String payee;
  final String? vpa;
  final TxnType type;

  /// Stored form ("Travel & Transport", not the phone's "Transport").
  final String category;
  final String? subcategory;

  String get label => categoryLabel(category, subcategory);
}

/// The question to ask after saving [description] under [phoneCategory] /
/// [sub], or null: nothing to learn (a transfer, no payee, the suggestion was
/// kept) or the person can't change rules (a viewer).
///
/// With a suggestion, it asks when the choice differs from it. With none, it
/// asks only for a payee already filed the same way in [history] (the choice
/// is among its top categories), so a one-off note ("Lunch with team") never
/// brings the question up. As the web's `useMerchantAssist`.
LearnOffer? learnOfferFor({
  required String description,
  required TxnType type,
  required String phoneCategory,
  required String? sub,
  required Suggestion? suggestion,
  required bool canWrite,
  required List<HistoryTxn> history,
  String? vpa,
}) {
  if (!canWrite || type == TxnType.transfer) return null;
  final cleaned = cleanPayee(description);
  final payee = cleaned.payee.trim();
  final category = storedCategoryFor(type, phoneCategory);
  final subcategory = type == TxnType.expense && sub != null && sub.isNotEmpty
      ? sub
      : null;
  if (payee.isEmpty) return null;
  final offer = suggestion != null
      ? shouldOfferRule(
          payee,
          suggestion,
          category: category,
          subcategory: subcategory,
        )
      : topCategoriesFor(payee, [
          for (final h in history)
            if (h.type == type) h,
        ]).any((p) => p.category == category && p.subcategory == subcategory);
  if (!offer) return null;
  final theVpa = (vpa ?? cleaned.vpa)?.trim().toLowerCase();
  return LearnOffer(
    payee: payee,
    vpa: theVpa == null || theVpa.isEmpty ? null : theVpa,
    type: type,
    category: category,
    subcategory: subcategory,
  );
}

/// Shows the question as a SnackBar with **Always** and **Just this once**.
/// [lead] goes before it ("Expense saved."); [action] keeps a SnackBar action
/// the save would have shown anyway. A rule that can't be saved says so; the
/// transaction is already saved either way.
void showLearnSnackBar(
  ScaffoldMessengerState messenger,
  MerchantRulesWriter writer,
  LearnOffer offer, {
  String? lead,
  SnackBarAction? action,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const Key('learn-rule-snackbar'),
        duration: const Duration(seconds: 10),
        action: action,
        content: Builder(
          builder: (context) {
            final buttonColor =
                Theme.of(context).snackBarTheme.actionTextColor ??
                Theme.of(context).colorScheme.inversePrimary;
            final style = TextButton.styleFrom(foregroundColor: buttonColor);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      if (lead != null) TextSpan(text: '$lead '),
                      const TextSpan(text: 'Always put '),
                      TextSpan(
                        text: offer.payee,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const TextSpan(text: ' in '),
                      TextSpan(
                        text: offer.label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const TextSpan(text: '?'),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      key: const Key('learn-rule-always'),
                      style: style,
                      onPressed: () async {
                        messenger.hideCurrentSnackBar();
                        try {
                          await writer.learn(
                            payee: offer.payee,
                            vpa: offer.vpa,
                            type: offer.type,
                            category: offer.category,
                            subcategory: offer.subcategory,
                          );
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                '${offer.payee} will go in ${offer.label}.',
                              ),
                            ),
                          );
                        } on Object catch (e) {
                          final why = e is Failure ? ' ${e.message}' : '';
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Saved, but the rule wasn\'t saved.$why',
                              ),
                            ),
                          );
                        }
                      },
                      child: const Text('Always'),
                    ),
                    TextButton(
                      key: const Key('learn-rule-once'),
                      style: style,
                      onPressed: messenger.hideCurrentSnackBar,
                      child: const Text('Just this once'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
}
