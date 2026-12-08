/// R8 (0.1.51) — plan limits, the phone's twin of the web's
/// `src/lib/planLimits.ts`. The server decides (SQL `plan_limit()`, read here
/// through that RPC); these only shape what is shown. A limit of 0 means not
/// on this plan, a negative one means no limit.
library;

enum PlanLimitKey {
  aiChatMonthly('ai_chat_monthly', 'Ask FinRoot questions a month'),
  spaces('spaces', 'Spaces you can make'),
  spaceMembers('space_members', 'People in each Space'),
  // R9 (0.1.52): bank sync.
  aaConnections('aa_connections', 'Banks you can connect'),
  aaRefreshesDaily('aa_refreshes_daily', 'Sync now taps a day'),
  syncRefundDays('sync_refund_days', 'Days of broken sync before a refund'),
  // R10 (0.1.53): credit reports through a bureau partner.
  creditScoresMonthly('credit_scores_monthly', 'Credit score checks a month'),
  cibilReportsMonthly('cibil_reports_monthly', 'CIBIL reports a month');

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
