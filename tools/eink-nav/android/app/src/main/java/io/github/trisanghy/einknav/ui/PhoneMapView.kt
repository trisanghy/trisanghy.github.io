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
    private var currentMapEngine = "google"
    private var showRoadSignsEnabled = true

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
                    webView.evaluateJavascript("window.setMapEngine && window.setMapEngine('$currentMapEngine');", null)
                    webView.evaluateJavascript("window.setShowRoadSigns && window.setShowRoadSigns($showRoadSignsEnabled);", null)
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

    fun setMapEngine(engine: String) {
        currentMapEngine = if (engine == "vector") "vector" else "google"
        if (mapReady) {
            webView.evaluateJavascript("window.setMapEngine && window.setMapEngine('$currentMapEngine');", null)
        }
    }

    fun setShowRoadSigns(enabled: Boolean) {
        showRoadSignsEnabled = enabled
        if (mapReady) {
            webView.evaluateJavascript("window.setShowRoadSigns && window.setShowRoadSigns($enabled);", null)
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
              <link rel="stylesheet" href="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css" />
              <script src="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js"></script>
              <style>
                html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: #f1f3f4; font-family: -apple-system, Roboto, sans-serif; }
                body.dark { background: #181a1f; }
                #map { position: fixed; inset: 0; width: 100%; height: 100%; }
                .maplibregl-ctrl-attrib, .maplibregl-ctrl-logo { display: none !important; }
                .veh-wrap { width: 34px; height: 34px; display:flex; align-items:center; justify-content:center; pointer-events:none; }
                .veh-arrow { width: 28px; height: 28px; filter: drop-shadow(0 2px 4px rgba(0,0,0,0.35)); }
                .tap-btn { background:#1A73E8; color:#fff; border:none; border-radius:20px; padding:9px 14px; font-weight:600; font-size:13px; cursor:pointer; width:100%; margin-top:8px; box-shadow:0 2px 6px rgba(26,115,232,0.35); }
                .tap-coord { font-size:12px; color:#5F6368; margin-bottom:2px; padding-right:22px; line-height:1.35; }
                .maplibregl-popup-content { border-radius:16px !important; padding:12px 14px !important; box-shadow:0 8px 24px rgba(0,0,0,0.24) !important; border:1px solid rgba(0,0,0,0.08); }
                .maplibregl-popup-close-button { font-size:16px; color:#5F6368; width:24px; height:24px; line-height:22px; top:8px; right:8px; border-radius:50%; padding:0; }
                body.dark .maplibregl-popup-content { background:#1f2227 !important; color:#f1f3f4; border-color:rgba(255,255,255,0.12); box-shadow:0 8px 24px rgba(0,0,0,0.45) !important; }
                body.dark .maplibregl-popup-close-button { color:#bdc1c6; }
                .maplibregl-popup-tip { display: none !important; }
                body.dark .tap-coord { color:#bdc1c6; }
                .alt-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:rgba(255,255,255,0.97); color:#1F1F1F; border:1.5px solid #9AA0A6; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.28); cursor:pointer; }
                body.dark .alt-badge { background:rgba(31,34,39,0.96); color:#F1F3F4; border-color:#5F6368; }
                .main-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:#1A73E8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.32); pointer-events:none; }
                .sign-spd { width:24px; height:24px; border-radius:50%; background:#FFFFFF; border:2.5px solid #D93025; color:#111111; font-size:10px; font-weight:800; display:flex; align-items:center; justify-content:center; box-shadow:0 2px 6px rgba(0,0,0,0.32); pointer-events:none; }
                .sign-cam { background:#D93025; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:8px; padding:2px 5px; font-size:9px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.35); pointer-events:none; }
                .sign-etc { background:#1A73E8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:5px; padding:1px 4px; font-size:9px; font-weight:800; letter-spacing:0.3px; box-shadow:0 2px 5px rgba(0,0,0,0.32); pointer-events:none; }
                .sign-fuel { background:#F59E0B; color:#111111; border:1.5px solid #FFFFFF; border-radius:6px; padding:1px 4px; font-size:9px; font-weight:800; box-shadow:0 2px 5px rgba(0,0,0,0.3); pointer-events:none; }
                .sign-kdc { background:#1D4ED8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:4px; padding:1px 4px; font-size:8px; font-weight:800; box-shadow:0 2px 5px rgba(0,0,0,0.3); pointer-events:none; }
              </style>
            </head>
            <body>
              <div id="map"></div>
              <script>
                const STYLE_LIGHT = 'https://tiles.openfreemap.org/styles/liberty';
                const STYLE_DARK = 'https://tiles.openfreemap.org/styles/dark';
                let currentDark = false;
                let currentLyrs = 'm';
                let currentEngine = 'google';
                let lastBearing = 0;
                let lastIsNav = false;
                let followVehicle = true;
                let rotateWithBearing = false;
                let pinMode = false;
                let hasAutoCentered = false;
                let lastPos = [21.0285, 105.8542]; // [lat, lng]
                let droppedPin = null;
                let activePopup = null;
                let badgeMarkers = [];
                let destMarker = null;
                let pendingRoute = null;
                let pendingFitAfterStyle = false;
                let styleReady = false;

                if (typeof maplibregl.addProtocol === 'function') {
                  try {
                    maplibregl.addProtocol('gmapdark', async (params) => {
                      const realUrl = params.url.replace('gmapdark://', 'https://');
                      const resp = await fetch(realUrl);
                      const blob = await resp.blob();
                      const bmp = await createImageBitmap(blob);
                      const cv = document.createElement('canvas');
                      cv.width = bmp.width;
                      cv.height = bmp.height;
                      const ctx = cv.getContext('2d');
                      ctx.filter = 'invert(100%) hue-rotate(180deg) brightness(92%) contrast(92%)';
                      ctx.drawImage(bmp, 0, 0);
                      if (typeof bmp.close === 'function') bmp.close();
                      const outBlob = await new Promise(res => cv.toBlob(res, 'image/png'));
                      return { data: await outBlob.arrayBuffer() };
                    });
                  } catch (_e) {}
                }

                function makeGoogleStyle(lyrs, isDark) {
                  const safeLyrs = encodeURIComponent(lyrs || 'm');
                  const useDarkProto = isDark && String(lyrs || 'm').charAt(0) === 'm';
                  const tileUrl = (useDarkProto ? 'gmapdark://' : 'https://') + 'mt1.google.com/vt/lyrs=' + safeLyrs + '&x={x}&y={y}&z={z}&hl=vi';
                  return {
                    version: 8,
                    sources: {
                      gmap: {
                        type: 'raster',
                        tiles: [tileUrl],
                        tileSize: 256,
                        maxzoom: 20
                      }
                    },
                    layers: [{ id: 'gmap-layer', type: 'raster', source: 'gmap' }]
                  };
                }

                function getTargetStyleSpec() {
                  const lyrs = currentLyrs || 'm';
                  if (currentEngine === 'vector' && lyrs === 'm') {
                    return {
                      key: 'vector:' + (currentDark ? 'dark' : 'light'),
                      spec: currentDark ? STYLE_DARK : STYLE_LIGHT
                    };
                  }
                  return {
                    key: 'google:' + lyrs + ':' + (currentDark ? '1' : '0'),
                    spec: makeGoogleStyle(lyrs, currentDark)
                  };
                }

                const initStyle = getTargetStyleSpec();
                const map = new maplibregl.Map({
                  container: 'map',
                  style: initStyle.spec,
                  center: [lastPos[1], lastPos[0]],
                  zoom: 15,
                  attributionControl: false
                });
                map._currentStyleKey = initStyle.key;

                const vehEl = document.createElement('div');
                vehEl.className = 'veh-wrap';
                vehEl.innerHTML = '<svg id="vehSvg" class="veh-arrow" viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" fill="#ffffff" stroke="#1A73E8" stroke-width="2.5"/><path d="M16 5 L23 23 L16 19 L9 23 Z" fill="#1A73E8"/></svg>';
                const vehicleMarker = new maplibregl.Marker({ element: vehEl, anchor: 'center' })
                  .setLngLat([lastPos[1], lastPos[0]])
                  .addTo(map);

                function updateArrowRotation() {
                  const svg = document.getElementById('vehSvg');
                  if (svg) svg.style.transform = 'rotate(' + (lastBearing - map.getBearing()).toFixed(1) + 'deg)';
                }
                map.on('rotate', updateArrowRotation);

                function makeCircleGeoJson(lat, lng, radiusM) {
                  if (!radiusM || radiusM <= 0) return { type: 'FeatureCollection', features: [] };
                  const pts = [];
                  const steps = 40;
                  const km = radiusM / 1000.0;
                  const dy = km / 110.574;
                  const dx = km / (111.320 * Math.max(0.01, Math.cos(lat * Math.PI / 180)));
                  for (let i = 0; i <= steps; i++) {
                    const a = (i / steps) * Math.PI * 2;
                    pts.push([lng + dx * Math.cos(a), lat + dy * Math.sin(a)]);
                  }
                  return { type: 'FeatureCollection', features: [{ type: 'Feature', geometry: { type: 'Polygon', coordinates: [pts] } }] };
                }

                function ensureCustomLayers() {
                  if (!map.getSource('acc-src')) {
                    map.addSource('acc-src', { type: 'geojson', data: makeCircleGeoJson(lastPos[0], lastPos[1], 0) });
                    map.addLayer({ id: 'acc-fill', type: 'fill', source: 'acc-src', paint: { 'fill-color': '#4285F4', 'fill-opacity': 0.14 } });
                    map.addLayer({ id: 'acc-stroke', type: 'line', source: 'acc-src', paint: { 'line-color': '#1A73E8', 'line-width': 1, 'line-opacity': 0.45 } });
                  }
                  if (!map.getSource('alt-src')) {
                    map.addSource('alt-src', { type: 'geojson', data: { type: 'FeatureCollection', features: [] } });
                    map.addLayer({ id: 'alt-hit', type: 'line', source: 'alt-src', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#5F6368', 'line-width': 34, 'line-opacity': 0.01 } });
                    map.addLayer({ id: 'alt-out', type: 'line', source: 'alt-src', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#5F6368', 'line-width': 7, 'line-opacity': 0.45 } });
                    map.addLayer({ id: 'alt-in', type: 'line', source: 'alt-src', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#9AA0A6', 'line-width': 4.5, 'line-opacity': 0.85 } });
                  }
                  if (!map.getSource('route-src')) {
                    map.addSource('route-src', { type: 'geojson', data: { type: 'FeatureCollection', features: [] } });
                    map.addLayer({ id: 'route-out', type: 'line', source: 'route-src', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#0B57D0', 'line-width': 8, 'line-opacity': 0.92 } });
                    map.addLayer({ id: 'route-in', type: 'line', source: 'route-src', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#4285F4', 'line-width': 5, 'line-opacity': 1.0 } });
                  }
                }

                function clearBadges() {
                  badgeMarkers.forEach(m => m.remove());
                  badgeMarkers = [];
                }

                function getSafeFitPadding() {
                  const h = (map.getContainer() && map.getContainer().clientHeight) || window.innerHeight || 720;
                  const w = (map.getContainer() && map.getContainer().clientWidth) || window.innerWidth || 360;
                  const top = Math.min(Math.max(150, Math.round(h * 0.20)), Math.round(h * 0.30));
                  const bottom = Math.min(Math.max(220, Math.round(h * 0.30)), Math.round(h * 0.38));
                  const left = Math.max(44, Math.round(w * 0.12));
                  const right = Math.max(72, Math.round(w * 0.19));
                  return { top, bottom, left, right };
                }

                function fitAllRouteBounds(routeObj) {
                  const r = routeObj || pendingRoute;
                  if (!r || !r.pts || r.pts.length < 2) return;
                  followVehicle = false;
                  rotateWithBearing = false;
                  hasAutoCentered = true;
                  if (typeof map.stop === 'function') map.stop();
                  if (typeof map.resize === 'function') map.resize();
                  const bounds = new maplibregl.LngLatBounds([r.pts[0][1], r.pts[0][0]], [r.pts[0][1], r.pts[0][0]]);
                  r.pts.forEach(p => { if (p && p.length >= 2) bounds.extend([p[1], p[0]]); });
                  if (Array.isArray(r.alts)) {
                    r.alts.forEach(alt => {
                      if (alt && Array.isArray(alt.pts)) {
                        alt.pts.forEach(p => { if (p && p.length >= 2) bounds.extend([p[1], p[0]]); });
                      }
                    });
                  }
                  const pad = getSafeFitPadding();
                  const cam = typeof map.cameraForBounds === 'function'
                    ? map.cameraForBounds(bounds, { padding: pad, maxZoom: 16.5, bearing: 0 })
                    : null;
                  if (cam && cam.center) {
                    const targetZoom = Math.min(16.5, Math.max(3, (cam.zoom || 15) - 0.35));
                    map.jumpTo({ center: cam.center, zoom: targetZoom, bearing: 0, pitch: 0 });
                  } else {
                    map.fitBounds(bounds, { padding: pad, maxZoom: 16.5, bearing: 0, duration: 0, animate: false });
                  }
                  updateArrowRotation();
                }

                function drawPendingRoute(fit) {
                  if (!styleReady || !pendingRoute) return;
                  ensureCustomLayers();
                  clearBadges();
                  if (destMarker) { destMarker.remove(); destMarker = null; }
                  const { pts, destName, alts, mainLabel } = pendingRoute;
                  if (!pts || pts.length < 2) {
                    map.getSource('route-src').setData({ type: 'FeatureCollection', features: [] });
                    map.getSource('alt-src').setData({ type: 'FeatureCollection', features: [] });
                    return;
                  }
                  const mainCoords = pts.map(p => [p[1], p[0]]);
                  const altFeatures = [];
                  const bounds = new maplibregl.LngLatBounds(mainCoords[0], mainCoords[0]);
                  mainCoords.forEach(c => bounds.extend(c));
                  if (Array.isArray(alts)) {
                    alts.forEach((alt, aIdx) => {
                      if (!alt || !alt.pts || alt.pts.length < 2) return;
                      const aCoords = alt.pts.map(p => [p[1], p[0]]);
                      aCoords.forEach(c => bounds.extend(c));
                      altFeatures.push({ type: 'Feature', properties: { index: alt.index }, geometry: { type: 'LineString', coordinates: aCoords } });
                      const frac = Math.min(0.75, 0.35 + (aIdx % 3) * 0.18);
                      const mid = aCoords[Math.floor(aCoords.length * frac)];
                      const el = document.createElement('div');
                      el.className = 'alt-badge';
                      el.textContent = alt.label || '';
                      el.onclick = (ev) => {
                        if (ev && ev.stopPropagation) ev.stopPropagation();
                        if (window.AndroidMap && window.AndroidMap.onSelectAltRoute) {
                          window.AndroidMap.onSelectAltRoute(alt.index);
                        }
                      };
                      badgeMarkers.push(new maplibregl.Marker({ element: el, anchor: 'center' }).setLngLat(mid).addTo(map));
                    });
                  }
                  map.getSource('alt-src').setData({ type: 'FeatureCollection', features: altFeatures });
                  map.getSource('route-src').setData({ type: 'FeatureCollection', features: [{ type: 'Feature', geometry: { type: 'LineString', coordinates: mainCoords } }] });
                  if (mainLabel) {
                    const mainMid = mainCoords[Math.floor(mainCoords.length * 0.55)];
                    const el = document.createElement('div');
                    el.className = 'main-badge';
                    el.textContent = mainLabel;
                    badgeMarkers.push(new maplibregl.Marker({ element: el, anchor: 'center' }).setLngLat(mainMid).addTo(map));
                  }
                  const endC = mainCoords[mainCoords.length - 1];
                  const dEl = document.createElement('div');
                  dEl.style.cssText = 'width:16px;height:16px;border-radius:50%;background:#EA4335;border:2.5px solid #fff;box-shadow:0 2px 5px rgba(0,0,0,0.35);';
                  if (destName) dEl.title = destName;
                  destMarker = new maplibregl.Marker({ element: dEl, anchor: 'center' }).setLngLat(endC).addTo(map);
                  if (fit) {
                    fitAllRouteBounds(pendingRoute);
                  }
                }

                function ensureStyleHydrated() {
                  try {
                    if (!map.getSource('route-src') || !map.getSource('alt-src')) {
                      ensureCustomLayers();
                    }
                    styleReady = true;
                    if (pendingRoute) {
                      const shouldFit = pendingFitAfterStyle;
                      pendingFitAfterStyle = false;
                      drawPendingRoute(shouldFit);
                    }
                    updateArrowRotation();
                  } catch (_e) {}
                }

                map.on('style.load', ensureStyleHydrated);
                map.on('styledata', () => {
                  if (!map.getSource('route-src')) ensureStyleHydrated();
                });

                function applyBaseStyle() {
                  const target = getTargetStyleSpec();
                  if (map._currentStyleKey !== target.key) {
                    styleReady = false;
                    map._currentStyleKey = target.key;
                    map.setStyle(target.spec, { diff: false });
                    setTimeout(ensureStyleHydrated, 120);
                    setTimeout(ensureStyleHydrated, 420);
                  }
                }

                window.setMapLayer = function(lyrs) {
                  currentLyrs = lyrs || 'm';
                  applyBaseStyle();
                };
                window.setMapEngine = function(engine) {
                  const next = engine === 'vector' ? 'vector' : 'google';
                  currentEngine = next;
                  if (next === 'vector') {
                    // Always show OpenFreeMap vector when user explicitly taps OpenMap
                    currentLyrs = 'm';
                  }
                  applyBaseStyle();
                };
                window.setDarkMode = function(isDark) {
                  currentDark = !!isDark;
                  document.body.classList.toggle('dark', currentDark);
                  applyBaseStyle();
                };

                let showRoadSigns = true;
                let signMarkers = [];
                let signMemCache = {};
                let signFetchTimer = null;
                let signLastCell = '';
                const SIGN_TTL_MS = 7 * 24 * 60 * 60 * 1000;
                const SIGN_CELL_DEG = 0.025;

                function clearSignMarkers() {
                  for (let i = 0; i < signMarkers.length; i++) {
                    try { signMarkers[i].remove(); } catch (_e) {}
                  }
                  signMarkers = [];
                }

                function renderSignsList(items) {
                  clearSignMarkers();
                  if (!showRoadSigns || map.getZoom() < 12.2 || !items || !items.length) return;
                  const seenSpd = {};
                  let count = 0;
                  for (let i = 0; i < items.length && count < 70; i++) {
                    const it = items[i];
                    if (it.t === 'spd') {
                      const rk = Math.round(it.la * 400) + '_' + Math.round(it.lo * 400);
                      if (seenSpd[rk]) continue;
                      seenSpd[rk] = true;
                    }
                    const el = document.createElement('div');
                    if (it.t === 'cam') { el.className = 'sign-cam'; el.textContent = 'CAM'; }
                    else if (it.t === 'etc') { el.className = 'sign-etc'; el.textContent = 'ETC'; }
                    else if (it.t === 'fuel') { el.className = 'sign-fuel'; el.textContent = '⛽'; }
                    else if (it.t === 'kdc') { el.className = 'sign-kdc'; el.textContent = it.v || 'KDC'; }
                    else { el.className = 'sign-spd'; el.textContent = String(it.v); }
                    signMarkers.push(new maplibregl.Marker({ element: el, anchor: 'center' }).setLngLat([it.lo, it.la]).addTo(map));
                    count++;
                  }
                }

                function parseOverpassSigns(elements) {
                  const out = [];
                  for (let i = 0; i < elements.length; i++) {
                    const el = elements[i];
                    const tags = el.tags || {};
                    const la = el.lat != null ? el.lat : (el.center ? el.center.lat : null);
                    const lo = el.lon != null ? el.lon : (el.center ? el.center.lon : null);
                    if (la == null || lo == null) continue;
                    if (tags.highway === 'speed_camera' || tags.enforcement) {
                      out.push({ t: 'cam', la: la, lo: lo, v: '' });
                    } else if (tags.barrier === 'toll_booth') {
                      out.push({ t: 'etc', la: la, lo: lo, v: 'ETC' });
                    } else if (tags.amenity === 'fuel') {
                      out.push({ t: 'fuel', la: la, lo: lo, v: '' });
                    } else if (tags.traffic_sign && /R\.?420|CITY_LIMIT/i.test(tags.traffic_sign)) {
                      out.push({ t: 'kdc', la: la, lo: lo, v: /421/.test(tags.traffic_sign) ? 'H.KDC' : 'KDC' });
                    } else if (tags.maxspeed) {
                      const m = String(tags.maxspeed).match(/(\d{2,3})/);
                      if (m) {
                        const v = parseInt(m[1], 10);
                        if (v >= 20 && v <= 120) out.push({ t: 'spd', la: la, lo: lo, v: v });
                      }
                    }
                  }
                  return out;
                }

                function fetchSignsForCell(lat, lng) {
                  if (!showRoadSigns || map.getZoom() < 12.2) { clearSignMarkers(); return; }
                  const clat = Math.floor(lat / SIGN_CELL_DEG);
                  const clng = Math.floor(lng / SIGN_CELL_DEG);
                  const key = clat + '_' + clng;
                  if (signLastCell === key && signMarkers.length > 0) return;
                  signLastCell = key;
                  const now = Date.now();
                  if (signMemCache[key] && (now - signMemCache[key].ts) < SIGN_TTL_MS) {
                    renderSignsList(signMemCache[key].items);
                    return;
                  }
                  try {
                    const raw = localStorage.getItem('eink_signs_v1_' + key);
                    if (raw) {
                      const parsed = JSON.parse(raw);
                      if (parsed && parsed.items && (now - parsed.ts) < SIGN_TTL_MS) {
                        signMemCache[key] = parsed;
                        renderSignsList(parsed.items);
                        return;
                      }
                    }
                  } catch (_e) {}
                  const s = clat * SIGN_CELL_DEG - 0.006;
                  const n = (clat + 1) * SIGN_CELL_DEG + 0.006;
                  const w = clng * SIGN_CELL_DEG - 0.006;
                  const e = (clng + 1) * SIGN_CELL_DEG + 0.006;
                  const bbox = s.toFixed(5) + ',' + w.toFixed(5) + ',' + n.toFixed(5) + ',' + e.toFixed(5);
                  const q = '[out:json][timeout:6];(node["highway"="speed_camera"](' + bbox + ');node["enforcement"~"^(maxspeed|traffic_signals|red_light)$"](' + bbox + ');node["barrier"="toll_booth"](' + bbox + ');node["amenity"="fuel"](' + bbox + ');node["traffic_sign"~"R\\\\.?42[01]|CITY_LIMIT"](' + bbox + ');way["highway"]["maxspeed"](' + bbox + '););out tags center 90;';
                  const body = 'data=' + encodeURIComponent(q);
                  const eps = [
                    'https://overpass-api.de/api/interpreter',
                    'https://overpass.kumi.systems/api/interpreter',
                    'https://maps.mail.ru/osm/tools/overpass/api/interpreter'
                  ];
                  let settled = false;
                  eps.forEach(function(ep) {
                    fetch(ep, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: body })
                      .then(function(r) { return r.ok ? r.json() : null; })
                      .then(function(j) {
                        if (settled || !j || !j.elements) return;
                        settled = true;
                        const items = parseOverpassSigns(j.elements);
                        const rec = { ts: Date.now(), items: items };
                        signMemCache[key] = rec;
                        try { localStorage.setItem('eink_signs_v1_' + key, JSON.stringify(rec)); } catch (_e) {}
                        if (signLastCell === key) renderSignsList(items);
                      })
                      .catch(function() {});
                  });
                }

                function scheduleSignsRefresh() {
                  if (signFetchTimer) clearTimeout(signFetchTimer);
                  if (!showRoadSigns || map.getZoom() < 12.2) { clearSignMarkers(); return; }
                  signFetchTimer = setTimeout(function() {
                    const c = map.getCenter();
                    fetchSignsForCell(c.lat, c.lng);
                  }, 650);
                }

                window.setShowRoadSigns = function(enabled) {
                  showRoadSigns = !!enabled;
                  if (!showRoadSigns) {
                    clearSignMarkers();
                  } else {
                    signLastCell = '';
                    scheduleSignsRefresh();
                  }
                };
                map.on('moveend', scheduleSignsRefresh);
                map.on('zoomend', scheduleSignsRefresh);

                map.on('dragstart', () => {
                  followVehicle = false;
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

                function clearDroppedPin() {
                  if (activePopup) { activePopup.remove(); activePopup = null; }
                  if (droppedPin) { droppedPin.remove(); droppedPin = null; }
                }

                function openPinPopup(lng, lat) {
                  if (activePopup) { activePopup.remove(); activePopup = null; }
                  const html = '<div class="tap-coord">' + lat.toFixed(5) + ', ' + lng.toFixed(5) + ' (kéo ghim để chỉnh)</div>' +
                    '<button class="tap-btn" onclick="window.pickPoint(' + lat + ',' + lng + ')">Dẫn đường tới điểm này</button>';
                  activePopup = new maplibregl.Popup({ offset: 28, closeOnClick: false })
                    .setLngLat([lng, lat])
                    .setHTML(html)
                    .addTo(map);
                }

                map.on('click', (e) => {
                  if (pinMode || lastIsNav) return;
                  if (map.getLayer('alt-hit')) {
                    const hits = map.queryRenderedFeatures([[e.point.x - 16, e.point.y - 16], [e.point.x + 16, e.point.y + 16]], { layers: ['alt-hit'] });
                    if (hits && hits.length > 0) {
                      const idx = hits[0].properties ? hits[0].properties.index : null;
                      if (idx !== null && idx !== undefined && window.AndroidMap && window.AndroidMap.onSelectAltRoute) {
                        clearDroppedPin();
                        window.AndroidMap.onSelectAltRoute(idx);
                        return;
                      }
                    }
                  }
                  const lng = e.lngLat.lng, lat = e.lngLat.lat;
                  clearDroppedPin();
                  droppedPin = new maplibregl.Marker({ draggable: true, color: '#EA4335' })
                    .setLngLat([lng, lat])
                    .addTo(map);
                  openPinPopup(lng, lat);
                  droppedPin.on('dragend', () => {
                    const p = droppedPin.getLngLat();
                    openPinPopup(p.lng, p.lat);
                  });
                });

                window.pickPoint = function(lat, lng) {
                  clearDroppedPin();
                  if (window.AndroidMap && window.AndroidMap.onPickDestination) {
                    window.AndroidMap.onPickDestination(lat, lng);
                  }
                };

                window.setPinMode = function(enabled) {
                  pinMode = !!enabled;
                  if (pinMode) {
                    followVehicle = false;
                    rotateWithBearing = false;
                    clearDroppedPin();
                    notifyCenter();
                  }
                };

                window.setVehicle = function(lat, lng, bearing, accuracy, hasFix, isNav) {
                  lastPos = [lat, lng];
                  lastBearing = bearing || 0;
                  lastIsNav = !!isNav;
                  if (lastIsNav && droppedPin) clearDroppedPin();
                  vehicleMarker.setLngLat([lng, lat]);
                  if (styleReady && map.getSource('acc-src')) {
                    map.getSource('acc-src').setData(makeCircleGeoJson(lat, lng, hasFix && accuracy > 0 ? Math.min(accuracy, 300) : 0));
                  }
                  if (hasFix && !hasAutoCentered) {
                    hasAutoCentered = true;
                    map.easeTo({ center: [lng, lat], zoom: 17, bearing: 0, duration: 350 });
                  } else if (followVehicle && !pinMode) {
                    map.easeTo({
                      center: [lng, lat],
                      bearing: (rotateWithBearing && lastIsNav) ? lastBearing : 0,
                      duration: 350
                    });
                  }
                  updateArrowRotation();
                };

                window.setRoute = function(pts, destName, alts, mainLabel) {
                  clearDroppedPin();
                  pendingRoute = { pts, destName, alts, mainLabel };
                  if (styleReady) {
                    pendingFitAfterStyle = false;
                    drawPendingRoute(true);
                  } else {
                    pendingFitAfterStyle = true;
                  }
                };

                window.fitRouteBounds = function() {
                  fitAllRouteBounds(pendingRoute);
                };

                window.recenterMap = function() {
                  followVehicle = true;
                  rotateWithBearing = true;
                  map.easeTo({
                    center: [lastPos[1], lastPos[0]],
                    zoom: Math.max(map.getZoom(), 17),
                    bearing: (lastIsNav && !pinMode) ? lastBearing : 0,
                    duration: 350
                  });
                  updateArrowRotation();
                };

                window.locateNorthUp = function() {
                  followVehicle = true;
                  rotateWithBearing = false;
                  map.easeTo({
                    center: [lastPos[1], lastPos[0]],
                    zoom: Math.max(map.getZoom(), 17),
                    bearing: 0,
                    duration: 350
                  });
                  updateArrowRotation();
                };

                window.zoomInMap = function() { map.zoomIn(); };
                window.zoomOutMap = function() { map.zoomOut(); };
              </script>
            </body>
            </html>
        """.trimIndent()
    }
}
