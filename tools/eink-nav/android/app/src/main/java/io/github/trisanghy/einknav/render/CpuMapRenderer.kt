package io.github.trisanghy.einknav.render

import android.graphics.*
import io.github.trisanghy.einknav.model.NavFrameState
import io.github.trisanghy.einknav.nav.GeoMath
import kotlin.math.cos
import kotlin.math.sin

/**
 * 100% Pure CPU 250x128 1-bit B&W Navigation Renderer.
 * NEVER uses GPU/MapView snapshots — safe for background screen-off execution.
 *
 * Layout (250x128):
 * - Left half (0..127, 128x128): Heading-up vector map, thin 1px secondary street grid,
 *   thick 5px solid black primary route, black vehicle heading triangle at bottom-center.
 * - Vertical black divider at x = 128.
 * - Right half (129..249, 121x128): Top-right HH:MM + battery icon, large crisp turn arrow,
 *   giant bold distance (e.g. "150m"), and concise Vietnamese instruction ("Rẽ phải").
 */
object CpuMapRenderer {
    const val WIDTH = 250
    const val HEIGHT = 128
    private const val SPLIT_X = 128

    fun render(state: NavFrameState): Bitmap {
        val bmp = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.WHITE)

        drawLeftHeadingUpMap(canvas, state)
        drawDivider(canvas)
        drawRightTurnHud(canvas, state)

        // Hard 1-bit threshold pass: guarantee pure #000000 or #FFFFFF, zero gray/dithering
        val pixels = IntArray(WIDTH * HEIGHT)
        bmp.getPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
        for (i in pixels.indices) {
            val c = pixels[i]
            val r = (c ushr 16) and 0xFF
            val g = (c ushr 8) and 0xFF
            val b = c and 0xFF
            val lum = (r * 77 + g * 150 + b * 29) ushr 8
            pixels[i] = if (lum >= 145) Color.WHITE else Color.BLACK
        }
        bmp.setPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
        return bmp
    }

    private fun drawDivider(canvas: Canvas) {
        val p = Paint().apply {
            color = Color.BLACK
            strokeWidth = 2f
            isAntiAlias = false
        }
        canvas.drawLine(SPLIT_X.toFloat(), 0f, SPLIT_X.toFloat(), HEIGHT.toFloat(), p)
    }

    private fun drawLeftHeadingUpMap(canvas: Canvas, state: NavFrameState) {
        canvas.save()
        canvas.clipRect(0, 0, SPLIT_X - 1, HEIGHT)

        val originX = SPLIT_X / 2f // 64
        val originY = 98f          // Vehicle anchor near bottom-center
        val scalePxPerMeter = when {
            state.distanceToTurnMeters > 400 -> 0.22f
            state.distanceToTurnMeters > 150 -> 0.38f
            else -> 0.55f
        }

        val bearingRad = Math.toRadians(state.bearingDeg)
        val cosB = cos(bearingRad)
        val sinB = sin(bearingRad)
        val cosLat = cos(Math.toRadians(state.currentPos.lat))
        val mPerDegLat = 111132.92
        val mPerDegLng = 111412.84 * cosLat

        // Subtle crisp secondary street blocks (double thin lines rotated by heading for clean urban map context)
        val streetPaint = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 1f
            isAntiAlias = false
        }
        val gridSpacingM = 95.0
        val worldOffsetX = ((state.currentPos.lng * mPerDegLng) % gridSpacingM)
        val worldOffsetY = ((state.currentPos.lat * mPerDegLat) % gridSpacingM)

        fun worldToScreen(eastM: Double, northM: Double): Pair<Float, Float> {
            // Rotate by -bearing so heading points straight UP (-Y)
            val rx = eastM * cosB - northM * sinB
            val ry = eastM * sinB + northM * cosB
            return Pair(
                (originX + rx * scalePxPerMeter).toFloat(),
                (originY - ry * scalePxPerMeter).toFloat()
            )
        }

        // Draw lightweight double-line city street cues (1px crisp outlines, matching the clean map look)
        for (gx in -3..3) {
            val east = gx * gridSpacingM - worldOffsetX
            val (x1, y1) = worldToScreen(east, -260.0)
            val (x2, y2) = worldToScreen(east, 360.0)
            canvas.drawLine(x1, y1, x2, y2, streetPaint)
            val (x1b, y1b) = worldToScreen(east + 14.0, -260.0)
            val (x2b, y2b) = worldToScreen(east + 14.0, 360.0)
            canvas.drawLine(x1b, y1b, x2b, y2b, streetPaint)
        }
        for (gy in -2..4) {
            val north = gy * gridSpacingM - worldOffsetY
            val (x1, y1) = worldToScreen(-320.0, north)
            val (x2, y2) = worldToScreen(320.0, north)
            canvas.drawLine(x1, y1, x2, y2, streetPaint)
            val (x1b, y1b) = worldToScreen(-320.0, north + 14.0)
            val (x2b, y2b) = worldToScreen(320.0, north + 14.0)
            canvas.drawLine(x1b, y1b, x2b, y2b, streetPaint)
        }

        // Build primary route path
        val routePath = Path()
        if (state.routePolyline.size >= 2) {
            var started = false
            for (pt in state.routePolyline) {
                val eastM = (pt.lng - state.currentPos.lng) * mPerDegLng
                val northM = (pt.lat - state.currentPos.lat) * mPerDegLat
                val (sx, sy) = worldToScreen(eastM, northM)
                if (!started) {
                    routePath.moveTo(sx, sy)
                    started = true
                } else {
                    routePath.lineTo(sx, sy)
                }
            }
        } else {
            // Fallback stylized preview route when no route is loaded yet
            routePath.moveTo(originX, HEIGHT.toFloat())
            routePath.lineTo(originX, 46f)
            when {
                state.maneuver.contains("LEFT") -> routePath.lineTo(8f, 46f)
                state.maneuver.contains("RIGHT") -> routePath.lineTo(SPLIT_X.toFloat(), 46f)
                else -> routePath.lineTo(originX, 0f)
            }
        }

        // White casing around primary route so it separates cleanly from thin secondary streets
        val casingPaint = Paint().apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = 9f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            isAntiAlias = false
        }
        val routePaint = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 5.5f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            isAntiAlias = false
        }
        canvas.drawPath(routePath, casingPaint)
        canvas.drawPath(routePath, routePaint)

        // Vehicle heading triangle (bottom-center, pointing up) with crisp white halo
        val haloTri = Path().apply {
            moveTo(originX, originY - 14f)
            lineTo(originX - 10f, originY + 10f)
            lineTo(originX, originY + 5f)
            lineTo(originX + 10f, originY + 10f)
            close()
        }
        val carTri = Path().apply {
            moveTo(originX, originY - 11f)
            lineTo(originX - 7.5f, originY + 7.5f)
            lineTo(originX, originY + 3.5f)
            lineTo(originX + 7.5f, originY + 7.5f)
            close()
        }
        canvas.drawPath(haloTri, Paint().apply { color = Color.WHITE; style = Paint.Style.FILL; isAntiAlias = false })
        canvas.drawPath(carTri, Paint().apply { color = Color.BLACK; style = Paint.Style.FILL; isAntiAlias = false })

        canvas.restore()
    }

    private fun drawRightTurnHud(canvas: Canvas, state: NavFrameState) {
        val rightCenterX = SPLIT_X + (WIDTH - SPLIT_X) / 2f // 189

        // 1. Top-right status bar: HH:MM + crisp battery icon
        val timePaint = Paint().apply {
            color = Color.BLACK
            textSize = 11f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            textAlign = Paint.Align.RIGHT
            isAntiAlias = false
        }
        canvas.drawText(state.timeText, WIDTH - 24f, 13f, timePaint)

        // Battery body (15x8) + nub (2x4)
        val bx = WIDTH - 20f
        val by = 5f
        val strokeP = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 1.2f
            isAntiAlias = false
        }
        val fillP = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.FILL
            isAntiAlias = false
        }
        canvas.drawRect(bx, by, bx + 14f, by + 8f, strokeP)
        canvas.drawRect(bx + 14f, by + 2f, bx + 16.5f, by + 6f, fillP)
        val fillW = (11f * (state.batteryPercent.coerceIn(0, 100) / 100f)).coerceAtLeast(1f)
        canvas.drawRect(bx + 1.5f, by + 1.5f, bx + 1.5f + fillW, by + 6.5f, fillP)

        // 2. Large crisp vector maneuver arrow (centered y = 42)
        drawManeuverIcon(canvas, rightCenterX, 42f, state.maneuver, state.shortLabel)

        // 3. Giant bold distance text ("150m", "1.2km", or "LỆCH")
        val distText = if (state.offRoute) "LỆCH" else GeoMath.formatDistanceCompact(state.distanceToTurnMeters)
        val distPaint = Paint().apply {
            color = Color.BLACK
            textSize = if (distText.length >= 6) 24f else 28f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isAntiAlias = false
        }
        canvas.drawText(distText, rightCenterX, 95f, distPaint)

        // 4. Concise Vietnamese instruction label ("Rẽ phải", "Rẽ trái", ...)
        val label = if (state.offRoute) "Tìm lại đường" else state.shortLabel
        val labelPaint = Paint().apply {
            color = Color.BLACK
            textSize = 14f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isAntiAlias = false
        }
        canvas.drawText(label, rightCenterX, 117f, labelPaint)
    }

    private fun drawManeuverIcon(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        maneuver: String,
        shortLabel: String
    ) {
        val m = maneuver.uppercase()
        val stroke = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 6.5f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            isAntiAlias = false
        }
        val fill = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.FILL
            isAntiAlias = false
        }

        fun drawArrowHead(tipX: Float, tipY: Float, angleDeg: Float) {
            canvas.save()
            canvas.translate(tipX, tipY)
            canvas.rotate(angleDeg)
            val head = Path().apply {
                moveTo(0f, 0f)
                lineTo(-13f, -9f)
                lineTo(-13f, 9f)
                close()
            }
            canvas.drawPath(head, fill)
            canvas.restore()
        }

        when {
            m == "ARRIVE" -> {
                canvas.drawCircle(cx, cy - 6f, 12f, fill)
                val pin = Path().apply {
                    moveTo(cx - 11f, cy - 2f)
                    lineTo(cx, cy + 18f)
                    lineTo(cx + 11f, cy - 2f)
                    close()
                }
                canvas.drawPath(pin, fill)
                canvas.drawCircle(cx, cy - 6f, 4.5f, Paint().apply { color = Color.WHITE; style = Paint.Style.FILL; isAntiAlias = false })
            }
            m.startsWith("ROUNDABOUT") -> {
                canvas.drawCircle(cx, cy - 2f, 11f, stroke.apply { strokeWidth = 5f })
                canvas.drawLine(cx, cy + 19f, cx, cy + 9f, stroke)
                canvas.drawLine(cx - 8f, cy - 10f, cx - 16f, cy - 18f, stroke)
                drawArrowHead(cx - 20f, cy - 22f, -135f)
                val exitNum = Regex("\\d+").find(shortLabel)?.value ?: "2"
                val numPaint = Paint().apply {
                    color = Color.BLACK
                    textSize = 12f
                    typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
                    textAlign = Paint.Align.CENTER
                    isAntiAlias = false
                }
                canvas.drawText(exitNum, cx, cy + 2f, numPaint)
            }
            m.startsWith("UTURN") -> {
                val sign = if (m.contains("RIGHT")) -1f else 1f
                val p = Path().apply {
                    moveTo(cx + 10f * sign, cy + 18f)
                    lineTo(cx + 10f * sign, cy - 5f)
                    quadTo(cx + 10f * sign, cy - 18f, cx, cy - 18f)
                    quadTo(cx - 10f * sign, cy - 18f, cx - 10f * sign, cy - 5f)
                    lineTo(cx - 10f * sign, cy + 8f)
                }
                canvas.drawPath(p, stroke)
                drawArrowHead(cx - 10f * sign, cy + 17f, 90f)
            }
            m.contains("SHARP_LEFT") -> {
                val p = Path().apply {
                    moveTo(cx + 11f, cy + 18f)
                    lineTo(cx + 11f, cy - 11f)
                    lineTo(cx - 10f, cy + 6f)
                }
                canvas.drawPath(p, stroke)
                drawArrowHead(cx - 17f, cy + 12f, 140f)
            }
            m.contains("SHARP_RIGHT") -> {
                val p = Path().apply {
                    moveTo(cx - 11f, cy + 18f)
                    lineTo(cx - 11f, cy - 11f)
                    lineTo(cx + 10f, cy + 6f)
                }
                canvas.drawPath(p, stroke)
                drawArrowHead(cx + 17f, cy + 12f, 40f)
            }
            m.contains("LEFT") -> {
                val p = Path().apply {
                    moveTo(cx + 9f, cy + 18f)
                    lineTo(cx + 9f, cy - 2f)
                    quadTo(cx + 9f, cy - 11f, cx, cy - 11f)
                    lineTo(cx - 12f, cy - 11f)
                }
                canvas.drawPath(p, stroke)
                drawArrowHead(cx - 21f, cy - 11f, 180f)
            }
            m.contains("RIGHT") -> {
                val p = Path().apply {
                    moveTo(cx - 9f, cy + 18f)
                    lineTo(cx - 9f, cy - 2f)
                    quadTo(cx - 9f, cy - 11f, cx, cy - 11f)
                    lineTo(cx + 12f, cy - 11f)
                }
                canvas.drawPath(p, stroke)
                drawArrowHead(cx + 21f, cy - 11f, 0f)
            }
            else -> {
                canvas.drawLine(cx, cy + 18f, cx, cy - 10f, stroke)
                drawArrowHead(cx, cy - 20f, -90f)
            }
        }
    }
}
