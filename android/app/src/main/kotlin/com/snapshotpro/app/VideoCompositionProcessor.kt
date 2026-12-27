package com.snapshotpro.app

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.GainProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Brightness
import androidx.media3.effect.Contrast
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.RgbAdjustment
import androidx.media3.effect.RgbFilter
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import java.io.File

@OptIn(UnstableApi::class)
internal object VideoCompositionProcessor {
    private var activeTransformer: Transformer? = null

    private fun colorEffects(filterId: String, effectId: String?, filterStrength: Float, effectStrength: Float): List<Effect> {
        val result = mutableListOf<Effect>()
        var strength = filterStrength.coerceIn(0f, 1f)
        fun rgb(red: Float, green: Float, blue: Float) {
            result.add(
                RgbAdjustment.Builder()
                    .setRedScale(1f + (red - 1f) * strength)
                    .setGreenScale(1f + (green - 1f) * strength)
                    .setBlueScale(1f + (blue - 1f) * strength)
                    .build()
            )
        }
        when (filterId) {
            "bw" -> result.add(RgbFilter.createGrayscaleFilter())
            "warm", "vintage", "retro" -> rgb(1.12f, 1.02f, .84f)
            "cool" -> rgb(.94f, 1.02f, 1.14f)
            "vivid", "ins_style" -> { rgb(1.15f, 1.15f, 1.15f); result.add(Contrast(.16f * filterStrength)) }
            "soft" -> result.add(Brightness(.03f * filterStrength))
            "dramatic" -> result.add(Contrast(.34f * filterStrength))
            "sepia" -> rgb(1.12f, .96f, .78f)
            "rose" -> rgb(1.10f, .98f, 1.08f)
            "teal" -> rgb(.94f, 1.05f, 1.12f)
            "pastel" -> { rgb(.96f, .96f, .96f); result.add(Brightness(.07f * filterStrength)) }
            "cinematic" -> { rgb(1.10f, 1.04f, .92f); result.add(Contrast(.18f * filterStrength)) }
            "sunset" -> rgb(1.16f, 1.03f, .82f)
            "emerald" -> rgb(.95f, 1.12f, .93f)
            "lavender" -> rgb(1.02f, .96f, 1.13f)
            "midnight" -> { rgb(.82f, .86f, 1.15f); result.add(Brightness(-.08f * filterStrength)) }
        }
        strength = effectStrength.coerceIn(0f, 1f)
        when (effectId) {
            "fade", "matte", "dreamy" -> result.add(Brightness(.07f * strength))
            "sunlight" -> { rgb(1.07f, 1.02f, .94f); result.add(Brightness(.08f * strength)) }
            "noir" -> { result.add(RgbFilter.createGrayscaleFilter()); result.add(Contrast(.24f * strength)) }
            "bloom", "glow" -> { result.add(Brightness(.10f * strength)); result.add(Contrast(.08f * strength)) }
            "light_leak" -> { rgb(1.08f, 1.02f, .94f); result.add(Brightness(.06f * strength)) }
            "frost" -> { rgb(.93f, 1.02f, 1.15f); result.add(Brightness(.04f * strength)) }
        }
        return result
    }

    fun export(
        context: Context,
        videoPath: String,
        musicPath: String?,
        musicVolume: Float,
        timestampTemplate: String?,
        language: String,
        recordingStartMillis: Long,
        filterId: String,
        effectId: String?,
        filterStrength: Float,
        effectStrength: Float,
        frameTemplateId: String?,
        stickerId: String?,
        faceSamples: List<FaceSample>,
        callback: (String?, String?) -> Unit
    ) {
        val videoFile = File(videoPath)
        require(videoFile.isFile) { "Recorded video file was not found" }
        val outputFile = File(context.cacheDir, "SnapShot_Final_${System.currentTimeMillis()}.mp4")
        val videoEffects = mutableListOf<Effect>()
        videoEffects.addAll(colorEffects(filterId, effectId, filterStrength, effectStrength))
        val overlays = mutableListOf<androidx.media3.effect.TextureOverlay>()
        if (!timestampTemplate.isNullOrBlank()) {
            overlays.add(TimestampRenderer.videoOverlay(timestampTemplate, language, recordingStartMillis))
        }
        if (!frameTemplateId.isNullOrBlank()) {
            overlays.add(VideoFrameOverlay(frameTemplateId))
        }
        if (!stickerId.isNullOrBlank() && faceSamples.isNotEmpty()) {
            overlays.add(VideoStickerOverlay(stickerId, faceSamples))
        }
        if (effectId in listOf("vignette", "glow", "light_leak", "sunlight", "grain")) {
            overlays.add(VideoEffectOverlay(effectId!!))
        }
        if (overlays.isNotEmpty()) videoEffects.add(OverlayEffect(overlays))
        val videoItem = EditedMediaItem.Builder(
            MediaItem.fromUri(Uri.fromFile(videoFile))
        ).setEffects(Effects(emptyList(), videoEffects)).build()
        val sequences = mutableListOf(
            EditedMediaItemSequence.withAudioAndVideoFrom(listOf(videoItem))
        )

        val validMusic = musicPath?.takeIf { it.isNotBlank() && File(it).isFile && musicVolume > 0f }
        if (validMusic != null) {
            val boundedVolume = musicVolume.coerceIn(0f, 1f)
            val gain = GainProcessor(object : GainProcessor.GainProvider {
                override fun getGainFactorAtSamplePosition(samplePosition: Long, sampleRate: Int): Float =
                    boundedVolume

                override fun isUnityUntil(samplePosition: Long, sampleRate: Int): Long =
                    if (boundedVolume >= 0.9999f) C.TIME_END_OF_SOURCE else C.TIME_UNSET
            })
            val musicItem = EditedMediaItem.Builder(
                MediaItem.fromUri(Uri.fromFile(File(validMusic)))
            ).setEffects(Effects(listOf(gain), emptyList())).build()
            val musicSequence = EditedMediaItemSequence.withAudioFrom(listOf(musicItem))
                .buildUpon()
                .setIsLooping(true)
                .build()
            sequences.add(musicSequence)
        }

        val composition = Composition.Builder(sequences).build()
        val mainHandler = Handler(Looper.getMainLooper())
        val listener = object : Transformer.Listener {
            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                mainHandler.post {
                    activeTransformer = null
                    callback(outputFile.absolutePath, null)
                }
            }

            override fun onError(
                composition: Composition,
                exportResult: ExportResult,
                exportException: ExportException
            ) {
                mainHandler.post {
                    activeTransformer = null
                    outputFile.delete()
                    callback(null, exportException.message ?: "Media composition failed")
                }
            }
        }
        val transformer = Transformer.Builder(context.applicationContext)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(listener)
            .build()
        activeTransformer = transformer
        transformer.start(composition, outputFile.absolutePath)
    }
}
