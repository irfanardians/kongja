package com.kongja.apps

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings

/**
 * Gets every Firebase push straight from Google Play services, next to the
 * Flutter plugin's own receiver. Calls, messages and bookings are shown here
 * in Android code, so a closed app rings and notifies without waiting for
 * Flutter to start in the background.
 */
class CallPushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val data = intent.extras ?: return
        val type = data.getString("type").orEmpty()
        if ((type == "telephone_ringing" || type == "video_ringing") && !MainActivity.isVisible) {
            ring(context, type, data)
            return
        }
        if (type != "incoming_call_cancelled" && !MainActivity.isVisible) {
            notifyAsync(context, type, data)
            return
        }
        val outcome = try {
            handle(context, type, data)
        } catch (error: Exception) {
            "gagal: ${error.javaClass.simpleName}: ${error.message}"
        }
        PushLog.add(context, type, outcome)
    }

    /** Messages and bookings, off the main thread: the sender's photo may download. */
    private fun notifyAsync(context: Context, type: String, data: android.os.Bundle) {
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            val outcome = try {
                handle(app, type, data)
            } catch (error: Exception) {
                "gagal: ${error.javaClass.simpleName}: ${error.message}"
            }
            PushLog.add(app, type, outcome)
            pending.finish()
        }.start()
    }

    /**
     * Rings with the caller's photo. The photo may take a moment to load,
     * so this runs off the main thread, waiting at most ~2.5 seconds.
     */
    private fun ring(context: Context, type: String, data: android.os.Bundle) {
        val call = IncomingCall.fromPush(data)
        if (call == null) {
            PushLog.add(context, type, "dilewati: waktu dering sudah habis")
            return
        }
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            var outcome = "berdering"
            try {
                val avatar = CallerAvatar.load(app, call.callerAvatar)
                IncomingCallRinger.show(app, call, avatar)
                if (avatar != null) {
                    outcome += " (dengan foto)"
                }
                // Allowed to show over other apps: open the call screen at
                // once, not only as a notification.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                    Settings.canDrawOverlays(app)
                ) {
                    try {
                        app.startActivity(IncomingCallActivity.intent(app, call))
                        outcome += ", layar panggilan dibuka"
                    } catch (_: Exception) {
                    }
                }
            } catch (error: Exception) {
                outcome = "gagal: ${error.javaClass.simpleName}: ${error.message}"
            } finally {
                PushLog.add(app, type, outcome)
                pending.finish()
            }
        }.start()
    }

    private fun handle(context: Context, type: String, data: android.os.Bundle): String {
        when (type) {
            // Closed or in the background: [ring] handled it already.
            "telephone_ringing", "video_ringing" ->
                return "aplikasi terbuka, ditampilkan oleh aplikasi"
            "incoming_call_cancelled" -> {
                val roomId = data.getString("room_id").orEmpty()
                if (roomId.isEmpty()) {
                    return "dilewati: tanpa room"
                }
                val reason = data.getString("reason").orEmpty()
                IncomingCallRinger.dismiss(
                    context,
                    roomId,
                    missed = reason != "accepted" && reason != "rejected",
                )
                return "dering dihentikan ($reason)"
            }
            else -> {
                // Messages, bookings and the rest. On screen, Flutter shows
                // them itself.
                if (MainActivity.isVisible) {
                    return "aplikasi terbuka, ditampilkan oleh aplikasi"
                }
                return if (ActivityNotifier.show(context, data)) {
                    "notifikasi ditampilkan"
                } else {
                    "dilewati: tanpa judul/isi (backend lama?)"
                }
            }
        }
    }
}
