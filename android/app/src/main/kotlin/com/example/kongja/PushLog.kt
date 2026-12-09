package com.kongja.apps

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * The last pushes that reached this phone, with what the app did with each.
 * Shown in the call test, to see whether pushes arrive while the app is
 * closed without a cable to the computer.
 */
object PushLog {
    private const val PREFS = "kongja_push_log"
    private const val KEY = "entries"
    private const val MAX = 15

    fun add(context: Context, type: String, outcome: String) {
        try {
            val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val old = JSONArray(prefs.getString(KEY, "[]"))
            val entries = JSONArray()
            entries.put(
                JSONObject()
                    .put("at", System.currentTimeMillis())
                    .put("type", type.ifEmpty { "(tanpa tipe)" })
                    .put("outcome", outcome)
                    .put("app_visible", MainActivity.isVisible),
            )
            for (i in 0 until minOf(old.length(), MAX - 1)) {
                entries.put(old.get(i))
            }
            prefs.edit().putString(KEY, entries.toString()).apply()
        } catch (_: Exception) {
            // Only a diagnosis; never break a push for it.
        }
    }

    /** Newest first, as JSON text. */
    fun read(context: Context): String =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, "[]") ?: "[]"
}
