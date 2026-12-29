package com.familyline.app

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    /** A call may have started Flutter already, before there was a screen. */
    override fun provideFlutterEngine(context: Context): FlutterEngine = CallManager.engine(context)

    override fun onCreate(savedInstanceState: Bundle?) {
        CallManager.mainActivity = this
        super.onCreate(savedInstanceState)
        // A restarted screen keeps its old intent; that call was answered already.
        if (savedInstanceState == null) answerFrom(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        answerFrom(intent)
    }

    /** After super, so that Dart can ask for the microphone on this screen. */
    private fun answerFrom(intent: Intent) {
        if (intent.action == CallManager.ACTION_ANSWER) {
            intent.getStringExtra(CallManager.EXTRA_CALL_ID)?.let { CallManager.answer(this, it) }
        }
    }

    override fun onDestroy() {
        if (CallManager.mainActivity === this) CallManager.mainActivity = null
        super.onDestroy()
    }
}
