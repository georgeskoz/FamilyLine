package com.ezetech.familyline.calls

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper

/** Decline and Hang up on a call's notification. */
class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val callId = intent.getStringExtra(CallNotifications.EXTRA_CALL_ID) ?: return
        CallManager.init(context)
        val saving = CallManager.hangUp(callId) ?: return
        // Lets the caller know before Android stops the app again.
        val pending = goAsync()
        var finished = false
        val finish = {
            if (!finished) {
                finished = true
                pending.finish()
            }
        }
        saving.addOnCompleteListener { finish() }
        Handler(Looper.getMainLooper()).postDelayed(finish, 8_000)
    }
}
