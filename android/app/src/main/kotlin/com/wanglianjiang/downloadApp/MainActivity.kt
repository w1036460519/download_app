package com.wanglianjiang.downloadApp

import android.os.Build
import android.os.StatFs
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fileImport: FileImport? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (fileImport?.handle(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        fileImport?.close()
        fileImport = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var playerStatusBarHidden = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && playerStatusBarHidden) updatePlayerStatusBar()
    }

    @Suppress("DEPRECATION")
    private fun updatePlayerStatusBar() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.let { controller ->
                if (playerStatusBarHidden) {
                    controller.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                    controller.hide(WindowInsets.Type.statusBars())
                } else {
                    controller.show(WindowInsets.Type.statusBars())
                    controller.systemBarsBehavior = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        WindowInsetsController.BEHAVIOR_DEFAULT
                    } else {
                        WindowInsetsController.BEHAVIOR_SHOW_BARS_BY_SWIPE
                    }
                }
            }
        } else {
            val flags = View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            val decor = window.decorView
            decor.systemUiVisibility = if (playerStatusBarHidden) {
                decor.systemUiVisibility or flags
            } else {
                decor.systemUiVisibility and flags.inv()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        fileImport = FileImport(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "leopard/player_window")
            .setMethodCallHandler { call, result ->
                if (call.method != "setStatusBarHidden") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val hidden = call.arguments as? Boolean
                if (hidden == null) {
                    result.error("invalid_argument", "Expected a Boolean", null)
                    return@setMethodCallHandler
                }
                playerStatusBarHidden = hidden
                updatePlayerStatusBar()
                result.success(null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "leopard/disk_space")
            .setMethodCallHandler { call, result ->
                if (call.method != "availableBytes") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.arguments as? String
                val available = path?.let {
                    try {
                        StatFs(it).availableBytes
                    } catch (_: IllegalArgumentException) {
                        null
                    }
                }
                result.success(available)
            }
    }
}
