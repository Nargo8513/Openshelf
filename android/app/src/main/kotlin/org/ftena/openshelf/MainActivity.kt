package org.ftena.openshelf

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.system.exitProcess

class MainActivity : FlutterActivity() {
    private val ICON_CHANNEL = "org.ftena.openshelf/icon"
    private val SYSTEM_CHANNEL = "org.ftena.openshelf/system"

    private var shortcutChannel: MethodChannel? = null

    /** Kept until the library is on screen and asks for it. */
    private var scanRequested = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Coming back from the recent apps replays the old intent.
        val replayed = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        scanRequested = !replayed && intent.getBooleanExtra(ScanShortcutActivity.EXTRA_SCAN, false)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (!intent.getBooleanExtra(ScanShortcutActivity.EXTRA_SCAN, false)) return
        scanRequested = true
        shortcutChannel?.invokeMethod("requested", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ICON_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "setAlternateIcon") {
                val iconName = call.argument<String?>("iconName")
                changeAppIcon(iconName, true)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        shortcutChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.ftena.openshelf/shortcut").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "takeScan") {
                    result.success(scanRequested)
                    scanRequested = false
                } else {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.ftena.openshelf/reminders").setMethodCallHandler { call, result ->
            if (call.method == "set") {
                Reminders.set(
                    applicationContext,
                    call.argument<List<Map<String, Any?>>>("reminders") ?: emptyList(),
                    call.argument<String>("channelName") ?: "Pages et Pions"
                )
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openWebPage" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.startsWith("https://")) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                        } catch (e: android.content.ActivityNotFoundException) {
                            Log.w("Openshelf", "No browser installed")
                        }
                    }
                    result.success(null)
                }
                "restartApp" -> {
                    val iconName = call.argument<String?>("iconName")
                    Log.i("Openshelf", "Native restartApp called")
                    restartApp(iconName)
                    result.success(null)
                }
                "closeApp" -> {
                    Log.i("Openshelf", "Native closeApp called")
                    closeApp()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun restartApp(iconName: String?) {
        try {
            val pm = packageManager
            val intent = pm.getLaunchIntentForPackage(packageName)
            if (intent != null) {
                val mainIntent = Intent.makeRestartActivityTask(intent.component)
                startActivity(mainIntent)
                exitProcess(0)
            } else {
                exitProcess(0)
            }
        } catch (e: Exception) {
            Log.e("Openshelf", "Error during restartApp: ${e.message}")
            exitProcess(1)
        }
    }

    private fun closeApp() {
        finishAffinity()
        exitProcess(0)
    }

    private fun changeAppIcon(iconName: String?, dontKill: Boolean) {
        val pm = packageManager
        val pkg = packageName
        val flags = if (dontKill) PackageManager.DONT_KILL_APP else 0

        val variants = listOf(
            "color0", "color1", "color2", "color3", "color4", "color5",
            "color6", "color7", "color8", "color9", "color10", "color11",
            "color12", "color13", "color14", "color15", "color16", "color17",
            "color18", "color19", "color20", "color21", "color22", "color23", "color24"
        )

        for (v in variants) {
            pm.setComponentEnabledSetting(
                ComponentName(pkg, "org.ftena.openshelf.$v"),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                flags
            )
        }

        if (iconName == null || iconName == "default") {
            pm.setComponentEnabledSetting(
                ComponentName(pkg, "org.ftena.openshelf.MainActivity"),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                flags
            )
        } else {
            pm.setComponentEnabledSetting(
                ComponentName(pkg, "org.ftena.openshelf.MainActivity"),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                flags
            )
            pm.setComponentEnabledSetting(
                ComponentName(pkg, "org.ftena.openshelf.$iconName"),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                flags
            )
        }
    }
}
