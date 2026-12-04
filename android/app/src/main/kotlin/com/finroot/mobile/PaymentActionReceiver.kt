package com.finroot.mobile

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * The Confirm button on a "₹385 paid to Uber" pop-up (PaymentPopup.kt). It
 * cannot save the payment itself (the ledger, the merchant rules and the
 * sign-in live in Flutter), so it marks the queued notice confirmed and closes
 * the pop-up; FinRoot saves it with the guessed category the next time it is
 * opened (ReviewActions.saveConfirmedFromNotification). Change opens FinRoot
 * into Quick Add instead, like tapping the pop-up.
 */
class PaymentActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_CONFIRM) return
        val noticeId = intent.getStringExtra(PaymentPopup.EXTRA_NOTICE_ID) ?: return
        PaymentCaptureStore.markConfirmed(context, noticeId)
        val tag = intent.getIntExtra(EXTRA_NOTIFICATION_ID, 0)
        context.getSystemService(NotificationManager::class.java)?.cancel(tag)
    }

    companion object {
        const val ACTION_CONFIRM = "com.finroot.mobile.CONFIRM_PAYMENT"
        const val EXTRA_NOTIFICATION_ID = "com.finroot.mobile.NOTIFICATION_ID"
    }
}
