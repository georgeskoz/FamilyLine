package com.ezetech.familyline.calls

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import com.ezetech.familyline.MainActivity
import com.google.android.gms.tasks.Task
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Rings the phone for incoming calls, whether or not the app is open. The
 * Android half of what `CallKitManager.swift` does, over the same channel.
 *
 * Dart connects calls. While it is not running, this class answers for it:
 * it stops ringing when the caller gives up, and saves a decline.
 *
 * Everything here runs on the main thread.
 */
@SuppressLint("StaticFieldLeak") // Holds only the application context and the live activity.
object CallManager {
    class Call(
        val id: String,
        val callerName: String,
        val video: Boolean,
    ) {
        var answered = false

        /** The microphone is open, so the call may go on in the background. */
        var hasMedia = false
        var timeout: Runnable? = null
        var listener: ListenerRegistration? = null
    }

    private const val TAG = "FamilyLineCalls"

    /** Slightly longer than the caller's 45 second ring, which normally ends it. */
    private const val RING_MS = 50_000L

    private val main = Handler(Looper.getMainLooper())
    private val calls = LinkedHashMap<String, Call>()

    /** Calls already dealt with, so a late push cannot ring for them again. */
    private val finished = HashSet<String>()

    /** Ringing calls whose notification is up. Posting again would ring again. */
    private val posted = HashSet<String>()
    private val observers = HashSet<() -> Unit>()

    private lateinit var context: Context
    private var channel: MethodChannel? = null
    private var dartReady = false
    private val pendingEvents = ArrayList<Map<String, Any>>()
    private var service: CallService? = null
    var mainActivity: MainActivity? = null

    val hasAnsweredCall get() = calls.values.any { it.answered }

    private val ongoing get() = calls.values.firstOrNull { it.answered }

    fun ringingCall(callId: String?): Call? = calls[callId]?.takeUnless { it.answered }

    fun init(context: Context) {
        this.context = context.applicationContext
    }

    fun observe(observer: () -> Unit) = observers.add(observer)

    fun stopObserving(observer: () -> Unit) = observers.remove(observer)

    // Dart

    fun attach(context: Context, messenger: BinaryMessenger) {
        init(context)
        channel =
            MethodChannel(messenger, "familyline/callkit").apply {
                setMethodCallHandler(::handle)
            }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        dartReady = false
        // Dart held the connection, so a call it was running is over.
        calls.values.filter { it.answered }.forEach {
            markEnded(it.id)
            finish(it.id)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val callId = call.argument<String>("callId")
        when (call.method) {
            "ready" -> {
                dartReady = true
                result.success(mapOf("events" to ArrayList(pendingEvents), "token" to null))
                pendingEvents.clear()
                sendToken()
            }
            "report" -> {
                val state =
                    ring(
                        callId ?: return result.error("bad-args", "callId is required", null),
                        call.argument<String>("callerName"),
                        call.argument<Boolean>("video") ?: false,
                        call.argument<Number>("startedAt")?.toLong(),
                    )
                if (state == null) {
                    result.error("notifications-off", "Android may not show the call", null)
                } else {
                    result.success(state)
                }
            }
            "active" -> {
                if (callId != null) {
                    val active =
                        calls.getOrPut(callId) {
                            Call(
                                callId,
                                call.argument<String>("name").orEmpty().ifEmpty { "FamilyLine" },
                                call.argument<Boolean>("video") ?: false,
                            )
                        }
                    stopWaiting(active)
                    active.answered = true
                    active.hasMedia = true
                    sync()
                }
                result.success(null)
            }
            "end" -> {
                if (callId != null) finish(callId)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun send(type: String, callId: String) = send(mapOf("type" to type, "callId" to callId))

    private fun send(event: Map<String, Any>) {
        if (dartReady) channel?.invokeMethod("event", event) else pendingEvents.add(event)
    }

    private fun sendToken() {
        FirebaseMessaging.getInstance().token
            .addOnSuccessListener(::onToken)
            .addOnFailureListener { Log.w(TAG, "no push token", it) }
    }

    /** Without Dart nobody is signed in to save it; "ready" asks again. */
    fun onToken(token: String) {
        if (dartReady) {
            send(mapOf("type" to "token", "token" to token, "environment" to "android"))
        }
    }

    // Calls

    /** A push arrived. */
    fun onPush(callId: String, callerName: String?, video: Boolean, startedAtMs: Long?) {
        if (calls.containsKey(callId)) return
        if (ring(callId, callerName, video, startedAtMs) != "ringing") return
        send("incoming", callId)
        if (!dartReady) markDelivered(callId)
    }

    /** Returns null if this phone does not let the app show notifications. */
    private fun ring(
        callId: String,
        callerName: String?,
        video: Boolean,
        startedAtMs: Long?,
    ): String? {
        if (callId in finished) return "finished"
        if (calls.containsKey(callId)) return "ringing"
        if (!CallNotifications.canRing(context)) return null
        val age = startedAtMs?.let { System.currentTimeMillis() - it } ?: 0
        val call = Call(callId, callerName.orEmpty().ifEmpty { "Family member" }, video)
        calls[callId] = call
        call.timeout =
            Runnable {
                finish(callId)
                // Without Dart there is nothing to forget the call.
                if (dartReady) send("missed", callId)
            }.also { main.postDelayed(it, (RING_MS - age).coerceIn(5_000, RING_MS)) }
        watch(call)
        sync()
        return "ringing"
    }

    /** Stops ringing when the caller hangs up or another phone answers. */
    private fun watch(call: Call) {
        call.listener =
            document(call.id).addSnapshotListener { snapshot, error ->
                if (error != null) {
                    Log.w(TAG, "cannot follow call ${call.id}", error)
                    return@addSnapshotListener
                }
                val status = snapshot?.getString("status") ?: return@addSnapshotListener
                if (status != "ringing" && !call.answered) finish(call.id)
            }
    }

    private fun stopWaiting(call: Call) {
        call.timeout?.let(main::removeCallbacks)
        call.timeout = null
        call.listener?.remove()
        call.listener = null
    }

    fun answer(callId: String) {
        val call = ringingCall(callId) ?: return
        stopWaiting(call)
        call.answered = true
        send("answer", callId)
        mainActivity?.showOverLockScreen(true)
        sync()
    }

    /** The person declined or hung up. Completes when it is saved, if Dart won't. */
    fun hangUp(callId: String): Task<Void>? {
        val known = calls.containsKey(callId)
        finish(callId)
        if (dartReady) {
            if (known) send("end", callId)
            return null
        }
        return markEnded(callId)
    }

    private fun finish(callId: String) {
        finished.add(callId)
        if (!dartReady) pendingEvents.removeAll { it["callId"] == callId }
        val call = calls.remove(callId) ?: return
        stopWaiting(call)
        sync()
        if (!hasAnsweredCall) mainActivity?.showOverLockScreen(false)
    }

    // Firestore, for when Dart is not running

    private fun document(callId: String) =
        FirebaseFirestore.getInstance().collection("callSessions").document(callId)

    private fun markEnded(callId: String) =
        document(callId).update("status", "ended", "endedAt", System.currentTimeMillis())

    private fun markDelivered(callId: String) {
        document(callId).update("deliveredAt", System.currentTimeMillis())
    }

    // Notifications

    /** Makes the notifications and the service match [calls]. */
    private fun sync() {
        val notifications = context.getSystemService(NotificationManager::class.java)
        for (call in calls.values) {
            if (!call.answered && posted.add(call.id)) {
                notifications.notify(
                    CallNotifications.incomingId(call.id),
                    CallNotifications.incoming(context, call),
                )
            }
        }
        val running = service
        if (running != null) {
            // A service that has not started yet does this when it does.
            updateService(running)
        } else if (calls.isNotEmpty()) {
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, CallService::class.java),
                )
            } catch (e: IllegalStateException) {
                // Android refuses this when it delivered the push late. The
                // notification above still rings.
                Log.w(TAG, "no call service", e)
            }
        }
        // After the service, which may have been holding one of these.
        for (callId in posted.filter { ringingCall(it) == null }) {
            posted.remove(callId)
            notifications.cancel(CallNotifications.incomingId(callId))
        }
        observers.toList().forEach { it() }
    }

    private fun updateService(service: CallService) {
        service.show(ongoing ?: calls.values.firstOrNull())
        if (calls.isEmpty()) {
            this.service = null
            service.stop()
        }
    }

    fun onServiceStarted(service: CallService) {
        this.service = service
        updateService(service)
    }

    fun onServiceStopped(service: CallService) {
        if (this.service === service) this.service = null
    }
}
