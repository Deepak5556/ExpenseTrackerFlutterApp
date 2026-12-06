package com.app.tracker.expense_journal_budget

import android.media.MediaPlayer
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.app.tracker.expense_journal_budget/sound"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "playAsset") {
                    val assetPath = call.argument<String>("asset")
                    if (assetPath.isNullOrBlank()) {
                        result.error("INVALID_ARG", "Asset path missing", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val lookupKey = FlutterInjector.instance().flutterLoader()
                            .getLookupKeyForAsset(assetPath)
                        val afd = assets.openFd(lookupKey)
                        val player = MediaPlayer()
                        player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                        afd.close()
                        player.setOnCompletionListener { mp ->
                            mp.release()
                        }
                        player.setOnErrorListener { mp, _, _ ->
                            mp.release()
                            true
                        }
                        player.prepare()
                        player.start()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("AUDIO_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }
}
