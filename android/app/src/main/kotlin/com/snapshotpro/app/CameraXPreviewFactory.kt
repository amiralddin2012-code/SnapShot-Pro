package com.snapshotpro.app

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.Typeface
import android.content.Context
import android.util.Log
import android.view.View
import androidx.camera.core.CameraEffect
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageProxy
import androidx.camera.view.LifecycleCameraController
import androidx.camera.view.PreviewView
import androidx.camera.view.video.AudioConfig
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.VideoRecordEvent
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.CanvasOverlay
import androidx.media3.effect.OverlayEffect as Media3OverlayEffect
import androidx.camera.media3.effect.Media3Effect
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions

@OptIn(UnstableApi::class)
class CameraXPreviewFactory(
    private val activity: Activity,
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return CameraXPreviewPlatformView(activity, context, messenger)
    }
}

@OptIn(UnstableApi::class)
private class CameraXPreviewPlatformView(
    activity: Activity,
    context: Context,
    messenger: BinaryMessenger
) : PlatformView {
    private val previewView = PreviewView(context).apply {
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

private data class TrackedFace(
    val centerX: Float,
    val top: Float,
    val width: Float
)

/**
 * A timestamp-driven Media3 overlay. Face coordinates are updated by ML Kit's
 * ImageAnalysis pipeline and consumed by the same GPU graph used for preview
 * and video encoding, so the sticker is burned into the recorded MP4.
 */
@OptIn(UnstableApi::class)
private class FaceStickerOverlay : CanvasOverlay(true) {
    @Volatile private var trackedFace: TrackedFace? = null
    @Volatile private var sticker: String? = null
    @Volatile private var filterId: String = "original"
    private val overlayLock = Any()
    private var staticOverlayBitmap: Bitmap? = null
    private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create("sans-serif", Typeface.NORMAL)
        setShadowLayer(10f, 0f, 4f, Color.argb(190, 0, 0, 0))
    }

    fun setSticker(value: String?) {
        sticker = value
    }

    fun setFilter(value: String) {
        filterId = value
    }

    fun setTrackedFace(value: TrackedFace?) {
        trackedFace = value
    }

    fun updateStaticOverlay(draw: (Canvas) -> Unit) {
        synchronized(overlayLock) {
            val bitmap = staticOverlayBitmap
                ?: Bitmap.createBitmap(720, 1280, Bitmap.Config.ARGB_8888).also {
                    staticOverlayBitmap = it
                }
            val bitmapCanvas = Canvas(bitmap)
            bitmapCanvas.drawColor(Color.TRANSPARENT, android.graphics.PorterDuff.Mode.CLEAR)
            draw(bitmapCanvas)
        }
    }

    fun clearStaticOverlay() {
        synchronized(overlayLock) {
            staticOverlayBitmap?.takeIf { !it.isRecycled }?.recycle()
            staticOverlayBitmap = null
        }
    }

    override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
        // Filter selection is data-only: never rebuild the Media3 GL graph while
        // the camera is streaming. A lightweight overlay keeps preview/recording live.
        val tint = when (filterId) {
            "warm", "vintage", "retro" -> Color.argb(24, 255, 166, 82)
            "cool" -> Color.argb(22, 72, 150, 255)
            "vivid", "ins_style" -> Color.argb(10, 255, 255, 255)
            "dramatic" -> Color.argb(18, 0, 0, 0)
            "soft", "natural" -> Color.argb(8, 255, 236, 218)
            "bw" -> Color.argb(38, 128, 128, 128)
            else -> Color.TRANSPARENT
        }
        if (tint != Color.TRANSPARENT) {
            canvas.drawColor(tint, android.graphics.PorterDuff.Mode.SRC_ATOP)
        }
        synchronized(overlayLock) {
            staticOverlayBitmap?.takeIf { !it.isRecycled }?.let { bitmap ->
                canvas.drawBitmap(
                    bitmap,
                    null,
                    RectF(0f, 0f, canvas.width.toFloat(), canvas.height.toFloat()),
                    bitmapPaint
                )
            }
        }
        val face = trackedFace ?: return
        val emoji = sticker ?: return
        if (emoji.isBlank()) return
        val size = (face.width * canvas.width * 0.92f).coerceIn(48f, 240f)
        paint.textSize = size
        paint.color = Color.WHITE
        val x = face.centerX * canvas.width
        val y = (face.top * canvas.height - size * 0.08f).coerceIn(size, canvas.height.toFloat())
        canvas.drawText(emoji, x, y, paint)
    }
}

@OptIn(UnstableApi::class)
internal object NativeCameraXBridge {
    private const val TAG = "SnapShotCameraX"
    private const val CHANNEL = "snapshot_pro/camera"
    private var activity: Activity? = null
    private var previewView: PreviewView? = null
    private var controller: LifecycleCameraController? = null
    private var media3Effect: Media3Effect? = null
    private var recording: androidx.camera.video.Recording? = null
    private var pendingStopResult: MethodChannel.Result? = null
    private var currentFilter = "original"
    private var currentTemplate: String? = null
    private var currentSticker: String? = null
    private var currentCreativeEffect: String? = null
    private var media3OverlayEffect: Media3OverlayEffect? = null
    private val faceStickerOverlay = FaceStickerOverlay()
    private var faceDetector: FaceDetector? = null
    private var faceAnalysisExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var smoothedFace: TrackedFace? = null
    private var channelInstalled = false

    fun attach(owner: Activity, view: PreviewView) {
        activity = owner
        previewView = view
    }

    fun installChannel(messenger: BinaryMessenger) {
        if (channelInstalled) return
        channelInstalled = true
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "initialize" -> initialize(call, result)
                "setLens" -> setLens(call, result)
                "setFilter" -> setFilter(call, result)
                "setOverlay" -> setOverlay(call, result)
                "takePicture" -> takePicture(result)
                "startRecording" -> startRecording(call, result)
                "stopRecording" -> stopRecording(result)
                "setFlash" -> setFlash(call, result)
                "setZoom" -> setZoom(call, result)
                "focus" -> focus(call, result)
                "dispose" -> {
                    release()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun initialize(call: MethodCall, result: MethodChannel.Result) {
        val owner = activity
        val view = previewView
        if (owner == null || view == null) {
            result.error("CAMERA_VIEW_MISSING", "Camera preview view is not ready.", null)
            return
        }
        try {
            if (controller == null) {
                val cameraController = LifecycleCameraController(owner)
                // Keep photo capture active initially. VideoCapture is enabled only
                // when recording starts to reduce simultaneous camera stream pressure.
                cameraController.setEnabledUseCases(
                    androidx.camera.view.CameraController.IMAGE_CAPTURE
                )
                val effect = Media3Effect(
                    owner,
                    CameraEffect.PREVIEW or CameraEffect.VIDEO_CAPTURE,
                    ContextCompat.getMainExecutor(owner)
                ) { error ->
                    Log.e(TAG, "Realtime effect pipeline failed", error)
                }
                val overlayEffect = Media3OverlayEffect(listOf(faceStickerOverlay))
                // Install the graph once. Replacing Media3 effects during an active
                // CameraX stream was the source of freezes/crashes on affected GPUs.
                effect.setEffects(listOf(overlayEffect))
                cameraController.setEffects(setOf(effect))
                media3Effect = effect
                media3OverlayEffect = overlayEffect
                controller = cameraController
                view.controller = cameraController
                cameraController.bindToLifecycle(owner as LifecycleOwner)
                configureFaceTracking(cameraController, owner)
            }
            val direction = call.argument<String>("direction") ?: "back"
            controller?.cameraSelector = if (direction == "front") {
                CameraSelector.DEFAULT_FRONT_CAMERA
            } else {
                CameraSelector.DEFAULT_BACK_CAMERA
            }
            applyFilter(currentFilter)
            result.success(true)
        } catch (error: Exception) {
            Log.e(TAG, "CameraX initialization failed", error)
            release()
            result.error("CAMERA_INIT_FAILED", error.message ?: "Could not initialize CameraX.", null)
        }
    }

    private fun setLens(call: MethodCall, result: MethodChannel.Result) {
        val direction = call.argument<String>("direction") ?: "back"
        try {
            controller?.cameraSelector = if (direction == "front") {
                CameraSelector.DEFAULT_FRONT_CAMERA
            } else {
                CameraSelector.DEFAULT_BACK_CAMERA
            }
            result.success(true)
        } catch (error: Exception) {
            result.error("CAMERA_SWITCH_FAILED", error.message, null)
        }
    }

    private fun setFilter(call: MethodCall, result: MethodChannel.Result) {
        currentFilter = call.argument<String>("filterId") ?: "original"
        try {
            applyFilter(currentFilter)
            result.success(true)
        } catch (error: Exception) {
            result.error("FILTER_FAILED", error.message, null)
        }
    }

    private fun applyFilter(filterId: String) {
        // Keep the installed GPU graph stable. Selection only updates volatile
        // overlay state, so no CameraX reconfiguration or GL resource churn occurs.
        faceStickerOverlay.setFilter(filterId)
    }

    private fun setOverlay(call: MethodCall, result: MethodChannel.Result) {
        // Do not replace/release a TextureOverlay while the recorder may still
        // be consuming frames from the active Media3 effect graph.
        if (recording != null) {
            result.error("OVERLAY_BUSY", "Stop recording before changing frames, stickers or effects.", null)
            return
        }
        currentTemplate = call.argument<String>("templateId")?.takeIf { it != "none" }
        currentSticker = call.argument<String>("stickerId")?.takeIf { it != "none" }
        currentCreativeEffect = call.argument<String>("effectId")?.takeIf { it != "none" }
        faceStickerOverlay.setSticker(currentSticker)
        try {
            // The overlay object is already installed in the Media3 graph.
            // Updating its backing bitmap/sticker is sufficient; calling setEffects()
            // here rebuilds the camera GL graph during a live session and can freeze
            // or crash devices with limited GPU/driver resources.
            rebuildOverlay()
            result.success(true)
        } catch (error: Exception) {
            Log.e(TAG, "Could not update realtime overlay", error)
            result.error("OVERLAY_FAILED", error.message, null)
        }
    }

    /**
     * Creates one transparent, frame-sized bitmap so the same selected frame/sticker
     * is composited by Media3 into both the live preview and the encoded MP4.
     * Face-anchored AR tracking is intentionally a separate ML pipeline.
     */
    private fun rebuildOverlay() {
        // Keep one CanvasOverlay instance attached to Media3 for the camera's
        // lifetime. Replacing/releasing TextureOverlay nodes on every tap could
        // race the GL render thread and freeze/crash the preview.
        faceStickerOverlay.updateStaticOverlay { canvas ->
            val width = canvas.width.toFloat()
            val height = canvas.height.toFloat()
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeJoin = Paint.Join.ROUND
            }
            val template = currentTemplate
            if (template != null) {
                val inset = if (template == "instant") 22f else 18f
                paint.color = when (template) {
                    "gold" -> Color.rgb(218, 176, 70)
                    "classic", "instant" -> Color.WHITE
                    else -> Color.rgb(238, 238, 238)
                }
                paint.strokeWidth = when (template) {
                    "film" -> 28f
                    "gold" -> 18f
                    else -> 14f
                }
                canvas.drawRect(RectF(inset, inset, width - inset, height - inset), paint)
                if (template == "instant") {
                    paint.style = Paint.Style.FILL
                    paint.color = Color.WHITE
                    canvas.drawRect(RectF(inset, height - 118f, width - inset, height - inset), paint)
                } else if (template == "film") {
                    paint.style = Paint.Style.FILL
                    paint.color = Color.rgb(28, 28, 28)
                    val holeWidth = 28f
                    val holeHeight = 12f
                    var x = 42f
                    while (x < width - 42f) {
                        canvas.drawRoundRect(RectF(x, 27f, x + holeWidth, 27f + holeHeight), 3f, 3f, paint)
                        canvas.drawRoundRect(RectF(x, height - 39f, x + holeWidth, height - 39f + holeHeight), 3f, 3f, paint)
                        x += 58f
                    }
                }
            }

            when (currentCreativeEffect) {
                "vignette" -> {
                    paint.style = Paint.Style.FILL
                    paint.shader = RadialGradient(
                        width / 2f, height / 2f, width * 0.78f,
                        intArrayOf(Color.TRANSPARENT, Color.argb(142, 0, 0, 0)),
                        floatArrayOf(0.52f, 1f), Shader.TileMode.CLAMP
                    )
                    canvas.drawRect(0f, 0f, width, height, paint)
                    paint.shader = null
                }
                "glow" -> {
                    paint.style = Paint.Style.FILL
                    paint.shader = RadialGradient(
                        width / 2f, height / 2f, width * 0.82f,
                        intArrayOf(Color.argb(38, 255, 255, 255), Color.TRANSPARENT),
                        floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
                    )
                    canvas.drawRect(0f, 0f, width, height, paint)
                    paint.shader = null
                }
                "fade", "matte" -> {
                    paint.style = Paint.Style.FILL
                    paint.color = Color.argb(30, 238, 230, 215)
                    canvas.drawRect(0f, 0f, width, height, paint)
                }
                "grain" -> {
                    paint.style = Paint.Style.FILL
                    val random = java.util.Random(27L)
                    repeat(3200) {
                        val x = random.nextFloat() * width
                        val y = random.nextFloat() * height
                        val alpha = 12 + random.nextInt(25)
                        val shade = if (random.nextBoolean()) 255 else 0
                        paint.color = Color.argb(alpha, shade, shade, shade)
                        canvas.drawPoint(x, y, paint)
                    }
                }
            }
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
        cameraController.takePicture(
            options,
            ContextCompat.getMainExecutor(owner),
            object : androidx.camera.core.ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(outputFileResults: androidx.camera.core.ImageCapture.OutputFileResults) {
                    result.success(output.absolutePath)
                }

                override fun onError(exception: androidx.camera.core.ImageCaptureException) {
                    result.error("PHOTO_CAPTURE_FAILED", exception.message, null)
                }
            }
        )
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
                androidx.camera.view.CameraController.VIDEO_CAPTURE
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
                            androidx.camera.view.CameraController.IMAGE_CAPTURE
                        )
                    } catch (restoreError: Exception) {
                        Log.e(TAG, "Could not restore photo capture use case", restoreError)
                    }
                    val stopResult = pendingStopResult
                    pendingStopResult = null
                    if (event.hasError()) {
                        stopResult?.error("VIDEO_FINALIZE_FAILED", "Video recording failed: ${event.error}", null)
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
                    androidx.camera.view.CameraController.IMAGE_CAPTURE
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

    private fun setFlash(call: MethodCall, result: MethodChannel.Result) {
        val cameraController = controller
        if (cameraController == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
            return
        }
        try {
            val mode = call.argument<String>("mode") ?: "off"
            when (mode) {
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
        if (cameraController == null || view == null || view.width <= 0 || view.height <= 0) {
            result.error("CAMERA_NOT_READY", "Camera preview is not ready for focus.", null)
            return
        }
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
                    result.error("FOCUS_FAILED", error.message, null)
                }
            }, ContextCompat.getMainExecutor(activity ?: return))
        } catch (error: Exception) {
            result.error("FOCUS_FAILED", error.message, null)
        }
    }

    private fun setZoom(call: MethodCall, result: MethodChannel.Result) {
        val ratio = call.argument<Double>("ratio")?.toFloat()
        if (ratio == null || ratio <= 0f) {
            result.error("INVALID_ZOOM", "Zoom ratio must be greater than zero.", null)
            return
        }
        val future = controller?.setZoomRatio(ratio)
        if (future == null) {
            result.error("CAMERA_NOT_READY", "Camera is not ready.", null)
        } else {
            val owner = activity
            if (owner == null) {
                result.error("CAMERA_NOT_READY", "Camera activity is not available.", null)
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
    }

    fun release() {
        try { recording?.stop() } catch (_: Exception) {}
        recording = null
        pendingStopResult?.error("CAMERA_RELEASED", "Camera was released.", null)
        pendingStopResult = null
        try { controller?.clearImageAnalysisAnalyzer() } catch (_: Exception) {}
        try { faceDetector?.close() } catch (_: Exception) {}
        faceDetector = null
        smoothedFace = null
        faceStickerOverlay.setTrackedFace(null)
        try { controller?.unbind() } catch (_: Exception) {}
        controller = null
        try { media3Effect?.close() } catch (_: Exception) {}
        media3Effect = null
        media3OverlayEffect = null
        faceStickerOverlay.clearStaticOverlay()
        previewView?.controller = null
    }

    fun detach(view: PreviewView) {
        if (previewView === view) {
            release()
            if (!faceAnalysisExecutor.isShutdown) faceAnalysisExecutor.shutdown()
            faceAnalysisExecutor = Executors.newSingleThreadExecutor()
            previewView = null
            activity = null
        }
    }

    private fun configureFaceTracking(cameraController: LifecycleCameraController, owner: Activity) {
        try {
            if (faceAnalysisExecutor.isShutdown) {
                faceAnalysisExecutor = Executors.newSingleThreadExecutor()
            }
            val options = FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .enableTracking()
                .setMinFaceSize(0.12f)
                .build()
            faceDetector?.close()
            faceDetector = FaceDetection.getClient(options)
            cameraController.setImageAnalysisAnalyzer(
                faceAnalysisExecutor,
                androidx.camera.core.ImageAnalysis.Analyzer { imageProxy ->
                    analyzeFaceFrame(imageProxy)
                }
            )
        } catch (error: Exception) {
            Log.e(TAG, "Face tracking could not be initialized; camera remains available", error)
        }
    }

    private fun analyzeFaceFrame(imageProxy: ImageProxy) {
        val mediaImage = imageProxy.image
        val detector = faceDetector
        if (mediaImage == null || detector == null) {
            imageProxy.close()
            return
        }
        val rotation = imageProxy.imageInfo.rotationDegrees
        val input = try {
            InputImage.fromMediaImage(mediaImage, rotation)
        } catch (error: Exception) {
            imageProxy.close()
            Log.w(TAG, "Could not create ML Kit input image", error)
            return
        }
        val orientedWidth = if (rotation == 90 || rotation == 270) imageProxy.height else imageProxy.width
        val orientedHeight = if (rotation == 90 || rotation == 270) imageProxy.width else imageProxy.height
        detector.process(input)
            .addOnSuccessListener { faces ->
                val face = faces.maxByOrNull { it.boundingBox.width().toLong() * it.boundingBox.height().toLong() }
                updateTrackedFace(face, orientedWidth, orientedHeight)
            }
            .addOnFailureListener { error ->
                Log.w(TAG, "Face detection frame failed", error)
            }
            .addOnCompleteListener {
                imageProxy.close()
            }
    }

    @Synchronized
    private fun updateTrackedFace(face: Face?, frameWidth: Int, frameHeight: Int) {
        if (face == null || frameWidth <= 0 || frameHeight <= 0) {
            smoothedFace = null
            faceStickerOverlay.setTrackedFace(null)
            return
        }
        val bounds = face.boundingBox
        val target = TrackedFace(
            centerX = (bounds.exactCenterX() / frameWidth).coerceIn(0f, 1f),
            top = (bounds.top.toFloat() / frameHeight).coerceIn(0f, 1f),
            width = (bounds.width().toFloat() / frameWidth).coerceIn(0.02f, 1f)
        )
        val previous = smoothedFace
        val smoothed = if (previous == null) target else TrackedFace(
            centerX = previous.centerX * 0.62f + target.centerX * 0.38f,
            top = previous.top * 0.62f + target.top * 0.38f,
            width = previous.width * 0.62f + target.width * 0.38f
        )
        smoothedFace = smoothed
        faceStickerOverlay.setTrackedFace(smoothed)
    }
}
