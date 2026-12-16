package com.wanglianjiang.downloadApp

import android.app.Activity
import android.media.AudioManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** 亮度只覆盖当前窗口，音量使用系统媒体流。 */
class PlayerLevels(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "leopard/player_levels")
    private val audio = activity.getSystemService(AudioManager::class.java)
    private val stream = AudioManager.STREAM_MUSIC
    private var original: Float? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val value = (call.arguments as? Number)?.toDouble()?.coerceIn(0.0, 1.0)
            when (call.method) {
                "brightness" -> result.success(brightness())
                "volume" -> result.success(volume())
                "setBrightness" -> {
                    if (value == null) return@setMethodCallHandler result.error("invalid", "缺少亮度", null)
                    if (original == null) original = activity.window.attributes.screenBrightness
                    applyBrightness(value.toFloat())
                    result.success(null)
                }
                "resetBrightness" -> {
                    reset()
                    result.success(null)
                }
                "setVolume" -> {
                    if (value == null) return@setMethodCallHandler result.error("invalid", "缺少音量", null)
                    val min = audio.getStreamMinVolume(stream)
                    val max = audio.getStreamMaxVolume(stream)
                    audio.setStreamVolume(stream, min + ((max - min) * value).roundToInt(), 0)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun volume(): Double {
        val min = audio.getStreamMinVolume(stream)
        val range = audio.getStreamMaxVolume(stream) - min
        return (audio.getStreamVolume(stream) - min).toDouble() / range.coerceAtLeast(1)
    }

    private fun brightness(): Double {
        val current = activity.window.attributes.screenBrightness
        if (current >= 0) return current.toDouble()
        return Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255.0
    }

    private fun applyBrightness(value: Float) {
        activity.window.attributes = activity.window.attributes.apply { screenBrightness = value }
    }

    private fun reset() {
        original?.let { applyBrightness(it) }
        original = null
    }

    fun close() {
        channel.setMethodCallHandler(null)
        reset()
    }
}
