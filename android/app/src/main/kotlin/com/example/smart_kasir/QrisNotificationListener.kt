package com.example.smart_kasir

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class QrisNotificationListener : NotificationListenerService() {

    companion object {
        var onPaymentNotification: ((Map<String, Any>) -> Unit)? = null

        private val PAYMENT_KEYWORDS = listOf(
            "qris", "pembayaran", "diterima", "berhasil", "masuk", "saldo",
            "transfer", "gopay", "gobiz", "dana", "ovo", "shopeepay", "linkaja",
            "bca", "mybca", "bri", "brimo", "mandiri", "livin", "bni", "wondr",
            "seabank", "jago", "blu", "bsi", "cimb", "permata", "merchant", "kasir"
        )

        private val RUPIAH_REGEX = Regex(
            """(?:rp\.?\s*|idr\s*)(\d{1,3}(?:[.,]\d{3})+|\d+)(?:[.,]\d{2})?""",
            RegexOption.IGNORE_CASE
        )

        fun extractAmount(text: String): Long? {
            val match = RUPIAH_REGEX.find(text) ?: return null
            val digits = match.groupValues[1].replace(".", "").replace(",", "")
            return digits.toLongOrNull()
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == applicationContext.packageName) return

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() ?: ""
        val combined = "$title $text $bigText".trim()
        if (combined.isEmpty()) return

        val lower = combined.lowercase()
        val isPayment = PAYMENT_KEYWORDS.any { lower.contains(it) }
        if (!isPayment) return

        val amount = extractAmount(combined) ?: return
        if (amount <= 0) return

        val payload = mapOf<String, Any>(
            "packageName" to pkg,
            "title" to title,
            "text" to (if (bigText.isNotEmpty()) bigText else text),
            "amount" to amount
        )
        onPaymentNotification?.invoke(payload)
    }
}
