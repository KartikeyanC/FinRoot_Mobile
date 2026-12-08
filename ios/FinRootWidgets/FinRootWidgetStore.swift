import Foundation

/// What the FinRoot widgets show, read from the App Group the app writes
/// (`HomeWidgetChannel` in Runner/AppDelegate.swift). The iPhone twin of
/// `HomeWidgetStore` in android/.../FinRootWidget.kt: formatted strings only,
/// the widget never sees a transaction.
///
/// NEVER COMPILED: written on Windows with no Mac (see docs/ios-build.md).
struct WidgetFiguresSnapshot {
  var signedIn = false
  var today = ""
  var month = ""
  var masked = false
  var zero = "₹0"
  var day = ""
  var monthKey = ""
  var budget = ""
  var budgetLabel = ""
  var budgetFigure = ""
  var budgetNote = ""
  var budgetPct = -1
  var budgetOver = false
  var dueTitle = ""
  var dueAmount = ""
  var dueDay = ""
}

enum FinRootWidgetStore {
  /// Same group and key as `HomeWidgetChannel` in AppDelegate.swift.
  static let appGroup = "group.com.finroot.mobile"
  static let figuresKey = "finroot.widget.figures"

  static func read() -> WidgetFiguresSnapshot {
    var f = WidgetFiguresSnapshot()
    guard
      let m = UserDefaults(suiteName: appGroup)?.dictionary(forKey: figuresKey)
    else { return f }
    func s(_ k: String, _ d: String = "") -> String { m[k] as? String ?? d }
    func b(_ k: String) -> Bool { m[k] as? Bool ?? false }
    f.signedIn = b("signedIn")
    f.today = s("today")
    f.month = s("month")
    f.masked = b("masked")
    f.zero = s("zero", "₹0")
    f.day = s("day")
    f.monthKey = s("monthKey")
    f.budget = s("budget")
    f.budgetLabel = s("budgetLabel")
    f.budgetFigure = s("budgetFigure")
    f.budgetNote = s("budgetNote")
    f.budgetPct = m["budgetPct"] as? Int ?? -1
    f.budgetOver = b("budgetOver")
    f.dueTitle = s("dueTitle")
    f.dueAmount = s("dueAmount")
    f.dueDay = s("dueDay")
    return f
  }
}

/// What a widget draws at a moment, worked out the way FinRootWidget.kt
/// does: dashes when signed out, ₹ •••• when "Hide income" is on, and ₹0 on
/// a new day or month before FinRoot has been opened.
struct WidgetDisplay {
  static let dash = "—"
  static let mask = "₹ ••••"

  let today: String
  let month: String
  /// Shown only for this month, with a budget set, and not masked.
  let budgetFigure: String?
  let budgetLabel: String
  let budgetNote: String
  /// 0...1 for the bar; nil without a budget.
  let budgetFraction: Double?
  let budgetOver: Bool
  let dueTitle: String?
  let dueAmount: String
  let dueWhen: String?
  let signedIn: Bool

  init(_ f: WidgetFiguresSnapshot, now: Date) {
    let day = WidgetDisplay.format(now, "yyyy-MM-dd")
    let monthKey = WidgetDisplay.format(now, "yyyy-MM")
    let thisMonth = f.signedIn && f.monthKey == monthKey
    signedIn = f.signedIn
    if !f.signedIn {
      today = WidgetDisplay.dash
      month = WidgetDisplay.dash
    } else if f.masked {
      today = WidgetDisplay.mask
      month = WidgetDisplay.mask
    } else {
      today = f.day == day ? f.today : f.zero
      month = thisMonth ? f.month : f.zero
    }
    let showBudget = thisMonth && !f.budgetFigure.isEmpty && f.budgetPct >= 0
    budgetFigure = showBudget ? f.budgetFigure : nil
    budgetLabel = f.budgetLabel.isEmpty ? "Budget left" : f.budgetLabel
    budgetNote = showBudget ? f.budgetNote : ""
    budgetFraction = showBudget ? Double(min(max(f.budgetPct, 0), 100)) / 100 : nil
    budgetOver = showBudget && f.budgetOver
    let when = f.signedIn ? WidgetDisplay.dueWhen(f, now: now) : nil
    dueWhen = when
    dueTitle = when == nil ? nil : f.dueTitle
    dueAmount = f.dueAmount
  }

  private static func format(_ date: Date, _ pattern: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = pattern
    return f.string(from: date)
  }

  /// "today", "tomorrow", "in 3 days", "5 Dec"; nil with no bill and once
  /// its day has passed. Same words as FinRootWidget.kt `dueWhen`.
  static func dueWhen(_ f: WidgetFiguresSnapshot, now: Date) -> String? {
    if f.dueTitle.isEmpty || f.dueDay.isEmpty { return nil }
    let parse = DateFormatter()
    parse.locale = Locale(identifier: "en_US_POSIX")
    parse.dateFormat = "yyyy-MM-dd"
    guard let due = parse.date(from: f.dueDay) else { return nil }
    let cal = Calendar.current
    let days = cal.dateComponents(
      [.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: due)
    ).day ?? -1
    switch days {
    case ..<0: return nil
    case 0: return "today"
    case 1: return "tomorrow"
    case 2...6: return "in \(days) days"
    default:
      let out = DateFormatter()
      out.locale = Locale(identifier: "en_GB")
      out.dateFormat = "d MMM"
      return out.string(from: due)
    }
  }
}
