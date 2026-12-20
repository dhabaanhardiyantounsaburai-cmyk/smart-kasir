package com.example.smart_kasir

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import kotlin.math.abs

class QrisNotificationListener : NotificationListenerService() {

    companion object {
        const val PREFS_NAME = "smart_kasir_qris_bg"
        const val KEY_OWNER_ID = "owner_id"
        const val KEY_ENABLED = "enabled"
        const val KEY_LAST_LOG = "last_qris_log"

        @Volatile
        var onPaymentNotification: ((Map<String, Any>) -> Unit)? = null

        private val bgExecutor = Executors.newSingleThreadExecutor()

        private val MERCHANT_PACKAGE_HINTS = listOf(
            "gojek", "gopay", "gobiz", "dana", "ovo", "shopee", "airpay",
            "bca", "bri", "brimo", "mandiri", "livin", "bni", "wondr",
            "seabank", "linkaja", "jago", "bsi", "cimb", "permata", "qris", "merchant"
        )

        private val PAYMENT_KEYWORDS = listOf(
            "qris", "pembayaran", "bayar", "diterima", "terima", "berhasil", "sukses",
            "masuk", "saldo", "transaksi", "uang", "dapat", "transfer", "lunas",
            "gopay", "gobiz", "gojek", "dana", "ovo", "shopeepay", "linkaja",
            "bca", "mybca", "bri", "brimo", "mandiri", "livin", "bni", "wondr",
            "seabank", "jago", "blu", "bsi", "cimb", "permata", "merchant"
        )

        private val RUPIAH_REGEX = Regex(
            """(?:rp\.?\s*|idr\s*)(\d{1,3}(?:[.,]\d{3})+|\d+)(?:[.,]\d{2})?""",
            RegexOption.IGNORE_CASE
        )

        private val FALLBACK_THOUSAND_REGEX = Regex("""\b(\d{1,3}(?:\.\d{3})+)\b""")

        fun extractAmount(text: String, isKnownMerchantPkg: Boolean): Long? {
            val match = RUPIAH_REGEX.find(text)
            if (match != null) {
                val digits = match.groupValues[1].replace(".", "").replace(",", "")
                return digits.toLongOrNull()
            }
            if (isKnownMerchantPkg) {
                val fb = FALLBACK_THOUSAND_REGEX.find(text)
                if (fb != null) {
                    val digits = fb.groupValues[1].replace(".", "")
                    return digits.toLongOrNull()
                }
            }
            return null
        }

        private fun formatRupiah(amount: Long): String {
            val nf = NumberFormat.getInstance(Locale("id", "ID"))
            return "Rp ${nf.format(amount)}"
        }

        private fun nowClock(): String {
            return SimpleDateFormat("HH:mm:ss", Locale.getDefault()).format(Date())
        }

        private fun saveLog(context: Context, msg: String) {
            try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(KEY_LAST_LOG, "[${nowClock()}] $msg")
                    .apply()
            } catch (_: Exception) {}
        }

        private fun parseIsoTimeMs(iso: String): Long {
            if (iso.isBlank()) return System.currentTimeMillis()
            return try {
                val cleaned = iso.replace(Regex("""\.\d+Z$"""), "Z")
                val sdf = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
                sdf.timeZone = TimeZone.getTimeZone("UTC")
                sdf.parse(cleaned)?.time ?: System.currentTimeMillis()
            } catch (_: Exception) {
                System.currentTimeMillis()
            }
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

        val pkgLower = pkg.lowercase()
        val textLower = combined.lowercase()
        val isKnownMerchantPkg = MERCHANT_PACKAGE_HINTS.any { pkgLower.contains(it) }
        val isPayment = isKnownMerchantPkg || PAYMENT_KEYWORDS.any { textLower.contains(it) }
        if (!isPayment) return

        val amount = extractAmount(combined, isKnownMerchantPkg) ?: return
        if (amount <= 0) return

        val source = title.ifBlank { pkg }
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean(KEY_ENABLED, false)
        val ownerId = prefs.getString(KEY_OWNER_ID, "") ?: ""

        if (!enabled || ownerId.isBlank()) {
            saveLog(applicationContext, "Terbaca $source (${formatRupiah(amount)}), tapi saklar Jembatan QRIS belum ON.")
            return
        }

        // SELALU verifikasi langsung secara Native via Firestore REST agar 100% jalan meski layar HP terkunci / background / Clear RAM!
        saveLog(applicationContext, "Menerima notif $source: ${formatRupiah(amount)} → mencocokkan tagihan kasir...")
        bgExecutor.execute {
            verifyPendingQrisNative(ownerId, amount, source)
        }
    }

    private fun verifyPendingQrisNative(ownerId: String, amount: Long, source: String) {
        var getConn: HttpURLConnection? = null
        var patchConn: HttpURLConnection? = null
        try {
            val listUrl =
                "https://firestore.googleapis.com/v1/projects/smart-kasir-948e8/databases/(default)/documents/stores/$ownerId/qris_pending?pageSize=25"
            getConn = (URL(listUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 8000
                readTimeout = 8000
            }
            if (getConn.responseCode !in 200..299) {
                saveLog(applicationContext, "Gagal cek tagihan kasir (HTTP ${getConn.responseCode}).")
                return
            }

            val respStr = BufferedReader(InputStreamReader(getConn.inputStream)).use { it.readText() }
            if (respStr.isBlank()) return

            val root = JSONObject(respStr)
            val docs = root.optJSONArray("documents")
            if (docs == null || docs.length() == 0) {
                saveLog(applicationContext, "$source (${formatRupiah(amount)}) terbaca, tapi tidak ada tagihan QRIS menunggu di kasir.")
                return
            }

            val nowMs = System.currentTimeMillis()
            var matchedDocName: String? = null
            var latestMatchedMs = 0L

            for (i in 0 until docs.length()) {
                val doc = docs.optJSONObject(i) ?: continue
                val docName = doc.optString("name", "")
                val fields = doc.optJSONObject("fields") ?: continue
                val status = fields.optJSONObject("status")?.optString("stringValue", "") ?: ""
                if (status != "pending") continue

                val amtObj = fields.optJSONObject("amount") ?: continue
                val pendingAmt = when {
                    amtObj.has("doubleValue") -> amtObj.optDouble("doubleValue", 0.0)
                    amtObj.has("integerValue") -> amtObj.optString("integerValue", "0").toDoubleOrNull() ?: 0.0
                    else -> 0.0
                }
                if (abs(pendingAmt - amount.toDouble()) >= 1.0) continue

                val createTimeStr = doc.optString("createTime", "")
                val createdMs = parseIsoTimeMs(createTimeStr)
                val ageMinutes = (nowMs - createdMs) / 60000L
                if (ageMinutes <= 20 && createdMs >= latestMatchedMs) {
                    latestMatchedMs = createdMs
                    matchedDocName = docName
                }
            }

            if (matchedDocName == null) {
                saveLog(applicationContext, "$source (${formatRupiah(amount)}) terbaca, tapi nominal tidak cocok dengan tagihan QRIS aktif.")
                return
            }

            val patchUrl =
                "https://firestore.googleapis.com/v1/$matchedDocName?updateMask.fieldPaths=status&updateMask.fieldPaths=verifiedBy"
            val patchBody = JSONObject().apply {
                put("fields", JSONObject().apply {
                    put("status", JSONObject().put("stringValue", "paid"))
                    put("verifiedBy", JSONObject().put("stringValue", "$source (Auto)"))
                })
            }

            patchConn = (URL(patchUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                setRequestProperty("X-HTTP-Method-Override", "PATCH")
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                doOutput = true
                connectTimeout = 8000
                readTimeout = 8000
            }
            OutputStreamWriter(patchConn.outputStream, Charsets.UTF_8).use {
                it.write(patchBody.toString())
                it.flush()
            }

            if (patchConn.responseCode in 200..299) {
                saveLog(applicationContext, "✅ BERHASIL! $source (${formatRupiah(amount)}) → Kasir otomatis LUNAS!")
                OwnerMonitorService.showLockScreenAlert(
                    applicationContext,
                    "✅ QRIS Terverifikasi Otomatis",
                    "Pembayaran ${formatRupiah(amount)} dari $source cocok! Kasir otomatis LUNAS & cetak struk."
                )
            } else {
                saveLog(applicationContext, "Gagal update LUNAS (HTTP ${patchConn.responseCode}).")
            }
        } catch (e: Exception) {
            saveLog(applicationContext, "Error koneksi QRIS: ${e.message}")
        } finally {
            try { getConn?.disconnect() } catch (_: Exception) {}
            try { patchConn?.disconnect() } catch (_: Exception) {}
        }
    }
}
