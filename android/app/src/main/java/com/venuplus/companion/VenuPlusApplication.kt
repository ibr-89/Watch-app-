package com.venuplus.companion

import android.app.Application

class VenuPlusApplication : Application() {

    lateinit var repo: Repository
        private set
    lateinit var bridge: GarminBridge
        private set

    override fun onCreate() {
        super.onCreate()
        repo = Repository(this)
        bridge = GarminBridge(this, repo)
    }
}
