package com.example.smart_kasir

import android.app.Application
import com.onesignal.OneSignal

class SmartKasirApplication : Application() {
    companion object {
        const val ONESIGNAL_APP_ID = "a1ede7ac-e7e1-48e6-a4e8-87c67ec43b91"
    }

    override fun onCreate() {
        super.onCreate()
        OneSignal.initWithContext(this, ONESIGNAL_APP_ID)
    }
}
