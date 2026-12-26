package com.app.tracker.expense_journal_budget

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.view.HapticFeedbackConstants
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val soundChannelName = "com.app.tracker.expense_journal_budget/sound"
    private val storageChannelName = "com.app.tracker.expense_journal_budget/storage"
    private val appInfoChannelName = "com.app.tracker.expense_journal_budget/app_info"
    private var pendingImagePickResult: MethodChannel.Result? = null
    private var activeMediaPlayer: MediaPlayer? = null

    companion object {
        private const val REQ_PICK_IMAGE = 4109
        private const val MAX_IMAGE_BYTES = 5 * 1024 * 1024
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Guard against Android spawning a duplicate launcher root on top of an
        // existing task when reopened from launchers/shortcuts/Recents.
        if (!isTaskRoot &&
            intent != null &&
            intent.hasCategory(Intent.CATEGORY_LAUNCHER) &&
            intent.action == Intent.ACTION_MAIN
        ) {
            super.onCreate(null)
            finish()
            return
        }
        // Discard stale OS Activity savedInstanceState across process death so
        // previously pushed modals/detail routes never resurrect as duplicates.
        super.onCreate(null)
    }

    override fun onDestroy() {
        activeMediaPlayer?.let { mp ->
            runCatching { mp.release() }
        }
        activeMediaPlayer = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        // Ensure plugins and the single Activity instance always read the
        // newest notification/launcher Intent instead of spawning another task.
        setIntent(intent)
        super.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, soundChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playAsset" -> {
                        val assetPath = call.argument<String>("asset")
                        val category = call.argument<String>("category") ?: "ui"
                        if (assetPath.isNullOrBlank()) {
                            result.error("INVALID_ARG", "Asset path missing", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val audioManager = getSystemService(AUDIO_SERVICE) as? AudioManager
                            if (audioManager != null &&
                                audioManager.ringerMode == AudioManager.RINGER_MODE_SILENT
                            ) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            activeMediaPlayer?.let { existing ->
                                runCatching {
                                    if (existing.isPlaying) existing.stop()
                                    existing.release()
                                }
                                activeMediaPlayer = null
                            }
                            val lookupKey = FlutterInjector.instance().flutterLoader()
                                .getLookupKeyForAsset(assetPath)
                            val afd = assets.openFd(lookupKey)
                            val player = MediaPlayer()
                            val usage = if (category == "notification") {
                                AudioAttributes.USAGE_NOTIFICATION
                            } else {
                                AudioAttributes.USAGE_ASSISTANCE_SONIFICATION
                            }
                            player.setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(usage)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build()
                            )
                            player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                            afd.close()
                            player.setOnCompletionListener { mp ->
                                if (activeMediaPlayer === mp) {
                                    activeMediaPlayer = null
                                }
                                runCatching { mp.release() }
                            }
                            player.setOnErrorListener { mp, _, _ ->
                                if (activeMediaPlayer === mp) {
                                    activeMediaPlayer = null
                                }
                                runCatching { mp.release() }
                                true
                            }
                            player.prepare()
                            activeMediaPlayer = player
                            player.start()
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("AUDIO_ERROR", e.message, null)
                        }
                    }
                    "triggerHaptic" -> {
                        val performed = runCatching {
                            window?.decorView?.performHapticFeedback(
                                HapticFeedbackConstants.LONG_PRESS
                            ) ?: false
                        }.getOrDefault(false)
                        result.success(performed)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exportToDownloads" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                        if (bytes == null || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARG", "Missing bytes or filename", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val savedPath = saveToDownloads(bytes, fileName, mimeType)
                            result.success(savedPath)
                        } catch (e: Exception) {
                            result.error("EXPORT_ERROR", e.message ?: "Failed to export file", null)
                        }
                    }
                    "pickLocalImage" -> {
                        if (pendingImagePickResult != null) {
                            result.error("BUSY", "Another file picker request is active", null)
                            return@setMethodCallHandler
                        }
                        try {
                            pendingImagePickResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "image/*"
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQ_PICK_IMAGE)
                        } catch (e: Exception) {
                            pendingImagePickResult = null
                            result.error("PICKER_ERROR", e.message ?: "Unable to open image picker", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appInfoChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppInfo" -> {
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    android.content.pm.PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pkgInfo.longVersionCode.toString()
                            } else {
                                @Suppress("DEPRECATION")
                                pkgInfo.versionCode.toString()
                            }
                            result.success(
                                mapOf(
                                    "version" to (pkgInfo.versionName ?: "1.0.0"),
                                    "buildNumber" to versionCode,
                                    "packageName" to packageName,
                                    "platform" to "Android",
                                    "osVersion" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})"
                                )
                            )
                        } catch (e: Exception) {
                            result.error("APP_INFO_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_IMAGE) return
        val callback = pendingImagePickResult
        pendingImagePickResult = null
        if (callback == null) return

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }
        val uri: Uri = data.data!!
        try {
            val mime = contentResolver.getType(uri) ?: ""
            if (!mime.startsWith("image/")) {
                callback.error("UNSUPPORTED_FORMAT", "Selected file is not an image.", null)
                return
            }
            val input = contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("Cannot read selected image")
            val rawBytes = input.use { it.readBytes() }
            if (rawBytes.size > MAX_IMAGE_BYTES) {
                callback.error("FILE_TOO_LARGE", "Image exceeds 5 MB limit.", null)
                return
            }
            val themeDir = File(filesDir, "kanakupillai_theme_images")
            if (!themeDir.exists()) themeDir.mkdirs()
            val ext = when {
                mime.contains("png") -> "png"
                mime.contains("webp") -> "webp"
                else -> "jpg"
            }
            val outFile = File(themeDir, "custom_header_${System.currentTimeMillis()}.$ext")
            outFile.writeBytes(rawBytes)
            callback.success(outFile.absolutePath)
        } catch (e: Exception) {
            callback.error("READ_ERROR", e.message ?: "Could not load selected image", null)
        }
    }

    private fun saveToDownloads(bytes: ByteArray, fileName: String, mimeType: String): String {
        val safeName = fileName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/Kanakupillai"
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Unable to create Downloads entry")
            try {
                resolver.openOutputStream(uri)?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IllegalStateException("Unable to write to Downloads")
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return "Downloads/Kanakupillai/$safeName"
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "Kanakupillai"
            )
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val outFile = File(downloadsDir, safeName)
            outFile.writeBytes(bytes)
            return outFile.absolutePath
        }
    }
}
