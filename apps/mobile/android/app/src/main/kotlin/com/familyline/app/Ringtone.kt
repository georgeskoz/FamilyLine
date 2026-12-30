package com.familyline.app

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.provider.Settings
import android.util.Log

/**
 * Plays the phone's own ringtone for as long as a call rings.
 *
 * The notification used to play it, but Android plays a notification's sound
 * only if the person's settings for it allow that, and stops it when they open
 * the notification shade. The phone's silent and Do Not Disturb modes still
 * mute this, as they do for any call.
 */
object Ringtone {
    private const val TAG = "FamilyLineCalls"
    private var player: MediaPlayer? = null

    fun start(context: Context) {
        if (player != null) return
        // Someone who set their ringtone to "None" gets another one: this is
        // the only sign of a call when the phone is out of sight.
        player = play(context, Settings.System.DEFAULT_RINGTONE_URI)
            ?: RingtoneManager.getValidRingtoneUri(context)?.let { play(context, it) }
        if (player == null) Log.w(TAG, "no ringtone to play")
    }

    fun stop() {
        player?.release()
        player = null
    }

    private fun play(context: Context, tone: Uri): MediaPlayer? {
        val player = MediaPlayer()
        return try {
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            player.setDataSource(context, tone)
            player.isLooping = true
            player.prepare()
            player.start()
            player
        } catch (e: Exception) {
            // A missing file, or one this app may not read.
            Log.w(TAG, "could not play $tone", e)
            player.release()
            null
        }
    }
}
