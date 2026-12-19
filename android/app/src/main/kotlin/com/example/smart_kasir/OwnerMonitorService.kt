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
import com.google.firebase.FirebaseApp
import com.google.firebase.firestore.DocumentChange
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.firestore.Query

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
                    wl.acquire(2500L)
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

    private var firestoreListener: ListenerRegistration? = null
    private var currentOwnerId: String = ""
    private var initialSnapshotLoaded: Boolean = false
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
            startNativeFirestoreListener(ownerId)
        }

        return START_STICKY
    }

    private fun startNativeFirestoreListener(ownerId: String) {
        if (currentOwnerId == ownerId && firestoreListener != null) return
        firestoreListener?.remove()
        firestoreListener = null
        currentOwnerId = ownerId
        initialSnapshotLoaded = false
        seenDocIds.clear()

        try {
            if (FirebaseApp.getApps(applicationContext).isEmpty()) {
                FirebaseApp.initializeApp(applicationContext)
            }
            val db = FirebaseFirestore.getInstance()
            firestoreListener = db.collection("stores")
                .document(ownerId)
                .collection("activity_logs")
                .orderBy("clientTimeMs", Query.Direction.DESCENDING)
                .limit(15)
                .addSnapshotListener { snap, err ->
                    if (err != null || snap == null) return@addSnapshotListener

                    if (!initialSnapshotLoaded) {
                        for (doc in snap.documents) {
                            seenDocIds.add(doc.id)
                        }
                        initialSnapshotLoaded = true
                        return@addSnapshotListener
                    }

                    for (change in snap.documentChanges) {
                        if (change.type != DocumentChange.Type.ADDED) continue
                        val doc = change.document
                        if (seenDocIds.contains(doc.id)) continue
                        seenDocIds.add(doc.id)

                        val title = doc.getString("title") ?: "Aktivitas Toko"
                        val body = doc.getString("body") ?: ""
                        showLockScreenAlert(applicationContext, title, body)
                    }
                }
        } catch (_: Exception) {}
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

    override fun onDestroy() {
        firestoreListener?.remove()
        firestoreListener = null
        super.onDestroy()
    }
}
