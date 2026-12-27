package com.snapshotpro.app

import android.app.Activity
import android.content.Context
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.util.Log
import android.view.View
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.view.LifecycleCameraController
import androidx.camera.view.PreviewView
import androidx.camera.view.video.AudioConfig
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.VideoRecordEvent
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.Executors
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions

class CameraXPreviewFactory(
    private val activity: Activity,
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return CameraXPreviewPlatformView(activity, context, messenger)
    }
}

private class CameraXPreviewPlatformView(
    activity: Activity,
    context: Context,
    messenger: BinaryMessenger
) : PlatformView {
    private val previewView = PreviewView(context).apply {
        // COMPATIBLE uses a SurfaceView-less texture path and avoids black frames
        // on devices whose GPU drivers cannot composite CameraX effects reliably.
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
    }

    init {
        NativeCameraXBridge.attach(activity, previewView)
        NativeCameraXBridge.installChannel(messenger)
    }

    override fun getView(): View = previewView

    override fun dispose() {
        NativeCameraXBridge.detach(previewView)
    }
}

/**
 * CameraX bridge with a bounded ML Kit image-analysis stream for face tracking.
 * Color-matrix looks are applied to the COMPATIBLE TextureView preview layer;
 * geometric decorations and advanced effects are composed by Flutter.
 * Still-photo finishing is handled by ImageEffectEngine after capture.
 */
internal object NativeCameraXBridge {
    private const val TAG = "SnapShotCameraX"
    private const val CHANNEL = "snapshot_pro/camera"
    private const val FACE_CHANNEL = "snapshot_pro/faces"
    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val faceDetector: FaceDetector by lazy {
        FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_NONE)
                .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_NONE)
                .enableTracking()
                .build()
        )
    }
    @Volatile private var faceEventSink: EventChannel.EventSink? = null
    @Volatile private var lastFaceEventAt = 0L

    private var activity: Activity? = null
    private var previewView: PreviewView? = null
    private var controller: LifecycleCameraController? = null
    private var currentDirection: String = "front"
    private var selectedVideoQuality: String = "HD"
    private var recording: androidx.camera.video.Recording? = null
    private var pendingStopResult: MethodChannel.Result? = null
    private var channelInstalled = false
    @Volatile private var lastFocusRequestAt = 0L

    fun attach(owner: Activity, view: PreviewView) {
        activity = owner
        previewView = view
    }

    fun installChannel(messenger: BinaryMessenger) {
        if (channelInstalled) return
        channelInstalled = true
        EventChannel(messenger, FACE_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                faceEventSink = events
            }

            override fun onCancel(arguments: Any?) {
                faceEventSink = null
            }
        })
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "initialize" -> initialize(call, result)
                "setLens" -> setLens(call, result)
                "takePicture" -> takePicture(result)
                "startRecording" -> startRecording(call, result)
                "stopRecording" -> stopRecording(result)
                "setFlash" -> setFlash(call, result)
                "setVideoQuality" -> setVideoQuality(call, result)
                "setZoom" -> setZoom(call, result)
                "focus" -> focus(call, result)
                "setPreviewLook" -> setPreviewLook(call, result)
                "dispose" -> {
                    release()
                    result.success(null)
                }
                // Kept as harmless compatibility shims for older Flutter code.
                "setFilter", "setOverlay" -> result.success(true)
                else -> result.notImplemented()
            }
        }
    }

    private fun setPreviewLook(call: MethodCall, result: MethodChannel.Result) {
        val view = previewView
        if (view == null) {
            result.error("PREVIEW_NOT_READY", "Camera preview is not ready.", null)
            return
        }
        try {
            val filterId = call.argument<String>("filterId") ?: "original"
            val effectId = call.argument<String>("effectId") ?: "none"
            val matrix = ColorMatrix()
            val filterStrength = (call.argument<Double>("filterStrength") ?: 1.0).toFloat().coerceIn(0f, 1f)
            val effectStrength = (call.argument<Double>("effectStrength") ?: 1.0).toFloat().coerceIn(0f, 1f)
            val filter = filterMatrix(filterId)?.let { blendMatrix(it, filterStrength) }
            val effect = effectMatrix(effectId)?.let { blendMatrix(it, effectStrength) }
            if (filter == null && effect == null) {
                view.setLayerType(View.LAYER_TYPE_NONE, null)
            } else {
                if (filter != null) matrix.set(filter)
                if (effect != null) matrix.postConcat(ColorMatrix(effect))
                val paint = Paint(Paint.FILTER_BITMAP_FLAG).apply {
                    colorFilter = ColorMatrixColorFilter(matrix)
                }
                // PreviewView uses COMPATIBLE/TextureView mode; a hardware layer
                // applies the color matrix to the live camera texture itself.
                view.setLayerType(View.LAYER_TYPE_HARDWARE, paint)
            }
            result.success(true)
        } catch (error: Exception) {
            Log.e(TAG, "Could not apply live preview color matrix", error)
            result.error("PREVIEW_LOOK_FAILED", error.message, null)
        }
    }

    private fun blendMatrix(matrix: FloatArray, strength: Float): FloatArray {
        val identity = floatArrayOf(
            1f,0f,0f,0f,0f, 0f,1f,0f,0f,0f,
            0f,0f,1f,0f,0f, 0f,0f,0f,1f,0f
        )
        return FloatArray(20) { index ->
            identity[index] + (matrix[index] - identity[index]) * strength
        }
    }

    private fun filterMatrix(id: String): FloatArray? = when (id) {
        "bw" -> floatArrayOf(
            .213f,.715f,.072f,0f,0f, .213f,.715f,.072f,0f,0f,
            .213f,.715f,.072f,0f,0f, 0f,0f,0f,1f,0f
        )
        "natural" -> floatArrayOf(
            1.04f,0f,0f,0f,2f, 0f,1.03f,0f,0f,2f,
            0f,0f,1.02f,0f,1f, 0f,0f,0f,1f,0f
        )
        "warm", "vintage" -> floatArrayOf(
            1.12f,.02f,0f,0f,8f, 0f,1.02f,0f,0f,2f,
            0f,0f,.82f,0f,-4f, 0f,0f,0f,1f,0f
        )
        "retro" -> floatArrayOf(
            1.10f,.03f,0f,0f,10f, .01f,.98f,0f,0f,3f,
            0f,0f,.78f,0f,-2f, 0f,0f,0f,1f,0f
        )
        "sepia" -> floatArrayOf(
            .393f,.769f,.189f,0f,0f, .349f,.686f,.168f,0f,0f,
            .272f,.534f,.131f,0f,0f, 0f,0f,0f,1f,0f
        )
        "rose" -> floatArrayOf(
            1.10f,.02f,.04f,0f,5f, .02f,.96f,.02f,0f,0f,
            .04f,.01f,1.08f,0f,4f, 0f,0f,0f,1f,0f
        )
        "teal" -> floatArrayOf(
            .92f,.02f,.02f,0f,0f, .02f,1.04f,.02f,0f,2f,
            .02f,.08f,1.12f,0f,8f, 0f,0f,0f,1f,0f
        )
        "pastel" -> floatArrayOf(
            .92f,.03f,.03f,0f,18f, .03f,.92f,.03f,0f,18f,
            .03f,.03f,.92f,0f,18f, 0f,0f,0f,1f,0f
        )
        "cinematic" -> floatArrayOf(
            1.12f,.02f,-.04f,0f,-8f, -.02f,1.04f,.02f,0f,1f,
            .02f,.06f,.92f,0f,3f, 0f,0f,0f,1f,0f
        )
        "sunset" -> floatArrayOf(
            1.18f,.03f,0f,0f,10f, .02f,1.02f,0f,0f,2f,
            0f,0f,.82f,0f,-8f, 0f,0f,0f,1f,0f
        )
        "emerald" -> floatArrayOf(
            .94f,.04f,.02f,0f,0f, .02f,1.12f,.04f,0f,4f,
            .04f,.08f,.92f,0f,0f, 0f,0f,0f,1f,0f
        )
        "lavender" -> floatArrayOf(
            1.02f,.02f,.08f,0f,4f, .02f,.94f,.06f,0f,0f,
            .06f,.02f,1.14f,0f,8f, 0f,0f,0f,1f,0f
        )
        "midnight" -> floatArrayOf(
            .78f,.02f,.08f,0f,-12f, .02f,.84f,.12f,0f,-8f,
            .08f,.12f,1.18f,0f,8f, 0f,0f,0f,1f,0f
        )
        "ins_style" -> floatArrayOf(
            1.22f,-.08f,-.08f,0f,0f, -.08f,1.22f,-.08f,0f,0f,
            -.08f,-.08f,1.22f,0f,0f, 0f,0f,0f,1f,0f
        )
        "cool" -> floatArrayOf(
            .94f,0f,0f,0f,0f, 0f,1.02f,0f,0f,0f,
            0f,0f,1.14f,0f,8f, 0f,0f,0f,1f,0f
        )
        "vivid", "ins_style" -> floatArrayOf(
            1.22f,-.08f,-.08f,0f,0f, -.08f,1.22f,-.08f,0f,0f,
            -.08f,-.08f,1.22f,0f,0f, 0f,0f,0f,1f,0f
        )
        "soft" -> floatArrayOf(
            1.06f,0f,0f,0f,8f, 0f,1.06f,0f,0f,8f,
            0f,0f,1.06f,0f,8f, 0f,0f,0f,1f,0f
        )
        "dramatic" -> floatArrayOf(
            1.28f,0f,0f,0f,-18f, 0f,1.28f,0f,0f,-18f,
            0f,0f,1.28f,0f,-18f, 0f,0f,0f,1f,0f
        )
        else -> null
    }

    private fun effectMatrix(id: String): FloatArray? = when (id) {
        "fade" -> floatArrayOf(
            .90f,0f,0f,0f,22f, 0f,.90f,0f,0f,22f,
            0f,0f,.90f,0f,22f, 0f,0f,0f,1f,0f
        )
        "matte" -> floatArrayOf(
            .88f,0f,0f,0f,28f, 0f,.88f,0f,0f,28f,
            0f,0f,.88f,0f,28f, 0f,0f,0f,1f,0f
        )
        "sunlight" -> floatArrayOf(
            1.08f,.02f,0f,0f,18f, .02f,1.02f,0f,0f,10f,
            0f,0f,.88f,0f,-2f, 0f,0f,0f,1f,0f
        )
        "dreamy" -> floatArrayOf(
            .94f,0f,0f,0f,22f, 0f,.94f,0f,0f,22f,
            0f,0f,.94f,0f,22f, 0f,0f,0f,1f,0f
        )
        "noir" -> floatArrayOf(
            .255f,.715f,.072f,0f,-18f, .255f,.715f,.072f,0f,-18f,
            .255f,.715f,.072f,0f,-18f, 0f,0f,0f,1f,0f
        )
        "bloom" -> floatArrayOf(
            1.08f,0f,0f,0f,12f, 0f,1.06f,0f,0f,12f,
            0f,0f,1.04f,0f,12f, 0f,0f,0f,1f,0f
        )
        "light_leak" -> floatArrayOf(
            1.10f,.02f,.02f,0f,28f, .02f,1.02f,.02f,0f,14f,
            .02f,.02f,.92f,0f,0f, 0f,0f,0f,1f,0f
        )
        "frost" -> floatArrayOf(
            .90f,.03f,.10f,0f,18f, .02f,1.02f,.04f,0f,18f,
            .08f,.10f,1.18f,0f,30f, 0f,0f,0f,1f,0f
        )
        else -> null
    }

    private fun selector(direction: String): CameraSelector =
        if (direction == "front") CameraSelector.DEFAULT_FRONT_CAMERA
        else CameraSelector.DEFAULT_BACK_CAMERA

    private fun bindCamera(direction: String) {
        val owner = activity ?: throw IllegalStateException("Camera activity is unavailable.")
        val view = previewView ?: throw IllegalStateException("Camera preview view is unavailable.")
        val lifecycleOwner = owner as? LifecycleOwner
            ?: throw IllegalStateException("Activity is not a LifecycleOwner.")

        // Fully unbind the previous lens before binding the next one. Updating
        // cameraSelector on a live controller alone left some devices in a
        // permanently black preview state.
        val oldController = controller
        view.controller = null
        try { oldController?.unbind() } catch (error: Exception) {
            Log.w(TAG, "Old camera controller unbind failed", error)
        }
        controller = null

        val nextController = LifecycleCameraController(owner)
        nextController.setImageCaptureMode(
            androidx.camera.core.ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY
        )
        nextController.setVideoCaptureQualitySelector(
            QualitySelector.from(
                when (selectedVideoQuality) {
                    "SD" -> Quality.SD
                    "FHD" -> Quality.FHD
                    else -> Quality.HD
                }
            )
        )
        nextController.setEnabledUseCases(
            androidx.camera.view.CameraController.IMAGE_CAPTURE or
                androidx.camera.view.CameraController.IMAGE_ANALYSIS
        )
        nextController.setImageAnalysisAnalyzer(analysisExecutor) { imageProxy ->
            val mediaImage = imageProxy.image
            if (mediaImage == null) {
                imageProxy.close()
            } else {
                val rotation = imageProxy.imageInfo.rotationDegrees
                try {
                    val input = InputImage.fromMediaImage(mediaImage, rotation)
                    faceDetector.process(input)
                        .addOnSuccessListener(analysisExecutor) { faces ->
                            val now = SystemClock.elapsedRealtime()
                            if (now - lastFaceEventAt >= 50L) {
                                lastFaceEventAt = now
                                val uprightWidth = if (rotation == 90 || rotation == 270) imageProxy.height else imageProxy.width
                                val uprightHeight = if (rotation == 90 || rotation == 270) imageProxy.width else imageProxy.height
                                val payload = mapOf(
                                    "imageWidth" to uprightWidth,
                                    "imageHeight" to uprightHeight,
                                    "faces" to faces.map { face ->
                                        val bounds = face.boundingBox
                                        mapOf(
                                            "left" to bounds.left.toDouble(),
                                            "top" to bounds.top.toDouble(),
                                            "right" to bounds.right.toDouble(),
                                            "bottom" to bounds.bottom.toDouble(),
                                            "yaw" to face.headEulerAngleY.toDouble(),
                                            "roll" to face.headEulerAngleZ.toDouble(),
                                            "trackingId" to (face.trackingId ?: -1)
                                        )
                                    }
                                )
                                mainHandler.post { faceEventSink?.success(payload) }
                            }
                        }
                        .addOnFailureListener(analysisExecutor) { error ->
                            Log.w(TAG, "Face analysis frame failed", error)
                        }
                        .addOnCompleteListener(analysisExecutor) { imageProxy.close() }
                } catch (error: Exception) {
                    imageProxy.close()
                    Log.w(TAG, "Could not create ML Kit input frame", error)
                }
            }
        }
        nextController.cameraSelector = selector(direction)

        try {
            view.controller = nextController
            nextController.bindToLifecycle(lifecycleOwner)
            controller = nextController
            currentDirection = direction
            Log.i(TAG, "Camera bound successfully: $direction")
        } catch (error: Exception) {
            view.controller = null
            try { nextController.unbind() } catch (_: Exception) {}
            controller = null
            Log.e(TAG, "Camera bind failed for $direction", error)
            throw error
        }
    }

    private fun initialize(call: MethodCall, result: MethodChannel.Result) {
        val direction = call.argument<String>("direction") ?: currentDirection
        try {
            if (controller == null) {
                bindCamera(direction)
            } else if (direction != currentDirection) {
                bindCamera(direction)
            } else {
                previewView?.controller = controller
            }
            result.success(true)
        } catch (error: Exception) {
            Log.e(TAG, "CameraX initialization failed", error)
            result.error("CAMERA_INIT_FAILED", error.message ?: "Could not initialize CameraX.", null)
        }
    }

    private fun setLens(call: MethodCall, result: MethodChannel.Result) {
        if (recording != null) {
            result.error("CAMERA_BUSY", "Stop recording before switching cameras.", null)
            return
        }
        val direction = call.argument<String>("direction") ?: "back"
        if (direction == currentDirection && controller != null) {
            result.success(true)
            return
        }
        val previousDirection = currentDirection
        try {
            bindCamera(direction)
            result.success(true)
        } catch (error: Exception) {
            Log.e(TAG, "Camera switch failed; restoring $previousDirection", error)
            try {
                bindCamera(previousDirection)
            } catch (restoreError: Exception) {
                Log.e(TAG, "Previous camera could not be restored", restoreError)
            }
            result.error("CAMERA_SWITCH_FAILED", error.message ?: "Could not switch camera.", null)
        }
    }

    private fun takePicture(result: MethodChannel.Result) {
        val owner = activity
        val cameraController = controller
        if (owner == null || cameraController == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
            return
        }
        val output = File(owner.cacheDir, "snapshot_${System.currentTimeMillis()}.jpg")
        val options = androidx.camera.core.ImageCapture.OutputFileOptions.Builder(output).build()
        try {
            cameraController.takePicture(
                options,
                ContextCompat.getMainExecutor(owner),
                object : androidx.camera.core.ImageCapture.OnImageSavedCallback {
                    override fun onImageSaved(outputFileResults: androidx.camera.core.ImageCapture.OutputFileResults) {
                        result.success(output.absolutePath)
                    }

                    override fun onError(exception: androidx.camera.core.ImageCaptureException) {
                        Log.e(TAG, "Photo capture failed", exception)
                        result.error("PHOTO_CAPTURE_FAILED", exception.message, null)
                    }
                }
            )
        } catch (error: Exception) {
            result.error("PHOTO_CAPTURE_FAILED", error.message, null)
        }
    }

    private fun startRecording(call: MethodCall, result: MethodChannel.Result) {
        val owner = activity
        val cameraController = controller
        if (owner == null || cameraController == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
            return
        }
        if (recording != null) {
            result.error("ALREADY_RECORDING", "A recording is already active.", null)
            return
        }
        try {
            cameraController.setEnabledUseCases(
                androidx.camera.view.CameraController.VIDEO_CAPTURE or
                    androidx.camera.view.CameraController.IMAGE_ANALYSIS
            )
            val directory = owner.getExternalFilesDir(android.os.Environment.DIRECTORY_MOVIES)
                ?: owner.filesDir
            if (!directory.exists()) directory.mkdirs()
            val output = File(directory, "SnapShot_${System.currentTimeMillis()}.mp4")
            val audioEnabled = call.argument<Boolean>("audioEnabled") ?: false
            val audioConfig = if (audioEnabled) AudioConfig.create(true) else AudioConfig.AUDIO_DISABLED
            recording = cameraController.startRecording(
                FileOutputOptions.Builder(output).build(),
                audioConfig,
                ContextCompat.getMainExecutor(owner)
            ) { event ->
                if (event is VideoRecordEvent.Finalize) {
                    recording = null
                    try {
                        cameraController.setEnabledUseCases(
                            androidx.camera.view.CameraController.IMAGE_CAPTURE or
                                androidx.camera.view.CameraController.IMAGE_ANALYSIS
                        )
                    } catch (restoreError: Exception) {
                        Log.e(TAG, "Could not restore photo capture use case", restoreError)
                    }
                    val stopResult = pendingStopResult
                    pendingStopResult = null
                    if (event.hasError()) {
                        stopResult?.error(
                            "VIDEO_FINALIZE_FAILED",
                            "Video recording failed: ${event.error}",
                            null
                        )
                    } else {
                        stopResult?.success(output.absolutePath)
                    }
                }
            }
            result.success(output.absolutePath)
        } catch (error: Exception) {
            recording = null
            try {
                cameraController.setEnabledUseCases(
                    androidx.camera.view.CameraController.IMAGE_CAPTURE or
                        androidx.camera.view.CameraController.IMAGE_ANALYSIS
                )
            } catch (restoreError: Exception) {
                Log.e(TAG, "Could not restore photo capture after recording start failure", restoreError)
            }
            result.error("VIDEO_START_FAILED", error.message, null)
        }
    }

    private fun stopRecording(result: MethodChannel.Result) {
        val active = recording
        if (active == null) {
            result.error("NOT_RECORDING", "There is no active recording.", null)
            return
        }
        if (pendingStopResult != null) {
            result.error("STOP_PENDING", "The recording is already being finalized.", null)
            return
        }
        pendingStopResult = result
        active.stop()
    }

    private fun setVideoQuality(call: MethodCall, result: MethodChannel.Result) {
        val cameraController = controller
        if (cameraController == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
            return
        }
        if (recording != null) {
            result.error("CAMERA_BUSY", "Stop recording before changing video quality.", null)
            return
        }
        try {
            val quality = when (call.argument<String>("quality") ?: "HD") {
                "SD" -> Quality.SD
                "FHD" -> Quality.FHD
                else -> Quality.HD
            }
            cameraController.setVideoCaptureQualitySelector(QualitySelector.from(quality))
            selectedVideoQuality = call.argument<String>("quality") ?: "HD"
            result.success(true)
        } catch (error: Exception) {
            result.error("VIDEO_QUALITY_FAILED", error.message ?: "Could not set video quality.", null)
        }
    }

    private fun setFlash(call: MethodCall, result: MethodChannel.Result) {
        val cameraController = controller
        if (cameraController == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
            return
        }
        try {
            when (call.argument<String>("mode") ?: "off") {
                "torch" -> {
                    cameraController.setImageCaptureFlashMode(androidx.camera.core.ImageCapture.FLASH_MODE_OFF)
                    cameraController.enableTorch(true)
                }
                "auto" -> {
                    cameraController.enableTorch(false)
                    cameraController.setImageCaptureFlashMode(androidx.camera.core.ImageCapture.FLASH_MODE_AUTO)
                }
                "always" -> {
                    cameraController.enableTorch(false)
                    cameraController.setImageCaptureFlashMode(androidx.camera.core.ImageCapture.FLASH_MODE_ON)
                }
                else -> {
                    cameraController.enableTorch(false)
                    cameraController.setImageCaptureFlashMode(androidx.camera.core.ImageCapture.FLASH_MODE_OFF)
                }
            }
            result.success(true)
        } catch (error: Exception) {
            result.error("FLASH_FAILED", error.message, null)
        }
    }

    private fun focus(call: MethodCall, result: MethodChannel.Result) {
        val cameraController = controller
        val view = previewView
        val owner = activity
        if (cameraController == null || view == null || owner == null || view.width <= 0 || view.height <= 0) {
            result.error("CAMERA_NOT_READY", "Camera preview is not ready for focus.", null)
            return
        }
        // Ignore rapid repeated taps. CameraX cancels the previous metering
        // future when a new startFocusAndMetering request arrives; cancellation
        // is expected behavior, not a fatal camera error.
        val now = SystemClock.elapsedRealtime()
        if (now - lastFocusRequestAt < 300L) {
            result.success(false)
            return
        }
        lastFocusRequestAt = now
        val x = (call.argument<Double>("x") ?: 0.5).toFloat().coerceIn(0f, 1f)
        val y = (call.argument<Double>("y") ?: 0.5).toFloat().coerceIn(0f, 1f)
        try {
            val point = view.meteringPointFactory.createPoint(
                x * view.width.toFloat(),
                y * view.height.toFloat()
            )
            val action = FocusMeteringAction.Builder(point)
                .setAutoCancelDuration(3, TimeUnit.SECONDS)
                .build()
            val future = cameraController.cameraControl.startFocusAndMetering(action)
            future.addListener({
                try {
                    future.get()
                    result.success(true)
                } catch (error: Exception) {
                    val root = error.cause ?: error
                    if (root.javaClass.simpleName.contains("CameraControlOperationCanceled") ||
                        root is java.util.concurrent.CancellationException) {
                        result.success(false)
                    } else {
                        Log.w(TAG, "Focus request failed without stopping camera preview", error)
                        result.success(false)
                    }
                }
            }, ContextCompat.getMainExecutor(owner))
        } catch (error: Exception) {
            Log.w(TAG, "Focus request was rejected; keeping camera preview alive", error)
            result.success(false)
        }
    }

    private fun setZoom(call: MethodCall, result: MethodChannel.Result) {
        val ratio = call.argument<Double>("ratio")?.toFloat()
        if (ratio == null || ratio <= 0f) {
            result.error("INVALID_ZOOM", "Zoom ratio must be greater than zero.", null)
            return
        }
        val owner = activity
        val future = controller?.setZoomRatio(ratio)
        if (future == null || owner == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
            return
        }
        future.addListener({
            try {
                future.get()
                result.success(true)
            } catch (error: Exception) {
                result.error("ZOOM_FAILED", error.cause?.message ?: error.message, null)
            }
        }, ContextCompat.getMainExecutor(owner))
    }

    fun release() {
        try { recording?.stop() } catch (_: Exception) {}
        recording = null
        pendingStopResult?.error("CAMERA_RELEASED", "Camera was released.", null)
        pendingStopResult = null
        val old = controller
        try { old?.clearImageAnalysisAnalyzer() } catch (_: Exception) {}
        controller = null
        try { old?.unbind() } catch (error: Exception) {
            Log.w(TAG, "Camera unbind failed during release", error)
        }
        previewView?.controller = null
    }

    fun detach(view: PreviewView) {
        if (previewView === view) {
            release()
            previewView = null
            activity = null
        }
    }
}
