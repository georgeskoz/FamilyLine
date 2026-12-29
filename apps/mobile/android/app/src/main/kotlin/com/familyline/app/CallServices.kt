package com.familyline.app

import android.Manifest
import android.app.Notification
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

private const val TAG = "FamilyLineCalls"

/** Receives the push that `ringIncomingCall` sends, even when the app is closed. */
class CallMessagingService : FirebaseMessagingService() {
    private val main = Handler(Looper.getMainLooper())

    override fun onMessageReceived(message: RemoteMessage) {
        main.post { CallManager.onPush(applicationContext, message.data) }
    }

    override fun onNewToken(token: String) {
        main.post { CallManager.onToken(token) }
    }
}

class DeclineReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        intent.getStringExtra(CallManager.EXTRA_CALL_ID)?.let {
            CallManager.decline(context.applicationContext, it)
        }
    }
}

/** Keeps Android from freezing the app while the phone rings. */
class RingingService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        running = this
        val call = CallManager.ringing
        // Android crashes an app that stops a service it asked for before the
        // service has shown itself, so if the caller hung up first, show and stop.
        val notification = call?.let { CallNotifications.ringing(this, it) }
            ?: CallNotifications.ongoing(this)
        enterForeground(
            CallNotifications.RINGING_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL,
        )
        if (call == null) stopSelf()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = null
        super.onDestroy()
    }

    companion object {
        private var running: Service? = null

        fun start(context: Context, call: CallManager.Call) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, RingingService::class.java))
            } catch (e: IllegalStateException) {
                // Android refuses when it has slowed our pushes down. The phone
                // can still ring, with less protection from being frozen.
                Log.w(TAG, "ringing without a service", e)
                try {
                    NotificationManagerCompat.from(context)
                        .notify(CallNotifications.RINGING_ID, CallNotifications.ringing(context, call))
                } catch (e: SecurityException) {
                    Log.w(TAG, "notifications are off", e)
                }
            }
        }

        fun stop(context: Context) {
            running?.stopSelf()
            NotificationManagerCompat.from(context).cancel(CallNotifications.RINGING_ID)
        }
    }
}

/** Android mutes the microphone of an app that is not on screen without this. */
class OngoingCallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        running = this
        enterForeground(
            CallNotifications.ONGOING_ID,
            CallNotifications.ongoing(this),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
        )
        if (!wanted) stopSelf()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = null
        super.onDestroy()
    }

    companion object {
        private var running: Service? = null

        /** The call can end before the service has started. */
        private var wanted = false

        fun start(context: Context) {
            val allowed = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO)
            if (allowed != PackageManager.PERMISSION_GRANTED) return
            wanted = true
            try {
                ContextCompat.startForegroundService(
                    context, Intent(context, OngoingCallService::class.java),
                )
            } catch (e: IllegalStateException) {
                Log.w(TAG, "the microphone will stop with the screen off", e)
            }
        }

        fun stop() {
            wanted = false
            running?.stopSelf()
        }
    }
}

private fun Service.enterForeground(id: Int, notification: Notification, type: Int) {
    try {
        ServiceCompat.startForeground(
            this, id, notification, if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) type else 0,
        )
    } catch (e: RuntimeException) {
        Log.w(TAG, "could not stay in the foreground", e)
        stopSelf()
    }
}
