package com.finroot.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * The FinRoot home-screen widget, as separate tiles on the wallpaper: today's
 * and this month's spend, the budget left this month, the next bill due, and
 * three buttons — Scan & pay (a shop's UPI QR), Scan bill, and the floating
 * Quick Add.
 *
 * It computes nothing. The app writes every figure, already formatted,
 * whenever the ledger changes (HomeWidgetStore, over the "finroot/home_widget"
 * channel), and the widget shows them. A figure written on an earlier day (or
 * month) reads as nothing spent, a bill whose day has passed is dropped, and
 * last month's budget is hidden, so the widget is right on a new morning
 * before the app is opened; the hourly update (finroot_widget_info.xml) is
 * what re-draws it then. Made short (2 rows), it keeps the spend and the
 * buttons and leaves the budget and bill out. Made narrow (2 columns, down to
 * 2×2), it switches to finroot_widget_compact: today's spend and the buttons
 * as four square tiles, with this month's spend, the budget and the bill
 * added once it is made taller.
 */
class FinRootWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { manager.updateAppWidget(it, views(context, manager, it)) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        manager.updateAppWidget(id, views(context, manager, id))
    }

    companion object {
        /** MainActivity actions a widget button starts with. */
        const val ACTION_SCAN_PAY = "com.finroot.mobile.action.SCAN_PAY"
        const val ACTION_SCAN_BILL = "com.finroot.mobile.action.SCAN_BILL"

        /** Re-draws every FinRoot widget on the home screen. */
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            manager.getAppWidgetIds(ComponentName(context, FinRootWidget::class.java))
                .forEach { manager.updateAppWidget(it, views(context, manager, it)) }
            FinRootPayWidget.refresh(context)
        }

        private fun views(context: Context, manager: AppWidgetManager, id: Int): RemoteViews =
            views(context, manager.getAppWidgetOptions(id))

        internal fun views(context: Context, options: Bundle?): RemoteViews {
            val f = HomeWidgetStore.read(context)

            // Portrait is the narrowest and tallest the widget gets: MIN_WIDTH
            // by MAX_HEIGHT. 0 means the launcher has not said yet.
            fun size(key: String) = options?.getInt(key, 0) ?: 0
            val width = size(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            val height = size(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            val narrow = width in 1 until WIDE_DP
            val v = RemoteViews(
                context.packageName,
                if (narrow) R.layout.finroot_widget_compact else R.layout.finroot_widget,
            )

            val now = Date()
            val day = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now)
            val month = SimpleDateFormat("yyyy-MM", Locale.US).format(now)
            val thisMonth = f.signedIn && f.monthKey == month
            val (today, spent) = when {
                !f.signedIn -> DASH to DASH
                f.masked -> MASK to MASK
                else -> (if (f.day == day) f.today else f.zero) to
                    (if (thisMonth) f.month else f.zero)
            }
            v.setTextViewText(R.id.widget_today, today)

            // Two rows tall leaves room for the spend and the buttons only.
            val tall = height == 0 || height >= TALL_DP
            // budgetFigure is empty until the app has run once since it was
            // updated to send it; the tile shows this month's spend till then.
            val showBudget = tall && thisMonth && f.budgetFigure.isNotEmpty() && f.budgetPct >= 0

            // Wide, the second tile is the budget and the month's spend sits
            // under today's; with no budget the tile is the month's spend.
            // Narrow, it is always the month's spend, with the budget under it.
            val budgetTile = showBudget && !narrow
            v.setTextViewText(
                R.id.widget_month_label,
                if (budgetTile) f.budgetLabel else context.getString(R.string.widget_month),
            )
            v.setTextViewText(R.id.widget_month, if (budgetTile) f.budgetFigure else spent)
            val note = when {
                !showBudget -> ""
                narrow -> f.budget
                else -> f.budgetNote
            }
            v.setTextViewText(R.id.widget_month_note, note)
            v.setViewVisibility(R.id.widget_month_note, shown(note.isNotEmpty()))
            v.setViewVisibility(R.id.widget_bar_box, shown(showBudget))
            if (showBudget) {
                v.setProgressBar(R.id.widget_budget_bar, 100, f.budgetPct, false)
                v.setViewVisibility(R.id.widget_budget_bar, shown(!f.budgetOver))
                v.setViewVisibility(R.id.widget_budget_bar_over, shown(f.budgetOver))
            }

            if (narrow) {
                v.setViewVisibility(R.id.widget_month_tile, shown(tall))
            } else {
                v.setTextViewText(
                    R.id.widget_today_note,
                    context.getString(R.string.widget_month_note, spent),
                )
                v.setViewVisibility(R.id.widget_today_note, shown(budgetTile))
                // Too small for words: the icon alone, in the middle of its tile.
                val labels = (width == 0 || width >= LABEL_WIDTH_DP) &&
                    (height == 0 || height >= LABEL_HEIGHT_DP)
                for ((tile, gap, label) in ACTION_TILES) {
                    v.setViewVisibility(gap, shown(labels))
                    v.setViewVisibility(label, shown(labels))
                    v.setInt(tile, "setGravity", if (labels) Gravity.START else Gravity.CENTER)
                }
            }

            // Narrow, the month tile already takes the first extra height.
            val dueFits = tall && (!narrow || height >= NARROW_DUE_DP)
            val dueWhen = if (dueFits && f.signedIn) dueWhen(f, now) else null
            v.setViewVisibility(R.id.widget_due, shown(dueWhen != null))
            if (dueWhen != null) {
                v.setTextViewText(R.id.widget_due_title, f.dueTitle)
                v.setTextViewText(R.id.widget_due_amount, f.dueAmount)
                v.setViewVisibility(R.id.widget_due_amount, shown(f.dueAmount.isNotEmpty()))
                v.setTextViewText(R.id.widget_due_when, dueWhen)
                v.setContentDescription(
                    R.id.widget_due,
                    "${context.getString(R.string.widget_due)}: " +
                        listOf(f.dueTitle, f.dueAmount, dueWhen)
                            .filter { it.isNotEmpty() }
                            .joinToString(", "),
                )
            }

            v.setOnClickPendingIntent(R.id.widget_today_tile, open(context, null, 0))
            v.setOnClickPendingIntent(R.id.widget_month_tile, open(context, null, 0))
            v.setOnClickPendingIntent(R.id.widget_due, open(context, null, 0))
            v.setOnClickPendingIntent(R.id.widget_pay, open(context, ACTION_SCAN_PAY, 1))
            v.setOnClickPendingIntent(R.id.widget_bill, open(context, ACTION_SCAN_BILL, 2))
            v.setOnClickPendingIntent(
                R.id.widget_add,
                PendingIntent.getActivity(
                    context,
                    3,
                    Intent(context, QuickAddDialogActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
            return v
        }

        private fun shown(yes: Boolean) = if (yes) View.VISIBLE else View.GONE

        /**
         * When the next bill falls due: "tomorrow", "in 3 days", "5 Dec".
         * Worded against today so it stays right overnight. Null with no bill,
         * and once its day has passed.
         */
        private fun dueWhen(f: HomeWidgetStore.Figures, now: Date): String? {
            if (f.dueTitle.isEmpty() || f.dueDay.isEmpty()) return null
            val due = try {
                SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(f.dueDay)
            } catch (e: java.text.ParseException) {
                null
            } ?: return null
            val today = Calendar.getInstance().apply {
                time = now
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.time
            val days = Math.round((due.time - today.time) / TimeUnit.DAYS.toMillis(1).toDouble())
            if (days < 0) return null
            return when (days) {
                0L -> "today"
                1L -> "tomorrow"
                in 2L..6L -> "in $days days"
                else -> SimpleDateFormat("d MMM", Locale.ENGLISH).format(due)
            }
        }

        /** FinRoot itself, told which button was tapped ([action], or none). */
        internal fun open(context: Context, action: String?, request: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(action ?: Intent.ACTION_MAIN)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP,
                )
            return PendingIntent.getActivity(
                context,
                request,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        /** Below this height (dp) the widget is two rows: spend and buttons only. */
        private const val TALL_DP = 220

        /** Two columns wide, the bill needs this height (dp) on top of the month tile. */
        private const val NARROW_DUE_DP = 290

        /** The button tiles need this much (dp) to fit a label under the icon. */
        private const val LABEL_WIDTH_DP = 230
        private const val LABEL_HEIGHT_DP = 150

        /** Each button tile with its spacer and its label (wide layout only). */
        private val ACTION_TILES = listOf(
            Triple(R.id.widget_pay, R.id.widget_pay_gap, R.id.widget_pay_label),
            Triple(R.id.widget_bill, R.id.widget_bill_gap, R.id.widget_bill_label),
            Triple(R.id.widget_add, R.id.widget_add_gap, R.id.widget_add_label),
        )

        /**
         * Below this width (dp) the widget is two columns and uses
         * finroot_widget_compact. 180 is the narrowest the full layout was
         * ever allowed (the old minResizeWidth), so it is known to fit there.
         */
        private const val WIDE_DP = 180
        private const val DASH = "—"
        private const val MASK = "₹ ••••"
    }
}

/**
 * The small 2×2 widget: one mint Scan & pay tile, like a payment app's button.
 * The whole tile opens Scan & pay; it shows no money at all.
 */
class FinRootPayWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isNotEmpty()) manager.updateAppWidget(ids, views(context))
    }

    companion object {
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, FinRootPayWidget::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.finroot_pay_widget)
            v.setOnClickPendingIntent(
                R.id.pay_widget_root,
                FinRootWidget.open(context, FinRootWidget.ACTION_SCAN_PAY, 4),
            )
            return v
        }
    }
}

/**
 * What the widget shows, written by the app (MainActivity's "finroot/home_widget"
 * channel) and read by [FinRootWidget]. Formatted strings only — the widget
 * never sees a transaction.
 */
object HomeWidgetStore {
    private const val PREFS = "finroot_home_widget"

    data class Figures(
        val signedIn: Boolean,
        val masked: Boolean,
        val today: String,
        val month: String,
        /** Zero in the same format, for a day or month that has moved on. */
        val zero: String,
        /** "yyyy-MM-dd" that [today] belongs to. */
        val day: String,
        /** "yyyy-MM" that [month] and the budget belong to. */
        val monthKey: String,
        /** "₹6,400 left of ₹25,000"; empty when no budget is set. */
        val budget: String,
        /** The same for a tile: "Budget left", "₹6,400", "of ₹25,000". */
        val budgetLabel: String,
        val budgetFigure: String,
        val budgetNote: String,
        /** 0–100, or -1 for none. */
        val budgetPct: Int,
        val budgetOver: Boolean,
        val dueTitle: String,
        val dueAmount: String,
        /** "yyyy-MM-dd". */
        val dueDay: String,
    )

    fun write(context: Context, m: Map<*, *>) {
        prefs(context).edit()
            .putBoolean("signedIn", true)
            .putBoolean("masked", m["masked"] == true)
            .putString("today", m["today"] as? String ?: "")
            .putString("month", m["month"] as? String ?: "")
            .putString("zero", m["zero"] as? String ?: "₹0")
            .putString("day", m["day"] as? String ?: "")
            .putString("monthKey", m["monthKey"] as? String ?: "")
            .putString("budget", m["budget"] as? String ?: "")
            .putString("budgetLabel", m["budgetLabel"] as? String ?: "")
            .putString("budgetFigure", m["budgetFigure"] as? String ?: "")
            .putString("budgetNote", m["budgetNote"] as? String ?: "")
            .putInt("budgetPct", (m["budgetPct"] as? Number)?.toInt() ?: -1)
            .putBoolean("budgetOver", m["budgetOver"] == true)
            .putString("dueTitle", m["dueTitle"] as? String ?: "")
            .putString("dueAmount", m["dueAmount"] as? String ?: "")
            .putString("dueDay", m["dueDay"] as? String ?: "")
            .apply()
    }

    /** Signed out: the widget shows dashes, not the last person's spend. */
    fun clear(context: Context) {
        prefs(context).edit().clear().apply()
    }

    fun read(context: Context): Figures {
        val p = prefs(context)
        fun s(k: String, d: String = "") = p.getString(k, d) ?: d
        return Figures(
            signedIn = p.getBoolean("signedIn", false),
            masked = p.getBoolean("masked", false),
            today = s("today"),
            month = s("month"),
            zero = s("zero", "₹0"),
            day = s("day"),
            monthKey = s("monthKey"),
            budget = s("budget"),
            budgetLabel = s("budgetLabel"),
            budgetFigure = s("budgetFigure"),
            budgetNote = s("budgetNote"),
            budgetPct = p.getInt("budgetPct", -1),
            budgetOver = p.getBoolean("budgetOver", false),
            dueTitle = s("dueTitle"),
            dueAmount = s("dueAmount"),
            dueDay = s("dueDay"),
        )
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
