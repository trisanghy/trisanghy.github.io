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
            val w = 22f
            val h = 18f
            val left = leftCx - w / 2f
            val top = if (lim != null) 35f else 10f
            canvas.drawRoundRect(left - 1.5f, top - 1.5f, left + w + 1.5f, top + h + 1.5f, 3f, 3f, whiteFill)
            canvas.drawRoundRect(left, top, left + w, top + h, 2.5f, 2.5f, blackBorder)
            val roof = Path().apply {
                moveTo(left + 2.2f, top + 10.5f)
                lineTo(left + 5.6f, top + 6.8f)
                lineTo(left + 9.0f, top + 10.5f)
                close()
            }
            canvas.drawPath(roof, blackFill)
            canvas.drawRect(left + 3.2f, top + 10.5f, left + 8.0f, top + 15.8f, blackFill)
            canvas.drawRect(left + 9.0f, top + 4.5f, left + 14.2f, top + 15.8f, blackFill)
            canvas.drawRect(left + 10.6f, top + 6.5f, left + 12.6f, top + 8.3f, whiteFill)
            canvas.drawRect(left + 10.6f, top + 10.0f, left + 12.6f, top + 11.8f, whiteFill)
            canvas.drawRect(left + 15.0f, top + 8.0f, left + 19.4f, top + 15.8f, blackFill)
            canvas.drawRect(left + 16.4f, top + 10.0f, left + 18.0f, top + 11.6f, whiteFill)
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

    fun renderSmartClock(
        timeText: String,
        dateText: String,
        batteryPercent: Int,
        weatherTempText: String,
        weatherLabel: String
    ): Bitmap {
        val bmp = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.WHITE)

        val borderP = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 2f
            isAntiAlias = false
        }
        canvas.drawRect(3f, 3f, (WIDTH - 3).toFloat(), (HEIGHT - 3).toFloat(), borderP)

        val topP = Paint().apply {
            color = Color.BLACK
            textSize = 12f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            isAntiAlias = false
        }
        canvas.drawText(dateText, 10f, 20f, topP)
        topP.textAlign = Paint.Align.RIGHT
        canvas.drawText("$batteryPercent%", (WIDTH - 10).toFloat(), 20f, topP)

        val clockP = Paint().apply {
            color = Color.BLACK
            textSize = 46f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            isAntiAlias = false
        }
        canvas.drawText(timeText, WIDTH / 2f, 76f, clockP)

        val lineP = Paint().apply { color = Color.BLACK; strokeWidth = 2f; isAntiAlias = false }
        canvas.drawLine(10f, 90f, (WIDTH - 10).toFloat(), 90f, lineP)

        val botLeftP = Paint().apply {
            color = Color.BLACK
            textSize = 15f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            isAntiAlias = false
        }
        canvas.drawText(if (weatherTempText.isEmpty()) "Chế độ chờ" else weatherTempText, 12f, 114f, botLeftP)

        val botRightP = Paint().apply {
            color = Color.BLACK
            textSize = 12.5f
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.RIGHT
            isAntiAlias = false
        }
        canvas.drawText(if (weatherLabel.isEmpty()) "E-Ink Nav" else weatherLabel, (WIDTH - 12).toFloat(), 114f, botRightP)

        val pixels = IntArray(WIDTH * HEIGHT)
        bmp.getPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
        for (i in pixels.indices) {
            val c = pixels[i]
            val r = (c shr 16) and 0xFF
            val g = (c shr 8) and 0xFF
            val b = c and 0xFF
            val lum = r * 299 + g * 587 + b * 114
            pixels[i] = if (lum < 160000) Color.BLACK else Color.WHITE
        }
        bmp.setPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
        return bmp
    }

}
