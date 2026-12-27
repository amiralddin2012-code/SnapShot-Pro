package com.snapshotpro.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.CanvasOverlay
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

internal object TimestampRenderer {
    private fun localeFor(language: String): Locale =
        if (language.lowercase(Locale.ROOT).startsWith("ar")) Locale("ar") else Locale.ENGLISH

    fun format(templateId: String, timestampMillis: Long, language: String): String {
        val locale = localeFor(language)
        val date = SimpleDateFormat("dd/MM/yyyy", locale).format(Date(timestampMillis))
        val time = SimpleDateFormat("hh:mm:ss a", locale).format(Date(timestampMillis))
        val day = SimpleDateFormat("EEEE", locale).format(Date(timestampMillis))
        return when (templateId) {
            "date_stamp" -> date
            "time_stamp" -> time
            "weekday_stamp" -> day
            else -> "$day  •  $date\n$time"
        }
    }

    fun draw(canvas: Canvas, width: Int, height: Int, templateId: String,
             language: String, timestampMillis: Long) {
        drawText(canvas, width, height, format(templateId, timestampMillis, language))
    }

    private fun drawText(canvas: Canvas, width: Int, height: Int, text: String) {
        if (width <= 0 || height <= 0) return
        val horizontalPadding = (width * 0.035f).coerceAtLeast(12f)
        val verticalPadding = (width * 0.018f).coerceAtLeast(7f)
        val textPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = (width * 0.034f).coerceIn(18f, 48f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }
        val maxTextWidth = (width * 0.88f).toInt().coerceAtLeast(120)
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, textPaint, maxTextWidth)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setIncludePad(false)
            .setLineSpacing(0f, 1.05f)
            .build()
        val boxWidth = layout.width + horizontalPadding * 2
        val boxHeight = layout.height + verticalPadding * 2
        val left = (width - boxWidth) / 2f
        val top = height - boxHeight - (height * 0.055f)
        val background = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(158, 12, 12, 16)
        }
        canvas.drawRoundRect(
            RectF(left, top, left + boxWidth, top + boxHeight),
            boxHeight * 0.24f, boxHeight * 0.24f, background
        )
        canvas.save()
        canvas.translate(left + horizontalPadding, top + verticalPadding)
        layout.draw(canvas)
        canvas.restore()
    }

    fun stampPhoto(path: String, templateId: String, language: String): String {
        val source = BitmapFactory.decodeFile(path)
            ?: throw IllegalArgumentException("Unable to decode captured photo")
        val bitmap = source.copy(Bitmap.Config.ARGB_8888, true)
            ?: run {
                source.recycle()
                throw IllegalStateException("Could not allocate timestamp bitmap")
            }
        source.recycle()
        draw(Canvas(bitmap), bitmap.width, bitmap.height, templateId, language, System.currentTimeMillis())
        val sourceFile = File(path)
        val output = File(sourceFile.parentFile, sourceFile.nameWithoutExtension + "_timestamp.jpg")
        FileOutputStream(output).use { stream ->
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 95, stream)) {
                throw IllegalStateException("Could not encode timestamp photo")
            }
            stream.flush()
        }
        bitmap.recycle()
        return output.absolutePath
    }

    @OptIn(UnstableApi::class)
    fun videoOverlay(templateId: String, language: String, startTimeMillis: Long): CanvasOverlay {
        return object : CanvasOverlay(true) {
            private var lastSecond = Long.MIN_VALUE
            private var cachedText = ""

            override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
                val timestamp = startTimeMillis + presentationTimeUs / 1000L
                val second = timestamp / 1000L
                if (second != lastSecond) {
                    cachedText = format(templateId, timestamp, language)
                    lastSecond = second
                }
                drawText(canvas, canvas.width, canvas.height, cachedText)
            }
        }
    }
}
