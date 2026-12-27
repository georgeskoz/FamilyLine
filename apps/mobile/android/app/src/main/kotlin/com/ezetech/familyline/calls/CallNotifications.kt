package com.ezetech.familyline.calls

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import com.ezetech.familyline.R

object CallNotifications {
    /** Android keeps a channel's sound for good, so a new sound needs a new id. */
    private const val INCOMING_CHANNEL = "incoming_calls"
    private const val ONGOING_CHANNEL = "ongoing_calls"
    const val ONGOING_ID = 4201

    fun incomingId(callId: String) = callId.hashCode()

    fun canRing(context: Context): Boolean {
        createChannels(context)
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val channel =
            context.getSystemService(NotificationManager::class.java)
                .getNotificationChannel(INCOMING_CHANNEL)
        return channel == null || channel.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val incoming =
            NotificationChannel(
                INCOMING_CHANNEL,
                "Incoming calls",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Rings when someone in your family calls"
                setSound(
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 1000, 1000)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        val ongoing =
            NotificationChannel(
                ONGOING_CHANNEL,
                "Calls in progress",
                NotificationManager.IMPORTANCE_LOW,
            )
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannels(listOf(incoming, ongoing))
    }

    /** Shows over the lock screen, or as a banner while the phone is in use. */
    fun incoming(context: Context, call: CallManager.Call): Notification {
        val screen = incomingScreen(context, call.id, answer = false)
        return builder(context, INCOMING_CHANNEL)
            .setContentTitle(call.callerName)
            .setContentText(if (call.video) "Incoming video call" else "Incoming voice call")
            .setContentIntent(screen)
            .setFullScreenIntent(screen, true)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .setVibrate(longArrayOf(0, 1000, 1000))
            .setOnlyAlertOnce(true)
            .setTimeoutAfter(60_000)
            .setStyle(
                NotificationCompat.CallStyle.forIncomingCall(
                    person(call),
                    hangUp(context, call.id),
                    incomingScreen(context, call.id, answer = true),
                ).setIsVideo(call.video),
            ).build()
            // Keeps ringing until it is answered, declined or taken away.
            .apply { flags = flags or Notification.FLAG_INSISTENT }
    }

    fun ongoing(context: Context, call: CallManager.Call): Notification =
        builder(context, ONGOING_CHANNEL)
            .setContentTitle(call.callerName)
            .setContentText("Call in progress")
            .setContentIntent(openApp(context))
            .setUsesChronometer(true)
            .setStyle(
                NotificationCompat.CallStyle.forOngoingCall(person(call), hangUp(context, call.id)),
            ).build()

    /** For a service that starts after its call is already over. */
    fun nothing(context: Context): Notification =
        builder(context, ONGOING_CHANNEL).setContentTitle("FamilyLine").build()

    private fun builder(context: Context, channel: String): NotificationCompat.Builder {
        createChannels(context)
        return NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ContextCompat.getColor(context, R.color.call_background))
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setOngoing(true)
    }

    private fun person(call: CallManager.Call) =
        Person.Builder().setName(call.callerName).setImportant(true).build()

    private const val PENDING_FLAGS =
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

    private fun incomingScreen(context: Context, callId: String, answer: Boolean) =
        PendingIntent.getActivity(
            context,
            31 * callId.hashCode() + if (answer) 1 else 0,
            IncomingCallActivity.intent(context, callId, answer),
            PENDING_FLAGS,
        )

    private fun hangUp(context: Context, callId: String) =
        PendingIntent.getBroadcast(
            context,
            callId.hashCode(),
            Intent(context, CallActionReceiver::class.java).putExtra(EXTRA_CALL_ID, callId),
            PENDING_FLAGS,
        )

    private fun openApp(context: Context): PendingIntent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 0, it, PENDING_FLAGS)
        }

    const val EXTRA_CALL_ID = "callId"
}
