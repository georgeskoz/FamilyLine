package com.ezetech.familyline.calls

import android.os.Handler
import android.os.Looper
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Hears the push that `ringIncomingCall` in `functions/` sends for a call. */
class CallMessagingService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        val callId = data["callId"] ?: return
        onMain {
            CallManager.onPush(
                callId = callId,
                callerName = data["callerName"],
                video = data["type"] == "video",
                startedAtMs = data["startedAt"]?.toLongOrNull(),
            )
        }
    }

    override fun onNewToken(token: String) = onMain { CallManager.onToken(token) }

    /** Android may stop the app as soon as the push is handled, so wait for it. */
    private fun onMain(action: () -> Unit) {
        val done = CountDownLatch(1)
        Handler(Looper.getMainLooper()).post {
            CallManager.init(this)
            try {
                action()
            } finally {
                done.countDown()
            }
        }
        done.await(5, TimeUnit.SECONDS)
    }
}
