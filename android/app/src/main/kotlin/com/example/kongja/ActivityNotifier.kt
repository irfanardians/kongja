package com.kongja.apps

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Shows messages, bookings and other activity pushes while the app is not on
 * screen, straight from the push like the incoming call. The channels and
 * the tag match the ones Flutter uses, so a message never shows twice.
 */
object ActivityNotifier {
    const val ACTION_OPEN_PUSH = "com.kongja.apps.OPEN_PUSH"
    const val EXTRA_TYPE = "kongja.push_type"
    const val EXTRA_ROOM_ID = "kongja.push_room_id"

    private const val CHAT_CHANNEL = "chat_messages"
    private const val UPDATES_CHANNEL = "kongja_updates"

    private const val HISTORY_PREFS = "kongja_chat_history"
    private const val HISTORY_SIZE = 7

    /**
     * False when the push has no text to show. May download the sender's
     * photo (up to ~2.5 s): call it off the main thread.
     */
    fun show(context: Context, data: Bundle): Boolean {
        val title = data.getString("title").orEmpty()
        val body = data.getString("body").orEmpty()
        if (title.isEmpty() && body.isEmpty()) {
            return false
        }
        val app = context.applicationContext
        val isChat = data.getString("channel") == CHAT_CHANNEL
        val channel = if (isChat) CHAT_CHANNEL else UPDATES_CHANNEL
        createChannel(app, channel)

        val messageId = data.getString("message_id").orEmpty().trim()
        // A booking has no room: its id travels in the same slot, so a tap
        // opens that booking.
        val roomId = data.getString("room_id").orEmpty().trim()
            .ifEmpty { data.getString("booking_id").orEmpty().trim() }
        val type = data.getString("type").orEmpty()
        val avatar = CallerAvatar.load(app, data.getString("sender_avatar_url").orEmpty())

        val open = PendingIntent.getActivity(
            app,
            "$type:$roomId:$messageId".hashCode(),
            openIntent(app, type, roomId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(app, channel)
            .setSmallIcon(R.drawable.ic_stat_kongja)
            .setContentTitle(title.ifEmpty { "Kongja" })
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(open)
            .apply { avatar?.let { setLargeIcon(it) } }

        // Messages: one notification per chat with the sender's name, photo
        // and latest messages, like WhatsApp.
        if (isChat && roomId.isNotEmpty()) {
            val sender = Person.Builder()
                .setName(title.ifEmpty { "Kongja" })
                .setKey(data.getString("actor_account_id") ?: roomId)
                .apply { avatar?.let { setIcon(IconCompat.createWithBitmap(it)) } }
                .build()
            val style = NotificationCompat.MessagingStyle(
                Person.Builder().setName("Anda").build(),
            )
            for (message in remember(app, roomId, messageId, body)) {
                style.addMessage(message.first, message.second, sender)
            }
            builder.setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setStyle(style)
                .setOnlyAlertOnce(false)
            conversationShortcut(app, roomId, type, sender, avatar)?.let {
                builder.setShortcutId(it)
            }
            notify(app, "chat:$roomId", 0, builder.build())
            return true
        }

        builder.setCategory(NotificationCompat.CATEGORY_EVENT)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
        // Flutter shows a message with id 0 and the message id as tag.
        val tag = messageId.ifEmpty { null }
        val id = if (tag != null) 0 else "$type:$roomId:${System.currentTimeMillis()}".hashCode()
        notify(app, tag, id, builder.build())
        return true
    }

    /** Forgets the stacked messages once the app is opened. */
    fun clearHistory(context: Context) {
        context.applicationContext
            .getSharedPreferences(HISTORY_PREFS, Context.MODE_PRIVATE)
            .edit().clear().apply()
    }

    private fun notify(context: Context, tag: String?, id: Int, notification: android.app.Notification) {
        try {
            NotificationManagerCompat.from(context).notify(tag, id, notification)
        } catch (_: SecurityException) {
            // Notifications are off for Kongja.
        }
    }

    private fun openIntent(context: Context, type: String, roomId: String): Intent =
        Intent(context, MainActivity::class.java)
            .setAction(ACTION_OPEN_PUSH)
            .putExtra(EXTRA_TYPE, type)
            .putExtra(EXTRA_ROOM_ID, roomId)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )

    /**
     * Adds the message to the chat's unread list (skipping a repeat of the
     * same message) and returns the latest ones as text and time.
     */
    private fun remember(
        context: Context,
        roomId: String,
        messageId: String,
        text: String,
    ): List<Pair<String, Long>> {
        val prefs = context.getSharedPreferences(HISTORY_PREFS, Context.MODE_PRIVATE)
        val list = try {
            JSONArray(prefs.getString(roomId, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }
        val seen = (0 until list.length()).any {
            messageId.isNotEmpty() && list.getJSONObject(it).optString("id") == messageId
        }
        if (!seen) {
            list.put(
                JSONObject()
                    .put("id", messageId)
                    .put("text", text)
                    .put("time", System.currentTimeMillis()),
            )
        }
        val from = maxOf(0, list.length() - HISTORY_SIZE)
        val kept = JSONArray()
        for (index in from until list.length()) {
            kept.put(list.getJSONObject(index))
        }
        prefs.edit().putString(roomId, kept.toString()).apply()
        return (0 until kept.length()).map {
            val item = kept.getJSONObject(it)
            item.optString("text") to item.optLong("time")
        }
    }

    /**
     * A conversation shortcut, so Android 11 and newer show the chat in the
     * "Conversations" part with the round photo, like WhatsApp. Null if the
     * phone refuses it; the notification then shows without it.
     */
    private fun conversationShortcut(
        context: Context,
        roomId: String,
        type: String,
        sender: Person,
        avatar: android.graphics.Bitmap?,
    ): String? {
        val id = "chat_$roomId"
        return try {
            val shortcut = ShortcutInfoCompat.Builder(context, id)
                .setShortLabel(sender.name ?: "Kongja")
                .setLongLived(true)
                .setPerson(sender)
                .setIcon(
                    avatar?.let { IconCompat.createWithBitmap(it) }
                        ?: IconCompat.createWithResource(context, R.mipmap.ic_launcher),
                )
                .setIntent(openIntent(context, type, roomId))
                .build()
            ShortcutManagerCompat.pushDynamicShortcut(context, shortcut)
            id
        } catch (_: Exception) {
            null
        }
    }

    /** Same ids and names as the channels Flutter creates. */
    private fun createChannel(context: Context, id: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(id) != null) {
            return
        }
        val channel = if (id == CHAT_CHANNEL) {
            NotificationChannel(id, "Chat Messages", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "Notifikasi untuk pesan chat masuk." }
        } else {
            NotificationChannel(id, "Aktivitas Kongja", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "Booking, pendapatan dan info penting lainnya." }
        }
        manager.createNotificationChannel(channel)
    }
}
