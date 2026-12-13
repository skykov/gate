package xyz.gate.vpn

import android.app.Application

class GateApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        UiProcessReclaimer.install(this)
    }
}
