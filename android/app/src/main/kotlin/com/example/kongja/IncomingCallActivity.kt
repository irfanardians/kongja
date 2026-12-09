package com.kongja.apps

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.content.ContextCompat

/**
 * The full-screen incoming call, shown over the lock screen when a call push
 * arrives while Kongja is closed. Plain Android views, so it opens at once
 * without starting Flutter.
 */
class IncomingCallActivity : Activity() {
    private var call: IncomingCall? = null
    private val handler = Handler(Looper.getMainLooper())
    private var stopReceiver: BroadcastReceiver? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        showOverLockScreen()
        val call = IncomingCall.fromExtras(intent.extras)
        if (call == null || !IncomingCallRinger.isRinging(this, call.roomId)) {
            finish()
            return
        }
        this.call = call
        setContentView(buildView(call))

        // Answered or ended elsewhere, or the caller hung up.
        stopReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val roomId = intent.getStringExtra(IncomingCall.EXTRA_ROOM_ID)
                if (roomId == call.roomId) {
                    finish()
                }
            }
        }
        ContextCompat.registerReceiver(
            this,
            stopReceiver,
            IntentFilter(IncomingCallRinger.ACTION_RING_STOPPED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        val left = call.ringUntil - System.currentTimeMillis()
        handler.postDelayed({ finish() }, left.coerceAtLeast(0L))
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        stopReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        super.onDestroy()
    }

    private fun answer() {
        val call = call ?: return
        IncomingCallRinger.dismiss(this, call.roomId)
        startActivity(IncomingCallRinger.answerIntent(this, call))
        finish()
    }

    private fun decline() {
        val call = call ?: return
        CallActionReceiver.declineCall(applicationContext, call)
        finish()
    }

    private fun showOverLockScreen() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics,
    ).toInt()

    private fun buildView(call: IncomingCall): View {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#11192A"))
        }

        val top = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        top.addView(text("Kongja", 14, "#9AA4B8"))
        top.addView(
            avatarView(call),
            LinearLayout.LayoutParams(dp(112), dp(112)).apply { topMargin = dp(36) },
        )
        top.addView(
            text(call.callerName, 28, "#FFFFFF", bold = true),
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(24) },
        )
        top.addView(
            text(
                if (call.isTest) {
                    "Tes panggilan Kongja"
                } else if (call.isVideo) {
                    "Video call masuk"
                } else {
                    "Panggilan suara masuk"
                },
                16,
                "#C9D1E0",
            ),
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(8) },
        )
        root.addView(
            top,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            ).apply { topMargin = dp(96) },
        )

        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        buttons.addView(roundButton("Tolak", R.drawable.ic_call_decline, "#E5484D") { decline() })
        buttons.addView(View(this), LinearLayout.LayoutParams(dp(96), 1))
        // A camera for a video call, a phone for a voice call.
        buttons.addView(
            roundButton(
                "Angkat",
                if (call.isVideo) R.drawable.ic_call_video else R.drawable.ic_call_answer,
                "#18B26A",
            ) { answer() },
        )
        root.addView(
            buttons,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            ).apply { bottomMargin = dp(88) },
        )
        return root
    }

    private fun text(value: String, sizeSp: Int, color: String, bold: Boolean = false) =
        TextView(this).apply {
            text = value
            setTextColor(Color.parseColor(color))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, sizeSp.toFloat())
            gravity = Gravity.CENTER
            if (bold) {
                typeface = Typeface.DEFAULT_BOLD
            }
        }

    /**
     * The caller's photo in a circle, over their first letter, which shows
     * until (or instead of) the photo.
     */
    private fun avatarView(call: IncomingCall): View {
        val frame = FrameLayout(this)
        frame.addView(
            TextView(this).apply {
                text = call.callerName.take(1).uppercase()
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 44f)
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor("#8B5A3C"))
                }
            },
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        val photo = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
        }
        frame.addView(
            photo,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        val cached = CallerAvatar.cached(this, call.callerAvatar)
        if (cached != null) {
            photo.setImageBitmap(cached)
        } else if (call.callerAvatar.isNotBlank()) {
            Thread {
                val loaded = CallerAvatar.load(applicationContext, call.callerAvatar, 5_000)
                if (loaded != null) {
                    runOnUiThread {
                        if (!isFinishing) {
                            photo.setImageBitmap(loaded)
                        }
                    }
                }
            }.start()
        }
        return frame
    }

    private fun roundButton(label: String, iconRes: Int, color: String, onTap: () -> Unit): View {
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        column.addView(
            ImageView(this).apply {
                setImageResource(iconRes)
                scaleType = ImageView.ScaleType.CENTER
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor(color))
                }
                isClickable = true
                setOnClickListener { onTap() }
                contentDescription = label
            },
            LinearLayout.LayoutParams(dp(72), dp(72)),
        )
        column.addView(
            text(label, 14, "#FFFFFF"),
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(10) },
        )
        return column
    }

    companion object {
        fun intent(context: Context, call: IncomingCall): Intent =
            Intent(context, IncomingCallActivity::class.java)
                .putExtras(call.toExtras())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
    }
}
