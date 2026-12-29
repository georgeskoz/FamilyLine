package com.familyline.app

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

object CallNotifications {
    const val RINGING_ID = 4201
    const val ONGOING_ID = 4202

    private const val RINGING_CHANNEL = "incoming_calls"
    private const val ONGOING_CHANNEL = "ongoing_calls"

    fun canRing(context: Context): Boolean {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return false
        createChannels(context)
        val channel = manager.getNotificationChannelCompat(RINGING_CHANNEL)
        return channel == null || channel.importance != NotificationManagerCompat.IMPORTANCE_NONE
    }

    private fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val ringing = NotificationChannel(
            RINGING_CHANNEL, "Incoming calls", NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Rings when someone calls you"
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            enableVibration(true)
            vibrationPattern = VIBRATION
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        val ongoing = NotificationChannel(
            ONGOING_CHANNEL, "Call in progress", NotificationManager.IMPORTANCE_LOW,
        )
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannels(listOf(ringing, ongoing))
    }

    fun ringing(context: Context, call: CallManager.Call): Notification {
        createChannels(context)
        val screen = PendingIntent.getActivity(
            context, 0, IncomingCallActivity.intent(context, call), FLAGS,
        )
        val answer = PendingIntent.getActivity(context, 1, answerIntent(context, call.id), FLAGS)
        val decline = PendingIntent.getBroadcast(
            context,
            2,
            Intent(context, DeclineReceiver::class.java)
                .setAction(CallManager.ACTION_DECLINE)
                .putExtra(CallManager.EXTRA_CALL_ID, call.id),
            FLAGS,
        )
        val caller = Person.Builder().setName(call.callerName).setImportant(true).build()
        return NotificationCompat.Builder(context, RINGING_CHANNEL)
            .setSmallIcon(R.drawable.ic_call)
            .setContentTitle(call.callerName)
            .setContentText(describe(call))
            .setStyle(
                NotificationCompat.CallStyle.forIncomingCall(caller, decline, answer)
                    .setIsVideo(call.video),
            )
            .addPerson(caller)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            // Used before Android 8, which has no channels.
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .setVibrate(VIBRATION)
            .setContentIntent(screen)
            .setFullScreenIntent(screen, true)
            .setOngoing(true)
            .build()
            // Keep ringing until it is answered, declined or taken away.
            .apply { flags = flags or Notification.FLAG_INSISTENT }
    }

    fun ongoing(context: Context): Notification {
        createChannels(context)
        val open = PendingIntent.getActivity(
            context,
            3,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            FLAGS,
        )
        return NotificationCompat.Builder(context, ONGOING_CHANNEL)
            .setSmallIcon(R.drawable.ic_call)
            .setContentTitle("FamilyLine call")
            .setContentText("Tap to go back to your call")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    fun describe(call: CallManager.Call) =
        if (call.video) "Incoming video call" else "Incoming voice call"

    fun answerIntent(context: Context, callId: String): Intent =
        Intent(context, MainActivity::class.java)
            .setAction(CallManager.ACTION_ANSWER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra(CallManager.EXTRA_CALL_ID, callId)

    private const val FLAGS = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    private val VIBRATION = longArrayOf(0, 1000, 1000)
}
