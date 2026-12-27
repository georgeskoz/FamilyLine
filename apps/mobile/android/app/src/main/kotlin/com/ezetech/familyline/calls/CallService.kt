package com.ezetech.familyline.calls

import android.Manifest
import android.app.Notification
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Keeps the app awake while a call rings, and keeps the microphone on when the
 * person leaves the app during a call. [CallManager] decides what it shows.
 */
class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        CallManager.init(this)
        CallManager.onServiceStarted(this)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        CallManager.onServiceStopped(this)
        super.onDestroy()
    }

    fun show(call: CallManager.Call?) {
        when {
            call == null ->
                foreground(CallNotifications.ONGOING_ID, CallNotifications.nothing(this))
            call.answered ->
                foreground(
                    CallNotifications.ONGOING_ID,
                    CallNotifications.ongoing(this, call),
                    microphone = call.hasMedia,
                )
            else ->
                foreground(
                    CallNotifications.incomingId(call.id),
                    CallNotifications.incoming(this, call),
                )
        }
    }

    private fun foreground(id: Int, notification: Notification, microphone: Boolean = false) {
        val phoneCall =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL
            } else {
                0
            }
        val mayRecord =
            ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
        if (microphone && mayRecord && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                ServiceCompat.startForeground(
                    this,
                    id,
                    notification,
                    phoneCall or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                )
                return
            } catch (e: Exception) {
                // Android allows the microphone only while the app is on screen.
                Log.w("FamilyLineCalls", "no microphone in the background", e)
            }
        }
        try {
            ServiceCompat.startForeground(this, id, notification, phoneCall)
        } catch (e: Exception) {
            Log.w("FamilyLineCalls", "no call service", e)
        }
    }

    fun stop() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
}
