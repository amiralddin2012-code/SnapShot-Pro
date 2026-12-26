package com.snapshotpro.app

import android.content.ContentValues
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
                if (call.method != "saveImage") {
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
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, "SnapShot_${System.currentTimeMillis()}.jpg")
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/SnapShot Pro")
                            put(MediaStore.Images.Media.IS_PENDING, 1)
                        } else {
                            @Suppress("DEPRECATION")
                            put(MediaStore.Images.Media.DATA, File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "SnapShot_${System.currentTimeMillis()}.jpg").absolutePath)
                        }
                    }
                    val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("MediaStore could not create image")
                    try {
                        resolver.openOutputStream(uri, "w")!!.use { output ->
                            FileInputStream(source).use { input -> input.copyTo(output) }
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            val ready = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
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
