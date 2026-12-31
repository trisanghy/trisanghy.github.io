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
import android.widget.LinearLayout
import android.widget.TextView
import io.github.trisanghy.einknav.model.LatLng
import io.github.trisanghy.einknav.model.NavFrameState
import io.github.trisanghy.einknav.model.NavRoute
import io.github.trisanghy.einknav.nav.GeoMath
import org.json.JSONArray

/**
 * Interactive Google-Maps-style map view for the phone UI only (screen ON).
 * Full features: My Location + GPS accuracy ring, center-pin destination picker,
 * tap-to-drop draggable pin, map layer switcher (Street/Satellite/Terrain),
 * +/- zoom controls, fit-route button, and floating turn-by-turn HUD banner.
 *
 * NOTE: E-Ink 250x128 rendering stays 100% pure CPU inside NavigationForegroundService
 * so turning off the phone screen never crashes or pauses E-Ink updates.
 */
@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
class PhoneMapView(
    context: Context,
    private val onMapLongPressOrTapRoute: (lat: Double, lng: Double) -> Unit,
    private val onRequestMyLocation: () -> Unit = {}
) : FrameLayout(context) {

    private val webView: WebView
    private val navBanner: LinearLayout
    private val tvBannerDist: TextView
    private val tvBannerInstruction: TextView
    private val tvGpsBadge: TextView
    private val btnMyLocation: TextView
    private val btnFitRoute: TextView
    private val btnLayer: TextView
    private val btnPinMode: TextView
    private val centerPinOverlay: TextView
    private val pinConfirmBar: LinearLayout
    private val tvPinCoords: TextView

    private var mapReady = false
    private var lastRouteRef: NavRoute? = null
    private var pendingPos: LatLng? = null
    private var pendingBearing: Double = 0.0
    private var pendingAccuracy: Float = 0f
    private var pendingHasFix: Boolean = false
    private var pendingRoute: NavRoute? = null
    private var pinModeActive = false
    private var pinCenterLat = 21.0285
    private var pinCenterLng = 105.8542
    private var layerIdx = 0 // 0=Street, 1=Satellite, 2=Terrain

    init {
        background = GradientDrawable().apply {
            setColor(Color.parseColor("#E5E7EB"))
            cornerRadius = dp(12).toFloat()
        }
        clipToOutline = true

        webView = WebView(context).apply {
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.userAgentString = "EinkNav-Android/1.0.19"
            addJavascriptInterface(MapBridge(), "AndroidMap")
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    mapReady = true
                    pendingRoute?.let { pushRouteToJs(it) }
                    pendingPos?.let { pushVehicleToJs(it, pendingBearing, pendingAccuracy, pendingHasFix) }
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

        // Floating Google-Maps-style dark-green turn banner at the top of the map
        navBanner = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#0F5338"))
                cornerRadius = dp(10).toFloat()
            }
            setPadding(dp(12), dp(8), dp(12), dp(8))
            visibility = View.GONE
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP
                setMargins(dp(8), dp(8), dp(8), 0)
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

        // GPS accuracy pill badge at top-left
        tvGpsBadge = TextView(context).apply {
            text = "GPS: Đang bắt..."
            textSize = 11f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#374151"))
            background = pillBg("#F2FFFFFF", "#D1D5DB")
            setPadding(dp(8), dp(4), dp(8), dp(4))
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP or Gravity.START
                setMargins(dp(10), dp(10), 0, 0)
            }
        }
        addView(tvGpsBadge)

        // Fixed center crosshair pin for Pin-Drop mode
        centerPinOverlay = TextView(context).apply {
            text = "📍"
            textSize = 32f
            visibility = View.GONE
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.CENTER
                bottomMargin = dp(24)
            }
        }
        addView(centerPinOverlay)

        // Right-side floating vertical toolbar (+, -, Layer, Fit Route, My Location)
        val rightControls = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.END
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.END
                setMargins(0, 0, dp(10), dp(10))
            }
        }

        val btnZoomIn = makeCircleButton("+") {
            if (mapReady) webView.evaluateJavascript("window.zoomInMap && window.zoomInMap();", null)
        }
        val btnZoomOut = makeCircleButton("−") {
            if (mapReady) webView.evaluateJavascript("window.zoomOutMap && window.zoomOutMap();", null)
        }
        btnLayer = makePillButton("🗺️ Đường") {
            layerIdx = (layerIdx + 1) % 3
            val (label, lyrs) = when (layerIdx) {
                1 -> "🛰️ Vệ tinh" to "y"
                2 -> "⛰️ Địa hình" to "p"
                else -> "🗺️ Đường" to "m"
            }
            btnLayer.text = label
            if (mapReady) webView.evaluateJavascript("window.setMapLayer && window.setMapLayer('$lyrs');", null)
        }
        btnFitRoute = makePillButton("⤢ Toàn tuyến") {
            if (mapReady) webView.evaluateJavascript("window.fitRouteBounds && window.fitRouteBounds();", null)
        }.apply { visibility = View.GONE }

        btnMyLocation = makePillButton("📍 Vị trí", textColor = "#1A73E8") {
            onRequestMyLocation()
            if (mapReady) webView.evaluateJavascript("window.recenterMap && window.recenterMap();", null)
        }

        rightControls.addView(btnZoomIn)
        rightControls.addView(btnZoomOut)
        rightControls.addView(btnLayer)
        rightControls.addView(btnFitRoute)
        rightControls.addView(btnMyLocation)
        addView(rightControls)

        // Bottom-left Pin Mode toggle button
        btnPinMode = makePillButton("📌 Ghim điểm", textColor = "#B91C1C") {
            setPinMode(!pinModeActive)
        }.apply {
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.START
                setMargins(dp(10), 0, 0, dp(10))
            }
        }
        addView(btnPinMode)

        // Pin-mode confirmation bar at bottom
        pinConfirmBar = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#FAFFFFFF"))
                setStroke(dp(1), Color.parseColor("#CBD5E1"))
                cornerRadius = dp(12).toFloat()
            }
            setPadding(dp(10), dp(8), dp(10), dp(8))
            visibility = View.GONE
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM
                setMargins(dp(10), 0, dp(10), dp(10))
            }
        }
        tvPinCoords = TextView(context).apply {
            text = "Kéo bản đồ đặt ghim..."
            textSize = 11.5f
            setTextColor(Color.parseColor("#111827"))
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val btnConfirmPin = TextView(context).apply {
            text = "✓ Dẫn đường"
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1A73E8"))
                cornerRadius = dp(8).toFloat()
            }
            setPadding(dp(10), dp(7), dp(10), dp(7))
            setOnClickListener {
                val lat = pinCenterLat
                val lng = pinCenterLng
                setPinMode(false)
                onMapLongPressOrTapRoute(lat, lng)
            }
        }
        val btnCancelPin = TextView(context).apply {
            text = "✕"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#4B5563"))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F3F4F6"))
                cornerRadius = dp(8).toFloat()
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

    private fun setPinMode(enabled: Boolean) {
        pinModeActive = enabled
        centerPinOverlay.visibility = if (enabled) View.VISIBLE else View.GONE
        pinConfirmBar.visibility = if (enabled) View.VISIBLE else View.GONE
        btnPinMode.visibility = if (enabled) View.GONE else View.VISIBLE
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
        if (isNavigating) {
            navBanner.visibility = View.VISIBLE
            val arrow = maneuverArrow(frame.maneuver)
            tvBannerDist.text = "$arrow ${GeoMath.formatDistanceCompact(frame.distanceToTurnMeters)}"
            val road = if (frame.streetName.isNotBlank()) " · ${frame.streetName}" else ""
            tvBannerInstruction.text = "${frame.shortLabel}$road"
            (tvGpsBadge.layoutParams as LayoutParams).topMargin = dp(62)
        } else {
            navBanner.visibility = View.GONE
            (tvGpsBadge.layoutParams as LayoutParams).topMargin = dp(10)
        }
        tvGpsBadge.requestLayout()

        if (hasGpsFix && gpsAccuracyMeters > 0f) {
            val acc = gpsAccuracyMeters.toInt()
            tvGpsBadge.text = "GPS ±${acc}m"
            tvGpsBadge.setTextColor(
                when {
                    acc <= 20 -> Color.parseColor("#15803D")
                    acc <= 60 -> Color.parseColor("#B45309")
                    else -> Color.parseColor("#B91C1C")
                }
            )
        } else {
            tvGpsBadge.text = "GPS: Đang bắt..."
            tvGpsBadge.setTextColor(Color.parseColor("#4B5563"))
        }

        btnFitRoute.visibility = if (route != null && route.polyline.size >= 2) View.VISIBLE else View.GONE

        if (route !== lastRouteRef) {
            lastRouteRef = route
            pendingRoute = route
            if (mapReady) pushRouteToJs(route)
        }

        pendingPos = frame.currentPos
        pendingBearing = frame.bearingDeg
        pendingAccuracy = gpsAccuracyMeters
        pendingHasFix = hasGpsFix
        if (mapReady) {
            pushVehicleToJs(frame.currentPos, frame.bearingDeg, gpsAccuracyMeters, hasGpsFix)
        }
    }

    private fun pushRouteToJs(route: NavRoute?) {
        if (route == null || route.polyline.isEmpty()) {
            webView.evaluateJavascript("window.setRoute && window.setRoute([], '');", null)
            return
        }
        val pts = JSONArray()
        val step = maxOf(1, route.polyline.size / 350)
        for (i in route.polyline.indices step step) {
            val p = route.polyline[i]
            pts.put(JSONArray().put(p.lat).put(p.lng))
        }
        val last = route.polyline.last()
        pts.put(JSONArray().put(last.lat).put(last.lng))
        val safeName = route.destinationName.replace("\\", "\\\\").replace("'", "\\'")
        webView.evaluateJavascript("window.setRoute && window.setRoute($pts, '$safeName');", null)
    }

    private fun pushVehicleToJs(pos: LatLng, bearing: Double, accuracy: Float, hasFix: Boolean) {
        webView.evaluateJavascript(
            "window.setVehicle && window.setVehicle(${pos.lat}, ${pos.lng}, ${bearing}, ${accuracy}, $hasFix);",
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
        cornerRadius = dp(16).toFloat()
    }

    private fun makeCircleButton(symbol: String, onClick: () -> Unit): TextView = TextView(context).apply {
        text = symbol
        textSize = 16f
        setTypeface(null, Typeface.BOLD)
        gravity = Gravity.CENTER
        setTextColor(Color.parseColor("#111827"))
        background = pillBg("#F5FFFFFF", "#D1D5DB")
        val size = dp(34)
        val lp = LinearLayout.LayoutParams(size, size)
        lp.bottomMargin = dp(6)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makePillButton(label: String, textColor: String = "#111827", onClick: () -> Unit): TextView = TextView(context).apply {
        text = label
        textSize = 11.5f
        setTypeface(null, Typeface.BOLD)
        setTextColor(Color.parseColor(textColor))
        background = pillBg("#F5FFFFFF", "#D1D5DB")
        setPadding(dp(10), dp(6), dp(10), dp(6))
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
                html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #eef2f6; font-family: -apple-system, Roboto, sans-serif; }
                .leaflet-control-attribution { font-size: 9px !important; opacity: 0.7; }
                .veh-wrap { width: 32px; height: 32px; display:flex; align-items:center; justify-content:center; }
                .veh-arrow { width: 26px; height: 26px; transition: transform 0.25s linear; filter: drop-shadow(0 2px 3px rgba(0,0,0,0.38)); }
                .tap-btn { background:#1A73E8; color:#fff; border:none; border-radius:6px; padding:6px 10px; font-weight:600; font-size:12px; cursor:pointer; width:100%; margin-top:4px; }
                .tap-coord { font-size:11px; color:#4B5563; margin-bottom:2px; }
              </style>
            </head>
            <body>
              <div id="map"></div>
              <script>
                const map = L.map('map', { zoomControl: false, attributionControl: true }).setView([21.0285, 105.8542], 15);
                let tileLayer = null;
                window.setMapLayer = function(lyrs) {
                  if (tileLayer) map.removeLayer(tileLayer);
                  tileLayer = L.tileLayer('https://' + 'mt{s}' + '.google.com/' + 'vt?lyrs=' + lyrs + '&hl=vi&x={x}&y={y}&z={z}', {
                    maxZoom: 20,
                    subdomains: ['0','1','2','3'],
                    attribution: '© Google Maps'
                  }).addTo(map);
                };
                window.setMapLayer('m');

                let followVehicle = true;
                let pinMode = false;
                let hasAutoCentered = false;
                let lastPos = [21.0285, 105.8542];
                let routeOutline = null;
                let routeLine = null;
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
                  iconSize: [32, 32],
                  iconAnchor: [16, 16],
                  html: '<svg id="vehSvg" class="veh-arrow" viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" fill="#ffffff" stroke="#1A73E8" stroke-width="2.5"/><path d="M16 5 L23 23 L16 19 L9 23 Z" fill="#1A73E8"/></svg>'
                });
                const vehicleMarker = L.marker(lastPos, { icon: vehIcon, zIndexOffset: 1000 }).addTo(map);

                map.on('dragstart', () => { followVehicle = false; });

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
                  if (pinMode) return;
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
                    map.closePopup();
                    if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
                    notifyCenter();
                  }
                };

                window.setVehicle = function(lat, lng, bearing, accuracy, hasFix) {
                  lastPos = [lat, lng];
                  vehicleMarker.setLatLng(lastPos);
                  accuracyCircle.setLatLng(lastPos);
                  accuracyCircle.setRadius(hasFix && accuracy > 0 ? Math.min(accuracy, 300) : 0);
                  const svg = document.getElementById('vehSvg');
                  if (svg) svg.style.transform = 'rotate(' + (bearing || 0) + 'deg)';
                  if (hasFix && !hasAutoCentered) {
                    hasAutoCentered = true;
                    map.setView(lastPos, 17, { animate: true });
                  } else if (followVehicle && !pinMode) {
                    map.panTo(lastPos, { animate: true, duration: 0.35 });
                  }
                };

                window.setRoute = function(pts, destName) {
                  if (routeOutline) { map.removeLayer(routeOutline); routeOutline = null; }
                  if (routeLine) { map.removeLayer(routeLine); routeLine = null; }
                  if (destMarker) { map.removeLayer(destMarker); destMarker = null; }
                  if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
                  if (!pts || pts.length < 2) return;
                  routeOutline = L.polyline(pts, { color: '#0B57D0', weight: 8, opacity: 0.9, lineCap: 'round', lineJoin: 'round' }).addTo(map);
                  routeLine = L.polyline(pts, { color: '#4285F4', weight: 5, opacity: 1.0, lineCap: 'round', lineJoin: 'round' }).addTo(map);
                  const endPt = pts[pts.length - 1];
                  destMarker = L.circleMarker(endPt, { radius: 8, color: '#ffffff', weight: 2.5, fillColor: '#EA4335', fillOpacity: 1 }).addTo(map);
                  if (destName) destMarker.bindTooltip(destName, { direction: 'top' });
                  followVehicle = false;
                  map.fitBounds(routeLine.getBounds(), { padding: [36, 42] });
                };

                window.fitRouteBounds = function() {
                  if (routeLine) {
                    followVehicle = false;
                    map.fitBounds(routeLine.getBounds(), { padding: [36, 42] });
                  }
                };

                window.recenterMap = function() {
                  followVehicle = true;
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
