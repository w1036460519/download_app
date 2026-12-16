package com.wanglianjiang.downloadApp

import android.os.StatFs
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var playerLevels: PlayerLevels? = null
    private var fileImport: FileImport? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (fileImport?.handle(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (imageFullscreen || playerStatusBarHidden) {
            imageFullscreen = false
            playerStatusBarHidden = false
            updateSystemBars()
        }
        playerLevels?.close()
        playerLevels = null
        fileImport?.close()
        fileImport = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var playerStatusBarHidden = false

    private var imageFullscreen = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && (imageFullscreen || playerStatusBarHidden)) updateSystemBars()
    }

    private fun updateSystemBars() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val bars = WindowInsetsCompat.Type.systemBars()
        controller.systemBarsBehavior = if (imageFullscreen || playerStatusBarHidden) {
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        } else {
            WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
        }
        // 视频仅隐藏状态栏，退出看图时保留播放器自己的显示策略。
        when {
            imageFullscreen -> controller.hide(bars)
            playerStatusBarHidden -> {
                controller.show(WindowInsetsCompat.Type.navigationBars())
                controller.hide(WindowInsetsCompat.Type.statusBars())
            }
            else -> controller.show(bars)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        playerLevels = PlayerLevels(this, flutterEngine.dartExecutor.binaryMessenger)
        fileImport = FileImport(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "leopard/player_window")
            .setMethodCallHandler { call, result ->
                if (call.method != "setStatusBarHidden" && call.method != "setImageFullscreen") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val hidden = call.arguments as? Boolean
                if (hidden == null) {
                    result.error("invalid_argument", "Expected a Boolean", null)
                    return@setMethodCallHandler
                }
                if (call.method == "setImageFullscreen") imageFullscreen = hidden
                else playerStatusBarHidden = hidden
                updateSystemBars()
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
