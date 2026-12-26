package com.snapshotpro.app

import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import java.io.File
import java.io.FileInputStream

class MainActivity: FlutterActivity() {
    private val channelName = "snapshot_pro/media"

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
}
