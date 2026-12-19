package com.example.smart_kasir

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class OwnerMonitorRestartReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_RESTART_MONITOR = "com.ryustudio.smartkasir.RESTART_MONITOR"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        try {
            val prefs = context.getSharedPreferences(OwnerMonitorService.PREFS_NAME, Context.MODE_PRIVATE)
            val ownerId = prefs.getString("owner_id", "") ?: ""
            val storeName = prefs.getString("store_name", "SMART KASIR") ?: "SMART KASIR"
            if (ownerId.isBlank()) return

            val svcIntent = Intent(context, OwnerMonitorService::class.java).apply {
                putExtra(OwnerMonitorService.EXTRA_OWNER_ID, ownerId)
                putExtra(OwnerMonitorService.EXTRA_STORE_NAME, storeName)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(svcIntent)
            } else {
                context.startService(svcIntent)
            }
        } catch (_: Exception) {}
    }
}
