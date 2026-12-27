package com.snapshotpro.app

import android.content.ContentValues
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import java.io.File
import java.io.FileInputStream

class MainActivity: FlutterActivity() {
    private val channelName = "snapshot_pro/media"
    private val audioPickerRequestCode = 9472
    private var pendingAudioPickerResult: MethodChannel.Result? = null
    private var backgroundMusicPlayer: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "snapshot_pro/camera_preview",
            CameraXPreviewFactory(this, flutterEngine.dartExecutor.binaryMessenger)
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "getSdkInt") {
                    result.success(Build.VERSION.SDK_INT)
                    return@setMethodCallHandler
                }
                if (call.method == "openShare") {
                    try {
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, "SnapShot Pro")
                        }
                        startActivity(Intent.createChooser(intent, "Share SnapShot Pro"))
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("SHARE_UNAVAILABLE", error.message ?: "No sharing app is available", null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "openGallery") {
                    try {
                        // Prefer the native Android Photo Picker on Android 13+.
                        // Older versions use ACTION_GET_CONTENT, which opens a picker
                        // and never the Sharesheet.
                        val intent = if (Build.VERSION.SDK_INT >= 33) {
                            Intent(MediaStore.ACTION_PICK_IMAGES)
                        } else {
                            Intent(Intent.ACTION_GET_CONTENT).apply {
                                type = "image/*"
                                addCategory(Intent.CATEGORY_OPENABLE)
                            }
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (error: Exception) {
                        result.error("GALLERY_UNAVAILABLE", error.message ?: "No gallery app is available", null)
                    }
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "pickMusic" -> {
                        if (pendingAudioPickerResult != null) {
                            result.error("PICKER_BUSY", "The music picker is already open.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            pendingAudioPickerResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "audio/*"
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                            }
                            startActivityForResult(intent, audioPickerRequestCode)
                        } catch (error: Exception) {
                            pendingAudioPickerResult = null
                            result.error("MUSIC_PICKER_FAILED", error.message ?: "Could not open music library", null)
                        }
                        return@setMethodCallHandler
                    }
                    "startBackgroundMusic" -> {
                        startBackgroundMusic(
                            call.argument<String>("path"),
                            (call.argument<Number>("volume")?.toFloat() ?: 0.35f).coerceIn(0f, 1f),
                            result
                        )
                        return@setMethodCallHandler
                    }
                    "setBackgroundMusicVolume" -> {
                        val volume = (call.argument<Number>("volume")?.toFloat() ?: 0.35f).coerceIn(0f, 1f)
                        try {
                            backgroundMusicPlayer?.setVolume(volume, volume)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("MUSIC_VOLUME_FAILED", error.message, null)
                        }
                        return@setMethodCallHandler
                    }
                    "stopBackgroundMusic" -> {
                        stopBackgroundMusic()
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    "stampPhoto" -> {
                        try {
                            val photoPath = call.argument<String>("path")
                                ?: throw IllegalArgumentException("Photo path is missing")
                            val template = call.argument<String>("templateId")
                                ?: throw IllegalArgumentException("Timestamp template is missing")
                            val language = call.argument<String>("language") ?: "en"
                            result.success(TimestampRenderer.stampPhoto(photoPath, template, language))
                        } catch (error: Exception) {
                            result.error("PHOTO_TIMESTAMP_FAILED", error.message, null)
                        }
                        return@setMethodCallHandler
                    }
                    "composeVideo" -> {
                        val videoPath = call.argument<String>("videoPath")
                        if (videoPath.isNullOrBlank()) {
                            result.error("VIDEO_PATH_MISSING", "Recorded video path is missing", null)
                            return@setMethodCallHandler
                        }
                        val musicPath = call.argument<String>("musicPath")
                        val musicVolume = (call.argument<Number>("musicVolume")?.toFloat() ?: 0.35f)
                            .coerceIn(0f, 1f)
                        val timestampTemplate = call.argument<String>("timestampTemplate")
                        val language = call.argument<String>("language") ?: "en"
                        val recordingStartMillis = call.argument<Number>("recordingStartMillis")
                            ?.toLong() ?: System.currentTimeMillis()
                        val filterId = call.argument<String>("filterId") ?: "natural"
                        val filterStrength = (call.argument<Number>("filterStrength")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                        val effectStrength = (call.argument<Number>("effectStrength")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                        val effectId = call.argument<String>("effectId")
                        val frameTemplateId = call.argument<String>("frameTemplateId")
                        val stickerId = call.argument<String>("stickerId")
                        val faceSamples = (call.argument<List<Map<String, Any?>>>("faceSamples") ?: emptyList())
                            .mapNotNull { sample ->
                                val time = (sample["timeMs"] as? Number)?.toLong() ?: return@mapNotNull null
                                val centerX = (sample["centerX"] as? Number)?.toFloat() ?: return@mapNotNull null
                                val top = (sample["top"] as? Number)?.toFloat() ?: return@mapNotNull null
                                val width = (sample["width"] as? Number)?.toFloat() ?: return@mapNotNull null
                                FaceSample(
                                    time,
                                    centerX,
                                    top,
                                    width,
                                    (sample["roll"] as? Number)?.toFloat() ?: 0f,
                                    (sample["yaw"] as? Number)?.toFloat() ?: 0f
                                )
                            }
                        try {
                            VideoCompositionProcessor.export(
                                this, videoPath, musicPath, musicVolume,
                                timestampTemplate, language, recordingStartMillis,
                                filterId, effectId, filterStrength, effectStrength, frameTemplateId, stickerId, faceSamples
                            ) { outputPath, errorMessage ->
                                if (outputPath != null) result.success(outputPath)
                                else result.error("VIDEO_COMPOSITION_FAILED", errorMessage, null)
                            }
                        } catch (error: Exception) {
                            result.error("VIDEO_COMPOSITION_FAILED", error.message, null)
                        }
                        return@setMethodCallHandler
                    }
                }
                if (call.method != "saveImage" && call.method != "saveVideo") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("INVALID_PATH", "Image path is missing", null)
                    return@setMethodCallHandler
                }
                try {
                    val source = File(path)
                    if (!source.isFile) {
                        result.error("FILE_NOT_FOUND", "Image file does not exist", null)
                        return@setMethodCallHandler
                    }
                    val resolver = applicationContext.contentResolver
                    val isVideo = call.method == "saveVideo"
                    val extension = if (isVideo) "mp4" else "jpg"
                    val mimeType = if (isVideo) "video/mp4" else "image/jpeg"
                    val mediaDirectory = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                    val collection = if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                        else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    val displayName = "SnapShot_${System.currentTimeMillis()}.$extension"
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                        put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            put(MediaStore.MediaColumns.RELATIVE_PATH, "$mediaDirectory/SnapShot Pro")
                            put(MediaStore.MediaColumns.IS_PENDING, 1)
                        } else {
                            @Suppress("DEPRECATION")
                            val legacyDirectory = File(
                                Environment.getExternalStoragePublicDirectory(mediaDirectory),
                                "SnapShot Pro"
                            ).apply { mkdirs() }
                            @Suppress("DEPRECATION")
                            put(MediaStore.MediaColumns.DATA, File(legacyDirectory, displayName).absolutePath)
                        }
                    }
                    val uri = resolver.insert(collection, values)
                        ?: throw IllegalStateException("MediaStore could not create media item")
                    try {
                        resolver.openOutputStream(uri, "w")!!.use { output ->
                            FileInputStream(source).use { input -> input.copyTo(output) }
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                            resolver.update(uri, ready, null, null)
                        }
                        result.success(uri.toString())
                    } catch (error: Exception) {
                        resolver.delete(uri, null, null)
                        throw error
                    }
                } catch (error: Exception) {
                    result.error("SAVE_FAILED", error.message ?: "Could not save image", null)
                }
            }
    }

    private fun startBackgroundMusic(path: String?, volume: Float, result: MethodChannel.Result) {
        if (path.isNullOrBlank() || !File(path).isFile) {
            result.error("MUSIC_FILE_MISSING", "Choose a music file before recording.", null)
            return
        }
        stopBackgroundMusic()
        try {
            val player = MediaPlayer()
            backgroundMusicPlayer = player
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            player.isLooping = true
            player.setVolume(volume, volume)
            player.setDataSource(path)
            player.setOnPreparedListener { prepared ->
                if (backgroundMusicPlayer === prepared) {
                    prepared.start()
                    result.success(true)
                }
            }
            player.setOnErrorListener { failed, what, extra ->
                if (backgroundMusicPlayer === failed) backgroundMusicPlayer = null
                failed.release()
                result.error("MUSIC_PLAYBACK_FAILED", "Music playback error ($what/$extra)", null)
                true
            }
            player.prepareAsync()
        } catch (error: Exception) {
            stopBackgroundMusic()
            result.error("MUSIC_PLAYBACK_FAILED", error.message ?: "Could not play selected music", null)
        }
    }

    private fun stopBackgroundMusic() {
        val player = backgroundMusicPlayer
        backgroundMusicPlayer = null
        try { player?.stop() } catch (_: Exception) {}
        try { player?.release() } catch (_: Exception) {}
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != audioPickerRequestCode) return
        val pending = pendingAudioPickerResult
        pendingAudioPickerResult = null
        if (pending == null) return
        val uri = if (resultCode == RESULT_OK) data?.data else null
        if (uri == null) {
            pending.success(null)
            return
        }
        try {
            try {
                contentResolver.takePersistableUriPermission(
                    uri, Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
            } catch (_: SecurityException) {
                // Some document providers return a transient grant only; copy below
                // makes the selected track available for this recording session.
            }
            val displayName = contentResolver.query(
                uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            } ?: "Selected music"
            val extension = displayName.substringAfterLast('.', "m4a")
                .lowercase().filter { it.isLetterOrDigit() }.take(8).ifBlank { "m4a" }
            val target = File(cacheDir, "snapshot_music_${System.currentTimeMillis()}.$extension")
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            } ?: throw IllegalStateException("Could not read the selected audio file")
            pending.success(mapOf("path" to target.absolutePath, "name" to displayName))
        } catch (error: Exception) {
            pending.error("MUSIC_IMPORT_FAILED", error.message ?: "Could not import selected music", null)
        }
    }

    override fun onDestroy() {
        stopBackgroundMusic()
        pendingAudioPickerResult?.error("ACTIVITY_DESTROYED", "Music selection was interrupted.", null)
        pendingAudioPickerResult = null
        super.onDestroy()
    }
}
