/// When a recurring item's "Mark paid" / "Mark received" opens.
///
/// Marking an item paid logs the transaction and moves it straight to its
/// next due date, so next month's rent used to be one tap away from being
/// paid a month early. The workspace chooses how many days before the due
/// date the button opens (default 10); before that it reads "Opens 21 Nov".
/// Overdue and due-today items are always open.
///
/// Stored per workspace in `tenant_settings` under `recurring_pay_window`,
/// the same row the web reads (`src/lib/recurringPayWindow.ts`) — keep the
/// two in step.
class RecurringPayWindow {
  const RecurringPayWindow({this.enabled = true, this.daysBefore = 10});

  /// Mark paid opens 10 days before the due date.
  static const defaults = RecurringPayWindow();

  /// The choices Settings offers (same as the web).
  static const dayChoices = [1, 3, 5, 7, 10, 14, 21, 30];

  /// false: Mark paid works at any time (the behaviour before this setting).
  final bool enabled;

  /// Mark paid opens this many days before the due date.
  final int daysBefore;

  /// Reads a stored value defensively: anything malformed is the default.
  factory RecurringPayWindow.fromJson(Object? value) {
    if (value is! Map) return defaults;
    final enabled = value['enabled'];
    final days = value['days_before'];
    final daysOk = days is int && days >= 0 && days <= 365;
    return RecurringPayWindow(
      enabled: enabled is bool ? enabled : defaults.enabled,
      daysBefore: daysOk ? days : defaults.daysBefore,
    );
  }

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'days_before': daysBefore,
  };

  /// The day Mark paid opens for an item due on [due], or null when it is
  /// never locked ("Any time").
  DateTime? opensOn(DateTime due) => enabled
      ? DateTime(due.year, due.month, due.day - daysBefore)
      : null;

  /// True when an item due on [due] can be marked paid / received today.
  bool canMark(DateTime due, {DateTime? now}) {
    final opens = opensOn(due);
    if (opens == null) return true;
    final t = now ?? DateTime.now();
    return !DateTime(t.year, t.month, t.day).isBefore(opens);
  }

  /// "10 days before due date" / "Any time", for Settings.
  String get label => enabled
      ? '$daysBefore ${daysBefore == 1 ? 'day' : 'days'} before due date'
      : 'Any time';

  @override
  bool operator ==(Object other) =>
      other is RecurringPayWindow &&
      other.enabled == enabled &&
      other.daysBefore == daysBefore;

  @override
  int get hashCode => Object.hash(enabled, daysBefore);
}
