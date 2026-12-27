package com.snapshotpro.app

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.audio.GainProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.OverlayEffect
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

    fun export(
        context: Context,
        videoPath: String,
        musicPath: String?,
        musicVolume: Float,
        timestampTemplate: String?,
        language: String,
        recordingStartMillis: Long,
        callback: (String?, String?) -> Unit
    ) {
        val videoFile = File(videoPath)
        require(videoFile.isFile) { "Recorded video file was not found" }
        val outputFile = File(context.cacheDir, "SnapShot_Final_${System.currentTimeMillis()}.mp4")
        val videoEffects = if (!timestampTemplate.isNullOrBlank()) {
            listOf(OverlayEffect(listOf(
                TimestampRenderer.videoOverlay(timestampTemplate, language, recordingStartMillis)
            )))
        } else {
            emptyList()
        }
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
            .addListener(listener)
            .build()
        activeTransformer = transformer
        transformer.start(composition, outputFile.absolutePath)
    }
}
