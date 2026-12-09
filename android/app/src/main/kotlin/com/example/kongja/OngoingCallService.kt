package com.kongja.apps

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Keeps the microphone (and camera for video) working while a call runs and
 * the app is not on screen: the app switcher, another app, the floating
 * window. Since Android 11 an app out of sight gets silence and a black
 * camera unless it runs a foreground service like this one, with an
 * "ongoing call" notification. This is what WhatsApp does too.
 */
class OngoingCallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val isVideo = intent?.getBooleanExtra(EXTRA_VIDEO, false) == true
        val peer = intent?.getStringExtra(EXTRA_PEER)?.takeIf { it.isNotBlank() }
        createChannel()

        val open = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_kongja)
            .setContentTitle(peer ?: "Kongja")
            .setContentText(
                if (isVideo) "Video call sedang berlangsung" else "Panggilan sedang berlangsung",
            )
            .setOngoing(true)
            .setContentIntent(pending)
            .setCategory(Notification.CATEGORY_CALL)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(NOTIFICATION_ID, notification, serviceTypes(isVideo))
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            // Not allowed now (e.g. started from the background): no crash,
            // the call just behaves as before.
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /** Only the types the user granted; asking for more throws on Android 14. */
    private fun serviceTypes(isVideo: Boolean): Int {
        var types = 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (granted(Manifest.permission.RECORD_AUDIO)) {
                types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (isVideo && granted(Manifest.permission.CAMERA)) {
                types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
            }
        }
        return if (types == 0) ServiceInfo.FOREGROUND_SERVICE_TYPE_MANIFEST else types
    }

    private fun granted(permission: String): Boolean =
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Panggilan berlangsung",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Tampil selama telepon atau video call berjalan."
                    setShowBadge(false)
                },
            )
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The app was swiped away: the call ends with it.
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    companion object {
        private const val CHANNEL_ID = "kongja_ongoing_call"
        private const val NOTIFICATION_ID = 4801
        private const val EXTRA_VIDEO = "is_video"
        private const val EXTRA_PEER = "peer_name"

        fun start(context: Context, isVideo: Boolean, peerName: String?) {
            val intent = Intent(context, OngoingCallService::class.java)
                .putExtra(EXTRA_VIDEO, isVideo)
                .putExtra(EXTRA_PEER, peerName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, OngoingCallService::class.java))
        }
    }
}
