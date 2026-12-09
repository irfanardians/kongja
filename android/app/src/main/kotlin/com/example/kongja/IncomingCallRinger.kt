package com.kongja.apps

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONObject

/** An incoming call read from a `telephone_ringing` / `video_ringing` push. */
data class IncomingCall(
    val roomId: String,
    val isVideo: Boolean,
    val callerName: String,
    val callerAvatar: String,
    /** When the ringing stops, in [System.currentTimeMillis] time. */
    val ringUntil: Long,
    /** Declines this call without the saved login, which may have expired. */
    val rejectToken: String = "",
) {
    val isTest: Boolean get() = roomId.startsWith("test-")

    fun toExtras(): Bundle = Bundle().apply {
        putString(EXTRA_ROOM_ID, roomId)
        putBoolean(EXTRA_IS_VIDEO, isVideo)
        putString(EXTRA_CALLER_NAME, callerName)
        putString(EXTRA_CALLER_AVATAR, callerAvatar)
        putLong(EXTRA_RING_UNTIL, ringUntil)
        putString(EXTRA_REJECT_TOKEN, rejectToken)
    }

    companion object {
        const val EXTRA_ROOM_ID = "kongja.room_id"
        const val EXTRA_IS_VIDEO = "kongja.is_video"
        const val EXTRA_CALLER_NAME = "kongja.caller_name"
        const val EXTRA_CALLER_AVATAR = "kongja.caller_avatar"
        const val EXTRA_RING_UNTIL = "kongja.ring_until"
        const val EXTRA_REJECT_TOKEN = "kongja.reject_token"

        /** The longest a call rings, like the server's missed-call timer. */
        private const val DEFAULT_RING_MS = 45_000L

        fun fromExtras(extras: Bundle?): IncomingCall? {
            val roomId = extras?.getString(EXTRA_ROOM_ID).orEmpty()
            if (roomId.isEmpty()) {
                return null
            }
            return IncomingCall(
                roomId = roomId,
                isVideo = extras!!.getBoolean(EXTRA_IS_VIDEO),
                callerName = extras.getString(EXTRA_CALLER_NAME).orEmpty(),
                callerAvatar = extras.getString(EXTRA_CALLER_AVATAR).orEmpty(),
                ringUntil = extras.getLong(EXTRA_RING_UNTIL),
                rejectToken = extras.getString(EXTRA_REJECT_TOKEN).orEmpty(),
            )
        }

        /**
         * Reads the push data, which arrives as string extras. Null for other
         * pushes and for a ring that is already over.
         */
        fun fromPush(data: Bundle, now: Long = System.currentTimeMillis()): IncomingCall? {
            val type = data.getString("type").orEmpty()
            if (type != "telephone_ringing" && type != "video_ringing") {
                return null
            }
            val roomId = data.getString("room_id").orEmpty().trim()
            if (roomId.isEmpty()) {
                return null
            }
            var name = ""
            var avatar = ""
            try {
                val caller = JSONObject(data.getString("caller") ?: "{}")
                name = caller.optString("display_name").trim()
                avatar = caller.optString("avatar_url").trim()
            } catch (_: Exception) {
                // No caller details: show a plain "User".
            }
            // The server counts the seconds left, so a wrong phone clock
            // does not matter.
            val left = data.getString("ring_remaining_seconds")?.toDoubleOrNull()
                ?.let { (it * 1000).toLong() }
                ?: DEFAULT_RING_MS
            if (left <= 0) {
                return null
            }
            return IncomingCall(
                roomId = roomId,
                isVideo = type == "video_ringing",
                callerName = name.ifEmpty { "User" },
                callerAvatar = avatar,
                ringUntil = now + minOf(left, DEFAULT_RING_MS),
                rejectToken = data.getString("reject_token").orEmpty(),
            )
        }
    }
}

/**
 * Rings the phone for an incoming call with Android's own tools, without
 * Flutter: a call notification with the phone's ringtone that opens the
 * full-screen [IncomingCallActivity], also on the lock screen. Works while
 * the app is closed because [CallPushReceiver] runs it straight from the
 * push, like WhatsApp.
 */
object IncomingCallRinger {
    const val ACTION_ANSWER = "com.kongja.apps.ANSWER_CALL"
    const val ACTION_DECLINE = "com.kongja.apps.DECLINE_CALL"

    /** Sent inside the app to close [IncomingCallActivity]. */
    const val ACTION_RING_STOPPED = "com.kongja.apps.RING_STOPPED"

    private const val CHANNEL_ID = "kongja_incoming_call_v1"
    private const val MISSED_CHANNEL_ID = "kongja_missed_call_v1"
    private const val PREFS = "kongja_incoming_calls"

    fun notificationId(roomId: String): Int = ("ring:$roomId").hashCode()

    private fun missedId(roomId: String): Int = ("missed:$roomId").hashCode()

    /** [avatar]: the caller's round photo, when it could be loaded. */
    fun show(context: Context, call: IncomingCall, avatar: Bitmap? = null) {
        val app = context.applicationContext
        createChannels(app)
        // Remember it, to tell a missed call from a declined one later.
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(call.roomId, call.callerName)
            .apply()

        val fullScreen = PendingIntent.getActivity(
            app,
            notificationId(call.roomId),
            IncomingCallActivity.intent(app, call),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val answer = PendingIntent.getActivity(
            app,
            notificationId(call.roomId) + 1,
            answerIntent(app, call),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val decline = PendingIntent.getBroadcast(
            app,
            notificationId(call.roomId) + 2,
            Intent(app, CallActionReceiver::class.java)
                .setAction(ACTION_DECLINE)
                .putExtras(call.toExtras()),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val caller = Person.Builder()
            .setName(call.callerName)
            .setImportant(true)
            .apply { avatar?.let { setIcon(IconCompat.createWithBitmap(it)) } }
            .build()
        val ringFor = (call.ringUntil - System.currentTimeMillis()).coerceAtLeast(1_000L)
        val builder = NotificationCompat.Builder(app, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_kongja)
            .setContentTitle(call.callerName)
            .setContentText(
                if (call.isVideo) "Video call masuk · Kongja" else "Panggilan suara masuk · Kongja",
            )
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setTimeoutAfter(ringFor)
            .setContentIntent(fullScreen)
            .setFullScreenIntent(fullScreen, true)
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .setVibrate(longArrayOf(0, 1000, 1000))
            .apply { avatar?.let { setLargeIcon(it) } }
            // A video call shows the camera on the answer button.
            .setStyle(
                NotificationCompat.CallStyle.forIncomingCall(caller, decline, answer)
                    .setIsVideo(call.isVideo),
            )

        val notification = try {
            builder.build()
        } catch (_: Exception) {
            // Some phones refuse the call style: plain buttons instead.
            builder.setStyle(null)
                .addAction(0, "Tolak", decline)
                .addAction(0, "Angkat", answer)
                .build()
        }
        // Ring until answered, declined or timed out, not just once.
        notification.flags = notification.flags or android.app.Notification.FLAG_INSISTENT
        try {
            NotificationManagerCompat.from(app).notify(notificationId(call.roomId), notification)
        } catch (_: SecurityException) {
            // Notifications are off for Kongja: nothing can ring.
        }
    }

    /**
     * Stops the ringing for [roomId]. With [missed], a call that was still
     * ringing leaves a "missed call" notification behind.
     */
    fun dismiss(context: Context, roomId: String, missed: Boolean = false) {
        val app = context.applicationContext
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val callerName = prefs.getString(roomId, null)
        prefs.edit().remove(roomId).apply()
        NotificationManagerCompat.from(app).cancel(notificationId(roomId))
        app.sendBroadcast(
            Intent(ACTION_RING_STOPPED)
                .setPackage(app.packageName)
                .putExtra(IncomingCall.EXTRA_ROOM_ID, roomId),
        )
        if (missed && callerName != null && !roomId.startsWith("test-")) {
            showMissed(app, roomId, callerName)
        }
    }

    fun dismissAll(context: Context) {
        val app = context.applicationContext
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        for (roomId in prefs.all.keys) {
            dismiss(app, roomId)
        }
    }

    fun isRinging(context: Context, roomId: String): Boolean =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .contains(roomId)

    /** Opens the app on the call; [MainActivity] hands it to Flutter. */
    fun answerIntent(context: Context, call: IncomingCall): Intent =
        Intent(context, MainActivity::class.java)
            .setAction(ACTION_ANSWER)
            .putExtras(call.toExtras())
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )

    private fun showMissed(context: Context, roomId: String, callerName: String) {
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val notification = NotificationCompat.Builder(context, MISSED_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_kongja)
            .setContentTitle("Panggilan tak terjawab")
            .setContentText(callerName)
            .setCategory(NotificationCompat.CATEGORY_MISSED_CALL)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .apply {
                if (open != null) {
                    setContentIntent(
                        PendingIntent.getActivity(
                            context,
                            missedId(roomId),
                            open,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                        ),
                    )
                }
            }
            .build()
        try {
            NotificationManagerCompat.from(context).notify(missedId(roomId), notification)
        } catch (_: SecurityException) {
        }
    }

    fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Panggilan masuk",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Panggilan dan video call dari user."
                    setSound(
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 1000, 1000)
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    setBypassDnd(true)
                },
            )
        }
        if (manager.getNotificationChannel(MISSED_CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    MISSED_CHANNEL_ID,
                    "Panggilan tak terjawab",
                    NotificationManager.IMPORTANCE_HIGH,
                ),
            )
        }
    }
}
