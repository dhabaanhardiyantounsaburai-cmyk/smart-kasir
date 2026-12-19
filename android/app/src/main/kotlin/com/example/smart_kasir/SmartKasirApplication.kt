package com.example.smart_kasir

import android.app.Application
import com.onesignal.OneSignal
import com.onesignal.notifications.INotificationClickEvent
import com.onesignal.notifications.INotificationClickListener

class SmartKasirApplication : Application() {
    companion object {
        const val ONESIGNAL_APP_ID = "a1ede7ac-e7e1-48e6-a4e8-87c67ec43b91"

        @Volatile
        var pendingNotificationClick: Map<String, String>? = null

        @Volatile
        var onNotificationClick: ((Map<String, String>) -> Unit)? = null
    }

    override fun onCreate() {
        super.onCreate()
        OneSignal.initWithContext(this, ONESIGNAL_APP_ID)

        OneSignal.Notifications.addClickListener(object : INotificationClickListener {
            override fun onClick(event: INotificationClickEvent) {
                try {
                    val data = event.notification.additionalData
                    val payload = mutableMapOf<String, String>(
                        "title" to (event.notification.title ?: ""),
                        "body" to (event.notification.body ?: ""),
                        "type" to (data?.optString("type", "") ?: ""),
                        "ownerId" to (data?.optString("ownerId", "") ?: ""),
                        "refId" to (data?.optString("refId", "") ?: "")
                    )
                    val listener = onNotificationClick
                    if (listener != null) {
                        listener.invoke(payload)
                    } else {
                        pendingNotificationClick = payload
                    }
                } catch (_: Exception) {}
            }
        })
    }
}
