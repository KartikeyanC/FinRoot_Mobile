/// R8 (0.1.51) — Spaces, totals-only family sharing (Fold parity #48). The
/// phone's twin of the web's `src/lib/spaces.ts`; the rules that matter are
/// in SQL (migration 20261207150000): members read totals through
/// `space_totals()` and nothing else.
library;

class Space {
  const Space({required this.id, required this.name, required this.ownerId});

  final String id;
  final String name;
  final String ownerId;

  factory Space.fromJson(Map<String, dynamic> j) => Space(
    id: '${j['id']}',
    name: '${j['name'] ?? 'Space'}',
    ownerId: '${j['owner_id']}',
  );
}

double? _num(Object? v) => switch (v) {
  null => null,
  final num n => n.toDouble(),
  final String s when s.isNotEmpty => double.tryParse(s),
  _ => null,
};

class SpaceMemberTotals {
  const SpaceMemberTotals({
    required this.userId,
    required this.name,
    required this.isOwner,
    required this.isMe,
    this.netWorth,
    this.netWorthOn,
    this.spent,
    this.income,
  });

  final String userId;
  final String name;
  final bool isOwner;
  final bool isMe;

  /// Null: not shared, or nothing recorded yet.
  final double? netWorth;

  /// "yyyy-mm-dd" of the net worth.
  final String? netWorthOn;
  final double? spent;
  final double? income;

  factory SpaceMemberTotals.fromJson(Map<String, dynamic> j) =>
      SpaceMemberTotals(
        userId: '${j['user_id']}',
        name: '${j['display_name'] ?? 'Member'}',
        isOwner: j['role'] == 'owner',
        isMe: j['is_me'] == true,
        netWorth: _num(j['net_worth']),
        netWorthOn: j['net_worth_on'] is String
            ? (j['net_worth_on'] as String)
            : null,
        spent: _num(j['spent']),
        income: _num(j['income']),
      );
}

class SpaceMonth {
  const SpaceMonth({required this.month, this.netWorth, this.spent});

  /// "yyyy-mm".
  final String month;
  final double? netWorth;
  final double? spent;

  factory SpaceMonth.fromJson(Map<String, dynamic> j) => SpaceMonth(
    month: '${j['month']}'.length >= 7
        ? '${j['month']}'.substring(0, 7)
        : '${j['month']}',
    netWorth: _num(j['net_worth']),
    spent: _num(j['spent']),
  );
}

class SpaceShare {
  const SpaceShare({
    required this.tenantId,
    required this.netWorth,
    required this.spending,
    required this.income,
  });

  final String tenantId;
  final bool netWorth;
  final bool spending;
  final bool income;

  SpaceShare copyWith({
    String? tenantId,
    bool? netWorth,
    bool? spending,
    bool? income,
  }) => SpaceShare(
    tenantId: tenantId ?? this.tenantId,
    netWorth: netWorth ?? this.netWorth,
    spending: spending ?? this.spending,
    income: income ?? this.income,
  );

  @override
  bool operator ==(Object other) =>
      other is SpaceShare &&
      other.tenantId == tenantId &&
      other.netWorth == netWorth &&
      other.spending == spending &&
      other.income == income;

  @override
  int get hashCode => Object.hash(tenantId, netWorth, spending, income);
}

/// One figure summed over the members who share it; null when nobody does.
class SpaceSum {
  const SpaceSum(this.total, this.count);
  final double? total;
  final int count;
}

SpaceSum sumOf(
  List<SpaceMemberTotals> members,
  double? Function(SpaceMemberTotals m) pick,
) {
  final vals = [
    for (final m in members)
      if (pick(m) != null) pick(m)!,
  ];
  if (vals.isEmpty) return const SpaceSum(null, 0);
  final total = vals.fold<double>(0, (a, b) => a + b);
  return SpaceSum((total * 100).roundToDouble() / 100, vals.length);
}

/// Invite codes: 8 letters/digits without 0, O, 1 or I.
String cleanCode(String input) =>
    input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

bool isCodeShape(String code) =>
    RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(code);

/// "ABCD-EFGH".
String showCode(String code) =>
    code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;

/// The web link that opens Spaces with the code filled in.
String inviteLink(String webAppUrl, String code) {
  final base = webAppUrl.endsWith('/')
      ? webAppUrl.substring(0, webAppUrl.length - 1)
      : webAppUrl;
  return '$base/app/spaces?join=${Uri.encodeQueryComponent(code)}';
}

/// What the server's refusal means, in the app's words.
String spaceErrorText(String? message) {
  final m = message ?? '';
  if (m.contains('PLAN_LIMIT')) return 'Your plan has no room for another Space.';
  if (m.contains('SPACE_FULL')) {
    return "This Space is full. Its owner's plan sets how many people can join.";
  }
  if (m.contains('BAD_CODE')) {
    return 'That code is wrong or has expired. Ask for a new one.';
  }
  if (m.contains('Only the workspace owner')) {
    return 'Only the owner of this workspace can make a Space.';
  }
  if (m.contains('own or manage')) return 'Pick a workspace you own or manage.';
  if (m.contains('up to 40')) return 'Give the Space a name (up to 40 letters).';
  return "That didn't work. Try again.";
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "2026-11" → "Nov 26".
String monthLabel(String ym) {
  final parts = ym.split('-');
  final y = parts.isNotEmpty ? parts[0] : '';
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  if (m < 1 || m > 12 || y.length < 2) return ym;
  return '${_months[m - 1]} ${y.substring(y.length - 2)}';
}

/// "as of 3 Dec" for a net worth not recorded [today] ("yyyy-mm-dd").
String? asOfText(String? on, String today) {
  if (on == null || on.compareTo(today) >= 0) return null;
  final p = on.split('-');
  if (p.length < 3) return null;
  final m = int.tryParse(p[1]) ?? 0;
  final d = int.tryParse(p[2]) ?? 0;
  if (m < 1 || m > 12) return null;
  return 'as of $d ${_months[m - 1]}';
}

/// The migration isn't applied yet: Spaces stays hidden.
bool isSpacesMissing({String? code, String? message}) {
  if (const {'42P01', 'PGRST205', 'PGRST202', '42883'}.contains(code)) {
    return true;
  }
  final msg = message ?? '';
  return RegExp('spaces|space_', caseSensitive: false).hasMatch(msg) &&
      RegExp(
        'does not exist|schema cache|could not find',
        caseSensitive: false,
      ).hasMatch(msg);
}
