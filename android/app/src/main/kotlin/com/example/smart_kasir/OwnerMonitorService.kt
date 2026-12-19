package com.example.smart_kasir

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

class OwnerMonitorService : Service() {

    companion object {
        const val MONITOR_CHANNEL_ID = "smart_kasir_monitor_bg_v2"
        const val ALERT_CHANNEL_ID = "smart_kasir_owner_alerts"
        const val MONITOR_NOTIF_ID = 9001
        const val EXTRA_STORE_NAME = "store_name"
        const val EXTRA_OWNER_ID = "owner_id"
        const val PREFS_NAME = "smart_kasir_owner_bg"

        val activeAlertIds: MutableSet<Int> = mutableSetOf()
        private var alertSeq: Int = 2000

        fun cancelAllOwnerAlerts(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                for (id in activeAlertIds.toList()) {
                    if (id != MONITOR_NOTIF_ID) {
                        nm.cancel(id)
                    }
                }
                activeAlertIds.clear()
            } catch (_: Exception) {}
        }

        fun showLockScreenAlert(context: Context, title: String, body: String, customId: Int? = null) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    if (nm.getNotificationChannel(ALERT_CHANNEL_ID) == null) {
                        val ch = NotificationChannel(
                            ALERT_CHANNEL_ID,
                            "Notifikasi Aktivitas Toko (Owner)",
                            NotificationManager.IMPORTANCE_HIGH
                        ).apply {
                            description = "Notifikasi real-time transaksi kasir, input barang, perubahan harga, dan QRIS masuk."
                            enableVibration(true)
                            vibrationPattern = longArrayOf(0, 220, 120, 220)
                            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                            setShowBadge(true)
                        }
                        nm.createNotificationChannel(ch)
                    }
                }

                // Bangunkan CPU sebentar agar notifikasi langsung bunyi & tampil di Lock Screen
                try {
                    val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                    val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SmartKasir::NotifWake")
                    wl.acquire(3000L)
                } catch (_: Exception) {}

                val rawId = customId ?: (++alertSeq)
                val safeId = if (rawId == MONITOR_NOTIF_ID) rawId + 1 else rawId

                val launchIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("dismiss_alert_id", safeId)
                }
                val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pendingIntent = PendingIntent.getActivity(context, safeId, launchIntent, pendingFlags)
                val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

                val builder = NotificationCompat.Builder(context, ALERT_CHANNEL_ID)
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setSound(soundUri)
                    .setVibrate(longArrayOf(0, 220, 120, 220))
                    .setAutoCancel(true)
                    .setContentIntent(pendingIntent)

                nm.notify(safeId, builder.build())
                activeAlertIds.add(safeId)
            } catch (_: Exception) {}
        }
    }

    private val scheduler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor()
    private var pollFuture: ScheduledFuture<*>? = null
    private var currentOwnerId: String = ""
    private val seenDocIds: MutableSet<String> = mutableSetOf()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val ownerId = intent?.getStringExtra(EXTRA_OWNER_ID)?.takeIf { it.isNotBlank() }
            ?: prefs.getString("owner_id", "") ?: ""
        val storeName = intent?.getStringExtra(EXTRA_STORE_NAME)?.takeIf { it.isNotBlank() }
            ?: prefs.getString("store_name", "SMART KASIR") ?: "SMART KASIR"

        if (ownerId.isNotBlank()) {
            prefs.edit()
                .putString("owner_id", ownerId)
                .putString("store_name", storeName)
                .apply()
        }

        ensureMonitorChannel()

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val notification: Notification = NotificationCompat.Builder(this, MONITOR_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("$storeName • Layanan Pantau Aktif")
            .setContentText("Berjalan senyap di latar belakang")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setVisibility(NotificationCompat.VISIBILITY_SECRET)
            .setContentIntent(pendingIntent)
            .build()

        startForeground(MONITOR_NOTIF_ID, notification)

        if (ownerId.isNotBlank()) {
            startHttpsPolling(ownerId)
        }

        return START_STICKY
    }

    private fun startHttpsPolling(ownerId: String) {
        if (currentOwnerId == ownerId && pollFuture != null && pollFuture?.isCancelled == false) return
        pollFuture?.cancel(true)
        currentOwnerId = ownerId
        seenDocIds.clear()

        pollFuture = scheduler.scheduleWithFixedDelay(
            { pollActivityLogsOnce(ownerId) },
            1L,
            5L,
            TimeUnit.SECONDS
        )
    }

    private fun pollActivityLogsOnce(ownerId: String) {
        var conn: HttpURLConnection? = null
        try {
            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val lastSeenKey = "last_seen_ms_$ownerId"
            var lastSeenMs = prefs.getLong(lastSeenKey, 0L)

            val endpoint =
                "https://firestore.googleapis.com/v1/projects/smart-kasir-948e8/databases/(default)/documents/stores/$ownerId/activity_logs?orderBy=clientTimeMs%20desc&pageSize=8"
            conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 8000
                readTimeout = 8000
            }
            if (conn.responseCode !in 200..299) return

            val bodyStr = BufferedReader(InputStreamReader(conn.inputStream)).use { it.readText() }
            if (bodyStr.isBlank()) return

            val root = JSONObject(bodyStr)
            val docs = root.optJSONArray("documents") ?: return
            if (docs.length() == 0) return

            data class LogItem(val id: String, val ms: Long, val title: String, val body: String)
            val items = mutableListOf<LogItem>()
            for (i in 0 until docs.length()) {
                val doc = docs.optJSONObject(i) ?: continue
                val fullName = doc.optString("name", "")
                val docId = fullName.substringAfterLast("/")
                val fields = doc.optJSONObject("fields") ?: continue
                val msStr = fields.optJSONObject("clientTimeMs")?.optString("integerValue", "0") ?: "0"
                val ms = msStr.toLongOrNull() ?: 0L
                val title = fields.optJSONObject("title")?.optString("stringValue", "Aktivitas Toko") ?: "Aktivitas Toko"
                val text = fields.optJSONObject("body")?.optString("stringValue", "") ?: ""
                if (docId.isNotEmpty() && ms > 0L) {
                    items.add(LogItem(docId, ms, title, text))
                }
            }

            if (items.isEmpty()) return

            // Pertama kali jalan: tandai log terbaru saat ini agar tidak spam riwayat lama
            if (lastSeenMs == 0L) {
                val maxMs = items.maxOf { it.ms }
                for (it in items) seenDocIds.add(it.id)
                prefs.edit().putLong(lastSeenKey, maxMs).apply()
                return
            }

            // Ambil semua log baru yang lebih baru dari lastSeenMs, urutkan dari paling lama ke terbaru
            val newItems = items
                .filter { it.ms > lastSeenMs && !seenDocIds.contains(it.id) }
                .sortedBy { it.ms }

            if (newItems.isNotEmpty()) {
                var newestMs = lastSeenMs
                for (item in newItems) {
                    seenDocIds.add(item.id)
                    if (item.ms > newestMs) newestMs = item.ms
                    showLockScreenAlert(applicationContext, item.title, item.body)
                }
                prefs.edit().putLong(lastSeenKey, newestMs).apply()
            }
        } catch (_: Exception) {
        } finally {
            try {
                conn?.disconnect()
            } catch (_: Exception) {}
        }
    }

    private fun ensureMonitorChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            try {
                nm.deleteNotificationChannel("smart_kasir_monitor_bg")
            } catch (_: Exception) {}
            if (nm.getNotificationChannel(MONITOR_CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    MONITOR_CHANNEL_ID,
                    "Layanan Latar Belakang (Senyap)",
                    NotificationManager.IMPORTANCE_MIN
                ).apply {
                    description = "Layanan senyap agar notifikasi transaksi & QRIS tetap aktif saat layar terkunci."
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_SECRET
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        try {
            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val ownerId = prefs.getString("owner_id", "") ?: ""
            if (ownerId.isNotBlank()) {
                val restartIntent = Intent(applicationContext, OwnerMonitorRestartReceiver::class.java).apply {
                    action = OwnerMonitorRestartReceiver.ACTION_RESTART_MONITOR
                }
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_ONE_SHOT
                }
                val pi = PendingIntent.getBroadcast(applicationContext, 9109, restartIntent, flags)
                val am = getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
                val triggerAt = System.currentTimeMillis() + 3000L
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
            }
        } catch (_: Exception) {}
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        pollFuture?.cancel(true)
        scheduler.shutdownNow()
        super.onDestroy()
    }
}
