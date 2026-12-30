package com.familyline.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Bundle
import android.view.View
import android.widget.TextView

/** The full-screen ringing screen, also over the lock screen. */
class IncomingCallActivity : Activity() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(AppLanguage.words(base))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val call = CallManager.ringing
        if (call == null) {
            finish()
            return
        }
        CallManager.ringingActivity = this
        CallManager.showOverLockScreen(this, true)
        volumeControlStream = AudioManager.STREAM_RING
        setContentView(R.layout.incoming_call)
        findViewById<TextView>(R.id.caller).text = call.callerName
        findViewById<TextView>(R.id.kind).text = CallNotifications.describe(this, call)
        findViewById<View>(R.id.decline).setOnClickListener {
            CallManager.decline(applicationContext, call.id)
        }
        for ((button, reply) in listOf(R.id.coming to "coming", R.id.later to "later")) {
            findViewById<View>(button).setOnClickListener {
                CallManager.decline(applicationContext, call.id, reply)
            }
        }
        findViewById<View>(R.id.answer).setOnClickListener {
            startActivity(CallNotifications.answerIntent(this, call.id))
        }
    }

    override fun onDestroy() {
        if (CallManager.ringingActivity === this) CallManager.ringingActivity = null
        super.onDestroy()
    }

    companion object {
        fun intent(context: Context, call: CallManager.Call): Intent =
            Intent(context, IncomingCallActivity::class.java)
                .putExtra(CallManager.EXTRA_CALL_ID, call.id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
    }
}
