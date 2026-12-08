/// "What's new" — the same entries as the web's What's new and /changelog,
/// kept in step by hand. Newest first. R1 spec §5.
class WhatsNewEntry {
  const WhatsNewEntry(this.version, this.date, this.points);

  final String version;

  /// As shown, e.g. "4 Dec 2026".
  final String date;
  final List<String> points;
}

const List<WhatsNewEntry> kWhatsNew = [
  // Credit score, loans from the report, card bills (R10).
  WhatsNewEntry('0.1.53', '8 Dec 2026', [
    'Credit score: upload the free report from CIBIL, Experian, Equifax or '
        'CRIF and see your score, every loan and card on it, and what is '
        'overdue. It is read on your device.',
    'Loans on your credit report go into Debts in a tap, with their EMIs.',
    "Card bills: see each card's last statement and what is left to pay, and "
        'pay it by UPI from your phone. Bill pay for electricity, mobile and '
        'more switches on with a server update.',
  ]),
  // Bank sync through an Account Aggregator (R9).
  WhatsNewEntry('0.1.52', '7 Dec 2026', [
    'Bank sync: connect a bank through an Account Aggregator and its spends '
        'arrive by themselves, daily at a time you choose or when you tap '
        'Sync now. Pick the date to track from, use a different mobile number '
        'for each bank, and reconnect in a tap. It switches on with a server '
        'update.',
    'Bank sync says when it is late, and lists the mutual funds, shares and '
        'balances your bank shares.',
  ]),
  // Family and AI chat (R8).
  WhatsNewEntry('0.1.51', '7 Dec 2026', [
    "Spaces: see your family's money together as totals (net worth, "
        'spending, income) while everyone keeps their details to themselves. '
        'Make one on a paid plan, join one on any plan.',
    'Ask FinRoot: ask about your own money in plain words and get answers '
        'with charts. Paid plans; it switches on with a server update.',
    'Perks: what your plan includes, its limits, and offers for paid members.',
  ]),
  // Documents and retirement accounts (R7).
  WhatsNewEntry('0.1.50', '7 Dec 2026', [
    'Fill a policy from its PDF, and see its terms in plain words',
    'How to claim with your insurer, with their helpline and claim ratio',
    'Account statements as PDF, and links that expire and need a password',
    'EPF passbook and NPS statement import; on the phone, read your EPF '
        'passbook straight from EPFO',
  ]),
  WhatsNewEntry('0.1.49', '7 Dec 2026', [
    'Investments show your return as XIRR, a yearly rate, beside what the '
        'same money would have made in the Nifty 50 on the same days. Under '
        'a year old, it is the plain gain.',
    'Your best and worst holdings, and what you bought and sold each month '
        'for the last year.',
    'See holdings as cards or as a list. Imported CAS statements and broker '
        'tradebooks now keep every buy and sale, so the return is exact.',
    'Net worth: count only your share of something you own with others, and '
        'see what an item was worth over time.',
    'Leave a loan out of net worth (one a parent pays, say), and tap any '
        'item on Net worth to open it.',
  ]),
  WhatsNewEntry('0.1.48', '5 Dec 2026', [
    'Will be paid back: mark an expense you expect money back for (a '
        "friend's share, a return, a work expense), then match the money "
        "when it comes in. Spending and budgets count only what you don't "
        'get back.',
    "A Refunds page: everything you're waiting for, what has come back, and "
        'likely matches for each payment.',
    "Refund groups keep a trip's or a shared flat's expenses together, with "
        "what's settled, still to come and any extra.",
  ]),
  WhatsNewEntry('0.1.47', '5 Dec 2026', [
    "A Cards page: each credit card's spending this cycle and last, its "
        'limit and the next due date, with Pay bill.',
    "Add a card's limit and statement day, and see a card's spending for "
        'this cycle or the last.',
    'Move a card spend into another cycle when the bank billed it later.',
    'Mark a card or account closed: it leaves the pickers and its history '
        'stays.',
    'Bookmark transactions and find them again.',
    'Search in plain words, like "swiggy over 500 last month", with the '
        'total of what it finds.',
    'Select every transaction a filter shows, then change their category or '
        'bookmark them together.',
    'A Cash flow card on Home: money in, out and invested, for the period '
        'and accounts you pick.',
    'ATM in Add: cash taken out at an ATM moves from your bank into Cash, '
        'not spending. Transfer offers Cash too, and adds the account if '
        'you have none.',
  ]),
  WhatsNewEntry('0.1.46', '5 Dec 2026', [
    'Imported transactions wait in To review: confirm, edit or delete each '
        'one, or confirm them all.',
    'Possible duplicates are flagged before you keep both.',
    "On Android, a detected payment's notification has Confirm and Change "
        'buttons.',
    'A dot marks transactions still to review.',
  ]),
  WhatsNewEntry('0.1.45', '4 Dec 2026', [
    'Payees are cleaned up: UPI and card codes become the shop\'s name.',
    'Categories filled in for 300 common shops, and learnt from your edits.',
    'Salary, interest and bank charges are spotted for you; see your hidden '
        'charges for the year.',
    'Moves between your own accounts can be turned into transfers.',
    'Merchant rules in Settings, and an Only import from date for statements.',
  ]),
  WhatsNewEntry('0.1.44', '4 Dec 2026', [
    'Free to spend on Home: your balance minus card dues and bills due this '
        'month.',
    'Warn me below: an alert when an account drops under the amount you set.',
    'Fixed and recurring deposits remind you before they mature (add a start '
        'date).',
    'Bank details on each account, ready to copy or share.',
    'Demo numbers: hide your real amounts for screenshots.',
    'A Your data page: where your money data lives and how to take it with '
        'you.',
  ]),
  WhatsNewEntry('0.1.43', '4 Dec 2026', [
    'Rename Needs, Wants and the other built-in budgets.',
  ]),
  WhatsNewEntry('0.1.42', '3 Dec 2026', [
    'A budget you add shows straight away in the expense form.',
  ]),
  WhatsNewEntry('0.1.41', '3 Dec 2026', [
    'Make budgets of your own.',
    'Filter Quick Log by budget.',
  ]),
  WhatsNewEntry('0.1.40', '3 Dec 2026', [
    'A Categories page on the phone.',
    'Choose Needs or Wants for each subcategory.',
  ]),
  WhatsNewEntry('0.1.39', '3 Dec 2026', [
    'Choose which budget each category counts in.',
  ]),
  WhatsNewEntry('0.1.38', '2 Dec 2026', [
    'Private demat accounts on the phone.',
    'New home-screen widgets.',
  ]),
  WhatsNewEntry('0.1.37', '2 Dec 2026', [
    'The Freedom page: how much is enough, and how far along you are.',
    'A new Home on the web.',
  ]),
];

/// The newest entry's version.
String get latestWhatsNewVersion => kWhatsNew.first.version;

/// What to do on app start, given the device's stored "last seen" version:
/// * nothing stored (first install) → store the newest silently, show nothing;
/// * the newest → nothing;
/// * anything else → show the newest entry.
enum WhatsNewAction { storeSilently, none, show }

WhatsNewAction whatsNewActionFor(String? lastSeen) {
  if (lastSeen == null || lastSeen.isEmpty) return WhatsNewAction.storeSilently;
  return lastSeen == latestWhatsNewVersion
      ? WhatsNewAction.none
      : WhatsNewAction.show;
}
