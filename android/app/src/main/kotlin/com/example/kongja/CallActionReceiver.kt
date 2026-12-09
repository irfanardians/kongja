package com.kongja.apps

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONObject

/** "Tolak" on the incoming call notification. */
class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != IncomingCallRinger.ACTION_DECLINE) {
            return
        }
        val call = IncomingCall.fromExtras(intent.extras) ?: return
        val pending = goAsync()
        declineCall(context.applicationContext, call) { pending.finish() }
    }

    companion object {
        /**
         * Stops the ringing and tells the server, so the caller hears the
         * call was declined. Runs without Flutter, with the decline token
         * the call push carries. If that fails, the server marks the call
         * missed after the ring time anyway.
         */
        fun declineCall(context: Context, call: IncomingCall, done: () -> Unit = {}) {
            IncomingCallRinger.dismiss(context, call.roomId)
            if (call.isTest) {
                done()
                return
            }
            // Flutter's shared_preferences file, keys prefixed "flutter.".
            val prefs = context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE,
            )
            val baseUrl = prefs.getString("flutter.native.api_base_url", null).orEmpty()
            // The login itself is encrypted and only Flutter reads it; the
            // push carries its own token to decline this one call.
            if (baseUrl.isEmpty() || call.rejectToken.isEmpty()) {
                done()
                return
            }
            val path = if (call.isVideo) "video-call" else "call"
            val base = "${baseUrl.trimEnd('/')}/$path/${call.roomId}"
            Thread {
                try {
                    post(
                        "$base/reject-from-push",
                        null,
                        JSONObject().put("token", call.rejectToken).toString(),
                    )
                } catch (_: Exception) {
                    // Offline or the login expired: it becomes a missed call.
                } finally {
                    done()
                }
            }.start()
        }

        private fun post(url: String, bearer: String?, body: String): Int {
            val connection = URL(url).openConnection() as HttpURLConnection
            return try {
                connection.requestMethod = "POST"
                connection.connectTimeout = 8_000
                connection.readTimeout = 8_000
                connection.doOutput = true
                bearer?.let { connection.setRequestProperty("Authorization", "Bearer $it") }
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write(body.toByteArray()) }
                connection.responseCode
            } finally {
                connection.disconnect()
            }
        }
    }
}
