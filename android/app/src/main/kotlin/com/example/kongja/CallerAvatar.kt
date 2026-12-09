package com.kongja.apps

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import java.io.File
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL

/**
 * The caller's profile photo for the incoming call, loaded without Flutter.
 * Kept in the app's cache folder, so the call screen shows it at once
 * after the notification loaded it.
 */
object CallerAvatar {
    private const val SIZE = 256

    /**
     * Makes the server's avatar address usable from the phone: a relative
     * path or a "localhost" address points at the Kongja server, like the
     * Flutter side does.
     */
    fun resolveUrl(context: Context, raw: String): String {
        val value = raw.trim()
        if (value.isEmpty()) {
            return ""
        }
        val origin = serverOrigin(context)
        return try {
            val uri = URI(value)
            when {
                uri.scheme == null -> if (origin.isEmpty()) "" else origin + (if (value.startsWith("/")) value else "/$value")
                uri.host == "localhost" || uri.host == "127.0.0.1" ->
                    if (origin.isEmpty()) value else origin + (uri.rawPath ?: "") + (uri.rawQuery?.let { "?$it" } ?: "")
                else -> value
            }
        } catch (_: Exception) {
            ""
        }
    }

    /** Scheme, host and port of the API address Flutter saved. */
    private fun serverOrigin(context: Context): String {
        val base = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.native.api_base_url", null).orEmpty()
        return try {
            val uri = URI(base)
            if (uri.scheme == null || uri.host == null) "" else
                "${uri.scheme}://${uri.host}${if (uri.port > 0) ":${uri.port}" else ""}"
        } catch (_: Exception) {
            ""
        }
    }

    private fun cacheFile(context: Context, url: String) =
        File(context.cacheDir, "caller_avatar_${url.hashCode()}.png")

    /** Only what is already saved; never waits for the network. */
    fun cached(context: Context, rawUrl: String): Bitmap? {
        val url = resolveUrl(context, rawUrl)
        if (url.isEmpty()) {
            return null
        }
        val file = cacheFile(context, url)
        return if (file.exists()) BitmapFactory.decodeFile(file.path) else null
    }

    /**
     * The round photo, from the cache or downloaded within [timeoutMs].
     * Null when there is none or it is too slow; the screen then shows the
     * caller's first letter.
     */
    fun load(context: Context, rawUrl: String, timeoutMs: Int = 2_500): Bitmap? {
        val url = resolveUrl(context, rawUrl)
        if (url.isEmpty()) {
            return null
        }
        cached(context, rawUrl)?.let { return it }
        return try {
            val connection = URL(url).openConnection() as HttpURLConnection
            connection.connectTimeout = timeoutMs
            connection.readTimeout = timeoutMs
            val bytes = connection.inputStream.use { it.readBytes() }
            connection.disconnect()
            val bitmap = decodeScaled(bytes) ?: return null
            val round = circle(bitmap)
            cacheFile(context, url).outputStream().use {
                round.compress(Bitmap.CompressFormat.PNG, 100, it)
            }
            round
        } catch (_: Exception) {
            null
        }
    }

    private fun decodeScaled(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= SIZE && bounds.outHeight / (sample * 2) >= SIZE) {
            sample *= 2
        }
        return BitmapFactory.decodeByteArray(
            bytes,
            0,
            bytes.size,
            BitmapFactory.Options().apply { inSampleSize = sample },
        )
    }

    /** Center square, cut to a circle. */
    private fun circle(source: Bitmap): Bitmap {
        val side = minOf(source.width, source.height)
        val output = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawOval(0f, 0f, SIZE.toFloat(), SIZE.toFloat(), paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        val left = (source.width - side) / 2
        val top = (source.height - side) / 2
        canvas.drawBitmap(
            source,
            Rect(left, top, left + side, top + side),
            Rect(0, 0, SIZE, SIZE),
            paint,
        )
        return output
    }
}
