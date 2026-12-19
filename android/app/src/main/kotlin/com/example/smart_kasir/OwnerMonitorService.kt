package com.example.smart_kasir

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class OwnerMonitorService : Service() {

    companion object {
        const val MONITOR_CHANNEL_ID = "smart_kasir_monitor_bg"
        const val MONITOR_NOTIF_ID = 9001
        const val EXTRA_STORE_NAME = "store_name"
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val storeName = intent?.getStringExtra(EXTRA_STORE_NAME)?.takeIf { it.isNotBlank() } ?: "SMART KASIR"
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
            .setContentTitle("$storeName • Pantau Toko Aktif")
            .setContentText("Notifikasi transaksi, barang & auto-verifikasi QRIS aktif di latar belakang.")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(pendingIntent)
            .build()

        startForeground(MONITOR_NOTIF_ID, notification)
        return START_STICKY
    }

    private fun ensureMonitorChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = nm.getNotificationChannel(MONITOR_CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    MONITOR_CHANNEL_ID,
                    "Pantau Toko & QRIS (Latar Belakang)",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Menjaga notifikasi Owner dan auto-verifikasi QRIS tetap aktif saat layar HP terkunci."
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(ch)
            }
        }
    }
}
