package com.snapshotpro.app

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.CanvasOverlay
import kotlin.math.max
import kotlin.math.min

internal data class FaceSample(
    val timeMs: Long,
    val centerX: Float,
    val top: Float,
    val width: Float,
    val roll: Float,
    val yaw: Float
)

@OptIn(UnstableApi::class)
internal class VideoFrameOverlay(private val templateId: String) : CanvasOverlay(true) {
    override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
        val width = canvas.width.toFloat()
        val height = canvas.height.toFloat()
        if (width <= 0f || height <= 0f) return
        val rect = RectF(0f, 0f, width, height)
        val gold = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(232, 190, 86)
            style = Paint.Style.STROKE
            strokeWidth = max(3f, width * .004f)
        }
        val white = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = max(2f, width * .0025f)
        }
        when (templateId) {
            "gold" -> {
                canvas.drawRoundRect(RectF(10f, 10f, width - 10f, height - 10f), 12f, 12f, gold)
                val inner = Paint(gold).apply { strokeWidth = max(1.5f, width * .0015f) }
                canvas.drawRoundRect(RectF(18f, 18f, width - 18f, height - 18f), 8f, 8f, inner)
            }
            "film" -> {
                val bandHeight = max(24f, height * .035f)
                val band = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(190, 8, 8, 8) }
                canvas.drawRect(0f, 0f, width, bandHeight, band)
                canvas.drawRect(0f, height - bandHeight, width, height, band)
                val hole = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(245, 245, 245) }
                var x = 12f
                while (x < width - 10f) {
                    canvas.drawRoundRect(RectF(x, bandHeight * .28f, x + bandHeight * .45f, bandHeight * .7f), 3f, 3f, hole)
                    canvas.drawRoundRect(RectF(x, height - bandHeight * .7f, x + bandHeight * .45f, height - bandHeight * .28f), 3f, 3f, hole)
                    x += bandHeight * .95f
                }
            }
            "polaroid" -> {
                val border = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(248, 245, 234); style = Paint.Style.STROKE; strokeWidth = max(8f, width * .012f) }
                canvas.drawRect(rect, border)
                val bottom = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(235, 248, 245, 234) }
                canvas.drawRect(0f, height - height * .13f, width, height, bottom)
            }
            "neon" -> {
                val cyan = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(64, 235, 255); style = Paint.Style.STROKE; strokeWidth = max(4f, width * .004f) }
                val pink = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(255, 55, 190); style = Paint.Style.STROKE; strokeWidth = max(2f, width * .002f) }
                canvas.drawRoundRect(RectF(8f, 8f, width - 8f, height - 8f), 18f, 18f, cyan)
                canvas.drawRoundRect(RectF(16f, 16f, width - 16f, height - 16f), 14f, 14f, pink)
            }
            "minimal", "white_frame" -> {
                canvas.drawRect(RectF(12f, 12f, width - 12f, height - 12f), white)
                if (templateId == "white_frame") {
                    val inner = Paint(white).apply { strokeWidth = max(2f, width * .002f) }
                    canvas.drawRect(RectF(20f, 20f, width - 20f, height - 20f), inner)
                }
            }
            "corner_gold", "classic" -> {
                val paint = if (templateId == "corner_gold") gold else white
                val length = min(width, height) * .075f
                val margin = max(12f, width * .018f)
                for (x in listOf(margin, width - margin)) {
                    for (y in listOf(margin, height - margin)) {
                        val sx = if (x < width / 2f) 1f else -1f
                        val sy = if (y < height / 2f) 1f else -1f
                        canvas.drawLine(x, y, x + sx * length, y, paint)
                        canvas.drawLine(x, y, x, y + sy * length, paint)
                    }
                }
            }
            "instant" -> {
                val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(70, 255, 255, 255) }
                canvas.drawRect(10f, height - 76f, width - 10f, height - 10f, fill)
                canvas.drawRect(RectF(10f, 10f, width - 10f, height - 10f), white)
            }
        }
    }
}

@OptIn(UnstableApi::class)
internal class VideoStickerOverlay(
    private val sticker: String,
    private val samples: List<FaceSample>
) : CanvasOverlay(true) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textAlign = Paint.Align.CENTER
        typeface = Typeface.DEFAULT
        setShadowLayer(8f, 0f, 2f, Color.BLACK)
    }

    override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
        if (samples.isEmpty()) return
        val timeMs = presentationTimeUs / 1000L
        var before: FaceSample? = null
        var after: FaceSample? = null
        for (sample in samples) {
            if (sample.timeMs <= timeMs) before = sample
            else { after = sample; break }
        }
        val a = before ?: samples.first()
        if (timeMs - a.timeMs > 550L || a.timeMs - timeMs > 250L) return
        val b = after ?: a
        val fraction = if (b.timeMs > a.timeMs) {
            ((timeMs - a.timeMs).toFloat() / (b.timeMs - a.timeMs).toFloat()).coerceIn(0f, 1f)
        } else 0f
        fun mix(first: Float, second: Float) = first + (second - first) * fraction
        val width = canvas.width.toFloat()
        val height = canvas.height.toFloat()
        val faceWidth = mix(a.width, b.width).coerceIn(.05f, .8f)
        val stickerSize = (faceWidth * width * .58f).coerceIn(48f, width * .28f)
        val centerX = mix(a.centerX, b.centerX) * width + mix(a.yaw, b.yaw).coerceIn(-35f, 35f) * .45f
        val top = mix(a.top, b.top) * height - stickerSize * .58f
        val centerY = top + stickerSize * .5f
        paint.textSize = stickerSize * .82f
        canvas.save()
        canvas.rotate(mix(a.roll, b.roll), centerX, centerY)
        canvas.drawText(sticker, centerX, centerY + paint.textSize * .34f, paint)
        canvas.restore()
    }
}

@OptIn(UnstableApi::class)
internal class VideoEffectOverlay(private val effectId: String) : CanvasOverlay(true) {
    override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
        val width = canvas.width.toFloat()
        val height = canvas.height.toFloat()
        if (width <= 0f || height <= 0f) return
        when (effectId) {
            "vignette" -> {
                val paint = Paint(Paint.ANTI_ALIAS_FLAG)
                paint.shader = RadialGradient(
                    width / 2f, height / 2f, max(width, height) * .76f,
                    intArrayOf(Color.TRANSPARENT, Color.argb(150, 0, 0, 0)),
                    floatArrayOf(.48f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, width, height, paint)
            }
            "glow" -> {
                val paint = Paint(Paint.ANTI_ALIAS_FLAG)
                paint.shader = RadialGradient(
                    width / 2f, height / 2f, max(width, height) * .78f,
                    intArrayOf(Color.argb(34, 255, 255, 255), Color.TRANSPARENT),
                    floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, width, height, paint)
            }
            "light_leak", "sunlight" -> {
                val paint = Paint(Paint.ANTI_ALIAS_FLAG)
                paint.shader = RadialGradient(
                    width * .12f, height * .08f, max(width, height) * .82f,
                    intArrayOf(Color.argb(78, 255, 176, 92), Color.TRANSPARENT),
                    floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawRect(0f, 0f, width, height, paint)
            }
            "grain" -> {
                val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 1.1f }
                var y = 9f
                while (y < height) {
                    var x = 7f
                    while (x < width) {
                        val selector = ((x.toInt() * 31 + y.toInt() * 17) % 7)
                        paint.color = Color.argb(if (selector < 2) 42 else 18, 255, 255, 255)
                        canvas.drawPoint(x, y, paint)
                        x += 37f
                    }
                    y += 31f
                }
            }
        }
    }
}
