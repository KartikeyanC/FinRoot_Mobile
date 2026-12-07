/// R8 (0.1.51) — plan limits, the phone's twin of the web's
/// `src/lib/planLimits.ts`. The server decides (SQL `plan_limit()`, read here
/// through that RPC); these only shape what is shown. A limit of 0 means not
/// on this plan, a negative one means no limit.
library;

enum PlanLimitKey {
  aiChatMonthly('ai_chat_monthly', 'Ask FinRoot questions a month'),
  spaces('spaces', 'Spaces you can make'),
  spaceMembers('space_members', 'People in each Space');

  const PlanLimitKey(this.wire, this.label);
  final String wire;
  final String label;
}

/// Whether [n] of something fits under [limit].
bool limitFits(int limit, int n) => limit < 0 || n <= limit;

/// "Unlimited", "Not included", or the number.
String limitText(int limit) => limit < 0
    ? 'Unlimited'
    : limit == 0
    ? 'Not included'
    : '$limit';

/// A plan_limit() answer as an int (0 for anything odd).
int limitFromWire(Object? v) => switch (v) {
  final int i => i,
  final num n => n.floor(),
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};
