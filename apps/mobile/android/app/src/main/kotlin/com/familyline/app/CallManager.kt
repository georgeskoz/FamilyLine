package com.familyline.app

import android.annotation.SuppressLint
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Rings the phone for incoming calls, whether or not the app is open.
 *
 * The Android side of what CallKitManager.swift does on iPhones, over the same
 * `familyline/callkit` channel. Ringing starts here and never waits for Dart.
 * Dart connects the call, and is told what the person did through events,
 * which are kept until it is listening. Everything runs on the main thread.
 */
@SuppressLint("StaticFieldLeak") // The activities clear themselves in onDestroy.
object CallManager {
    const val ACTION_ANSWER = "com.familyline.app.ANSWER"
    const val ACTION_DECLINE = "com.familyline.app.DECLINE"
    const val EXTRA_CALL_ID = "callId"

    private const val TAG = "FamilyLineCalls"
    private const val ENGINE = "main"

    /** Slightly longer than the caller's 45 second ring, which normally ends it. */
    private const val RING_MS = 50_000L
    private const val ENGINE_DELAY_MS = 1_000L

    data class Call(val id: String, val callerName: String, val video: Boolean)

    /** Who is calling, in this phone's language. */
    private fun label(context: Context, data: Map<String, String>): String {
        // Only pushes for calls from outside the family have the name by itself.
        val outsider = data["outsiderName"] ?: return data["callerName"].orEmpty()
        val words = AppLanguage.words(context)
        return words.getString(
            R.string.not_in_your_family, outsider.ifEmpty { words.getString(R.string.someone) },
        )
    }

    var mainActivity: Activity? = null
    var ringingActivity: Activity? = null

    /** The call the phone is ringing for. */
    var ringing: Call? = null
        private set

    private val handler = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var dartReady = false
    private val pendingEvents = mutableListOf<Map<String, Any>>()
    private var token: String? = null

    /** The call answered here, which may show over the lock screen. */
    private var answered: String? = null

    /** Calls already dealt with, so a late push cannot ring for them again. */
    private val finished = mutableSetOf<String>()

    // region Dart

    /** The one Flutter engine, started for the first screen or the first push. */
    fun engine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get(ENGINE)?.let { return it }
        val app = context.applicationContext
        val engine = FlutterEngine(app)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "familyline/callkit").apply {
            setMethodCallHandler { call, result -> handle(app, call, result) }
        }
        AppLanguage.attach(app, engine.dartExecutor.binaryMessenger)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        cache.put(ENGINE, engine)
        return engine
    }

    private fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ready" -> {
                dartReady = true
                val events = pendingEvents.toList()
                pendingEvents.clear()
                result.success(mapOf("events" to events, "token" to token?.let(::tokenInfo)))
                if (token == null) fetchToken()
            }
            "report" -> {
                val callId = call.argument<String>("callId")
                if (callId == null) {
                    result.error("bad-args", "callId is required", null)
                } else if (callId in finished) {
                    result.success("finished")
                } else if (
                    ring(
                        context,
                        Call(
                            id = callId,
                            callerName = call.argument<String>("callerName").orEmpty(),
                            video = call.argument<Boolean>("video") ?: false,
                        ),
                        call.argument<Number>("startedAt")?.toLong(),
                    )
                ) {
                    result.success("ringing")
                } else {
                    result.error("cannot-ring", "Notifications are off or another call is ringing", null)
                }
            }
            "end" -> {
                call.argument<String>("callId")?.let { finish(context, it) }
                result.success(null)
            }
            "holdMicrophone" -> {
                OngoingCallService.start(context)
                result.success(null)
            }
            "releaseMicrophone" -> {
                OngoingCallService.stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun send(event: Map<String, Any>) {
        val channel = channel
        if (dartReady && channel != null) {
            channel.invokeMethod("event", event)
        } else {
            pendingEvents += event
        }
    }

    private fun tokenInfo(token: String) = mapOf("token" to token, "environment" to "android")

    private fun fetchToken() {
        try {
            FirebaseMessaging.getInstance().token
                .addOnSuccessListener(::onToken)
                .addOnFailureListener { Log.w(TAG, "no push token", it) }
        } catch (e: IllegalStateException) {
            Log.w(TAG, "Firebase is not set up", e)
        }
    }

    fun onToken(token: String) {
        this.token = token
        // Before Dart is ready, "ready" returns the token instead.
        if (dartReady) send(mapOf("type" to "token") + tokenInfo(token))
    }

    // endregion

    // region Calls

    fun onPush(context: Context, data: Map<String, String>) {
        val callId = data["callId"] ?: return
        if (callId in finished || ringing?.id == callId || answered == callId) return
        val call = Call(callId, label(context, data), data["type"] == "video")
        if (!ring(context, call, data["startedAt"]?.toLongOrNull())) return
        send(mapOf("type" to "incoming", "callId" to callId))
        // Dart tells the caller this phone is ringing, and stops it if they hang up.
        // Starting it holds up the main thread, so let the ringing screen draw first.
        handler.postDelayed({ engine(context) }, ENGINE_DELAY_MS)
    }

    /** False if the phone cannot ring, or already rings for someone else. */
    private fun ring(context: Context, call: Call, startedAtMs: Long?): Boolean {
        ringing?.let { return it.id == call.id }
        if (!CallNotifications.canRing(context)) return false
        val named = if (call.callerName.isEmpty()) {
            call.copy(callerName = AppLanguage.words(context).getString(R.string.family_member))
        } else {
            call
        }
        ringing = named
        RingingService.start(context, named)
        Ringtone.start(context)
        if (mainActivity?.hasWindowFocus() == true) {
            // Android shows only a banner over an app that is in use.
            context.startActivity(IncomingCallActivity.intent(context, named))
        }

        val age = startedAtMs?.let { System.currentTimeMillis() - it } ?: 0
        handler.postDelayed({
            if (ringing?.id == call.id) {
                finish(context, call.id)
                send(mapOf("type" to "missed", "callId" to call.id))
            }
        }, (RING_MS - age).coerceIn(5_000, RING_MS))
        return true
    }

    /** Called once the app's screen is up, which Android needs for the microphone. */
    fun answer(context: Context, callId: String) {
        if (ringing?.id != callId) return
        answered = callId
        showOverLockScreen(true)
        stopRinging(context)
        send(mapOf("type" to "answer", "callId" to callId))
    }

    /** With a [reply], "coming" or "later", Dart also tells the caller why. */
    fun decline(context: Context, callId: String, reply: String? = null) {
        if (ringing?.id != callId) return
        finish(context, callId)
        send(
            if (reply == null) {
                mapOf("type" to "end", "callId" to callId)
            } else {
                mapOf("type" to "reply", "callId" to callId, "reply" to reply)
            },
        )
    }

    private fun finish(context: Context, callId: String) {
        finished += callId
        if (ringing?.id == callId) stopRinging(context)
        if (answered == callId) {
            answered = null
            showOverLockScreen(false)
        }
    }

    private fun stopRinging(context: Context) {
        ringing = null
        Ringtone.stop()
        RingingService.stop(context)
        ringingActivity?.finish()
    }

    /** Only during a call: the rest of the app stays behind the lock. */
    private fun showOverLockScreen(show: Boolean) {
        mainActivity?.let { showOverLockScreen(it, show) }
    }

    fun showOverLockScreen(activity: Activity, show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            activity.setShowWhenLocked(show)
            activity.setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) activity.window.addFlags(flags) else activity.window.clearFlags(flags)
        }
        if (!show) {
            val keyguard = activity.getSystemService(KeyguardManager::class.java)
            if (keyguard.isKeyguardLocked) activity.moveTaskToBack(true)
        }
    }

    // endregion
}
