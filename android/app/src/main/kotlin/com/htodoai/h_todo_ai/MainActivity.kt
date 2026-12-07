package com.htodoai.h_todo_ai

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        const val CHANNEL = "com.htodoai.h_todo_ai/native"
        const val EXTRA_WIDGET_ACTION = "htodo_widget_action"
    }

    private var nativeChannel: MethodChannel? = null
    private var pendingWidgetAction: String? = null
    private var pendingSharedText: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
        captureWidgetAction(intent)
        captureSharedText(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(EXTRA_WIDGET_ACTION)?.trim()
        if (!action.isNullOrEmpty()) {
            val channel = nativeChannel
            if (channel != null) {
                channel.invokeMethod("onWidgetAction", action)
            } else {
                pendingWidgetAction = action
            }
        }
        val shared = extractSharedText(intent)
        if (!shared.isNullOrEmpty()) {
            val channel = nativeChannel
            if (channel != null) {
                channel.invokeMethod("onSharedText", shared)
            } else {
                pendingSharedText = shared
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nativeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "refreshWidgets" -> {
                        WidgetTaskStore.refreshAllWidgets(applicationContext)
                        result.success(null)
                    }
                    "consumePendingAction" -> {
                        val action = pendingWidgetAction
                        pendingWidgetAction = null
                        result.success(action)
                    }
                    "consumePendingSharedText" -> {
                        val shared = pendingSharedText
                        pendingSharedText = null
                        result.success(shared)
                    }
                    "openNotificationChannelSettings" -> {
                        val channelId = call.argument<String>("channelId")
                        openNotificationSettings(channelId)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun captureWidgetAction(intent: Intent?) {
        val action = intent?.getStringExtra(EXTRA_WIDGET_ACTION)?.trim()
        if (!action.isNullOrEmpty()) {
            pendingWidgetAction = action
        }
    }

    private fun captureSharedText(intent: Intent?) {
        val shared = extractSharedText(intent)
        if (!shared.isNullOrEmpty()) {
            pendingSharedText = shared
        }
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        val mime = intent.type?.lowercase() ?: ""
        if (!mime.startsWith("text/")) return null
        val body = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: return null
        if (body.isEmpty()) return null
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim()
        return if (!subject.isNullOrEmpty() && !body.contains(subject)) {
            "$subject\n$body"
        } else {
            body
        }
    }

    private fun openNotificationSettings(channelId: String?) {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !channelId.isNullOrEmpty()) {
                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                }
            } else {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                }
            }
            startActivity(intent)
        } catch (_: Throwable) {
            // Safely ignore if OEM strips channel settings activity.
        }
    }

    private fun enableHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            @Suppress("DEPRECATION")
            val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                windowManager.defaultDisplay
            } ?: return

            val currentMode = activeDisplay.mode
            val bestMode = activeDisplay.supportedModes
                .filter {
                    it.physicalWidth == currentMode.physicalWidth &&
                        it.physicalHeight == currentMode.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return

            window.attributes = window.attributes.apply {
                preferredDisplayModeId = bestMode.modeId
            }
        } catch (_: Throwable) {
            // Leave system default refresh rate if device OEM blocks mode selection.
        }
    }
}
