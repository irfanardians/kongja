package com.kongja.apps

import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.Manifest
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.util.Rational
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Adds picture-in-picture for video calls: while a call is on, leaving the
 * app shrinks it to a small floating window, like WhatsApp. Flutter turns it
 * on and off over the "kongja/pip" channel and hears when it changes.
 */
class MainActivity : FlutterActivity() {
    private var pipChannel: MethodChannel? = null
    private var callChannel: MethodChannel? = null
    private var pipEnabled = false

    /** A call answered on the native incoming call, waiting for Flutter. */
    private var pendingAnswer: Map<String, Any?>? = null

    /** Waiting for the answer to the notification permission dialog. */
    private var notificationPermissionResult: MethodChannel.Result? = null

    /** A tapped message or booking notification, waiting for Flutter. */
    private var pendingOpen: Map<String, Any?>? = null

    companion object {
        /** On screen: the app shows incoming calls itself, no native ring. */
        @Volatile
        var isVisible = false

        private const val NOTIFICATION_REQUEST = 4802
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        takeAnswer(intent)
        takeOpenedPush(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeAnswer(intent)?.let { answer ->
            callChannel?.invokeMethod("answered", answer)
        }
        takeOpenedPush(intent)?.let { opened ->
            callChannel?.invokeMethod("openedPush", opened)
        }
    }

    private fun takeOpenedPush(intent: Intent?): Map<String, Any?>? {
        if (intent?.action != ActivityNotifier.ACTION_OPEN_PUSH) {
            return null
        }
        intent.action = null
        val opened = mapOf(
            "type" to intent.getStringExtra(ActivityNotifier.EXTRA_TYPE).orEmpty(),
            "room_id" to intent.getStringExtra(ActivityNotifier.EXTRA_ROOM_ID).orEmpty(),
        )
        pendingOpen = opened
        return opened
    }

    override fun onStart() {
        super.onStart()
        isVisible = true
        // Opened: the next message notification starts a fresh list.
        ActivityNotifier.clearHistory(this)
    }

    override fun onStop() {
        super.onStop()
        isVisible = false
    }

    /** Keeps an answer from [IncomingCallRinger] until Flutter takes it. */
    private fun takeAnswer(intent: Intent?): Map<String, Any?>? {
        if (intent?.action != IncomingCallRinger.ACTION_ANSWER) {
            return null
        }
        val call = IncomingCall.fromExtras(intent.extras) ?: return null
        // Handle it once, also after the screen turns.
        intent.action = null
        IncomingCallRinger.dismiss(this, call.roomId)
        // Answered on the lock screen: the call shows without unlocking.
        setCallShowsWhenLocked(true)
        val answer = mapOf(
            "room_id" to call.roomId,
            "is_video" to call.isVideo,
            "caller_name" to call.callerName,
            "caller_avatar" to call.callerAvatar,
        )
        pendingAnswer = answer
        return answer
    }

    private fun setCallShowsWhenLocked(enabled: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(enabled)
            setTurnScreenOn(enabled)
        } else {
            @Suppress("DEPRECATION")
            val flags = android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (enabled) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "kongja/pip",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEnabled" -> {
                        pipEnabled = call.argument<Boolean>("enabled") == true
                        applyPipParams()
                        result.success(isPipSupported())
                    }
                    "isSupported" -> result.success(isPipSupported())
                    "enter" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }
        callChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "kongja/incoming_call",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeAnswered" -> {
                        result.success(pendingAnswer)
                        pendingAnswer = null
                    }
                    "takeOpenedPush" -> {
                        result.success(pendingOpen)
                        pendingOpen = null
                    }
                    "dismiss" -> {
                        IncomingCallRinger.dismiss(
                            this,
                            call.argument<String>("room_id").orEmpty(),
                        )
                        result.success(true)
                    }
                    "pushLog" -> result.success(PushLog.read(this))
                    "dismissAll" -> {
                        IncomingCallRinger.dismissAll(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "kongja/system",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "manufacturer" -> result.success(Build.MANUFACTURER.lowercase())
                "notificationStatus" -> result.success(notificationStatus())
                "requestNotifications" -> requestNotifications(result)
                "openNotificationSettings" -> result.success(openNotificationSettings())
                "requestFullScreenIntent" -> result.success(requestFullScreenIntent())
                "requestOverlay" -> result.success(requestOverlay())
                "isIgnoringBatteryOptimizations" ->
                    result.success(isIgnoringBatteryOptimizations())
                "requestIgnoreBatteryOptimizations" ->
                    result.success(requestIgnoreBatteryOptimizations())
                "openAutostartSettings" -> result.success(openAutostartSettings())
                "openAppDetails" -> result.success(openAppDetails())
                "startOngoingCall" -> {
                    try {
                        OngoingCallService.start(
                            this,
                            call.argument<Boolean>("is_video") == true,
                            call.argument<String>("peer_name"),
                        )
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "stopOngoingCall" -> {
                    OngoingCallService.stop(this)
                    setCallShowsWhenLocked(false)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    // --- Notifications: allowed, not muted, full screen for calls ---

    /** The Kongja channels a user can mute one by one in the phone settings. */
    private val kongjaChannels = mapOf(
        "chat_messages" to "Chat Messages",
        "kongja_updates" to "Aktivitas Kongja",
        "kongja_incoming_call_v1" to "Panggilan masuk",
    )

    private fun notificationStatus(): Map<String, Any?> {
        // The call channel exists from the start, so it can be checked.
        IncomingCallRinger.createChannels(this)
        val compat = NotificationManagerCompat.from(this)
        val blocked = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            for ((id, name) in kongjaChannels) {
                val channel = manager.getNotificationChannel(id) ?: continue
                if (channel.importance == NotificationManager.IMPORTANCE_NONE) {
                    blocked.add(name)
                }
            }
        }
        val fullScreen = if (Build.VERSION.SDK_INT >= 34) {
            getSystemService(NotificationManager::class.java).canUseFullScreenIntent()
        } else {
            true
        }
        val overlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
        return mapOf(
            "enabled" to compat.areNotificationsEnabled(),
            "blocked_channels" to blocked,
            "full_screen" to fullScreen,
            "overlay" to overlay,
        )
    }

    /**
     * Shows Android's "Allow notifications?" dialog. Once refused twice,
     * Android no longer shows it: then the notification settings open.
     */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (NotificationManagerCompat.from(this).areNotificationsEnabled()) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            notificationPermissionResult?.success(false)
            notificationPermissionResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
            return
        }
        // Granted but switched off in the settings, or Android 12 and older.
        openNotificationSettings()
        result.success(false)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATION_REQUEST) {
            return
        }
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        if (!granted && Build.VERSION.SDK_INT >= 33 &&
            !shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        ) {
            // Refused for good: only the settings page can turn it on now.
            openNotificationSettings()
        }
        notificationPermissionResult?.success(granted)
        notificationPermissionResult = null
    }

    private fun openNotificationSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            tryStart(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
            )
        ) {
            return true
        }
        return openAppDetails()
    }

    /** Android 14+: calls may fill the screen only with this allowed. */
    private fun requestFullScreenIntent(): Boolean {
        if (Build.VERSION.SDK_INT < 34) {
            return true
        }
        return tryStart(
            Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT)
                .setData(Uri.parse("package:$packageName")),
        ) || openAppDetails()
    }

    /**
     * "Display over other apps": lets an incoming call open its screen at
     * once while the phone is in use, also on Vivo and Xiaomi.
     */
    private fun requestOverlay(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true
        }
        return tryStart(
            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION)
                .setData(Uri.parse("package:$packageName")),
        ) || openAppDetails()
    }

    // --- Running in the background, so calls and messages always arrive ---

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true
        }
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(packageName)
    }

    private fun requestIgnoreBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true
        }
        return tryStart(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                .setData(Uri.parse("package:$packageName")),
        ) || tryStart(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    /**
     * Phones from Xiaomi, Oppo, Vivo, Realme, Huawei and others kill closed
     * apps unless "Autostart" is on. Each brand keeps that page elsewhere.
     * Returns "autostart" when the brand's page opened, "app_details" for the
     * app's own settings page as a fallback.
     */
    private fun openAutostartSettings(): String {
        val pages = listOf(
            // Xiaomi, Redmi, POCO
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            // Oppo, Realme, OnePlus (ColorOS)
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            "com.coloros.oppoguardelf" to "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity",
            // Vivo, iQOO
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            // Huawei, Honor
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.optimize.process.ProtectActivity",
            "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            // Asus
            "com.asus.mobilemanager" to "com.asus.mobilemanager.autostart.AutoStartActivity",
            // Letv
            "com.letv.android.letvsafe" to "com.letv.android.letvsafe.AutobootManageActivity",
        )
        for ((pkg, cls) in pages) {
            if (tryStart(Intent().setComponent(ComponentName(pkg, cls)))) {
                return "autostart"
            }
        }
        // Xiaomi: the "other permissions" page, with "Show on lock screen" and
        // "Display pop-up windows while running in the background".
        if (tryStart(
                Intent("miui.intent.action.APP_PERM_EDITOR")
                    .putExtra("extra_pkgname", packageName),
            )
        ) {
            return "autostart"
        }
        return if (openAppDetails()) "app_details" else "none"
    }

    private fun openAppDetails(): Boolean = tryStart(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.parse("package:$packageName")),
    )

    private fun tryStart(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isPipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun buildPipParams(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return null
        }
        val builder = PictureInPictureParams.Builder()
            // A portrait window, like the face in a WhatsApp video call.
            .setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+: the system shrinks the app smoothly on leaving.
            builder.setAutoEnterEnabled(pipEnabled)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun applyPipParams() {
        if (!isPipSupported()) {
            return
        }
        try {
            buildPipParams()?.let { setPictureInPictureParams(it) }
        } catch (_: Exception) {
            // Not allowed on this device; the call simply goes on in the background.
        }
    }

    private fun enterPip(): Boolean {
        if (!isPipSupported()) {
            return false
        }
        return try {
            buildPipParams()?.let { enterPictureInPictureMode(it) } ?: false
        } catch (_: Exception) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Home, the app switcher or another app: shrink instead of stopping.
        // Android 12+ also auto-enters, but some phones (MIUI, ColorOS) only
        // do it for Home, so ask here too.
        if (pipEnabled && !isInPipMode()) {
            enterPip()
        }
    }

    override fun onPause() {
        super.onPause()
        // Switching apps with a gesture can skip onUserLeaveHint on some
        // phones. Shrink then too, unless the app is closing.
        if (pipEnabled && !isInPipMode() && !isFinishing && !isChangingConfigurations) {
            enterPip()
        }
    }

    private fun isInPipMode(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("changed", isInPictureInPictureMode)
    }
}
