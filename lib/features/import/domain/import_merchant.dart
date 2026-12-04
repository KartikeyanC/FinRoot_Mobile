import '../../../domain/constants.dart';
import '../../merchants/domain/merchant_engine.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import 'import_rows.dart';

/// Statement import with the merchant engine (R2): a category for rows the
/// file gave none, the payee's name in place of the bank's narration, and an
/// "Only import from" date (#11). The web twin is
/// `src/components/import/importMerchant.ts`; the rows saved are the same on
/// both apps (categories in their stored, web form), so the shared
/// `import_hash` still de-duplicates a file imported on each.
///
/// Not wired into the import screen yet: `import_screen.dart` is being
/// changed in another session.

/// A statement row with what the merchant engine made of it.
class MerchantImportRow {
  const MerchantImportRow({required this.row, this.subcategory, this.raw});

  /// The row, its description now the payee (when one was found) and its
  /// category filled in (when the file gave none).
  final ImportRow row;
  final String? subcategory;

  /// The description as it was in the file.
  final String? raw;
}

bool _unfiled(ImportRow r) =>
    r.category == 'Uncategorized' ||
    r.category == 'Other' ||
    r.category.isEmpty;

/// Fills in what a bank statement leaves out: a category for rows the file
/// gave none (the workspace's rules first, then the built-in merchants and
/// salary/interest/charges), and the payee's name in place of the narration.
/// A category the file did give is kept.
List<MerchantImportRow> enrichImportRows(
  List<ImportRow> rows, {
  List<MerchantRule> rules = const [],
  List<HistoryTxn> history = const [],
}) => [
  for (final r in rows)
    () {
      final raw = r.description;
      final type = r.isIncome ? TxnType.income : TxnType.expense;
      final s = raw.isEmpty
          ? null
          : suggest(
              description: raw,
              type: type,
              amount: r.amount.toDouble(),
              date: isoDay(r.date),
              rules: rules,
              history: history,
            );
      final payee = s?.payee ?? (raw.isEmpty ? '' : cleanPayee(raw).payee);
      final description = payee.isEmpty ? raw : payee;
      if (!_unfiled(r) || s == null) {
        return MerchantImportRow(
          row: _with(r, description: description),
          raw: raw,
        );
      }
      return MerchantImportRow(
        row: _with(r, description: description, category: s.category),
        subcategory: type == TxnType.expense ? s.subcategory : null,
        raw: raw,
      );
    }(),
];

ImportRow _with(ImportRow r, {required String description, String? category}) =>
    ImportRow(
      date: r.date,
      type: r.type,
      amount: r.amount,
      category: category ?? r.category,
      description: description,
      currency: r.currency,
    );

/// What gets saved: rows on or after [from] ("yyyy-mm-dd"; null for all),
/// the payee or the file's own text ([cleanNames]), and an expense's
/// subcategory in the usual `Sub · note` form. [skipped] counts the rows
/// before [from] ("12 rows before 1 Oct skipped").
({List<ImportRow> rows, int skipped}) importRowsToSave(
  List<MerchantImportRow> rows, {
  String? from,
  bool cleanNames = true,
}) {
  final picked = importFrom(rows, from, (r) => isoDay(r.row.date));
  return (
    rows: [
      for (final m in picked.kept)
        () {
          final note = cleanNames
              ? m.row.description
              : (m.raw ?? m.row.description);
          return ImportRow(
            date: m.row.date,
            type: m.row.type,
            amount: m.row.amount,
            category: m.row.category,
            description: m.row.isIncome
                ? note.trim()
                : composeDescription(m.subcategory, note),
            currency: m.row.currency,
          );
        }(),
    ],
    skipped: picked.skipped,
  );
}
