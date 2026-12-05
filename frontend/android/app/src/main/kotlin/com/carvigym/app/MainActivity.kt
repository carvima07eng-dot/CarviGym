package com.carvigym.app

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val WAKELOCK_CHANNEL = "carvigym/wakelock"
        private const val SECURITY_CHANNEL = "carvigym/security"

        private fun extractBoolArgument(call: MethodCall, vararg keys: String): Boolean {
            return when (val args = call.arguments) {
                is Boolean -> args
                is Map<*, *> -> {
                    for (key in keys) {
                        val value = args[key]
                        if (value is Boolean) return value
                    }
                    false
                }
                else -> false
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WAKELOCK_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEnabled" -> {
                        val enabled = extractBoolArgument(call, "enabled")
                        runOnUiThread {
                            if (enabled) {
                                window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setScreenSecure" -> {
                        val enabled = extractBoolArgument(call, "enabled", "secure")
                        runOnUiThread {
                            if (enabled) {
                                window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
