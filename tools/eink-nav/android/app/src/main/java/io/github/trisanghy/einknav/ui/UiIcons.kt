package io.github.trisanghy.einknav.ui

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import io.github.trisanghy.einknav.model.PlaceResult
import io.github.trisanghy.einknav.model.SavedPlace
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.cos
import kotlin.math.sin

object UiIcons {

    fun icon(
        context: Context,
        name: String,
        sizeDp: Int = 20,
        color: Int = Color.parseColor("#3C4043")
    ): Drawable {
        val px = (sizeDp * context.resources.displayMetrics.density).toInt().coerceAtLeast(12)
        return VectorIconDrawable(name, px, color)
    }

    fun speedLimitSign(context: Context, speedKmh: Int, sizeDp: Int = 46): Drawable {
        val px = (sizeDp * context.resources.displayMetrics.density).toInt().coerceAtLeast(24)
        return SpeedLimitSignDrawable(speedKmh, px)
    }

    fun residentialZoneSign(context: Context, widthDp: Int = 52, heightDp: Int = 38): Drawable {
        val d = context.resources.displayMetrics.density
        return ResidentialZoneSignDrawable((widthDp * d).toInt().coerceAtLeast(28), (heightDp * d).toInt().coerceAtLeast(20))
    }

    fun mapPreviewThumb(context: Context, kind: String, widthDp: Int = 64, heightDp: Int = 64): Drawable {
        val d = context.resources.displayMetrics.density
        return MapThumbDrawable(kind, (widthDp * d).toInt(), (heightDp * d).toInt())
    }

    private class VectorIconDrawable(
        private val name: String,
        private val sizePx: Int,
        private val tintColor: Int
    ) : Drawable() {

        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = tintColor
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = tintColor
            style = Paint.Style.FILL
        }

        override fun getIntrinsicWidth(): Int = sizePx
        override fun getIntrinsicHeight(): Int = sizePx

        override fun draw(canvas: Canvas) {
            val b = bounds
            val w = if (b.width() > 0) b.width().toFloat() else sizePx.toFloat()
            val h = if (b.height() > 0) b.height().toFloat() else sizePx.toFloat()
            val s = minOf(w, h)
            val ox = b.left + (w - s) / 2f
            val oy = b.top + (h - s) / 2f
            val u = s / 24f

            strokePaint.strokeWidth = (2.0f * u).coerceAtLeast(1.5f)
            canvas.save()
            canvas.translate(ox, oy)

            when (name) {
                "search" -> {
                    canvas.drawCircle(10.5f * u, 10.5f * u, 6.2f * u, strokePaint)
                    canvas.drawLine(15.2f * u, 15.2f * u, 20.2f * u, 20.2f * u, strokePaint)
                }
                "mic" -> {
                    val r = RectF(8.5f * u, 3f * u, 15.5f * u, 13.5f * u)
                    canvas.drawRoundRect(r, 3.5f * u, 3.5f * u, strokePaint)
                    val arc = RectF(5.5f * u, 7f * u, 18.5f * u, 17.5f * u)
                    canvas.drawArc(arc, 0f, 180f, false, strokePaint)
                    canvas.drawLine(12f * u, 17.5f * u, 12f * u, 21f * u, strokePaint)
                    canvas.drawLine(8.5f * u, 21f * u, 15.5f * u, 21f * u, strokePaint)
                }
                "gear" -> {
                    val cx = 12f * u
                    val cy = 12f * u
                    val rOuter = 9.6f * u
                    val rInner = 7.4f * u
                    val teeth = 8
                    val gearPath = Path()
                    val step = (Math.PI * 2.0) / teeth
                    for (i in 0 until teeth) {
                        val a0 = i * step - Math.PI / 2.0
                        val a1 = a0 + step * 0.22
                        val a2 = a0 + step * 0.34
                        val a3 = a0 + step * 0.66
                        val a4 = a0 + step * 0.78
                        val p0x = cx + rInner * cos(a0).toFloat()
                        val p0y = cy + rInner * sin(a0).toFloat()
                        if (i == 0) gearPath.moveTo(p0x, p0y) else gearPath.lineTo(p0x, p0y)
                        gearPath.lineTo(cx + rInner * cos(a1).toFloat(), cy + rInner * sin(a1).toFloat())
                        gearPath.lineTo(cx + rOuter * cos(a2).toFloat(), cy + rOuter * sin(a2).toFloat())
                        gearPath.lineTo(cx + rOuter * cos(a3).toFloat(), cy + rOuter * sin(a3).toFloat())
                        gearPath.lineTo(cx + rInner * cos(a4).toFloat(), cy + rInner * sin(a4).toFloat())
                    }
                    gearPath.close()
                    val prevWidth = strokePaint.strokeWidth
                    strokePaint.strokeWidth = (1.75f * u).coerceAtLeast(1.4f)
                    strokePaint.strokeJoin = Paint.Join.ROUND
                    canvas.drawPath(gearPath, strokePaint)
                    canvas.drawCircle(cx, cy, 3.1f * u, strokePaint)
                    strokePaint.strokeWidth = prevWidth
                }
                "volume_on" -> {
                    val body = Path().apply {
                        moveTo(4f * u, 9.5f * u)
                        lineTo(8f * u, 9.5f * u)
                        lineTo(13f * u, 5.5f * u)
                        lineTo(13f * u, 18.5f * u)
                        lineTo(8f * u, 14.5f * u)
                        lineTo(4f * u, 14.5f * u)
                        close()
                    }
                    canvas.drawPath(body, strokePaint)
                    canvas.drawArc(RectF(13f * u, 8.5f * u, 17.5f * u, 15.5f * u), -55f, 110f, false, strokePaint)
                    canvas.drawArc(RectF(13.5f * u, 5.5f * u, 21f * u, 18.5f * u), -55f, 110f, false, strokePaint)
                }
                "volume_off" -> {
                    val body = Path().apply {
                        moveTo(4f * u, 9.5f * u)
                        lineTo(8f * u, 9.5f * u)
                        lineTo(13f * u, 5.5f * u)
                        lineTo(13f * u, 18.5f * u)
                        lineTo(8f * u, 14.5f * u)
                        lineTo(4f * u, 14.5f * u)
                        close()
                    }
                    canvas.drawPath(body, strokePaint)
                    canvas.drawLine(16f * u, 9f * u, 21f * u, 15f * u, strokePaint)
                    canvas.drawLine(21f * u, 9f * u, 16f * u, 15f * u, strokePaint)
                }
                "pin" -> {
                    val p = Path().apply {
                        moveTo(12f * u, 21.5f * u)
                        cubicTo(12f * u, 21.5f * u, 5.5f * u, 14.5f * u, 5.5f * u, 9.5f * u)
                        arcTo(RectF(5.5f * u, 3f * u, 18.5f * u, 16f * u), 180f, 180f, false)
                        cubicTo(18.5f * u, 14.5f * u, 12f * u, 21.5f * u, 12f * u, 21.5f * u)
                        close()
                    }
                    canvas.drawPath(p, strokePaint)
                    canvas.drawCircle(12f * u, 9.5f * u, 2.3f * u, fillPaint)
                }
                "pin_filled" -> {
                    val p = Path().apply {
                        moveTo(12f * u, 22f * u)
                        cubicTo(12f * u, 22f * u, 5f * u, 14.5f * u, 5f * u, 9.5f * u)
                        arcTo(RectF(5f * u, 2.5f * u, 19f * u, 16.5f * u), 180f, 180f, false)
                        cubicTo(19f * u, 14.5f * u, 12f * u, 22f * u, 12f * u, 22f * u)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                    val hole = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.FILL }
                    canvas.drawCircle(12f * u, 9.5f * u, 2.8f * u, hole)
                }
                "layers" -> {
                    val top = Path().apply {
                        moveTo(12f * u, 3.5f * u)
                        lineTo(20.5f * u, 8.2f * u)
                        lineTo(12f * u, 12.9f * u)
                        lineTo(3.5f * u, 8.2f * u)
                        close()
                    }
                    canvas.drawPath(top, strokePaint)
                    val mid = Path().apply {
                        moveTo(3.5f * u, 12.5f * u)
                        lineTo(12f * u, 17.2f * u)
                        lineTo(20.5f * u, 12.5f * u)
                    }
                    canvas.drawPath(mid, strokePaint)
                    val bot = Path().apply {
                        moveTo(3.5f * u, 16.6f * u)
                        lineTo(12f * u, 21.2f * u)
                        lineTo(20.5f * u, 16.6f * u)
                    }
                    canvas.drawPath(bot, strokePaint)
                }
                "clock" -> {
                    canvas.drawCircle(12f * u, 12f * u, 8.5f * u, strokePaint)
                    canvas.drawLine(12f * u, 7f * u, 12f * u, 12f * u, strokePaint)
                    canvas.drawLine(12f * u, 12f * u, 16f * u, 14.2f * u, strokePaint)
                }
                "history" -> {
                    val arc = RectF(4f * u, 4f * u, 20f * u, 20f * u)
                    canvas.drawArc(arc, -150f, 300f, false, strokePaint)
                    canvas.drawLine(12f * u, 7.5f * u, 12f * u, 12.5f * u, strokePaint)
                    canvas.drawLine(12f * u, 12.5f * u, 15.5f * u, 14.5f * u, strokePaint)
                }
                "play" -> {
                    val p = Path().apply {
                        moveTo(7f * u, 5f * u)
                        lineTo(19.5f * u, 12f * u)
                        lineTo(7f * u, 19f * u)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                }
                "stop" -> {
                    canvas.drawRoundRect(RectF(6f * u, 6f * u, 18f * u, 18f * u), 2f * u, 2f * u, fillPaint)
                }
                "close" -> {
                    canvas.drawLine(6.5f * u, 6.5f * u, 17.5f * u, 17.5f * u, strokePaint)
                    canvas.drawLine(17.5f * u, 6.5f * u, 6.5f * u, 17.5f * u, strokePaint)
                }
                "plus" -> {
                    canvas.drawLine(12f * u, 5.5f * u, 12f * u, 18.5f * u, strokePaint)
                    canvas.drawLine(5.5f * u, 12f * u, 18.5f * u, 12f * u, strokePaint)
                }
                "minus" -> {
                    canvas.drawLine(5.5f * u, 12f * u, 18.5f * u, 12f * u, strokePaint)
                }
                "expand" -> {
                    canvas.drawLine(6f * u, 18f * u, 18f * u, 6f * u, strokePaint)
                    canvas.drawLine(12.5f * u, 6f * u, 18f * u, 6f * u, strokePaint)
                    canvas.drawLine(18f * u, 6f * u, 18f * u, 11.5f * u, strokePaint)
                    canvas.drawLine(6f * u, 12.5f * u, 6f * u, 18f * u, strokePaint)
                    canvas.drawLine(6f * u, 18f * u, 11.5f * u, 18f * u, strokePaint)
                }
                "my_location" -> {
                    canvas.drawCircle(12f * u, 12f * u, 6.2f * u, strokePaint)
                    canvas.drawCircle(12f * u, 12f * u, 2.4f * u, fillPaint)
                    canvas.drawLine(12f * u, 2.5f * u, 12f * u, 5.5f * u, strokePaint)
                    canvas.drawLine(12f * u, 18.5f * u, 12f * u, 21.5f * u, strokePaint)
                    canvas.drawLine(2.5f * u, 12f * u, 5.5f * u, 12f * u, strokePaint)
                    canvas.drawLine(18.5f * u, 12f * u, 21.5f * u, 12f * u, strokePaint)
                }
                "follow_nav" -> {
                    val p = Path().apply {
                        moveTo(12f * u, 3.2f * u)
                        lineTo(19.2f * u, 19.6f * u)
                        lineTo(12f * u, 16.0f * u)
                        lineTo(4.8f * u, 19.6f * u)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                }
                "home" -> {
                    val p = Path().apply {
                        moveTo(3.5f * u, 11.5f * u)
                        lineTo(12f * u, 4.2f * u)
                        lineTo(20.5f * u, 11.5f * u)
                    }
                    canvas.drawPath(p, strokePaint)
                    val bPath = Path().apply {
                        moveTo(6f * u, 10.5f * u)
                        lineTo(6f * u, 19.8f * u)
                        lineTo(18f * u, 19.8f * u)
                        lineTo(18f * u, 10.5f * u)
                    }
                    canvas.drawPath(bPath, strokePaint)
                }
                "work" -> {
                    canvas.drawRoundRect(RectF(3.5f * u, 8f * u, 20.5f * u, 19.5f * u), 2.2f * u, 2.2f * u, strokePaint)
                    val handle = Path().apply {
                        moveTo(8.5f * u, 8f * u)
                        lineTo(8.5f * u, 5.5f * u)
                        lineTo(15.5f * u, 5.5f * u)
                        lineTo(15.5f * u, 8f * u)
                    }
                    canvas.drawPath(handle, strokePaint)
                }
                "bookmark" -> {
                    val p = Path().apply {
                        moveTo(6.5f * u, 4f * u)
                        lineTo(17.5f * u, 4f * u)
                        lineTo(17.5f * u, 20.5f * u)
                        lineTo(12f * u, 16.5f * u)
                        lineTo(6.5f * u, 20.5f * u)
                        close()
                    }
                    canvas.drawPath(p, strokePaint)
                }
                "bookmark_filled" -> {
                    val p = Path().apply {
                        moveTo(6.5f * u, 4f * u)
                        lineTo(17.5f * u, 4f * u)
                        lineTo(17.5f * u, 20.5f * u)
                        lineTo(12f * u, 16.5f * u)
                        lineTo(6.5f * u, 20.5f * u)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                }
                "ev_charge" -> {
                    val p = Path().apply {
                        moveTo(13.5f * u, 2.8f * u)
                        lineTo(6.2f * u, 13.2f * u)
                        lineTo(11.6f * u, 13.2f * u)
                        lineTo(10.5f * u, 21.2f * u)
                        lineTo(17.8f * u, 10.8f * u)
                        lineTo(12.4f * u, 10.8f * u)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                }
                "gas" -> {
                    canvas.drawRoundRect(RectF(4.5f * u, 4.5f * u, 14.5f * u, 20f * u), 2f * u, 2f * u, strokePaint)
                    canvas.drawLine(6.8f * u, 9.5f * u, 12.2f * u, 9.5f * u, strokePaint)
                    val hose = Path().apply {
                        moveTo(14.5f * u, 8.5f * u)
                        lineTo(17.5f * u, 8.5f * u)
                        lineTo(17.5f * u, 16.5f * u)
                        lineTo(19.5f * u, 16.5f * u)
                        lineTo(19.5f * u, 7f * u)
                    }
                    canvas.drawPath(hose, strokePaint)
                }
                "food" -> {
                    canvas.drawLine(7.5f * u, 4f * u, 7.5f * u, 20f * u, strokePaint)
                    canvas.drawLine(5.2f * u, 4f * u, 5.2f * u, 10f * u, strokePaint)
                    canvas.drawLine(9.8f * u, 4f * u, 9.8f * u, 10f * u, strokePaint)
                    canvas.drawLine(5.2f * u, 10f * u, 9.8f * u, 10f * u, strokePaint)
                    canvas.drawLine(16.5f * u, 4f * u, 16.5f * u, 20f * u, strokePaint)
                    canvas.drawArc(RectF(14f * u, 4f * u, 19f * u, 12.5f * u), -90f, 180f, false, strokePaint)
                }
                "market" -> {
                    canvas.drawRoundRect(RectF(4.5f * u, 8.5f * u, 19.5f * u, 20f * u), 2f * u, 2f * u, strokePaint)
                    val handle = Path().apply {
                        moveTo(8.5f * u, 8.5f * u)
                        arcTo(RectF(8.5f * u, 4f * u, 15.5f * u, 12f * u), 180f, 180f, false)
                    }
                    canvas.drawPath(handle, strokePaint)
                }
                "school" -> {
                    val cap = Path().apply {
                        moveTo(12f * u, 4.5f * u)
                        lineTo(21f * u, 9.2f * u)
                        lineTo(12f * u, 14f * u)
                        lineTo(3f * u, 9.2f * u)
                        close()
                    }
                    canvas.drawPath(cap, strokePaint)
                    val base = Path().apply {
                        moveTo(6.5f * u, 11.5f * u)
                        lineTo(6.5f * u, 17f * u)
                        quadTo(12f * u, 20.5f * u, 17.5f * u, 17f * u)
                        lineTo(17.5f * u, 11.5f * u)
                    }
                    canvas.drawPath(base, strokePaint)
                }
                "check" -> {
                    val p = Path().apply {
                        moveTo(5f * u, 12.5f * u)
                        lineTo(9.8f * u, 17.5f * u)
                        lineTo(19f * u, 6.8f * u)
                    }
                    canvas.drawPath(p, strokePaint)
                }
                "back" -> {
                    canvas.drawLine(19f * u, 12f * u, 5.5f * u, 12f * u, strokePaint)
                    val p = Path().apply {
                        moveTo(11f * u, 6.5f * u)
                        lineTo(5.5f * u, 12f * u)
                        lineTo(11f * u, 17.5f * u)
                    }
                    canvas.drawPath(p, strokePaint)
                }
                "sun" -> {
                    canvas.drawCircle(12f * u, 12f * u, 4.2f * u, strokePaint)
                    for (i in 0 until 8) {
                        val a = Math.toRadians(i * 45.0)
                        canvas.drawLine(
                            12f * u + (6.8f * u) * cos(a).toFloat(),
                            12f * u + (6.8f * u) * sin(a).toFloat(),
                            12f * u + (9.6f * u) * cos(a).toFloat(),
                            12f * u + (9.6f * u) * sin(a).toFloat(),
                            strokePaint
                        )
                    }
                }
                "moon" -> {
                    val p = Path().apply {
                        moveTo(15.5f * u, 4.5f * u)
                        cubicTo(10f * u, 5.5f * u, 7f * u, 11.5f * u, 10.5f * u, 16.5f * u)
                        cubicTo(13f * u, 19.8f * u, 18f * u, 19.5f * u, 19.5f * u, 17f * u)
                        cubicTo(14.5f * u, 17.5f * u, 11.8f * u, 12f * u, 15.5f * u, 4.5f * u)
                        close()
                    }
                    canvas.drawPath(p, strokePaint)
                }
                "auto_theme" -> {
                    canvas.drawCircle(12f * u, 12f * u, 8.2f * u, strokePaint)
                    val half = RectF(3.8f * u, 3.8f * u, 20.2f * u, 20.2f * u)
                    canvas.drawArc(half, -90f, 180f, true, fillPaint)
                }
                "star" -> {
                    val p = Path()
                    for (i in 0 until 10) {
                        val r = if (i % 2 == 0) 9.2f * u else 4.2f * u
                        val a = Math.toRadians(i * 36.0 - 90.0)
                        val x = 12f * u + r * cos(a).toFloat()
                        val y = 12f * u + r * sin(a).toFloat()
                        if (i == 0) p.moveTo(x, y) else p.lineTo(x, y)
                    }
                    p.close()
                    canvas.drawPath(p, fillPaint)
                }
                else -> {
                    canvas.drawCircle(12f * u, 12f * u, 5f * u, fillPaint)
                }
            }
            canvas.restore()
        }

        override fun setAlpha(alpha: Int) {
            strokePaint.alpha = alpha
            fillPaint.alpha = alpha
        }

        override fun setColorFilter(colorFilter: ColorFilter?) {
            strokePaint.colorFilter = colorFilter
            fillPaint.colorFilter = colorFilter
        }

        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }

    /**
     * Vietnam QCVN 41 circular Speed Limit sign (white center, bold red ring, bold black speed).
     */
    private class SpeedLimitSignDrawable(
        private val speedKmh: Int,
        private val sizePx: Int
    ) : Drawable() {
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.FILL }
        private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#D93025"); style = Paint.Style.STROKE }
        private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#111827")
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }

        override fun getIntrinsicWidth(): Int = sizePx
        override fun getIntrinsicHeight(): Int = sizePx

        override fun draw(canvas: Canvas) {
            val b = bounds
            val s = minOf(if (b.width() > 0) b.width() else sizePx, if (b.height() > 0) b.height() else sizePx).toFloat()
            val cx = b.left + (if (b.width() > 0) b.width() else sizePx) / 2f
            val cy = b.top + (if (b.height() > 0) b.height() else sizePx) / 2f
            val r = s * 0.44f
            ringPaint.strokeWidth = s * 0.11f
            canvas.drawCircle(cx, cy, r, bgPaint)
            canvas.drawCircle(cx, cy, r, ringPaint)
            textPaint.textSize = if (speedKmh >= 100) s * 0.32f else s * 0.39f
            val fm = textPaint.fontMetrics
            val ty = cy - (fm.ascent + fm.descent) / 2f
            canvas.drawText(speedKmh.toString(), cx, ty, textPaint)
        }

        override fun setAlpha(alpha: Int) { bgPaint.alpha = alpha; ringPaint.alpha = alpha; textPaint.alpha = alpha }
        override fun setColorFilter(cf: ColorFilter?) { bgPaint.colorFilter = cf; ringPaint.colorFilter = cf; textPaint.colorFilter = cf }
        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }

    /**
     * Vietnam QCVN 41 R.420 Residential / Urban Zone sign
     * (solid blue plate #0067B8, thin white inner border, solid white 6-building skyline silhouette, no windows).
     */
    private class ResidentialZoneSignDrawable(
        private val wPx: Int,
        private val hPx: Int
    ) : Drawable() {
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#0067B8"); style = Paint.Style.FILL }
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.STROKE }
        private val cityPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.FILL }

        override fun getIntrinsicWidth(): Int = wPx
        override fun getIntrinsicHeight(): Int = hPx

        override fun draw(canvas: Canvas) {
            val b = bounds
            val w = (if (b.width() > 0) b.width() else wPx).toFloat()
            val h = (if (b.height() > 0) b.height() else hPx).toFloat()
            val left = b.left.toFloat()
            val top = b.top.toFloat()
            val outerRad = minOf(w, h) * 0.14f
            canvas.drawRoundRect(RectF(left, top, left + w, top + h), outerRad, outerRad, bgPaint)

            val pad = minOf(w, h) * 0.08f
            borderPaint.strokeWidth = maxOf(1.2f, minOf(w, h) * 0.055f)
            val innerRect = RectF(left + pad, top + pad, left + w - pad, top + h - pad)
            canvas.drawRoundRect(innerRect, outerRad * 0.7f, outerRad * 0.7f, borderPaint)

            // Official QCVN 41 R.420 solid white 6-building skyline (no windows)
            val baseY = top + h * 0.78f
            val p = Path().apply {
                // 1. Small left peaked house
                moveTo(left + w * 0.12f, baseY)
                lineTo(left + w * 0.12f, top + h * 0.56f)
                lineTo(left + w * 0.20f, top + h * 0.44f)
                lineTo(left + w * 0.28f, top + h * 0.56f)
                lineTo(left + w * 0.28f, top + h * 0.47f)
                // 2. Tall pointed tower/church steeple
                lineTo(left + w * 0.31f, top + h * 0.47f)
                lineTo(left + w * 0.31f, top + h * 0.31f)
                lineTo(left + w * 0.35f, top + h * 0.19f)
                lineTo(left + w * 0.39f, top + h * 0.31f)
                lineTo(left + w * 0.39f, top + h * 0.56f)
                // 3. Medium low gabled house
                lineTo(left + w * 0.46f, top + h * 0.48f)
                lineTo(left + w * 0.54f, top + h * 0.56f)
                lineTo(left + w * 0.54f, top + h * 0.30f)
                // 4. Tall flat-top stepped high-rise
                lineTo(left + w * 0.56f, top + h * 0.30f)
                lineTo(left + w * 0.56f, top + h * 0.22f)
                lineTo(left + w * 0.65f, top + h * 0.22f)
                lineTo(left + w * 0.65f, top + h * 0.34f)
                lineTo(left + w * 0.67f, top + h * 0.34f)
                lineTo(left + w * 0.67f, top + h * 0.58f)
                // 5. Right gabled house
                lineTo(left + w * 0.71f, top + h * 0.58f)
                lineTo(left + w * 0.71f, top + h * 0.48f)
                lineTo(left + w * 0.79f, top + h * 0.37f)
                lineTo(left + w * 0.87f, top + h * 0.48f)
                lineTo(left + w * 0.87f, top + h * 0.60f)
                // 6. Small far-right peaked roof
                lineTo(left + w * 0.88f, top + h * 0.60f)
                lineTo(left + w * 0.88f, top + h * 0.52f)
                lineTo(left + w * 0.90f, top + h * 0.52f)
                lineTo(left + w * 0.90f, baseY)
                close()
            }
            canvas.drawPath(p, cityPaint)
        }

        override fun setAlpha(alpha: Int) { bgPaint.alpha = alpha; borderPaint.alpha = alpha; cityPaint.alpha = alpha }
        override fun setColorFilter(cf: ColorFilter?) { bgPaint.colorFilter = cf; borderPaint.colorFilter = cf; cityPaint.colorFilter = cf }
        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }

    /**
     * Crisp vector thumbnail cards for the Map Type & Map Details sheet (Google Maps style).
     */
    private class MapThumbDrawable(
        private val kind: String,
        private val wPx: Int,
        private val hPx: Int
    ) : Drawable() {
        private val pFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        private val pStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        override fun getIntrinsicWidth(): Int = wPx
        override fun getIntrinsicHeight(): Int = hPx

        override fun draw(canvas: Canvas) {
            val b = bounds
            val w = (if (b.width() > 0) b.width() else wPx).toFloat()
            val h = (if (b.height() > 0) b.height() else hPx).toFloat()
            val l = b.left.toFloat()
            val t = b.top.toFloat()
            val r = RectF(l, t, l + w, t + h)
            val rad = minOf(w, h) * 0.20f
            val clipPath = Path().apply { addRoundRect(r, rad, rad, Path.Direction.CW) }

            canvas.save()
            canvas.clipPath(clipPath)

            when (kind) {
                "m" -> {
                    // Mặc định: bản đồ đường phố sáng với công viên, sông và tuyến đường
                    pFill.color = Color.parseColor("#F1F3F4")
                    canvas.drawRect(r, pFill)
                    // Công viên xanh
                    pFill.color = Color.parseColor("#C8E6C9")
                    canvas.drawRect(l, t + h * 0.48f, l + w * 0.46f, t + h, pFill)
                    // Mặt nước
                    pFill.color = Color.parseColor("#AADAFF")
                    val water = Path().apply {
                        moveTo(l + w * 0.56f, t)
                        lineTo(l + w, t)
                        lineTo(l + w, t + h * 0.52f)
                        quadTo(l + w * 0.68f, t + h * 0.44f, l + w * 0.56f, t)
                        close()
                    }
                    canvas.drawPath(water, pFill)
                    // Đường phụ trắng
                    pStroke.color = Color.WHITE
                    pStroke.strokeWidth = w * 0.08f
                    canvas.drawLine(l - w * 0.05f, t + h * 0.28f, l + w * 1.05f, t + h * 0.72f, pStroke)
                    // Trục đường chính
                    pStroke.color = Color.WHITE
                    pStroke.strokeWidth = w * 0.14f
                    canvas.drawLine(l + w * 0.08f, t + h * 1.04f, l + w * 0.90f, t - h * 0.04f, pStroke)
                    pStroke.color = Color.parseColor("#F9AB00")
                    pStroke.strokeWidth = w * 0.06f
                    canvas.drawLine(l + w * 0.08f, t + h * 1.04f, l + w * 0.90f, t - h * 0.04f, pStroke)
                    // Ghim định vị xanh ở giữa trên
                    pFill.color = Color.parseColor("#1A73E8")
                    canvas.drawCircle(l + w * 0.48f, t + h * 0.42f, w * 0.11f, pFill)
                    pFill.color = Color.WHITE
                    canvas.drawCircle(l + w * 0.48f, t + h * 0.42f, w * 0.045f, pFill)
                }
                "y" -> {
                    // Vệ tinh: mảng ảnh chụp từ trên cao
                    pFill.color = Color.parseColor("#24342B")
                    canvas.drawRect(r, pFill)
                    pFill.color = Color.parseColor("#354A3E")
                    canvas.drawRect(l, t, l + w * 0.46f, t + h * 0.44f, pFill)
                    pFill.color = Color.parseColor("#475C4E")
                    canvas.drawRect(l + w * 0.50f, t + h * 0.46f, l + w, t + h, pFill)
                    pFill.color = Color.parseColor("#2C4C63")
                    val river = Path().apply {
                        moveTo(l + w * 0.62f, t)
                        cubicTo(l + w * 0.46f, t + h * 0.35f, l + w * 0.36f, t + h * 0.65f, l + w * 0.18f, t + h)
                        lineTo(l + w * 0.34f, t + h)
                        cubicTo(l + w * 0.50f, t + h * 0.65f, l + w * 0.62f, t + h * 0.35f, l + w * 0.78f, t)
                        close()
                    }
                    canvas.drawPath(river, pFill)
                    // Đường giao thông mảnh màu xám sáng
                    pStroke.color = Color.parseColor("#B0BEC5")
                    pStroke.strokeWidth = w * 0.045f
                    canvas.drawLine(l - w * 0.04f, t + h * 0.24f, l + w * 1.04f, t + h * 0.68f, pStroke)
                }
                "p" -> {
                    // Địa hình: 2 lớp núi đồi rõ ràng
                    pFill.color = Color.parseColor("#E3F2E1")
                    canvas.drawRect(r, pFill)
                    // Núi sau
                    pFill.color = Color.parseColor("#A5C89F")
                    val backHill = Path().apply {
                        moveTo(l - w * 0.05f, t + h)
                        lineTo(l + w * 0.66f, t + h * 0.30f)
                        lineTo(l + w * 1.05f, t + h)
                        close()
                    }
                    canvas.drawPath(backHill, pFill)
                    // Đỉnh tuyết / highlight núi sau
                    pFill.color = Color.parseColor("#E8F5E9")
                    val peakCap = Path().apply {
                        moveTo(l + w * 0.66f, t + h * 0.30f)
                        lineTo(l + w * 0.56f, t + h * 0.46f)
                        lineTo(l + w * 0.66f, t + h * 0.42f)
                        lineTo(l + w * 0.74f, t + h * 0.48f)
                        close()
                    }
                    canvas.drawPath(peakCap, pFill)
                    // Núi trước
                    pFill.color = Color.parseColor("#5B8E55")
                    val frontHill = Path().apply {
                        moveTo(l - w * 0.05f, t + h)
                        lineTo(l + w * 0.34f, t + h * 0.42f)
                        lineTo(l + w * 0.80f, t + h)
                        close()
                    }
                    canvas.drawPath(frontHill, pFill)
                }
                "traffic" -> {
                    // Giao thông: cột đèn xanh-vàng-đỏ trên nền tối dịu mắt
                    pFill.color = Color.parseColor("#EEF2F5")
                    canvas.drawRect(r, pFill)
                    val boxW = w * 0.34f
                    val boxH = h * 0.74f
                    val bx = l + (w - boxW) * 0.5f
                    val by = t + (h - boxH) * 0.5f
                    pFill.color = Color.parseColor("#263238")
                    canvas.drawRoundRect(RectF(bx, by, bx + boxW, by + boxH), boxW * 0.45f, boxW * 0.45f, pFill)
                    val dotR = boxW * 0.28f
                    pFill.color = Color.parseColor("#EA4335")
                    canvas.drawCircle(l + w * 0.5f, by + boxH * 0.22f, dotR, pFill)
                    pFill.color = Color.parseColor("#FBBC04")
                    canvas.drawCircle(l + w * 0.5f, by + boxH * 0.50f, dotR, pFill)
                    pFill.color = Color.parseColor("#34A853")
                    canvas.drawCircle(l + w * 0.5f, by + boxH * 0.78f, dotR, pFill)
                }
                "transit" -> {
                    // Phương tiện công cộng: đầu tàu điện/bus rõ nét
                    pFill.color = Color.parseColor("#E8F0FE")
                    canvas.drawRect(r, pFill)
                    val tw = w * 0.48f
                    val th = h * 0.52f
                    val tx = l + (w - tw) * 0.5f
                    val ty = t + h * 0.16f
                    pFill.color = Color.parseColor("#1A73E8")
                    canvas.drawRoundRect(RectF(tx, ty, tx + tw, ty + th), w * 0.10f, w * 0.10f, pFill)
                    // Kính lái
                    pFill.color = Color.parseColor("#E8F0FE")
                    canvas.drawRoundRect(
                        RectF(tx + tw * 0.14f, ty + th * 0.16f, tx + tw * 0.86f, ty + th * 0.52f),
                        w * 0.04f, w * 0.04f, pFill
                    )
                    // Hai đèn pha
                    pFill.color = Color.WHITE
                    canvas.drawCircle(tx + tw * 0.28f, ty + th * 0.76f, w * 0.055f, pFill)
                    canvas.drawCircle(tx + tw * 0.72f, ty + th * 0.76f, w * 0.055f, pFill)
                    // Hai đường ray dưới chân
                    pStroke.color = Color.parseColor("#1A73E8")
                    pStroke.strokeWidth = w * 0.06f
                    canvas.drawLine(tx + tw * 0.24f, ty + th + h * 0.02f, tx + tw * 0.10f, t + h * 0.84f, pStroke)
                    canvas.drawLine(tx + tw * 0.76f, ty + th + h * 0.02f, tx + tw * 0.90f, t + h * 0.84f, pStroke)
                    canvas.drawLine(l + w * 0.24f, t + h * 0.77f, l + w * 0.76f, t + h * 0.77f, pStroke)
                }
                else -> { // bike: biểu tượng xe đạp rõ nét
                    pFill.color = Color.parseColor("#E6F4EA")
                    canvas.drawRect(r, pFill)
                    val col = Color.parseColor("#137333")
                    pStroke.color = col
                    pStroke.strokeWidth = w * 0.06f
                    val wr = w * 0.15f
                    val wy = t + h * 0.62f
                    val wl = l + w * 0.27f
                    val wrx = l + w * 0.73f
                    // Hai bánh xe
                    canvas.drawCircle(wl, wy, wr, pStroke)
                    canvas.drawCircle(wrx, wy, wr, pStroke)
                    // Khung xe đạp
                    val pedalX = l + w * 0.48f
                    val pedalY = t + h * 0.62f
                    val seatX = l + w * 0.40f
                    val seatY = t + h * 0.38f
                    val handleX = l + w * 0.63f
                    val handleY = t + h * 0.38f
                    canvas.drawLine(wl, wy, pedalX, pedalY, pStroke)
                    canvas.drawLine(wl, wy, seatX, seatY, pStroke)
                    canvas.drawLine(seatX, seatY, pedalX, pedalY, pStroke)
                    canvas.drawLine(pedalX, pedalY, handleX, handleY, pStroke)
                    canvas.drawLine(seatX, seatY, handleX, handleY, pStroke)
                    canvas.drawLine(handleX, handleY, wrx, wy, pStroke)
                    // Yên & tay lái
                    canvas.drawLine(seatX - w * 0.06f, seatY, seatX + w * 0.06f, seatY, pStroke)
                    canvas.drawLine(handleX - w * 0.02f, handleY - h * 0.06f, handleX + w * 0.08f, handleY - h * 0.06f, pStroke)
                }
            }

            canvas.restore()
        }

        override fun setAlpha(alpha: Int) { pFill.alpha = alpha; pStroke.alpha = alpha }
        override fun setColorFilter(cf: ColorFilter?) { pFill.colorFilter = cf; pStroke.colorFilter = cf }
        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }
}

class AddressBookStore(context: Context) {
    private val sp = context.getSharedPreferences("eink_nav_places", Context.MODE_PRIVATE)

    fun loadAll(): MutableList<SavedPlace> {
        val raw = sp.getString("places_json", null) ?: return mutableListOf()
        val out = mutableListOf<SavedPlace>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                out.add(
                    SavedPlace(
                        id = o.optString("id"),
                        label = o.optString("label"),
                        name = o.optString("name"),
                        address = o.optString("address"),
                        lat = o.optDouble("lat"),
                        lng = o.optDouble("lng"),
                        category = o.optString("category", "saved")
                    )
                )
            }
        } catch (_: Exception) {
        }
        return out
    }

    private fun saveAll(list: List<SavedPlace>) {
        val arr = JSONArray()
        for (p in list) {
            arr.put(
                JSONObject()
                    .put("id", p.id)
                    .put("label", p.label)
                    .put("name", p.name)
                    .put("address", p.address)
                    .put("lat", p.lat)
                    .put("lng", p.lng)
                    .put("category", p.category)
            )
        }
        sp.edit().putString("places_json", arr.toString()).apply()
    }

    fun getByCategory(cat: String): List<SavedPlace> = loadAll().filter { it.category == cat }

    fun getSpecial(cat: String): SavedPlace? = loadAll().firstOrNull { it.category == cat }

    fun setSpecial(cat: String, label: String, place: PlaceResult) {
        val all = loadAll().filterNot { it.category == cat }.toMutableList()
        all.add(
            0,
            SavedPlace(
                id = "${cat}_${System.currentTimeMillis()}",
                label = label,
                name = place.name,
                address = place.address,
                lat = place.lat,
                lng = place.lng,
                category = cat
            )
        )
        saveAll(all)
    }

    fun isBookmarked(place: PlaceResult): Boolean =
        loadAll().any {
            it.category == "saved" &&
                kotlin.math.abs(it.lat - place.lat) < 0.0002 &&
                kotlin.math.abs(it.lng - place.lng) < 0.0002
        }

    fun toggleBookmark(place: PlaceResult): Boolean {
        val all = loadAll()
        val idx = all.indexOfFirst {
            it.category == "saved" &&
                kotlin.math.abs(it.lat - place.lat) < 0.0002 &&
                kotlin.math.abs(it.lng - place.lng) < 0.0002
        }
        return if (idx >= 0) {
            all.removeAt(idx)
            saveAll(all)
            false
        } else {
            all.add(
                0,
                SavedPlace(
                    id = "saved_${System.currentTimeMillis()}",
                    label = place.name,
                    name = place.name,
                    address = place.address,
                    lat = place.lat,
                    lng = place.lng,
                    category = "saved"
                )
            )
            saveAll(all)
            true
        }
    }

    fun deleteById(id: String) {
        val all = loadAll().filterNot { it.id == id }
        saveAll(all)
    }

    fun deleteByIds(ids: Set<String>) {
        if (ids.isEmpty()) return
        val all = loadAll().filterNot { ids.contains(it.id) }
        saveAll(all)
    }

    fun addSavedPlace(name: String, address: String, lat: Double, lng: Double, category: String = "saved") {
        val finalName = name.trim().ifBlank {
            when (category) {
                "home" -> "Nhà riêng"
                "work" -> "Nơi làm việc"
                else -> "Địa điểm đã lưu"
            }
        }
        val finalAddr = address.trim().ifBlank { "%.5f, %.5f".format(lat, lng) }
        val all = loadAll()
        if (category == "home" || category == "work") {
            all.removeAll { it.category == category }
        }
        all.add(
            0,
            SavedPlace(
                id = "${category}_${System.currentTimeMillis()}_${(100..999).random()}",
                label = when (category) {
                    "home" -> "Nhà riêng"
                    "work" -> "Nơi làm việc"
                    else -> finalName
                },
                name = finalName,
                address = finalAddr,
                lat = lat,
                lng = lng,
                category = category
            )
        )
        saveAll(all)
    }

    fun updateById(id: String, name: String, address: String, lat: Double, lng: Double, category: String) {
        val all = loadAll()
        val old = all.firstOrNull { it.id == id } ?: return
        val finalName = name.trim().ifBlank { old.name }
        val finalAddr = address.trim().ifBlank { "%.5f, %.5f".format(lat, lng) }
        if ((category == "home" || category == "work") && category != old.category) {
            all.removeAll { it.category == category && it.id != id }
        }
        val idx = all.indexOfFirst { it.id == id }
        if (idx >= 0) {
            all[idx] = SavedPlace(
                id = old.id,
                label = when (category) {
                    "home" -> "Nhà riêng"
                    "work" -> "Nơi làm việc"
                    else -> finalName
                },
                name = finalName,
                address = finalAddr,
                lat = lat,
                lng = lng,
                category = category
            )
            saveAll(all)
        }
    }

    fun recordRecent(place: PlaceResult) {
        val all = loadAll()
        val nonRecent = all.filterNot { it.category == "recent" }
        val recents = all.filter { it.category == "recent" }.filterNot {
            it.name.equals(place.name, ignoreCase = true) ||
                (kotlin.math.abs(it.lat - place.lat) < 0.0002 && kotlin.math.abs(it.lng - place.lng) < 0.0002)
        }.toMutableList()
        recents.add(
            0,
            SavedPlace(
                id = "recent_${System.currentTimeMillis()}",
                label = place.name,
                name = place.name,
                address = place.address,
                lat = place.lat,
                lng = place.lng,
                category = "recent"
            )
        )
        saveAll(nonRecent + recents.take(10))
    }
}
