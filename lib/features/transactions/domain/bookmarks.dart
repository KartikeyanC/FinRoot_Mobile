/// Bookmarked transactions (R4 of the Fold-parity plan, #23): workspace
/// setting [bookmarksSettingKey], a list of transaction ids, newest first
/// (no migration). The web reads and writes the same key
/// (`src/lib/bookmarks.ts`).
library;

const bookmarksSettingKey = 'bookmarked_transactions';

/// Plenty for one workspace; the oldest bookmark goes first past it.
const maxBookmarks = 2000;

List<String> parseBookmarks(Object? raw) {
  if (raw is! List) return const [];
  final seen = <String>{};
  final out = <String>[];
  for (final v in raw) {
    if (v is! String || v.isEmpty || !seen.add(v)) continue;
    out.add(v);
  }
  return out.length > maxBookmarks ? out.sublist(0, maxBookmarks) : out;
}

/// [list] with every id in [ids] bookmarked ([on]) or not; new ones go first.
List<String> withBookmarks(List<String> list, Iterable<String> ids, bool on) {
  final drop = ids.toSet();
  final rest = [for (final id in list) if (!drop.contains(id)) id];
  return on ? parseBookmarks([...ids, ...rest]) : rest;
}
