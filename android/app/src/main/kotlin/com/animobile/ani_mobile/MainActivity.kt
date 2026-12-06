package com.animobile.ani_mobile

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.animobile.ani_mobile/background_download"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startOrUpdate" -> {
                    val title = call.argument<String>("title") ?: "ani-mobile Downloads"
                    val body = call.argument<String>("body") ?: "Downloading in background..."
                    val progress = call.argument<Int>("progress") ?: -1

                    val intent = Intent(this, DownloadForegroundService::class.java).apply {
                        action = DownloadForegroundService.ACTION_START_OR_UPDATE
                        putExtra(DownloadForegroundService.EXTRA_TITLE, title)
                        putExtra(DownloadForegroundService.EXTRA_BODY, body)
                        putExtra(DownloadForegroundService.EXTRA_PROGRESS, progress)
                    }

                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("FG_START_ERROR", e.message, null)
                    }
                }

                "stop" -> {
                    try {
                        val stopIntent = Intent(this, DownloadForegroundService::class.java).apply {
                            action = DownloadForegroundService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    } catch (_: Exception) {
                        try {
                            stopService(Intent(this, DownloadForegroundService::class.java))
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }
}
