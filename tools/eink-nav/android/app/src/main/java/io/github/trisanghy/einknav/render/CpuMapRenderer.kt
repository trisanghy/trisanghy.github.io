package io.github.trisanghy.einknav.render

import kotlin.math.roundToInt
import android.graphics.*
import io.github.trisanghy.einknav.model.NavFrameState
import io.github.trisanghy.einknav.nav.GeoMath
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.abs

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
    private const val SPLIT_X = 100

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

    /**
     * Dedicated 250x128 1-bit Turn-Only HUD for Android Google Maps Notification Bridge:
     * - Left (x=4..90): Large crisp turn arrow (either Google Maps LargeIcon binarized or vector fallback)
     * - Right (x=98..244): Giant distance ("150m"), HH:MM + battery, 2-line Vietnamese road/instruction, ETA footer.
     * Respects 6px top/bottom safe bezel margins for 250x122 visible glass!
     */
    fun renderNotificationMode(
        distanceText: String,
        roadOrInstruction: String,
        etaSubtext: String,
        maneuver: String,
        googleIconBitmap: Bitmap?,
        timeText: String,
        batteryPercent: Int
    ): Bitmap {
        val bmp = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.WHITE)

        val splitX = 92

        // 1. Left column: Google Maps LargeIcon (converted to crisp black-on-white) OR vector arrow
        if (googleIconBitmap != null) {
            val binarized = binarizeGoogleTurnIcon(googleIconBitmap)
            val dst = Rect(12, 24, splitX - 10, HEIGHT - 24)
            canvas.drawBitmap(binarized, null, dst, Paint().apply { isFilterBitmap = false; isAntiAlias = false })
        } else {
            drawManeuverIcon(canvas, splitX / 2f, HEIGHT / 2f, maneuver, roadOrInstruction)
        }

        // Vertical divider
        val divP = Paint().apply { color = Color.BLACK; strokeWidth = 2f; isAntiAlias = false }
        canvas.drawLine(splitX.toFloat(), 8f, splitX.toFloat(), (HEIGHT - 8).toFloat(), divP)

        val rx = splitX + 8f
        val rw = WIDTH - splitX - 14f

        // 2. Top-right status bar: HH:MM + battery (safe y=17)
        val timePaint = Paint().apply {
            color = Color.BLACK
            textSize = 10.5f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            textAlign = Paint.Align.RIGHT
            isAntiAlias = false
        }
        canvas.drawText(timeText, WIDTH - 24f, 17f, timePaint)
        val bx = WIDTH - 20f
        val by = 9f
        val strokeP = Paint().apply { color = Color.BLACK; style = Paint.Style.STROKE; strokeWidth = 1.2f; isAntiAlias = false }
        val fillP = Paint().apply { color = Color.BLACK; style = Paint.Style.FILL; isAntiAlias = false }
        canvas.drawRect(bx, by, bx + 14f, by + 8f, strokeP)
        canvas.drawRect(bx + 14f, by + 2f, bx + 16.5f, by + 6f, fillP)
        val fillW = (11f * (batteryPercent.coerceIn(0, 100) / 100f)).coerceAtLeast(1f)
        canvas.drawRect(bx + 1.5f, by + 1.5f, bx + 1.5f + fillW, by + 6.5f, fillP)

        // 3. Giant bold distance on top-left of right pane
        val distPaint = Paint().apply {
            color = Color.BLACK
            textSize = if (distanceText.length >= 6) 24f else 28f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.LEFT
            isAntiAlias = false
        }
        canvas.drawText(distanceText, rx, 44f, distPaint)

        // Horizontal rule under distance
        canvas.drawLine(rx, 50f, (WIDTH - 6).toFloat(), 50f, Paint().apply { color = Color.BLACK; strokeWidth = 1.5f; isAntiAlias = false })

        // 4. Road name / turn instruction (2 crisp wrapped lines in Vietnamese)
        val roadPaint = Paint().apply {
            color = Color.BLACK
            textSize = 15f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.LEFT
            isAntiAlias = false
        }
        val wrapped = wrapTextTwoLines(roadOrInstruction, roadPaint, rw)
        canvas.drawText(wrapped.first, rx, 70f, roadPaint)
        if (wrapped.second.isNotBlank()) {
            canvas.drawText(wrapped.second, rx, 89f, roadPaint)
        }

        // 5. Bottom footer: ETA & remaining distance from Google Maps
        canvas.drawLine(rx, 98f, (WIDTH - 6).toFloat(), 98f, Paint().apply { color = Color.BLACK; strokeWidth = 1f; isAntiAlias = false })
        val etaPaint = Paint().apply {
            color = Color.BLACK
            textSize = 11.5f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            textAlign = Paint.Align.LEFT
            isAntiAlias = false
        }
        val footer = etaSubtext.ifBlank { "Google Maps · Đồng bộ trực tiếp" }
        val trimmedFooter = trimToWidth(footer, etaPaint, rw)
        canvas.drawText(trimmedFooter, rx, 114f, etaPaint)

        // Hard 1-bit threshold pass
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

    /**
     * Converts Google Maps' white-on-transparent (or white-on-green) notification LargeIcon
     * into crisp black-on-white 1-bit icon for E-Ink.
     */
    private fun binarizeGoogleTurnIcon(src: Bitmap): Bitmap {
        val w = src.width
        val h = src.height
        val px = IntArray(w * h)
        src.getPixels(px, 0, w, 0, 0, w, h)

        var transparentCount = 0
        var brightOpaqueCount = 0
        var darkOpaqueCount = 0
        for (c in px) {
            val a = (c ushr 24) and 0xFF
            if (a < 80) {
                transparentCount++
            } else {
                val r = (c ushr 16) and 0xFF
                val g = (c ushr 8) and 0xFF
                val b = c and 0xFF
                val lum = (r * 77 + g * 150 + b * 29) ushr 8
                if (lum > 180) brightOpaqueCount++ else darkOpaqueCount++
            }
        }

        val out = IntArray(w * h)
        val hasTransparency = transparentCount > (w * h) / 6
        for (i in px.indices) {
            val c = px[i]
            val a = (c ushr 24) and 0xFF
            val r = (c ushr 16) and 0xFF
            val g = (c ushr 8) and 0xFF
            val b = c and 0xFF
            val lum = (r * 77 + g * 150 + b * 29) ushr 8

            val isArrowForeground = if (hasTransparency) {
                a >= 100
            } else if (brightOpaqueCount < darkOpaqueCount) {
                // White arrow on solid green/dark Google Maps background
                lum > 185
            } else {
                // Dark arrow on light background
                lum < 140
            }
            out[i] = if (isArrowForeground) Color.BLACK else Color.WHITE
        }
        return Bitmap.createBitmap(out, w, h, Bitmap.Config.ARGB_8888)
    }

    private fun wrapTextTwoLines(text: String, paint: Paint, maxWidth: Float): Pair<String, String> {
        val words = text.trim().split(Regex("\\s+")).filter { it.isNotBlank() }
        if (words.isEmpty()) return Pair("", "")
        val line1 = StringBuilder()
        val line2 = StringBuilder()
        var onSecond = false
        for (w in words) {
            if (!onSecond) {
                val candidate = if (line1.isEmpty()) w else "$line1 $w"
                if (paint.measureText(candidate) <= maxWidth || line1.isEmpty()) {
                    if (line1.isNotEmpty()) line1.append(' ')
                    line1.append(w)
                } else {
                    onSecond = true
                    line2.append(w)
                }
            } else {
                val candidate = if (line2.isEmpty()) w else "$line2 $w"
                if (paint.measureText(candidate) <= maxWidth) {
                    if (line2.isNotEmpty()) line2.append(' ')
                    line2.append(w)
                } else {
                    break
                }
            }
        }
        return Pair(trimToWidth(line1.toString(), paint, maxWidth), trimToWidth(line2.toString(), paint, maxWidth))
    }

    private fun fitTextSize(text: String, paint: Paint, maxWidth: Float, maxSize: Float, minSize: Float): Float {
        var sz = maxSize
        paint.textSize = sz
        while (sz > minSize && paint.measureText(text) > maxWidth) {
            sz = (sz - 0.5f).coerceAtLeast(minSize)
            paint.textSize = sz
        }
        return sz
    }

    private fun trimToWidth(text: String, paint: Paint, maxWidth: Float): String {
        if (paint.measureText(text) <= maxWidth) return text
        var end = text.length
        while (end > 1 && paint.measureText(text.substring(0, end) + "…") > maxWidth) {
            end--
        }
        return text.substring(0, end) + "…"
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
        canvas.clipRect(0, 6, SPLIT_X - 1, HEIGHT - 6)

        val anchorPos = state.mapAnchorPos ?: state.currentPos
        val anchorBearing = state.mapAnchorBearing ?: state.bearingDeg
        val anchorDist = state.mapAnchorDistanceMeters ?: state.distanceToTurnMeters

        val originX = SPLIT_X / 2f // 64
        val originY = 98f          // Vehicle starts near bottom so arrow travels smoothly upward
        // Tight neighborhood zoom (~260m ahead) matching Chi's reference map view
        val lookaheadMeters = state.minimapRadiusMeters.coerceIn(100, 5000).toDouble()
        val scalePxPerMeter = (88.0 / lookaheadMeters).toFloat()

        val bearingRad = Math.toRadians(anchorBearing)
        val cosB = cos(bearingRad)
        val sinB = sin(bearingRad)
        val cosLat = cos(Math.toRadians(anchorPos.lat))
        val mPerDegLat = 111132.92
        val mPerDegLng = 111412.84 * cosLat


        fun worldToScreen(eastM: Double, northM: Double): Pair<Float, Float> {
            val rx = eastM * cosB - northM * sinB
            val ry = eastM * sinB + northM * cosB
            return Pair(
                (originX + rx * scalePxPerMeter).toFloat(),
                (originY - ry * scalePxPerMeter).toFloat()
            )
        }

      

        // Draw real nearby branch roads as crisp thin 1px black lines underneath main route
        if (state.nearbyRoads.isNotEmpty()) {
            val branchPaint = Paint().apply {
                color = Color.BLACK
                style = Paint.Style.STROKE
                strokeWidth = 1.2f
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                isAntiAlias = false
            }
            for (road in state.nearbyRoads) {
                if (road.size < 2) continue
                val p = Path()
                var minX = Float.POSITIVE_INFINITY
                var maxX = Float.NEGATIVE_INFINITY
                var minY = Float.POSITIVE_INFINITY
                var maxY = Float.NEGATIVE_INFINITY
                for (i in road.indices) {
                    val pt = road[i]
                    val eastM = (pt.lng - anchorPos.lng) * mPerDegLng
                    val northM = (pt.lat - anchorPos.lat) * mPerDegLat
                    val (sx, sy) = worldToScreen(eastM, northM)
                    if (sx < minX) minX = sx
                    if (sx > maxX) maxX = sx
                    if (sy < minY) minY = sy
                    if (sy > maxY) maxY = sy
                    if (i == 0) p.moveTo(sx, sy) else p.lineTo(sx, sy)
                }
                if (maxX >= -8f && minX <= SPLIT_X + 8f && maxY >= -8f && minY <= HEIGHT + 8f) {
                    canvas.drawPath(p, branchPaint)
                }
            }
        }

        // Build primary route path anchored to frozen map pose
        val routePath = Path()
        if (state.routePolyline.size >= 2) {
            var started = false
            for (pt in state.routePolyline) {
                val eastM = (pt.lng - anchorPos.lng) * mPerDegLng
                val northM = (pt.lat - anchorPos.lat) * mPerDegLat
                val (sx, sy) = worldToScreen(eastM, northM)
                if (!started) {
                    routePath.moveTo(sx, sy)
                    started = true
                } else {
                    routePath.lineTo(sx, sy)
                }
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
               if (state.routePolyline.size >= 2) { canvas.drawPath(routePath, casingPaint); canvas.drawPath(routePath, routePaint) }

        // Project live vehicle position onto the FROZEN minimap & rotate arrow relative to anchorBearing
        val carEastM = (state.currentPos.lng - anchorPos.lng) * mPerDegLng
        val carNorthM = (state.currentPos.lat - anchorPos.lat) * mPerDegLat
        val (rawCarX, rawCarY) = worldToScreen(carEastM, carNorthM)
        val carX = rawCarX.coerceIn(14f, SPLIT_X - 14f)
        val carY = rawCarY.coerceIn(16f, HEIGHT - 14f)
        val relHeadingDeg = ((state.bearingDeg - anchorBearing + 540.0) % 360.0 - 180.0).toFloat()

        canvas.save()
        canvas.translate(carX, carY)
        canvas.rotate(relHeadingDeg)
        val haloTri = Path().apply {
            moveTo(0f, -13f)
            lineTo(-9.5f, 9.5f)
            lineTo(0f, 4.5f)
            lineTo(9.5f, 9.5f)
            close()
        }
        val carTri = Path().apply {
            moveTo(0f, -10f)
            lineTo(-7f, 7f)
            lineTo(0f, 3.2f)
            lineTo(7f, 7f)
            close()
        }
        canvas.drawPath(haloTri, Paint().apply { color = Color.WHITE; style = Paint.Style.FILL; isAntiAlias = false })
        canvas.drawPath(carTri, Paint().apply { color = Color.BLACK; style = Paint.Style.FILL; isAntiAlias = false })
        canvas.restore()
        // Compass letters (B/Đ/N/T) kept clear of top clock & battery corners
        val compassBg = Paint().apply { color = Color.WHITE; style = Paint.Style.FILL; isAntiAlias = false }
        val compassText = Paint().apply { color = Color.BLACK; textSize = 10f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isAntiAlias = false }
        val boxCx = SPLIT_X / 2f; val boxCy = 70f; val halfW = (SPLIT_X / 2f) - 10f; val halfH = 44f
        for ((lbl, worldDeg) in listOf("B" to 0.0, "Đ" to 90.0, "N" to 180.0, "T" to 270.0)) {
            val relRad = Math.toRadians(worldDeg - anchorBearing)
            val dx = sin(relRad)
            val dy = -cos(relRad)
            val scale = minOf(if (abs(dx) > 1e-4) halfW / abs(dx) else 1e6, if (abs(dy) > 1e-4) halfH / abs(dy) else 1e6)
            val lx = (boxCx + dx * scale).toFloat()
            val ly = (boxCy + dy * scale).toFloat()
            canvas.drawCircle(lx, ly, 6f, compassBg)
            canvas.drawText(lbl, lx, ly + 3.5f, compassText)
        }

        // Seamless clock (top-left) & battery (top-right) floating directly over the minimap (no divider bar)
        val haloBg = Paint().apply { color = Color.WHITE; style = Paint.Style.FILL; isAntiAlias = false }
        val clockPaint = Paint().apply {
            color = Color.BLACK
            textSize = 10.5f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            textAlign = Paint.Align.LEFT
            isAntiAlias = false
        }
        val clockW = clockPaint.measureText(state.timeText)
        canvas.drawRoundRect(2f, 5f, 6f + clockW, 18f, 3f, 3f, haloBg)
        canvas.drawText(state.timeText, 4f, 15.5f, clockPaint)

        val bat = state.batteryPercent.coerceIn(0, 100)
        val batText = "${bat}%"
        val pctPaint = Paint().apply {
            color = Color.BLACK
            textSize = 10f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.RIGHT
            isAntiAlias = false
        }
        val pctW = pctPaint.measureText(batText)
        val batTotalW = pctW + 19f
        val batRight = (SPLIT_X - 4).toFloat()
        val batLeft = (batRight - batTotalW).coerceAtLeast(clockW + 10f)
        canvas.drawRoundRect(batLeft - 2f, 5f, batRight + 2f, 18f, 3f, 3f, haloBg)
        canvas.drawText(batText, batRight, 15.5f, pctPaint)

        val bx = batLeft
        val by = 8f
        val strokeP = Paint().apply { color = Color.BLACK; style = Paint.Style.STROKE; strokeWidth = 1.2f; isAntiAlias = false }
        val fillP = Paint().apply { color = Color.BLACK; style = Paint.Style.FILL; isAntiAlias = false }
        canvas.drawRect(bx, by, bx + 13f, by + 7.5f, strokeP)
        canvas.drawRect(bx + 13f, by + 2f, bx + 15f, by + 5.5f, fillP)
        val fillW = ((9.5f * bat) / 100f).coerceIn(0f, 9.5f)
        if (fillW > 0.5f) canvas.drawRect(bx + 1.8f, by + 1.8f, bx + 1.8f + fillW, by + 5.8f, fillP)

        canvas.restore()
    }


    // Open-aperture 8x14 pixel digits for 2-digit speed limits (unmistakable 5 vs 8 on 1-bit E-Ink)
    private val speedDigits8x14: Map<Char, IntArray> = mapOf(
        '0' to intArrayOf(0x3C,0x7E,0xE7,0xC3,0xC3,0xC3,0xC3,0xC3,0xC3,0xC3,0xC3,0xE7,0x7E,0x3C),
        '1' to intArrayOf(0x18,0x38,0x78,0xF8,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x7E,0x7E),
        '2' to intArrayOf(0x7E,0xFF,0xC3,0x03,0x03,0x06,0x1C,0x38,0x70,0xE0,0xC0,0xC0,0xFF,0xFF),
        '3' to intArrayOf(0x7E,0xFF,0x03,0x03,0x03,0x06,0x3C,0x3C,0x06,0x03,0x03,0x03,0xFF,0x7E),
        '4' to intArrayOf(0x0E,0x1E,0x36,0x66,0xC6,0xC6,0xC6,0xFF,0xFF,0x06,0x06,0x06,0x06,0x06),
        '5' to intArrayOf(0xFF,0xFF,0xC0,0xC0,0xC0,0xFE,0xFF,0x03,0x03,0x03,0x03,0x03,0xFF,0xFE),
        '6' to intArrayOf(0x3E,0x7E,0xC0,0xC0,0xC0,0xFE,0xFF,0xC3,0xC3,0xC3,0xC3,0xC3,0xFF,0x7E),
        '7' to intArrayOf(0xFF,0xFF,0x03,0x06,0x06,0x0C,0x0C,0x18,0x18,0x30,0x30,0x30,0x30,0x30),
        '8' to intArrayOf(0x7E,0xFF,0xC3,0xC3,0xC3,0xE7,0x7E,0x7E,0xE7,0xC3,0xC3,0xC3,0xFF,0x7E),
        '9' to intArrayOf(0x7E,0xFF,0xC3,0xC3,0xC3,0xC3,0xFF,0x7F,0x03,0x03,0x03,0x03,0xFE,0x7C)
    )

    // Crisp 5x11 pixel digits for 3-digit speed limits (100..120)
    private val speedDigits5x11: Map<Char, IntArray> = mapOf(
        '0' to intArrayOf(0x0E,0x1F,0x11,0x11,0x11,0x11,0x11,0x11,0x11,0x1F,0x0E),
        '1' to intArrayOf(0x04,0x0C,0x1C,0x04,0x04,0x04,0x04,0x04,0x04,0x1F,0x1F),
        '2' to intArrayOf(0x1E,0x1F,0x01,0x01,0x02,0x0E,0x18,0x10,0x10,0x1F,0x1F),
        '3' to intArrayOf(0x1E,0x1F,0x01,0x01,0x0E,0x0E,0x01,0x01,0x01,0x1F,0x1E),
        '4' to intArrayOf(0x03,0x07,0x0B,0x13,0x13,0x1F,0x1F,0x03,0x03,0x03,0x03),
        '5' to intArrayOf(0x1F,0x1F,0x10,0x10,0x1E,0x1F,0x01,0x01,0x01,0x1F,0x1E),
        '6' to intArrayOf(0x0F,0x1F,0x10,0x10,0x1E,0x1F,0x11,0x11,0x11,0x1F,0x0E),
        '7' to intArrayOf(0x1F,0x1F,0x01,0x02,0x02,0x04,0x04,0x08,0x08,0x08,0x08),
        '8' to intArrayOf(0x0E,0x1F,0x11,0x11,0x0E,0x0E,0x11,0x11,0x11,0x1F,0x0E),
        '9' to intArrayOf(0x0E,0x1F,0x11,0x11,0x1F,0x0F,0x01,0x01,0x01,0x1E,0x1C)
    )

    private fun drawSpeedLimitDigits(canvas: Canvas, text: String, cx: Float, cy: Float, paint: Paint) {
        val isThree = text.length >= 3
        val w = if (isThree) 5 else 8
        val h = if (isThree) 11 else 14
        val gap = if (isThree) 1 else 2
        val totalW = text.length * w + (text.length - 1).coerceAtLeast(0) * gap
        val startX = (cx - totalW / 2f).roundToInt()
        val startY = (cy - h / 2f).roundToInt()
        val topBit = w - 1
        for (idx in text.indices) {
            val ch = text[idx]
            val rows = if (isThree) speedDigits5x11[ch] else speedDigits8x14[ch]
            if (rows == null) continue
            val ox = startX + idx * (w + gap)
            for (ry in rows.indices) {
                val bits = rows[ry]
                for (col in 0 until w) {
                    if ((bits and (1 shl (topBit - col))) != 0) {
                        val px = (ox + col).toFloat()
                        val py = (startY + ry).toFloat()
                        canvas.drawRect(px, py, px + 1f, py + 1f, paint)
                    }
                }
            }
        }
    }

    private fun drawRoadSignBadgesBw(canvas: Canvas, state: NavFrameState) {
        val lim = state.speedLimitKmh
        val nextLim = state.nextSpeedLimitKmh
        val nextDist = state.nextSpeedLimitDistanceMeters
        val inRes = state.inResidentialZone
        val camDist = state.nextCameraDistanceMeters
        if (lim == null && nextLim == null && !inRes && (camDist == null || camDist <= 0)) return

        val whiteFill = Paint().apply { color = Color.WHITE; style = Paint.Style.FILL; isAntiAlias = false }
        val blackFill = Paint().apply { color = Color.BLACK; style = Paint.Style.FILL; isAntiAlias = false }
        val blackRing = Paint().apply { color = Color.BLACK; style = Paint.Style.STROKE; strokeWidth = 1.0f; isAntiAlias = false }
        val blackBorder = Paint().apply { color = Color.BLACK; style = Paint.Style.STROKE; strokeWidth = 1.3f; isAntiAlias = false }

        // Left column of right HUD: Current speed limit (thin 1px ring + crisp open-aperture pixel digits) + R.420 (below)
        val leftCx = SPLIT_X + 18.0f // 118.0f
        if (lim != null) {
            val cy = 18f
            val overspeed = state.speedKmh > lim
            canvas.drawCircle(leftCx, cy, 14.5f, whiteFill)
            if (overspeed) {
                canvas.drawCircle(leftCx, cy, 13.5f, blackFill)
            } else {
                canvas.drawCircle(leftCx, cy, 13.5f, blackRing)
            }
            drawSpeedLimitDigits(canvas, lim.toString(), leftCx, cy, if (overspeed) whiteFill else blackFill)
        }

        if (inRes) {
            // Official QCVN 41 R.420 (E-Ink polarity: solid black plate, thin white border, solid white 6-building skyline)
            val w = 24f
            val h = 18f
            val left = leftCx - w / 2f
            val top = if (lim != null) 35f else 10f
            val whiteStroke = Paint().apply { color = Color.WHITE; style = Paint.Style.STROKE; strokeWidth = 1.0f; isAntiAlias = false }
            canvas.drawRoundRect(left - 1f, top - 1f, left + w + 1f, top + h + 1f, 2.5f, 2.5f, whiteFill)
            canvas.drawRoundRect(left, top, left + w, top + h, 2f, 2f, blackFill)
            canvas.drawRoundRect(left + 1.4f, top + 1.4f, left + w - 1.4f, top + h - 1.4f, 1.2f, 1.2f, whiteStroke)
            val baseY = top + h * 0.79f
            val skyline = Path().apply {
                moveTo(left + w * 0.12f, baseY)
                lineTo(left + w * 0.12f, top + h * 0.57f)
                lineTo(left + w * 0.20f, top + h * 0.45f)
                lineTo(left + w * 0.28f, top + h * 0.57f)
                lineTo(left + w * 0.28f, top + h * 0.47f)
                lineTo(left + w * 0.31f, top + h * 0.47f)
                lineTo(left + w * 0.31f, top + h * 0.32f)
                lineTo(left + w * 0.35f, top + h * 0.21f)
                lineTo(left + w * 0.39f, top + h * 0.32f)
                lineTo(left + w * 0.39f, top + h * 0.56f)
                lineTo(left + w * 0.46f, top + h * 0.48f)
                lineTo(left + w * 0.54f, top + h * 0.56f)
                lineTo(left + w * 0.54f, top + h * 0.30f)
                lineTo(left + w * 0.56f, top + h * 0.30f)
                lineTo(left + w * 0.56f, top + h * 0.23f)
                lineTo(left + w * 0.65f, top + h * 0.23f)
                lineTo(left + w * 0.65f, top + h * 0.34f)
                lineTo(left + w * 0.67f, top + h * 0.34f)
                lineTo(left + w * 0.67f, top + h * 0.58f)
                lineTo(left + w * 0.71f, top + h * 0.58f)
                lineTo(left + w * 0.71f, top + h * 0.49f)
                lineTo(left + w * 0.79f, top + h * 0.38f)
                lineTo(left + w * 0.87f, top + h * 0.49f)
                lineTo(left + w * 0.87f, top + h * 0.60f)
                lineTo(left + w * 0.88f, top + h * 0.60f)
                lineTo(left + w * 0.88f, baseY)
                close()
            }
            canvas.drawPath(skyline, whiteFill)
        }

        // Right column of right HUD: Next speed limit (thin 1px ring + crisp pixel digits) + distance below
        val rightCx = WIDTH - 18.0f // 232.0f
        val hasNextLim = nextLim != null && nextDist != null && nextDist > 0
        if (hasNextLim) {
            val cy = 18f
            canvas.drawCircle(rightCx, cy, 14.5f, whiteFill)
            canvas.drawCircle(rightCx, cy, 13.5f, blackRing)
            drawSpeedLimitDigits(canvas, nextLim!!.toString(), rightCx, cy, blackFill)

            val distStr = GeoMath.formatDistanceCompact(nextDist!!)
            val dTp = Paint().apply {
                color = Color.BLACK
                textSize = 11.0f
                typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
                isAntiAlias = false
            }
            canvas.drawText(distStr, rightCx, 44f, dTp)
        }

        // Borderless camera icon + distance below (right column)
        if (camDist != null && camDist > 0) {
            val camTop = if (hasNextLim) 50f else 8f
            val bodyLeft = rightCx - 8.5f
            val bodyRight = rightCx + 4.5f
            val bodyBottom = camTop + 10.5f
            canvas.drawRoundRect(bodyLeft, camTop, bodyRight, bodyBottom, 1.8f, 1.8f, blackFill)
            val lensHood = Path().apply {
                moveTo(bodyRight, camTop + 3.2f)
                lineTo(rightCx + 8.8f, camTop + 1.0f)
                lineTo(rightCx + 8.8f, bodyBottom - 1.0f)
                lineTo(bodyRight, bodyBottom - 3.2f)
                close()
            }
            canvas.drawPath(lensHood, blackFill)
            canvas.drawCircle(bodyLeft + 6.0f, camTop + 5.2f, 2.1f, whiteFill)

            val cTp = Paint().apply {
                color = Color.BLACK
                textSize = 10.5f
                typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
                isAntiAlias = false
            }
            canvas.drawText(GeoMath.formatDistanceCompact(camDist), rightCx, bodyBottom + 10.5f, cTp)
        }
    }


    private fun formatTripDuration(secs: Int): String {
        val s = secs.coerceAtLeast(1)
        if (s < 60) return "$s giây"
        val mins = kotlin.math.round(s / 60.0).toInt().coerceAtLeast(1)
        if (mins < 60) return "$mins phút"
        val h = mins / 60
        val m = mins % 60
        return if (m > 0) "${h}h ${m}p" else "$h giờ"
    }

    private fun formatTripDistance(meters: Int): String {
        val m = meters.coerceAtLeast(0)
        return if (m >= 1000) {
            val km = m / 1000.0
            if (km >= 100.0) String.format(java.util.Locale.US, "%.0f km", km)
            else String.format(java.util.Locale.US, "%.1f km", km)
        } else {
            "$m m"
        }
    }

    private fun drawArrivalSummary(canvas: Canvas, state: NavFrameState, rightCenterX: Float) {
        val fillPaint = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.FILL
            isAntiAlias = false
        }
        val strokePaint = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 1f
            isAntiAlias = false
        }

        // 1. Checkered flag icon at top-left of right panel
        val fx = SPLIT_X + 5f
        val fy = 7f
        canvas.drawRect(fx, fy, fx + 2f, fy + 17f, fillPaint)
        val cell = 3f
        for (r in 0 until 3) {
            for (c in 0 until 4) {
                if ((r + c) % 2 == 0) {
                    val x0 = fx + 2f + c * cell
                    val y0 = fy + r * cell
                    canvas.drawRect(x0, y0, x0 + cell, y0 + cell, fillPaint)
                }
            }
        }
        canvas.drawRect(fx + 2f, fy, fx + 14f, fy + 9f, strokePaint)

        // Header title (auto-fit large bold)
        val titleText = "Bạn đã đến nơi"
        val titlePaint = Paint().apply {
            color = Color.BLACK
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.LEFT
            isAntiAlias = false
        }
        fitTextSize(titleText, titlePaint, (WIDTH - (fx + 18f) - 3f), 14.5f, 11.5f)
        canvas.drawText(titleText, fx + 17f, 20f, titlePaint)

        // Top divider
        canvas.drawRect(SPLIT_X + 4f, 25f, WIDTH - 4f, 26.2f, fillPaint)

        // Crisp 4-row key-value layout (auto-fit large bold labels & values filling wide 150px panel)
        val labelPaint = Paint().apply {
            color = Color.BLACK
            textSize = 12.5f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.LEFT
            isAntiAlias = false
        }
        val valPaint = Paint().apply {
            color = Color.BLACK
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.RIGHT
            isAntiAlias = false
        }
        val leftX = SPLIT_X + 5f
        val rightX = WIDTH - 4f
        val fullRowW = rightX - leftX

        val rows = listOf(
            Triple("Quãng đường", formatTripDistance(state.tripDistanceMeters), 42f),
            Triple("Thời gian", formatTripDuration(state.tripDurationSeconds), 61f),
            Triple("Tốc độ TB", "${state.tripAvgSpeedKmh.coerceAtLeast(0)} km/h", 80f),
            Triple("Tối đa", "${state.tripMaxSpeedKmh.coerceAtLeast(0)} km/h", 99f)
        )
        for ((lbl, v, baseY) in rows) {
            labelPaint.textSize = 12.5f
            val lblW = labelPaint.measureText(lbl)
            val availValW = (fullRowW - lblW - 5f).coerceAtLeast(48f)
            fitTextSize(v, valPaint, availValW, 15.0f, 11.5f)
            canvas.drawText(lbl, leftX, baseY, labelPaint)
            canvas.drawText(trimToWidth(v, valPaint, availValW), rightX, baseY, valPaint)
        }

        // Bottom divider + start -> end time (auto-fit large bold)
        canvas.drawRect(SPLIT_X + 4f, 105f, WIDTH - 4f, 106.2f, fillPaint)
        val footPaint = Paint().apply {
            color = Color.BLACK
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isAntiAlias = false
        }
        val startT = state.tripStartTimeText.ifBlank { state.timeText }
        val endT = state.tripEndTimeText.ifBlank { state.timeText }
        val footText = "$startT → $endT"
        fitTextSize(footText, footPaint, (WIDTH - SPLIT_X - 10).toFloat(), 15.5f, 11.5f)
        canvas.drawText(footText, rightCenterX, 122f, footPaint)
    }

    private fun drawRightTurnHud(canvas: Canvas, state: NavFrameState) {
        canvas.save()
        canvas.clipRect(SPLIT_X + 2, 0, WIDTH, HEIGHT)
        val rightCenterX = SPLIT_X + (WIDTH - SPLIT_X) / 2f // 189
        val maxW = (WIDTH - SPLIT_X - 8).toFloat()

        val isArrived = !state.offRoute &&
            state.maneuver.equals("ARRIVE", ignoreCase = true) &&
            state.distanceToTurnMeters <= 35 &&
            state.remainingTotalMeters <= 35

        if (isArrived) {
            drawArrivalSummary(canvas, state, rightCenterX)
            canvas.restore()
            return
        }

        val hasStreet = !state.offRoute && state.streetName.isNotBlank()
        val hasFooter = !state.offRoute && (state.remainingTotalMeters > 0 || state.etaText.isNotBlank()) && state.shortLabel != "Test 00-100m"

        // 1. Large crisp turn arrow at top (clock & battery moved to minimap) + top-corner road signs
        drawManeuverIcon(canvas, rightCenterX, if (hasStreet && hasFooter) 21f else 26f, state.maneuver, state.shortLabel)
        drawRoadSignBadgesBw(canvas, state)

        // 2. Giant bold distance (auto-fit up to 33pt, shrinks only when long)
        val distText = if (state.offRoute) "LỆCH"
        else if (state.shortLabel == "Test 00-100m") String.format("%02dm", state.distanceToTurnMeters)
        else GeoMath.formatDistanceCompact(state.distanceToTurnMeters)
        val distPaint = Paint().apply {
            color = Color.BLACK
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isAntiAlias = false
        }
        fitTextSize(distText, distPaint, maxW, 33f, 21f)
        val distY = when {
            hasStreet && hasFooter -> 65f
            hasStreet || hasFooter -> 73f
            else -> 84f
        }
        canvas.drawText(distText, rightCenterX, distY, distPaint)

        // 3. Action label kept compact since arrow already shows turn direction (auto-shrinks if long)
        val rawLabel = if (state.offRoute) "Tìm lại đường" else state.shortLabel
        val labelPaint = Paint().apply {
            color = Color.BLACK
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isAntiAlias = false
        }
        fitTextSize(rawLabel, labelPaint, maxW, 13.5f, 10.5f)
        val labelY = when {
            hasStreet && hasFooter -> 80f
            hasStreet || hasFooter -> 90f
            else -> 104f
        }
        canvas.drawText(trimToWidth(rawLabel, labelPaint, maxW), rightCenterX, labelY, labelPaint)

        // 4. Real street name — large & easy to read, auto-shrinks only when long
        if (hasStreet) {
            val streetText = state.streetName.trim()
            val streetPaint = Paint().apply {
                color = Color.BLACK
                typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
                isAntiAlias = false
            }
            fitTextSize(streetText, streetPaint, maxW, 18.5f, 11.5f)
            val streetY = if (hasFooter) 99f else 113f
            canvas.drawText(trimToWidth(streetText, streetPaint, maxW), rightCenterX, streetY, streetPaint)
        }

        // 5. Bottom footer: remaining km · ETA (auto-fit large bold)
        if (hasFooter) {
            canvas.drawLine(
                (SPLIT_X + 6).toFloat(),
                104f,
                (WIDTH - 6).toFloat(),
                104f,
                Paint().apply { color = Color.BLACK; strokeWidth = 1f; isAntiAlias = false }
            )
            val remStr = if (state.remainingTotalMeters > 0) GeoMath.formatDistanceCompact(state.remainingTotalMeters) else ""
            val footerRaw = when {
                remStr.isNotBlank() && state.etaText.isNotBlank() -> "$remStr · ${state.etaText}"
                remStr.isNotBlank() -> remStr
                else -> state.etaText
            }
            val footerPaint = Paint().apply {
                color = Color.BLACK
                typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
                isAntiAlias = false
            }
            fitTextSize(footerRaw, footerPaint, maxW, 14.5f, 10.5f)
            canvas.drawText(trimToWidth(footerRaw, footerPaint, maxW), rightCenterX, 120f, footerPaint)
        }
        canvas.restore()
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

    private fun jdFromDate(dd: Int, mm: Int, yy: Int): Int {
        val a = (14 - mm) / 12
        val y = yy + 4800 - a
        val m = mm + 12 * a - 3
        return dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
    }

    private fun newMoonDay(k: Int, tz: Double = 7.0): Int {
        val t = k / 1236.85
        val t2 = t * t
        val t3 = t2 * t
        val dr = Math.PI / 180.0
        var jd1 = 2415020.75933 + 29.53058868 * k + 0.0001178 * t2 - 0.000000155 * t3
        jd1 += 0.00033 * kotlin.math.sin((166.56 + 132.87 * t - 0.009173 * t2) * dr)
        val m = 359.2242 + 29.10535608 * k - 0.0000333 * t2 - 0.00000347 * t3
        val mpr = 306.0253 + 385.81691806 * k + 0.0107306 * t2 + 0.00001236 * t3
        val f = 21.2964 + 390.67050646 * k - 0.0016528 * t2 - 0.00000239 * t3
        var c1 = (0.1734 - 0.000393 * t) * kotlin.math.sin(m * dr) + 0.0021 * kotlin.math.sin(2 * dr * m)
        c1 -= 0.4068 * kotlin.math.sin(mpr * dr) + 0.0161 * kotlin.math.sin(dr * 2 * mpr)
        c1 -= 0.0004 * kotlin.math.sin(dr * 3 * mpr)
        c1 += 0.0104 * kotlin.math.sin(dr * 2 * f) - 0.0051 * kotlin.math.sin(dr * (m + mpr))
        c1 -= 0.0074 * kotlin.math.sin(dr * (m - mpr)) + 0.0004 * kotlin.math.sin(dr * (2 * f + m))
        c1 -= 0.0004 * kotlin.math.sin(dr * (2 * f - m)) - 0.0006 * kotlin.math.sin(dr * (2 * f + mpr))
        c1 += 0.0010 * kotlin.math.sin(dr * (2 * f - mpr)) + 0.0005 * kotlin.math.sin(dr * (2 * mpr + m))
        val deltaT = -0.000278 + 0.000265 * t + 0.000262 * t2
        return kotlin.math.floor(jd1 + c1 - deltaT + 0.5 + tz / 24.0).toInt()
    }

    private fun sunLongitudeSector(jdn: Int, tz: Double = 7.0): Int {
        val t = (jdn - 0.5 - tz / 24.0 - 2451545.0) / 36525.0
        val t2 = t * t
        val dr = Math.PI / 180.0
        val m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2
        val l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2
        var dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * kotlin.math.sin(dr * m)
        dl += (0.019993 - 0.000101 * t) * kotlin.math.sin(dr * 2 * m) + 0.000290 * kotlin.math.sin(dr * 3 * m)
        var l = (l0 + dl) * dr
        l -= Math.PI * 2 * kotlin.math.floor(l / (Math.PI * 2))
        return kotlin.math.floor(l / Math.PI * 6).toInt()
    }

    private fun lunarMonth11(yy: Int, tz: Double = 7.0): Int {
        val off = jdFromDate(31, 12, yy) - 2415021
        val k = kotlin.math.floor(off / 29.530588853).toInt()
        var nm = newMoonDay(k, tz)
        if (sunLongitudeSector(nm, tz) >= 9) nm = newMoonDay(k - 1, tz)
        return nm
    }

    fun toVietnameseLunarDayMonth(day: Int, month: Int, year: Int): String {
        val dayNum = jdFromDate(day, month, year)
        val k = kotlin.math.floor((dayNum - 2415021.076998695) / 29.530588853).toInt()
        var monthStart = newMoonDay(k + 1)
        if (monthStart > dayNum) monthStart = newMoonDay(k)
        var a11 = lunarMonth11(year)
        var b11 = a11
        if (a11 >= monthStart) {
            a11 = lunarMonth11(year - 1)
        } else {
            b11 = lunarMonth11(year + 1)
        }
        val lunarDay = dayNum - monthStart + 1
        val diff = ((monthStart - a11) / 29.0).toInt()
        var lunarMonth = diff + 11
        if (b11 - a11 > 365) {
            val kA = kotlin.math.floor((a11 - 2415021.076998695) / 29.530588853).toInt()
            var i = 1
            var arc = sunLongitudeSector(newMoonDay(kA + i))
            while (i < 14) {
                val last = arc
                i++
                arc = sunLongitudeSector(newMoonDay(kA + i))
                if (arc == last) break
            }
            if (diff >= i - 1) lunarMonth = diff + 10
        }
        if (lunarMonth > 12) lunarMonth -= 12
        return String.format(java.util.Locale.US, "%02d/%02d", lunarDay, lunarMonth)
    }

    private fun drawDropOutline(canvas: Canvas, cx: Float, topY: Float, strokeP: Paint, whiteP: Paint) {
        val path = Path().apply {
            moveTo(cx, topY)
            lineTo(cx - 3.6f, topY + 5.6f)
            lineTo(cx - 2.6f, topY + 8.6f)
            lineTo(cx, topY + 9.6f)
            lineTo(cx + 2.6f, topY + 8.6f)
            lineTo(cx + 3.6f, topY + 5.6f)
            close()
        }
        canvas.drawPath(path, whiteP)
        val sp = Paint(strokeP).apply { style = Paint.Style.STROKE; strokeWidth = 1.1f; strokeJoin = Paint.Join.ROUND }
        canvas.drawPath(path, sp)
    }

    private fun drawWindOutline(canvas: Canvas, x: Float, y: Float, strokeP: Paint) {
        val sp = Paint(strokeP).apply { style = Paint.Style.STROKE; strokeWidth = 1.1f; strokeCap = Paint.Cap.ROUND }
        canvas.drawLine(x, y + 2f, x + 8.5f, y + 2f, sp)
        canvas.drawArc(x + 6.5f, y - 0.5f, x + 11.5f, y + 3.5f, 200f, 200f, false, sp)
        canvas.drawLine(x, y + 5f, x + 11.5f, y + 5f, sp)
        canvas.drawLine(x + 1f, y + 8f, x + 7.5f, y + 8f, sp)
    }

    private fun drawWeatherIconMini(canvas: Canvas, code: Int, cx: Float, cy: Float, scale: Float, blackP: Paint, whiteP: Paint, redP: Paint) {
        val s = scale
        val isSun = code == 0
        val isPartly = code == 1 || code == 2
        val isRain = code in 51..67 || code in 80..82
        val isStorm = code in 95..99
        if (isSun) {
            val r = 4.6f * s
            val rp = Paint(redP).apply { style = Paint.Style.STROKE; strokeWidth = 1.25f * s; strokeCap = Paint.Cap.ROUND }
            canvas.drawCircle(cx, cy, r, whiteP)
            canvas.drawCircle(cx, cy, r, rp)
            for (deg in 0 until 360 step 45) {
                val rad = Math.toRadians(deg.toDouble())
                canvas.drawLine(
                    (cx + kotlin.math.cos(rad) * (r + 1.8f * s)).toFloat(),
                    (cy + kotlin.math.sin(rad) * (r + 1.8f * s)).toFloat(),
                    (cx + kotlin.math.cos(rad) * (r + 4.2f * s)).toFloat(),
                    (cy + kotlin.math.sin(rad) * (r + 4.2f * s)).toFloat(),
                    rp
                )
            }
            return
        }
        if (isPartly) {
            val sx = cx + 4.2f * s
            val sy = cy - 4.0f * s
            val sr = 3.2f * s
            val rp = Paint(redP).apply { style = Paint.Style.STROKE; strokeWidth = 1.15f * s; strokeCap = Paint.Cap.ROUND }
            canvas.drawCircle(sx, sy, sr, whiteP)
            canvas.drawCircle(sx, sy, sr, rp)
            canvas.drawLine(sx, sy - sr - 1.2f * s, sx, sy - sr - 2.6f * s, rp)
            canvas.drawLine(sx + sr + 1.2f * s, sy, sx + sr + 2.6f * s, sy, rp)
            canvas.drawLine(sx + (sr * 0.8f), sy - (sr * 0.8f), sx + (sr + 2.0f * s) * 0.75f, sy - (sr + 2.0f * s) * 0.75f, rp)
        }
        // Pure outline-only hollow cloud (outer border + carved white interior = zero blobbing on 1-bit E-Ink)
        val cloudY = cy + 1.0f * s
        val rL = 3.6f * s
        val rM = 4.6f * s
        val rR = 3.7f * s
        val baseBot = cloudY + 4.4f * s
        val strokeP = Paint(blackP).apply { style = Paint.Style.STROKE; strokeWidth = 1.25f * s }
        canvas.drawCircle(cx - 4.6f * s, cloudY + 0.8f * s, rL, blackP)
        canvas.drawCircle(cx - 0.6f * s, cloudY - 2.0f * s, rM, blackP)
        canvas.drawCircle(cx + 4.3f * s, cloudY + 0.7f * s, rR, blackP)
        canvas.drawRect(cx - 4.6f * s, cloudY + 0.6f * s, cx + 4.3f * s, baseBot, blackP)
        val inset = 1.25f * s
        canvas.drawCircle(cx - 4.6f * s, cloudY + 0.8f * s, (rL - inset).coerceAtLeast(1f), whiteP)
        canvas.drawCircle(cx - 0.6f * s, cloudY - 2.0f * s, (rM - inset).coerceAtLeast(1f), whiteP)
        canvas.drawCircle(cx + 4.3f * s, cloudY + 0.7f * s, (rR - inset).coerceAtLeast(1f), whiteP)
        canvas.drawRect(cx - 4.6f * s, cloudY + 0.4f * s, cx + 4.3f * s, baseBot - inset, whiteP)
        if (isRain || isStorm) {
            val dropP = Paint(if (isStorm) redP else blackP).apply { style = Paint.Style.STROKE; strokeWidth = 1.2f * s; strokeCap = Paint.Cap.ROUND }
            canvas.drawLine(cx - 3.8f * s, baseBot + 1.4f * s, cx - 5.0f * s, baseBot + 4.8f * s, dropP)
            canvas.drawLine(cx + 0.2f * s, baseBot + 1.4f * s, cx - 1.0f * s, baseBot + 4.8f * s, dropP)
            canvas.drawLine(cx + 4.2f * s, baseBot + 1.4f * s, cx + 3.0f * s, baseBot + 4.8f * s, dropP)
        }
        val _unused = strokeP
    }

    private fun drawBatteryRight(canvas: Canvas, percent: Int, rightX: Float, topY: Float, blackP: Paint, redP: Paint, textSize: Float = 10.5f) {
        val pctText = "$percent%"
        val tp = Paint(blackP).apply { this.textSize = textSize; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.RIGHT }
        val tw = tp.measureText(pctText)
        canvas.drawText(pctText, rightX, topY + textSize - 1.5f, tp)
        val bw = 15f
        val bh = 8f
        val bx = rightX - tw - bw - 5f
        val by = topY + (textSize - bh) / 2f - 0.5f
        val stroke = Paint(blackP).apply { style = Paint.Style.STROKE; strokeWidth = 1.15f }
        canvas.drawRect(bx, by, bx + bw, by + bh, stroke)
        canvas.drawRect(bx + bw, by + 2f, bx + bw + 2f, by + bh - 2f, blackP)
        val fillW = ((bw - 3f) * (percent.coerceIn(0, 100) / 100f)).coerceAtLeast(1f)
        canvas.drawRect(bx + 1.5f, by + 1.5f, bx + 1.5f + fillW, by + bh - 1.5f, if (percent <= 20) redP else blackP)
    }

    private fun drawPinIcon(canvas: Canvas, cx: Float, cy: Float, r: Float, redP: Paint, whiteP: Paint) {
        val sp = Paint(redP).apply { style = Paint.Style.STROKE; strokeWidth = 1.15f; strokeJoin = Paint.Join.ROUND }
        val pinPath = Path().apply {
            addCircle(cx, cy - r * 0.35f, r, Path.Direction.CW)
            moveTo(cx - r * 0.72f, cy + r * 0.05f)
            lineTo(cx, cy + r * 1.35f)
            lineTo(cx + r * 0.72f, cy + r * 0.05f)
        }
        canvas.drawCircle(cx, cy - r * 0.35f, r, whiteP)
        canvas.drawPath(pinPath, sp)
        canvas.drawCircle(cx, cy - r * 0.35f, (r * 0.34f).coerceAtLeast(1f), redP)
    }

    private fun drawBatteryNumOnly(canvas: Canvas, x: Float, y: Float, percent: Int, blackP: Paint, redP: Paint, whiteP: Paint, bw: Float = 20f, bh: Float = 13f) {
        val pct = percent.coerceIn(0, 100)
        val fgP = if (pct <= 20) redP else blackP
        val strokeP = Paint(fgP).apply { style = Paint.Style.STROKE; strokeWidth = 1.2f }
        canvas.drawRect(x, y, x + bw - 1f, y + bh - 1f, whiteP)
        canvas.drawRect(x, y, x + bw - 1f, y + bh - 1f, strokeP)
        canvas.drawRect(x + bw, y + 4f, x + bw + 2f, y + bh - 4f, fgP)
        val txt = "$pct"
        val tp = Paint(fgP).apply {
            textSize = if (pct >= 100) 8.2f else 9.8f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isFakeBoldText = true
        }
        val fm = tp.fontMetrics
        val ty = y + bh / 2f - (fm.ascent + fm.descent) / 2f
        canvas.drawText(txt, x + bw / 2f, ty, tp)
    }

    private fun drawUniform2pxLine(canvas: Canvas, x0: Int, y0: Int, x1: Int, y1: Int, paint: Paint) {
        var cx = x0
        var cy = y0
        val dx = abs(x1 - x0)
        val dy = abs(y1 - y0)
        val sx = if (x0 < x1) 1 else -1
        val sy = if (y0 < y1) 1 else -1
        var err = dx - dy
        while (true) {
            canvas.drawRect(cx.toFloat(), cy.toFloat(), (cx + 1).toFloat(), (cy + 2).toFloat(), paint)
            if (cx == x1 && cy == y1) break
            val e2 = 2 * err
            if (e2 > -dy) {
                err -= dy
                cx += sx
            }
            if (e2 < dx) {
                err += dx
                cy += sy
            }
        }
    }

    private fun drawV12ClockHeader(
        canvas: Canvas,
        timeText: String,
        autoWeekday: String,
        dateText: String,
        autoLunar: String,
        batteryPercent: Int,
        locShort: String,
        blackP: Paint,
        whiteP: Paint,
        redP: Paint
    ) {
        // Big balanced clock centered inside x=2..94 (symmetric breathing room on both sides)
        val parts = timeText.split(":")
        val hh = parts.getOrElse(0) { timeText }
        val mm = parts.getOrElse(1) { "" }
        val numP = Paint(blackP).apply {
            textSize = 27.5f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            isFakeBoldText = true
        }
        val hhW = numP.measureText(hh)
        val mmW = numP.measureText(mm)
        val colW = 3f
        val colGap = 3f
        val totalClockW = hhW + colGap + colW + colGap + mmW
        val startX = 2f + (92f - totalClockW) / 2f
        val fmC = numP.fontMetrics
        val clockBaseY = 20.5f - (fmC.ascent + fmC.descent) / 2f
        canvas.drawText(hh, startX, clockBaseY, numP)
        val colX = startX + hhW + colGap
        canvas.drawRect(colX, 11f, colX + colW, 15f, redP)
        canvas.drawRect(colX, 23f, colX + colW, 27f, redP)
        canvas.drawText(mm, colX + colW + colGap, clockBaseY, numP)

        // Vertical divider
        canvas.drawRect(95f, 3f, 96.2f, 38f, blackP)

        // Hollow battery top-right (number only, NO %, NO bottom bar, red when <= 20)
        val batX = 226f
        drawBatteryNumOnly(canvas, batX, 3f, batteryPercent, blackP, redP, whiteP, 20f, 13f)

        // Row 1: Solar + red Lunar auto-fitted to fill x=100..223 (123px)
        val sText = "$autoWeekday $dateText · "
        val lText = "ÂL $autoLunar"
        val row1MaxW = (batX - 3f) - 100f
        var dateSz = 13.5f
        val dateP = Paint(blackP).apply { typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); isFakeBoldText = true }
        val lunP = Paint(redP).apply { typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); isFakeBoldText = true }
        while (dateSz > 9.0f) {
            dateP.textSize = dateSz
            lunP.textSize = dateSz
            if (dateP.measureText(sText) + lunP.measureText(lText) <= row1MaxW) break
            dateSz -= 0.5f
        }
        dateP.textSize = dateSz
        lunP.textSize = dateSz
        val fmD = dateP.fontMetrics
        val row1BaseY = 10.5f - (fmD.ascent + fmD.descent) / 2f
        canvas.drawText(sText, 100f, row1BaseY, dateP)
        canvas.drawText(lText, 100f + dateP.measureText(sText), row1BaseY, lunP)

        // Row 2: NO pin icon! Full 148px width (x=100..248), flush left with Row 1
        if (locShort.isNotEmpty()) {
            val locP = Paint(blackP).apply { typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); isFakeBoldText = true }
            fitTextSize(locShort, locP, 148f, 14.5f, 9.0f)
            val fmL = locP.fontMetrics
            val row2BaseY = 29.5f - (fmL.ascent + fmL.descent) / 2f
            canvas.drawText(trimToWidth(locShort, locP, 148f), 100f, row2BaseY, locP)
        }

        // Bottom rule under header
        canvas.drawRect(2f, 41f, (WIDTH - 2).toFloat(), 42.2f, blackP)
    }

    private fun drawSymmetricClock(canvas: Canvas, timeText: String, cx: Float, baselineY: Float, size: Float, blackP: Paint, redP: Paint) {
        val parts = timeText.split(":")
        val hh = parts.getOrElse(0) { timeText }
        val mm = parts.getOrElse(1) { "" }
        val numP = Paint(blackP).apply { textSize = size; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
        val colP = Paint(redP).apply { textSize = size * 0.92f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER }
        val gap = if (size >= 36f) 6f else 3f
        numP.textAlign = Paint.Align.RIGHT
        canvas.drawText(hh, cx - gap, baselineY, numP)
        canvas.drawText(":", cx, baselineY - size * 0.07f, colP)
        numP.textAlign = Paint.Align.LEFT
        canvas.drawText(mm, cx + gap, baselineY, numP)
    }

    fun renderSmartClock(
        timeText: String,
        dateText: String,
        batteryPercent: Int,
        weatherTempText: String,
        weatherLabel: String,
        style: Int = 1,
        weekdayLabel: String = "",
        lunarText: String = "",
        locationName: String = "",
        weather: io.github.trisanghy.einknav.model.WeatherSnapshot? = null
    ): Bitmap {
        val bmp = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.WHITE)

        val redColor = Color.rgb(210, 30, 30)
        val blackP = Paint().apply { color = Color.BLACK; this.style = Paint.Style.FILL; isAntiAlias = false }
        val whiteP = Paint().apply { color = Color.WHITE; this.style = Paint.Style.FILL; isAntiAlias = false }
        val redP = Paint().apply { color = redColor; this.style = Paint.Style.FILL; isAntiAlias = false }
        val padX = 6f
        val rightX = WIDTH - padX

        val cal = java.util.Calendar.getInstance()
        val autoWeekday = if (weekdayLabel.isNotEmpty()) weekdayLabel else when (cal.get(java.util.Calendar.DAY_OF_WEEK)) {
            java.util.Calendar.MONDAY -> "T2"
            java.util.Calendar.TUESDAY -> "T3"
            java.util.Calendar.WEDNESDAY -> "T4"
            java.util.Calendar.THURSDAY -> "T5"
            java.util.Calendar.FRIDAY -> "T6"
            java.util.Calendar.SATURDAY -> "T7"
            else -> "CN"
        }
        val isWeekend = autoWeekday == "T7" || autoWeekday == "CN"
        val autoLunar = if (lunarText.isNotEmpty()) lunarText else toVietnameseLunarDayMonth(
            cal.get(java.util.Calendar.DAY_OF_MONTH),
            cal.get(java.util.Calendar.MONTH) + 1,
            cal.get(java.util.Calendar.YEAR)
        )
        val locShort = locationName.trim().take(48)
        val tempDisplay = weatherTempText.ifEmpty { if (weather != null && weather.label.isNotEmpty()) "${weather.tempC.roundToInt()}°C" else "Chờ GPS" }
        val labelDisplay = weatherLabel.ifEmpty { weather?.label?.ifEmpty { "E-Ink Nav" } ?: "E-Ink Nav" }

        when (style.coerceIn(0, 3)) {
            0 -> {
                // Màn 1 · Cơ bản (B&W chuẩn màn gốc)
                val borderP = Paint(blackP).apply { this.style = Paint.Style.STROKE; strokeWidth = 2f }
                canvas.drawRect(3f, 3f, (WIDTH - 3).toFloat(), (HEIGHT - 3).toFloat(), borderP)
                val topP = Paint(blackP).apply { textSize = 11.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                canvas.drawText("$autoWeekday $dateText · ÂL:$autoLunar", 9f, 19f, topP)
                topP.textAlign = Paint.Align.RIGHT
                canvas.drawText("$batteryPercent%", (WIDTH - 9).toFloat(), 19f, topP)
                val clockP = Paint(blackP).apply { textSize = 46f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER }
                canvas.drawText(timeText, WIDTH / 2f, 75f, clockP)
                canvas.drawRect(9f, 91f, (WIDTH - 9).toFloat(), 93f, blackP)
                val botP = Paint(blackP).apply { textSize = 14f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                canvas.drawText(tempDisplay, 11f, 114f, botP)
                botP.textAlign = Paint.Align.RIGHT
                canvas.drawText(labelDisplay, (WIDTH - 11).toFloat(), 114f, botP)
            }
            1 -> {
                // Màn 2 · Đồng hồ lớn + Vị trí (icon viền rỗng lớn, nhãn ẩm/gió rõ ràng)
                val wdP = Paint(if (isWeekend) redP else blackP).apply { textSize = 12f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                canvas.drawText(autoWeekday, padX, 16f, wdP)
                val wdW = wdP.measureText(autoWeekday)
                val dtP = Paint(blackP).apply { textSize = 12f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                canvas.drawText(dateText, padX + wdW + 4f, 16f, dtP)
                val dtW = dtP.measureText(dateText)
                val alP = Paint(blackP).apply { textSize = 10.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                canvas.drawText("ÂL:$autoLunar", padX + wdW + dtW + 9f, 16f, alP)
                drawBatteryRight(canvas, batteryPercent, rightX, 5f, blackP, redP, 10.5f)
                canvas.drawRect(padX, 22f, rightX, 23f, blackP)
                drawSymmetricClock(canvas, timeText, WIDTH / 2f, 65f, 47f, blackP, redP)
                if (locShort.isNotEmpty()) {
                    val locP = Paint(blackP).apply { textSize = 11.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                    val lw = locP.measureText(locShort)
                    val totalW = 13f + lw
                    val sx = WIDTH / 2f - totalW / 2f
                    drawPinIcon(canvas, sx + 4f, 79f, 3.6f, blackP, whiteP)
                    canvas.drawText(locShort, sx + 13f, 84f, locP)
                }
                canvas.drawRect(padX, 91f, rightX, 92.2f, blackP)
                drawWeatherIconMini(canvas, weather?.weatherCode ?: 3, padX + 15f, 109f, 1.25f, blackP, whiteP, redP)
                val tP = Paint(redP).apply { textSize = 19f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                canvas.drawText(tempDisplay, padX + 34f, 115f, tP)
                val cP = Paint(blackP).apply { textSize = 11f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                val tw = tP.measureText(tempDisplay)
                canvas.drawText(labelDisplay.take(10), padX + 41f + tw, 114f, cP)
                canvas.drawRect(171f, 95f, 172f, 124f, blackP)
                val metaP = Paint(blackP).apply { textSize = 11f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.LEFT }
                if (weather != null) {
                    drawDropOutline(canvas, 181f, 96f, blackP, whiteP)
                    canvas.drawText("${weather.humidityPercent}%", 190f, 105f, metaP)
                    drawWindOutline(canvas, 176f, 111f, blackP)
                    canvas.drawText("${weather.windKmh}km/h", 191f, 120f, metaP)
                }
            }
            2 -> {
                // Màn 3 · Thời tiết theo giờ (Header v12: giờ 28px thoáng đều, bỏ ghim, pin chỉ số, đường đều 2px)
                drawV12ClockHeader(canvas, timeText, autoWeekday, dateText, autoLunar, batteryPercent, locShort, blackP, whiteP, redP)
                val hourly = weather?.hourly?.take(6).orEmpty()
                if (hourly.isNotEmpty()) {
                    val n = hourly.size
                    val cellW = (rightX - padX) / n
                    val tMin = hourly.minOf { it.tempC }.toFloat()
                    val tMax = hourly.maxOf { it.tempC }.toFloat()
                    val tSpan = (tMax - tMin).coerceAtLeast(1f)
                    val ptsX = FloatArray(n)
                    val ptsY = FloatArray(n)
                    for (i in 0 until n) {
                        val h = hourly[i]
                        val cx = padX + cellW * i + cellW / 2f
                        drawWeatherIconMini(canvas, h.weatherCode, cx, 55f, 1.05f, blackP, whiteP, redP)
                        ptsX[i] = cx
                        ptsY[i] = 94f - ((h.tempC - tMin) / tSpan) * 9f
                    }
                    for (i in 0 until n - 1) {
                        val bothPeak = hourly[i].tempC.toFloat() == tMax && hourly[i + 1].tempC.toFloat() == tMax
                        drawUniform2pxLine(
                            canvas,
                            ptsX[i].roundToInt(),
                            ptsY[i].roundToInt(),
                            ptsX[i + 1].roundToInt(),
                            ptsY[i + 1].roundToInt(),
                            if (bothPeak) redP else blackP
                        )
                    }
                    val hTempP = Paint().apply { textSize = 13.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    val hLblP = Paint(blackP).apply { textSize = 10.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    val rProbP = Paint().apply { textSize = 10.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    for (i in 0 until n) {
                        val h = hourly[i]
                        val isPeak = h.tempC.toFloat() == tMax
                        canvas.drawCircle(ptsX[i], ptsY[i], 2.8f, whiteP)
                        val ringP = Paint(if (isPeak) redP else blackP).apply { this.style = Paint.Style.STROKE; strokeWidth = 1.4f }
                        canvas.drawCircle(ptsX[i], ptsY[i], 2.8f, ringP)
                        hTempP.color = if (isPeak) redColor else Color.BLACK
                        canvas.drawText("${h.tempC}°", ptsX[i], 76f, hTempP)
                        val bx = 26f + i * 37.5f
                        canvas.drawText(h.hourLabel, bx, 111f, hLblP)
                        rProbP.color = if (h.precipProb >= 50) redColor else Color.BLACK
                        canvas.drawText("${h.precipProb}%", bx, 123f, rProbP)
                    }
                    canvas.drawRect(padX, 99f, rightX, 100f, blackP)
                    drawDropOutline(canvas, 10f, 114f, blackP, whiteP)
                } else {
                    val emptyP = Paint(blackP).apply { textSize = 12f; textAlign = Paint.Align.CENTER; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                    canvas.drawText("Đang tải dự báo theo giờ...", WIDTH / 2f, 86f, emptyP)
                }
            }
            else -> {
                // Màn 4 · Thời tiết 7 ngày (Header v12: giờ 28px thoáng đều, bỏ ghim, pin chỉ số)
                drawV12ClockHeader(canvas, timeText, autoWeekday, dateText, autoLunar, batteryPercent, locShort, blackP, whiteP, redP)
                val daily = weather?.daily?.take(7).orEmpty()
                if (daily.isNotEmpty()) {
                    val n = daily.size
                    val cellW = (rightX - padX) / n
                    val maxAll = daily.maxOf { it.highC }
                    val dDayP = Paint().apply { textSize = 11f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    val dDateP = Paint().apply { textSize = 11.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    val hiP = Paint().apply { textSize = 14f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    val loP = Paint(blackP).apply { textSize = 11.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); textAlign = Paint.Align.CENTER; isFakeBoldText = true }
                    for (i in 0 until n) {
                        val d = daily[i]
                        val cx = padX + cellW * i + cellW / 2f
                        dDayP.color = if (d.isWeekend) redColor else Color.BLACK
                        dDateP.color = if (d.isWeekend) redColor else Color.BLACK
                        canvas.drawText(d.dayLabel, cx, 53f, dDayP)
                        val dayOnly = d.dateLabel.substringBefore("/")
                        canvas.drawText(dayOnly, cx, 65f, dDateP)
                        drawWeatherIconMini(canvas, d.weatherCode, cx, 81f, 1.0f, blackP, whiteP, redP)
                        hiP.color = if (d.highC == maxAll) redColor else Color.BLACK
                        canvas.drawText("${d.highC}°", cx, 106f, hiP)
                        canvas.drawText("${d.lowC}°", cx, 121f, loP)
                        if (i < n - 1) {
                            val sepX = padX + cellW * (i + 1)
                            var dy = 45f
                            while (dy < 123f) {
                                canvas.drawRect(sepX, dy, sepX + 1f, dy + 2f, blackP)
                                dy += 5f
                            }
                        }
                    }
                } else {
                    val emptyP = Paint(blackP).apply { textSize = 12f; textAlign = Paint.Align.CENTER; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD) }
                    canvas.drawText("Đang tải dự báo 7 ngày...", WIDTH / 2f, 86f, emptyP)
                }
            }
        }

        val pixels = IntArray(WIDTH * HEIGHT)
        bmp.getPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
        for (i in pixels.indices) {
            val c = pixels[i]
            val r = (c shr 16) and 0xFF
            val g = (c shr 8) and 0xFF
            val b = c and 0xFF
            val isRed = style != 0 && r > 130 && g < 90 && b < 90
            pixels[i] = when {
                isRed -> redColor
                (r * 299 + g * 587 + b * 114) < 195000 -> Color.BLACK
                else -> Color.WHITE
            }
        }
        bmp.setPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
        return bmp
    }

}
