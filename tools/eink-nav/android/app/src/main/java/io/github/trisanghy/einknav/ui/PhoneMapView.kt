package io.github.trisanghy.einknav.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import io.github.trisanghy.einknav.model.LatLng
import io.github.trisanghy.einknav.model.NavFrameState
import io.github.trisanghy.einknav.model.NavRoute
import io.github.trisanghy.einknav.nav.GeoMath
import org.json.JSONArray

/**
 * Full-screen edge-to-edge Google-Maps-style interactive map view for the phone UI (screen ON).
 * Supports dynamic safe insets so floating map controls align cleanly between MainActivity's
 * top floating search pill / E-Ink PiP and the bottom sheet.
 *
 * NOTE: E-Ink 250x128 rendering stays 100% pure CPU inside NavigationForegroundService
 * so turning off the phone screen never crashes or pauses E-Ink updates.
 */
@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
class PhoneMapView(
    context: Context,
    private val onMapLongPressOrTapRoute: (lat: Double, lng: Double) -> Unit,
    private val onRequestMyLocation: () -> Unit = {},
    private val onOpenMapLayers: () -> Unit = {},
    private val onSelectAlternativeRoute: (Int) -> Unit = {},
    private val onToggleVoiceAlerts: () -> Unit = {},
    private val onOpenVoiceSettings: () -> Unit = {}
) : FrameLayout(context) {

    private val webView: WebView
    private val navBanner: LinearLayout
    private val tvBannerDist: TextView
    private val tvBannerInstruction: TextView
    private val tvGpsBadge: TextView
    private val rightControls: LinearLayout
    private val btnMyLocation: ImageView
    private val btnFollowVehicle: ImageView
    private val btnFitRoute: ImageView
    private val btnLayer: ImageView
    private val btnVoiceToggle: ImageView
    private val btnZoomIn: ImageView
    private val btnZoomOut: ImageView
    private val btnPinMode: TextView
    private val centerTargetDot: View
    private val centerPinOverlay: ImageView
    private val pinConfirmBar: LinearLayout
    private val tvPinCoords: TextView

    private var mapReady = false
    private var lastRouteRef: NavRoute? = null
    private var pendingPos: LatLng? = null
    private var pendingBearing: Double = 0.0
    private var pendingAccuracy: Float = 0f
    private var pendingHasFix: Boolean = false
    private var pendingIsNav: Boolean = false
    private var pendingRoute: NavRoute? = null
    private var pinModeActive = false
    private var pinCenterLat = 21.0285
    private var pinCenterLng = 105.8542
    private var currentMapLyrs = "m"

    private var safeTopPx = dp(82)
    private var safeBottomPx = dp(176)
    private var showBuiltInBanner = false
    private var darkModeEnabled = false
    private var voiceAlertsOnCache = true

    fun updateVoiceIcon(enabled: Boolean) {
        voiceAlertsOnCache = enabled
        val bgHex = if (enabled) "#2563EB" else if (darkModeEnabled) "#F01F2227" else "#FAFFFFFF"
        val strokeHex = if (enabled) "#3B82F6" else if (darkModeEnabled) "#353942" else "#E0E3E7"
        val iconColor = if (enabled) Color.WHITE else Color.parseColor(if (darkModeEnabled) "#9AA0A6" else "#5F6368")
        btnVoiceToggle.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor(bgHex))
            setStroke(dp(1), Color.parseColor(strokeHex))
        }
        btnVoiceToggle.setImageDrawable(
            UiIcons.icon(context, if (enabled) "volume_on" else "volume_off", 20, iconColor)
        )
    }

    init {
        setBackgroundColor(Color.parseColor("#EEF2F6"))

        webView = WebView(context).apply {
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.userAgentString = "EinkNav-Android/1.0.25"
            addJavascriptInterface(MapBridge(), "AndroidMap")
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    mapReady = true
                    webView.evaluateJavascript("window.setDarkMode && window.setDarkMode($darkModeEnabled);", null)
                    webView.evaluateJavascript("window.setMapLayer && window.setMapLayer('$currentMapLyrs');", null)
                    pendingRoute?.let { pushRouteToJs(it) }
                    pendingPos?.let { pushVehicleToJs(it, pendingBearing, pendingAccuracy, pendingHasFix, pendingIsNav) }
                }
            }
            setOnTouchListener { v, event ->
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE ->
                        v.parent?.requestDisallowInterceptTouchEvent(true)
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL ->
                        v.parent?.requestDisallowInterceptTouchEvent(false)
                }
                false
            }
            loadDataWithBaseURL(
                "https://einknav.local/",
                MAP_HTML,
                "text/html",
                "UTF-8",
                null
            )
        }
        addView(webView)

        // Optional Google-Maps-style dark-green turn banner (disabled when MainActivity handles HUD)
        navBanner = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#0F5338"))
                cornerRadius = dp(14).toFloat()
            }
            elevation = dp(6).toFloat()
            setPadding(dp(12), dp(8), dp(12), dp(8))
            visibility = View.GONE
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP
                setMargins(dp(12), safeTopPx, dp(12), 0)
            }
        }
        tvBannerDist = TextView(context).apply {
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            setPadding(0, 0, dp(10), 0)
        }
        tvBannerInstruction = TextView(context).apply {
            textSize = 13f
            setTextColor(Color.parseColor("#E6F4EA"))
            maxLines = 2
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        navBanner.addView(tvBannerDist)
        navBanner.addView(tvBannerInstruction)
        addView(navBanner)

        // GPS accuracy pill badge at top-end (so top-start stays completely clear for E-Ink LiveView PiP)
        tvGpsBadge = TextView(context).apply {
            text = "GPS ..."
            textSize = 11f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#3C4043"))
            background = pillBg("#F5FFFFFF", "#DADCE0")
            elevation = dp(4).toFloat()
            visibility = View.GONE
            setPadding(dp(10), dp(5), dp(10), dp(5))
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP or Gravity.END
                setMargins(0, safeTopPx, dp(12), 0)
            }
        }
        addView(tvGpsBadge)

        // Exact ground-contact target dot at dead-center (matches Leaflet map.getCenter())
        centerTargetDot = View(context).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#EA4335"))
                setStroke(dp(2), Color.WHITE)
            }
            elevation = dp(5).toFloat()
            visibility = View.GONE
            layoutParams = LayoutParams(dp(10), dp(10)).apply {
                gravity = Gravity.CENTER
            }
        }
        addView(centerTargetDot)

        // Fixed center crosshair pin for Pin-Drop mode (tip rests directly on centerTargetDot)
        centerPinOverlay = ImageView(context).apply {
            setImageDrawable(UiIcons.icon(context, "pin_filled", 40, Color.parseColor("#EA4335")))
            visibility = View.GONE
            layoutParams = LayoutParams(dp(40), dp(40)).apply {
                gravity = Gravity.CENTER
                bottomMargin = dp(20)
            }
        }
        addView(centerPinOverlay)

        // Right-side floating Google Maps vertical toolbar (Layers, +, −, Fit Route, My Location)
        rightControls = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.END
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.END
                setMargins(0, 0, dp(12), safeBottomPx)
            }
        }

        btnLayer = makeCircleIconButton("layers", desc = "Loại bản đồ") {
            onOpenMapLayers()
        }
        btnVoiceToggle = makeCircleIconButton("volume_on", iconColor = "#1A73E8", desc = "Bật/tắt âm thanh") {
            onToggleVoiceAlerts()
        }.apply {
            setOnLongClickListener {
                it.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                onOpenVoiceSettings()
                true
            }
        }
        btnZoomIn = makeCircleIconButton("plus", desc = "Phóng to") {
            if (mapReady) webView.evaluateJavascript("window.zoomInMap && window.zoomInMap();", null)
        }.apply { visibility = View.GONE }
        btnZoomOut = makeCircleIconButton("minus", desc = "Thu nhỏ") {
            if (mapReady) webView.evaluateJavascript("window.zoomOutMap && window.zoomOutMap();", null)
        }.apply { visibility = View.GONE }
        btnFitRoute = makeCircleIconButton("expand", desc = "Toàn tuyến") {
            if (mapReady) webView.evaluateJavascript("window.fitRouteBounds && window.fitRouteBounds();", null)
        }.apply { visibility = View.GONE }

        btnFollowVehicle = makeCircleIconButton("follow_nav", iconColor = "#1A73E8", sizeDp = 44, iconDp = 20, desc = "Theo dõi xoay theo hướng xe") {
            if (mapReady) webView.evaluateJavascript("window.recenterMap && window.recenterMap();", null)
        }

        btnMyLocation = makeCircleIconButton("my_location", iconColor = "#1A73E8", sizeDp = 44, iconDp = 20, desc = "Vị trí hiện tại (đứng im)") {
            onRequestMyLocation()
            if (mapReady) webView.evaluateJavascript("window.locateNorthUp && window.locateNorthUp();", null)
        }

        rightControls.addView(btnLayer)
        rightControls.addView(btnVoiceToggle)
        rightControls.addView(btnZoomIn)
        rightControls.addView(btnZoomOut)
        rightControls.addView(btnFitRoute)
        rightControls.addView(btnFollowVehicle)
        rightControls.addView(btnMyLocation)
        addView(rightControls)

        // Top-left Pin Mode toggle pill (hidden by default when MainActivity displays the unified chips bar)
        btnPinMode = makePillButton("Ghim điểm", textColor = "#1F1F1F") {
            setPinMode(!pinModeActive)
        }.apply {
            visibility = View.GONE
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP or Gravity.START
                setMargins(dp(12), safeTopPx, 0, 0)
            }
        }
        addView(btnPinMode)

        // Pin-mode confirmation bar above bottom sheet
        pinConfirmBar = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#FAFFFFFF"))
                setStroke(dp(1), Color.parseColor("#DADCE0"))
                cornerRadius = dp(16).toFloat()
            }
            elevation = dp(6).toFloat()
            setPadding(dp(12), dp(8), dp(10), dp(8))
            visibility = View.GONE
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM
                setMargins(dp(12), 0, dp(12), safeBottomPx)
            }
        }
        tvPinCoords = TextView(context).apply {
            text = "Kéo bản đồ đặt ghim..."
            textSize = 12f
            setTextColor(Color.parseColor("#1F1F1F"))
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val btnConfirmPin = TextView(context).apply {
            text = "Dẫn đường"
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1A73E8"))
                cornerRadius = dp(18).toFloat()
            }
            setPadding(dp(12), dp(7), dp(12), dp(7))
            setOnClickListener {
                val lat = pinCenterLat
                val lng = pinCenterLng
                setPinMode(false)
                onMapLongPressOrTapRoute(lat, lng)
            }
        }
        val btnCancelPin = TextView(context).apply {
            text = "Hủy"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#3C4043"))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F1F3F4"))
                cornerRadius = dp(18).toFloat()
            }
            setPadding(dp(10), dp(7), dp(10), dp(7))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.leftMargin = dp(6)
            layoutParams = lp
            setOnClickListener { setPinMode(false) }
        }
        pinConfirmBar.addView(tvPinCoords)
        pinConfirmBar.addView(btnConfirmPin)
        pinConfirmBar.addView(btnCancelPin)
        addView(pinConfirmBar)
    }

    fun setSafeInsets(topPx: Int, bottomPx: Int) {
        safeTopPx = topPx
        safeBottomPx = bottomPx
        (navBanner.layoutParams as LayoutParams).topMargin = topPx
        (tvGpsBadge.layoutParams as LayoutParams).topMargin = topPx
        (rightControls.layoutParams as LayoutParams).bottomMargin = bottomPx
        (btnPinMode.layoutParams as LayoutParams).topMargin = topPx
        (pinConfirmBar.layoutParams as LayoutParams).bottomMargin = bottomPx
        navBanner.requestLayout()
        tvGpsBadge.requestLayout()
        rightControls.requestLayout()
        btnPinMode.requestLayout()
        pinConfirmBar.requestLayout()
    }

    fun setDarkMode(enabled: Boolean) {
        darkModeEnabled = enabled
        val bgHex = if (enabled) "#F01F2227" else "#FAFFFFFF"
        val strokeHex = if (enabled) "#353942" else "#E0E3E7"
        val fgColor = Color.parseColor(if (enabled) "#E8EAED" else "#1F1F1F")
        val greenColor = Color.parseColor(if (enabled) "#81C995" else "#137333")
        tvGpsBadge.background = pillBg(bgHex, strokeHex)
        tvGpsBadge.setTextColor(greenColor)
        btnPinMode.background = pillBg(bgHex, strokeHex)
        btnPinMode.setTextColor(fgColor)
        val blueColor = Color.parseColor(if (enabled) "#8AB4F8" else "#1A73E8")
        listOf(
            btnLayer to "layers",
            btnZoomIn to "plus",
            btnZoomOut to "minus",
            btnFitRoute to "expand",
            btnFollowVehicle to "follow_nav",
            btnMyLocation to "my_location"
        ).forEach { (b, iconName) ->
            b.background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor(bgHex))
                setStroke(dp(1), Color.parseColor(strokeHex))
            }
            val isBlue = iconName == "my_location" || iconName == "follow_nav"
            val c = if (isBlue) blueColor else fgColor
            val sz = if (iconName == "my_location") 22 else 20
            b.setImageDrawable(UiIcons.icon(context, iconName, sz, c))
        }
        pinConfirmBar.background = pillBg(bgHex, strokeHex)
        tvPinCoords.setTextColor(fgColor)
        updateVoiceIcon(voiceAlertsOnCache)
        if (mapReady) {
            webView.evaluateJavascript("window.setDarkMode && window.setDarkMode($enabled);", null)
        }
    }

    fun setShowBuiltInBanner(show: Boolean) {
        showBuiltInBanner = show
        if (!show) navBanner.visibility = View.GONE
    }

    fun togglePinMode(): Boolean {
        setPinMode(!pinModeActive)
        return pinModeActive
    }

    fun isPinModeActive(): Boolean = pinModeActive

    fun setMapLayers(lyrs: String) {
        currentMapLyrs = lyrs.ifBlank { "m" }
        if (mapReady) {
            webView.evaluateJavascript("window.setMapLayer && window.setMapLayer('$currentMapLyrs');", null)
        }
    }

    fun recenterOnVehicle() {
        if (mapReady) webView.evaluateJavascript("window.recenterMap && window.recenterMap();", null)
    }

    fun locateNorthUp() {
        if (mapReady) webView.evaluateJavascript("window.locateNorthUp && window.locateNorthUp();", null)
    }

    fun setPinMode(enabled: Boolean) {
        pinModeActive = enabled
        centerTargetDot.visibility = if (enabled) View.VISIBLE else View.GONE
        centerPinOverlay.visibility = if (enabled) View.VISIBLE else View.GONE
        pinConfirmBar.visibility = if (enabled) View.VISIBLE else View.GONE
        btnPinMode.visibility = View.GONE
        if (mapReady) {
            webView.evaluateJavascript("window.setPinMode && window.setPinMode($enabled);", null)
        }
    }

    fun updateState(
        isNavigating: Boolean,
        route: NavRoute?,
        frame: NavFrameState,
        gpsAccuracyMeters: Float = 0f,
        hasGpsFix: Boolean = false
    ) {
        if (showBuiltInBanner && isNavigating) {
            navBanner.visibility = View.VISIBLE
            val arrow = maneuverArrow(frame.maneuver)
            tvBannerDist.text = "$arrow ${GeoMath.formatDistanceCompact(frame.distanceToTurnMeters)}"
            val road = if (frame.streetName.isNotBlank()) " · ${frame.streetName}" else ""
            tvBannerInstruction.text = "${frame.shortLabel}$road"
            (tvGpsBadge.layoutParams as LayoutParams).topMargin = safeTopPx + dp(56)
        } else {
            navBanner.visibility = View.GONE
            (tvGpsBadge.layoutParams as LayoutParams).topMargin = safeTopPx
        }
        tvGpsBadge.requestLayout()

        if (hasGpsFix && gpsAccuracyMeters > 0f) {
            val acc = gpsAccuracyMeters.toInt()
            tvGpsBadge.text = "GPS ±${acc}m"
            tvGpsBadge.setTextColor(
                when {
                    acc <= 20 -> Color.parseColor("#137333")
                    acc <= 60 -> Color.parseColor("#B06000")
                    else -> Color.parseColor("#C5221F")
                }
            )
        } else {
            tvGpsBadge.text = "GPS ..."
            tvGpsBadge.setTextColor(Color.parseColor("#5F6368"))
        }

        btnFitRoute.visibility = if (route != null && route.polyline.size >= 2) View.VISIBLE else View.GONE
        btnPinMode.visibility = View.GONE

        if (route !== lastRouteRef) {
            lastRouteRef = route
            pendingRoute = route
            if (mapReady) pushRouteToJs(route)
        }

        pendingPos = frame.currentPos
        pendingBearing = frame.bearingDeg
        pendingAccuracy = gpsAccuracyMeters
        pendingHasFix = hasGpsFix
        pendingIsNav = isNavigating
        if (mapReady) {
            pushVehicleToJs(frame.currentPos, frame.bearingDeg, gpsAccuracyMeters, hasGpsFix, isNavigating)
        }
    }

    private fun pushRouteToJs(route: NavRoute?) {
        if (route == null || route.polyline.isEmpty()) {
            webView.evaluateJavascript("window.setRoute && window.setRoute([], '');", null)
            return
        }
        val pts = JSONArray()
        val n = route.polyline.size
        // Keep full detail for the first 500 points (local streets & turns) + up to 4000 points across long 300km+ trips
        val detailEnd = minOf(n, 500)
        for (i in 0 until detailEnd) {
            val p = route.polyline[i]
            pts.put(JSONArray().put(p.lat).put(p.lng))
        }
        if (n > detailEnd) {
            val step = maxOf(1, (n - detailEnd) / 3500)
            var i = detailEnd
            while (i < n - 1) {
                val p = route.polyline[i]
                pts.put(JSONArray().put(p.lat).put(p.lng))
                i += step
            }
            val last = route.polyline.last()
            pts.put(JSONArray().put(last.lat).put(last.lng))
        }
        val safeName = route.destinationName.replace("\\", "\\\\").replace("'", "\\'")
        val mainMins = maxOf(1, (route.durationSeconds + 30) / 60)
        val mainLabel = if (mainMins >= 60) "${mainMins / 60}g${mainMins % 60}p" else "$mainMins phút"
        val altsJson = JSONArray()
        route.alternatives.forEachIndexed { idx, alt ->
            if (alt.polyline.size >= 2) {
                val aPts = JSONArray()
                val an = alt.polyline.size
                val aStep = maxOf(1, an / 1200)
                var ai = 0
                while (ai < an - 1) {
                    val p = alt.polyline[ai]
                    aPts.put(JSONArray().put(p.lat).put(p.lng))
                    ai += aStep
                }
                val aLast = alt.polyline.last()
                aPts.put(JSONArray().put(aLast.lat).put(aLast.lng))
                val mins = maxOf(1, (alt.durationSeconds + 30) / 60)
                val label = if (mins >= 60) "${mins / 60}g${mins % 60}p" else "$mins phút"
                altsJson.put(org.json.JSONObject().put("index", idx).put("label", label).put("pts", aPts))
            }
        }
        webView.evaluateJavascript("window.setRoute && window.setRoute($pts, '$safeName', $altsJson, '$mainLabel');", null)
    }

    private fun pushVehicleToJs(pos: LatLng, bearing: Double, accuracy: Float, hasFix: Boolean, isNav: Boolean) {
        webView.evaluateJavascript(
            "window.setVehicle && window.setVehicle(${pos.lat}, ${pos.lng}, ${bearing}, ${accuracy}, $hasFix, $isNav);",
            null
        )
    }

    private fun maneuverArrow(maneuver: String): String = when (maneuver.uppercase()) {
        "TURN_LEFT", "TURN_SHARP_LEFT" -> "↰"
        "TURN_RIGHT", "TURN_SHARP_RIGHT" -> "↱"
        "TURN_SLIGHT_LEFT", "FORK_LEFT", "RAMP_LEFT" -> "↖"
        "TURN_SLIGHT_RIGHT", "FORK_RIGHT", "RAMP_RIGHT" -> "↗"
        "UTURN_LEFT", "UTURN_RIGHT" -> "↶"
        "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT" -> "⟳"
        "ARRIVE" -> "⚑"
        else -> "↑"
    }

    private fun pillBg(fillHex: String, strokeHex: String): GradientDrawable = GradientDrawable().apply {
        setColor(Color.parseColor(fillHex))
        setStroke(dp(1), Color.parseColor(strokeHex))
        cornerRadius = dp(22).toFloat()
    }

    private fun makeCircleIconButton(
        iconName: String,
        iconColor: String = "#1F1F1F",
        sizeDp: Int = 44,
        iconDp: Int = 20,
        desc: String = "",
        onClick: () -> Unit
    ): ImageView = ImageView(context).apply {
        setImageDrawable(UiIcons.icon(context, iconName, iconDp, Color.parseColor(iconColor)))
        scaleType = ImageView.ScaleType.CENTER
        contentDescription = desc
        background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor("#FAFFFFFF"))
            setStroke(dp(1), Color.parseColor("#E0E3E7"))
        }
        elevation = dp(5).toFloat()
        setOnTouchListener { v, ev ->
            when (ev.actionMasked) {
                android.view.MotionEvent.ACTION_DOWN -> v.animate().scaleX(0.90f).scaleY(0.90f).alpha(0.84f).setDuration(80).start()
                android.view.MotionEvent.ACTION_UP, android.view.MotionEvent.ACTION_CANCEL -> v.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(140).start()
            }
            false
        }
        val size = dp(sizeDp)
        val lp = LinearLayout.LayoutParams(size, size)
        lp.bottomMargin = dp(8)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makePillButton(label: String, textColor: String = "#1F1F1F", onClick: () -> Unit): TextView = TextView(context).apply {
        text = label
        textSize = 12f
        setTypeface(null, Typeface.BOLD)
        setTextColor(Color.parseColor(textColor))
        background = pillBg("#FAFFFFFF", "#E0E3E7")
        elevation = dp(5).toFloat()
        setPadding(dp(12), dp(8), dp(12), dp(8))
        val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        lp.bottomMargin = dp(6)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private inner class MapBridge {
        @JavascriptInterface
        fun onPickDestination(lat: Double, lng: Double) {
            post { onMapLongPressOrTapRoute(lat, lng) }
        }

        @JavascriptInterface
        fun onSelectAltRoute(index: Int) {
            post { onSelectAlternativeRoute(index) }
        }

        @JavascriptInterface
        fun onCenterMoved(lat: Double, lng: Double) {
            post {
                pinCenterLat = lat
                pinCenterLng = lng
                tvPinCoords.text = "Ghim: %.5f, %.5f".format(lat, lng)
            }
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    companion object {
        private val MAP_HTML = """
            <!doctype html>
            <html>
            <head>
              <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
              <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
              <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
              <style>
                html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: #f1f3f4; font-family: -apple-system, Roboto, sans-serif; }
                body.dark { background: #181a1f; }
                #map-wrap { position: fixed; inset: 0; overflow: hidden; }
                #map { position: absolute; left: 50%; top: 50%; width: 165vmax; height: 165vmax; margin: 0; padding: 0; background: #f1f3f4; transform: translate(-50%, -50%) rotate(0deg); transform-origin: 50% 50%; transition: transform 0.35s ease-out; }
                body.dark #map { background: #181a1f; }
                body.dark.road-layer .leaflet-tile-pane,
                body.dark.terrain-layer .leaflet-tile-pane { filter: invert(0.92) hue-rotate(180deg) saturate(0.28) brightness(0.86) contrast(1.06); }
                body.dark.road-layer.traffic-on .leaflet-tile-pane,
                body.dark.terrain-layer.traffic-on .leaflet-tile-pane { filter: invert(0.92) hue-rotate(180deg) saturate(0.72) brightness(0.90) contrast(1.08); }
                .leaflet-control-attribution { display: none !important; }
                .veh-wrap { width: 34px; height: 34px; display:flex; align-items:center; justify-content:center; }
                .veh-arrow { width: 28px; height: 28px; transition: transform 0.25s linear; filter: drop-shadow(0 2px 4px rgba(0,0,0,0.35)); }
                .tap-btn { background:#1A73E8; color:#fff; border:none; border-radius:18px; padding:7px 12px; font-weight:600; font-size:12px; cursor:pointer; width:100%; margin-top:6px; }
                .tap-coord { font-size:11px; color:#5F6368; margin-bottom:2px; }
                .alt-badge-wrap { background:transparent; border:none; }
                .alt-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:rgba(255,255,255,0.97); color:#1F1F1F; border:1.5px solid #9AA0A6; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.28); cursor:pointer; transform:translate(-50%,-50%); }
                body.dark .alt-badge { background:rgba(31,34,39,0.96); color:#F1F3F4; border-color:#5F6368; }
                .main-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:#1A73E8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.32); transform:translate(-50%,-50%); pointer-events:none; }
              </style>
            </head>
            <body>
              <div id="map-wrap"><div id="map"></div></div>
              <script>
                const mapEl = document.getElementById('map');
                const map = L.map('map', { zoomControl: false, attributionControl: false }).setView([21.0285, 105.8542], 15);
                let mapRotDeg = 0;
                let lastBearing = 0;
                let lastIsNav = false;
                function shortestAngle(fromDeg, toDeg) {
                  let d = ((toDeg - fromDeg + 540) % 360) - 180;
                  return fromDeg + d;
                }
                function setMapRotation(deg) {
                  mapRotDeg = shortestAngle(mapRotDeg, deg);
                  mapEl.style.transform = 'translate(-50%,-50%) rotate(' + mapRotDeg.toFixed(1) + 'deg)';
                }
                let tileLayer = null;
                let currentLyrs = 'm';
                let currentDark = false;
                let routeOutline = null;
                let routeLine = null;
                let altPolylines = [];
                function isTrafficOn() {
                  return (currentLyrs || '').split(',').indexOf('traffic') >= 0;
                }
                function applyRouteTrafficStyle() {
                  const t = isTrafficOn();
                  if (routeOutline && routeLine) {
                    routeOutline.setStyle(t
                      ? { color: '#1A73E8', weight: 10, opacity: 0.90 }
                      : { color: '#0B57D0', weight: 8, opacity: 0.90 });
                    routeLine.setStyle(t
                      ? { color: '#4285F4', weight: 5, opacity: 0.22 }
                      : { color: '#4285F4', weight: 5, opacity: 1.0 });
                  }
                  altPolylines.forEach(pair => {
                    pair.out.setStyle(t
                      ? { color: '#5F6368', weight: 8, opacity: 0.60 }
                      : { color: '#5F6368', weight: 7, opacity: 0.45 });
                    pair.inn.setStyle(t
                      ? { color: '#9AA0A6', weight: 4, opacity: 0.16 }
                      : { color: '#9AA0A6', weight: 4.5, opacity: 0.80 });
                  });
                }
                function applyTiles() {
                  if (tileLayer) map.removeLayer(tileLayer);
                  const isRoad = currentLyrs.startsWith('m');
                  const isTerrain = currentLyrs.startsWith('p');
                  document.body.classList.toggle('road-layer', isRoad && currentDark);
                  document.body.classList.toggle('terrain-layer', isTerrain && currentDark);
                  document.body.classList.toggle('traffic-on', isTrafficOn());
                  tileLayer = L.tileLayer('https://' + 'mt{s}' + '.google.com/' + 'vt?lyrs=' + currentLyrs + '&hl=vi&x={x}&y={y}&z={z}', {
                    maxZoom: 20,
                    subdomains: ['0','1','2','3']
                  }).addTo(map);
                  applyRouteTrafficStyle();
                }
                window.setMapLayer = function(lyrs) {
                  currentLyrs = lyrs || 'm';
                  applyTiles();
                };
                window.setDarkMode = function(isDark) {
                  currentDark = !!isDark;
                  document.body.classList.toggle('dark', currentDark);
                  applyTiles();
                };
                applyTiles();

                let followVehicle = true;
                let rotateWithBearing = false;
                let pinMode = false;
                let hasAutoCentered = false;
                let lastPos = [21.0285, 105.8542];
                let altLayers = [];
                let destMarker = null;
                let droppedPin = null;

                const accuracyCircle = L.circle(lastPos, {
                  radius: 0,
                  color: '#1A73E8',
                  weight: 1,
                  opacity: 0.45,
                  fillColor: '#4285F4',
                  fillOpacity: 0.14
                }).addTo(map);

                const vehIcon = L.divIcon({
                  className: 'veh-wrap',
                  iconSize: [34, 34],
                  iconAnchor: [17, 17],
                  html: '<svg id="vehSvg" class="veh-arrow" viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" fill="#ffffff" stroke="#1A73E8" stroke-width="2.5"/><path d="M16 5 L23 23 L16 19 L9 23 Z" fill="#1A73E8"/></svg>'
                });
                const vehicleMarker = L.marker(lastPos, { icon: vehIcon, zIndexOffset: 1000 }).addTo(map);

                map.on('dragstart', () => {
                  followVehicle = false;
                  setMapRotation(0);
                });

                function notifyCenter() {
                  if (!pinMode) return;
                  const c = map.getCenter();
                  if (window.AndroidMap && window.AndroidMap.onCenterMoved) {
                    window.AndroidMap.onCenterMoved(c.lat, c.lng);
                  }
                }
                map.on('move', notifyCenter);
                map.on('moveend', notifyCenter);

                function openPinPopup(marker, lat, lng) {
                  const html = '<div class="tap-coord">' + lat.toFixed(5) + ', ' + lng.toFixed(5) + ' (kéo ghim để chỉnh)</div>' +
                    '<button class="tap-btn" onclick="window.pickPoint(' + lat + ',' + lng + ')">Dẫn đường tới điểm này</button>';
                  marker.bindPopup(html).openPopup();
                }

                map.on('click', (e) => {
                  if (pinMode || lastIsNav) return;
                  const lat = e.latlng.lat;
                  const lng = e.latlng.lng;
                  if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
                  droppedPin = L.marker([lat, lng], { draggable: true }).addTo(map);
                  openPinPopup(droppedPin, lat, lng);
                  droppedPin.on('dragend', (ev) => {
                    const p = ev.target.getLatLng();
                    openPinPopup(droppedPin, p.lat, p.lng);
                  });
                });

                window.pickPoint = function(lat, lng) {
                  map.closePopup();
                  if (window.AndroidMap && window.AndroidMap.onPickDestination) {
                    window.AndroidMap.onPickDestination(lat, lng);
                  }
                };

                window.setPinMode = function(enabled) {
                  pinMode = !!enabled;
                  if (pinMode) {
                    followVehicle = false;
                    setMapRotation(0);
                    map.closePopup();
                    if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
                    notifyCenter();
                  }
                };

                window.setVehicle = function(lat, lng, bearing, accuracy, hasFix, isNav) {
                  lastPos = [lat, lng];
                  lastBearing = bearing || 0;
                  lastIsNav = !!isNav;
                  if (lastIsNav && droppedPin) {
                    map.closePopup();
                    map.removeLayer(droppedPin);
                    droppedPin = null;
                  }
                  vehicleMarker.setLatLng(lastPos);
                  accuracyCircle.setLatLng(lastPos);
                  accuracyCircle.setRadius(hasFix && accuracy > 0 ? Math.min(accuracy, 300) : 0);
                  const svg = document.getElementById('vehSvg');
                  if (followVehicle && rotateWithBearing && lastIsNav && !pinMode) {
                    setMapRotation(-lastBearing);
                  } else {
                    setMapRotation(0);
                  }
                  if (svg) svg.style.transform = 'rotate(' + lastBearing.toFixed(1) + 'deg)';
                  if (hasFix && !hasAutoCentered) {
                    hasAutoCentered = true;
                    map.setView(lastPos, 17, { animate: true });
                  } else if (followVehicle && !pinMode) {
                    map.panTo(lastPos, { animate: true, duration: 0.35 });
                  }
                };

                window.setRoute = function(pts, destName, alts, mainLabel) {
                  if (routeOutline) { map.removeLayer(routeOutline); routeOutline = null; }
                  if (routeLine) { map.removeLayer(routeLine); routeLine = null; }
                  if (destMarker) { map.removeLayer(destMarker); destMarker = null; }
                  if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
                  altLayers.forEach(l => map.removeLayer(l));
                  altLayers = [];
                  altPolylines = [];
                  if (!pts || pts.length < 2) return;
                  const allGroups = [];
                  if (Array.isArray(alts)) {
                    alts.forEach((alt, aIdx) => {
                      if (!alt || !alt.pts || alt.pts.length < 2) return;
                      const altOut = L.polyline(alt.pts, { color: '#5F6368', weight: 7, opacity: 0.48, lineCap: 'round', lineJoin: 'round', interactive: false }).addTo(map);
                      const altIn = L.polyline(alt.pts, { color: '#9AA0A6', weight: 4.5, opacity: 0.85, lineCap: 'round', lineJoin: 'round', interactive: false }).addTo(map);
                      const altHit = L.polyline(alt.pts, { color: '#000000', weight: 30, opacity: 0.001, lineCap: 'round', lineJoin: 'round', interactive: true }).addTo(map);
                      altPolylines.push({ out: altOut, inn: altIn });
                      const onPickAlt = () => {
                        if (window.AndroidMap && window.AndroidMap.onSelectAltRoute) {
                          window.AndroidMap.onSelectAltRoute(alt.index);
                        }
                      };
                      altHit.on('click', onPickAlt);
                      const frac = Math.min(0.75, 0.35 + (aIdx % 3) * 0.18);
                      const mid = alt.pts[Math.floor(alt.pts.length * frac)];
                      const badge = L.marker(mid, {
                        zIndexOffset: 650,
                        icon: L.divIcon({
                          className: 'alt-badge-wrap',
                          html: '<div class="alt-badge">' + (alt.label || '') + '</div>',
                          iconSize: null,
                          iconAnchor: [0, 0]
                        })
                      }).addTo(map);
                      badge.on('click', onPickAlt);
                      altLayers.push(altOut, altIn, altHit, badge);
                      allGroups.push(altIn);
                    });
                  }
                  routeOutline = L.polyline(pts, { color: '#0B57D0', weight: 8, opacity: 0.9, lineCap: 'round', lineJoin: 'round' }).addTo(map);
                  routeLine = L.polyline(pts, { color: '#4285F4', weight: 5, opacity: 1.0, lineCap: 'round', lineJoin: 'round' }).addTo(map);
                  applyRouteTrafficStyle();
                  if (mainLabel) {
                    const mainMid = pts[Math.floor(pts.length * 0.55)];
                    const mainBadge = L.marker(mainMid, {
                      interactive: false,
                      zIndexOffset: 700,
                      icon: L.divIcon({
                        className: 'alt-badge-wrap',
                        html: '<div class="main-badge">' + mainLabel + '</div>',
                        iconSize: null,
                        iconAnchor: [0, 0]
                      })
                    }).addTo(map);
                    altLayers.push(mainBadge);
                  }
                  allGroups.push(routeLine);
                  const endPt = pts[pts.length - 1];
                  destMarker = L.circleMarker(endPt, { radius: 8, color: '#ffffff', weight: 2.5, fillColor: '#EA4335', fillOpacity: 1 }).addTo(map);
                  if (destName) destMarker.bindTooltip(destName, { direction: 'top' });
                  followVehicle = false;
                  map.fitBounds(L.featureGroup(allGroups).getBounds(), { padding: [56, 120] });
                };

                window.fitRouteBounds = function() {
                  if (routeLine) {
                    followVehicle = false;
                    rotateWithBearing = false;
                    setMapRotation(0);
                    map.invalidateSize({ animate: false });
                    map.fitBounds(routeLine.getBounds(), {
                      paddingTopLeft: [36, 140],
                      paddingBottomRight: [56, 180],
                      animate: false
                    });
                  }
                };

                window.recenterMap = function() {
                  followVehicle = true;
                  rotateWithBearing = true;
                  if (lastIsNav && !pinMode) {
                    setMapRotation(-lastBearing);
                  }
                  map.setView(lastPos, Math.max(map.getZoom(), 17), { animate: true });
                };

                window.locateNorthUp = function() {
                  followVehicle = true;
                  rotateWithBearing = false;
                  setMapRotation(0);
                  map.setView(lastPos, Math.max(map.getZoom(), 17), { animate: true });
                };

                window.zoomInMap = function() { map.zoomIn(); };
                window.zoomOutMap = function() { map.zoomOut(); };
              </script>
            </body>
            </html>
        """.trimIndent()
    }
}
