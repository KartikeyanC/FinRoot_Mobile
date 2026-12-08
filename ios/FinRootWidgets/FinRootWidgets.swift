import SwiftUI
import WidgetKit

// FinRoot's iPhone widgets (R9, gate B6): a home-screen widget with the same
// figures as the Android one (today's spend, this month's spend or budget
// left, the next bill due) and two lock-screen widgets.
//
// NEVER COMPILED: written on Windows with no Mac and no Xcode. Add this
// folder as a Widget Extension target named FinRootWidgets (iOS 16.0) by
// following docs/ios-build.md, then build and fix anything Xcode flags.
//
// Tapping a widget opens FinRoot (its home). The Android widget's Scan & pay,
// Scan bill and Add buttons are not here: there is no Scan & pay on iPhone,
// and widgets on iOS 16 cannot run buttons.

@main
struct FinRootWidgetBundle: WidgetBundle {
  var body: some Widget {
    FinRootHomeWidget()
    FinRootLockWidget()
  }
}

// ---- timeline ----------------------------------------------------------------

struct FiguresEntry: TimelineEntry {
  let date: Date
  let display: WidgetDisplay
}

struct FiguresProvider: TimelineProvider {
  func placeholder(in context: Context) -> FiguresEntry {
    var f = WidgetFiguresSnapshot()
    f.signedIn = true
    f.today = "₹420"
    f.month = "₹18,600"
    f.day = Self.key(Date(), "yyyy-MM-dd")
    f.monthKey = Self.key(Date(), "yyyy-MM")
    return FiguresEntry(date: Date(), display: WidgetDisplay(f, now: Date()))
  }

  func getSnapshot(in context: Context, completion: @escaping (FiguresEntry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
  }

  /// The app reloads every timeline when its figures change; between those,
  /// one entry now and one just after midnight, so a new day shows ₹0 even
  /// before FinRoot is opened (as the Android widget does).
  func getTimeline(in context: Context, completion: @escaping (Timeline<FiguresEntry>) -> Void) {
    let now = Date()
    let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 60)
    completion(Timeline(entries: [entry(at: now), entry(at: midnight)], policy: .after(midnight)))
  }

  private func entry(at date: Date) -> FiguresEntry {
    FiguresEntry(date: date, display: WidgetDisplay(FinRootWidgetStore.read(), now: date))
  }

  private static func key(_ date: Date, _ pattern: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = pattern
    return f.string(from: date)
  }
}

// ---- home screen -------------------------------------------------------------

struct FinRootHomeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "FinRootHome", provider: FiguresProvider()) { entry in
      HomeWidgetView(display: entry.display)
        .widgetURL(URL(string: "finroot://home"))
    }
    .configurationDisplayName("FinRoot")
    .description("Today's spend, this month, and the next bill due.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct HomeWidgetView: View {
  @Environment(\.widgetFamily) var family
  let display: WidgetDisplay

  var body: some View {
    let content = Group {
      if family == .systemSmall {
        small
      } else {
        medium
      }
    }
    if #available(iOS 17.0, *) {
      content.containerBackground(.fill.tertiary, for: .widget)
    } else {
      content.padding()
    }
  }

  private var small: some View {
    VStack(alignment: .leading, spacing: 6) {
      Figure(label: "Today", value: display.today, big: true)
      Spacer(minLength: 0)
      if let figure = display.budgetFigure {
        Figure(label: display.budgetLabel, value: figure, big: false)
        BudgetBar(fraction: display.budgetFraction, over: display.budgetOver)
      } else {
        Figure(label: "This month", value: display.month, big: false)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var medium: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Figure(label: "Today", value: display.today, big: true)
          if display.budgetFigure != nil {
            Text("\(display.month) this month")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 2) {
          if let figure = display.budgetFigure {
            Figure(label: display.budgetLabel, value: figure, big: true)
            if !display.budgetNote.isEmpty {
              Text(display.budgetNote).font(.caption2).foregroundStyle(.secondary)
            }
            BudgetBar(fraction: display.budgetFraction, over: display.budgetOver)
          } else {
            Figure(label: "This month", value: display.month, big: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      Spacer(minLength: 0)
      if let title = display.dueTitle, let when = display.dueWhen {
        HStack(spacing: 4) {
          Image(systemName: "calendar")
          Text("Next due: \(title)").lineLimit(1)
          if !display.dueAmount.isEmpty { Text(display.dueAmount).bold() }
          Text("· \(when)").foregroundStyle(.secondary)
        }
        .font(.caption)
      }
    }
  }
}

private struct Figure: View {
  let label: String
  let value: String
  let big: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(value)
        .font(big ? .title2.bold() : .headline)
        .minimumScaleFactor(0.6)
        .lineLimit(1)
    }
  }
}

private struct BudgetBar: View {
  let fraction: Double?
  let over: Bool

  var body: some View {
    if let fraction {
      ProgressView(value: over ? 1 : fraction)
        .tint(over ? .red : .green)
    }
  }
}

// ---- lock screen (iOS 16) ------------------------------------------------------

struct FinRootLockWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "FinRootLock", provider: FiguresProvider()) { entry in
      LockWidgetView(display: entry.display)
        .widgetURL(URL(string: "finroot://home"))
    }
    .configurationDisplayName("FinRoot spend")
    .description("Today's and this month's spend on the lock screen.")
    .supportedFamilies([.accessoryRectangular, .accessoryInline])
  }
}

struct LockWidgetView: View {
  @Environment(\.widgetFamily) var family
  let display: WidgetDisplay

  var body: some View {
    let content = Group {
      switch family {
      case .accessoryInline:
        Text("Today \(display.today) · Month \(display.month)")
      default:
        VStack(alignment: .leading, spacing: 1) {
          Text("FinRoot").font(.headline).widgetAccentable()
          Text("Today \(display.today)")
          if let figure = display.budgetFigure {
            Text("\(display.budgetLabel) \(figure)")
          } else {
            Text("This month \(display.month)")
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    if #available(iOS 17.0, *) {
      content.containerBackground(.clear, for: .widget)
    } else {
      content
    }
  }
}
