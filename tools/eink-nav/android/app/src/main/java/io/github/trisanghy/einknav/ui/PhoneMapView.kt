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
 * Displays live street tiles, blue navigation route polyline, rotating vehicle chevron,
 * floating dark-green turn-by-turn HUD banner, recenter button, and tap-to-navigate.
 *
 * NOTE: E-Ink 250x128 rendering stays 100% pure CPU inside NavigationForegroundService
 * so turning off the phone screen never crashes or pauses E-Ink updates.
 */
@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
class PhoneMapView(
    context: Context,
    private val onMapLongPressOrTapRoute: (lat: Double, lng: Double) -> Unit
) : FrameLayout(context) {

    private val webView: WebView
    private val navBanner: LinearLayout
    private val tvBannerDist: TextView
    private val tvBannerInstruction: TextView
    private val btnRecenter: TextView

    private var mapReady = false
    private var lastRouteRef: NavRoute? = null
    private var pendingPos: LatLng? = null
    private var pendingBearing: Double = 0.0
    private var pendingRoute: NavRoute? = null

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
            settings.userAgentString = "EinkNav-Android/1.0.5"
            addJavascriptInterface(MapBridge(), "AndroidMap")
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    mapReady = true
                    pendingRoute?.let { pushRouteToJs(it) }
                    pendingPos?.let { pushVehicleToJs(it, pendingBearing) }
                }
            }
            // Prevent outer ScrollView from stealing drag/pinch gestures on the map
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

        // Floating Recenter / Follow Vehicle button at bottom-right
        btnRecenter = TextView(context).apply {
            text = "◎ Theo xe"
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F5FFFFFF"))
                setStroke(dp(1), Color.parseColor("#D1D5DB"))
                cornerRadius = dp(16).toFloat()
            }
            setPadding(dp(10), dp(6), dp(10), dp(6))
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.END
                setMargins(0, 0, dp(10), dp(10))
            }
            setOnClickListener {
                if (mapReady) webView.evaluateJavascript("window.recenterMap && window.recenterMap();", null)
            }
        }
        addView(btnRecenter)
    }

    fun updateState(isNavigating: Boolean, route: NavRoute?, frame: NavFrameState) {
        if (isNavigating) {
            navBanner.visibility = View.VISIBLE
            val arrow = maneuverArrow(frame.maneuver)
            tvBannerDist.text = "$arrow ${GeoMath.formatDistanceCompact(frame.distanceToTurnMeters)}"
            val road = if (frame.streetName.isNotBlank()) " · ${frame.streetName}" else ""
            tvBannerInstruction.text = "${frame.shortLabel}$road"
        } else {
            navBanner.visibility = View.GONE
        }

        if (route !== lastRouteRef) {
            lastRouteRef = route
            pendingRoute = route
            if (mapReady) pushRouteToJs(route)
        }

        pendingPos = frame.currentPos
        pendingBearing = frame.bearingDeg
        if (mapReady) {
            pushVehicleToJs(frame.currentPos, frame.bearingDeg)
        }
    }

    private fun pushRouteToJs(route: NavRoute?) {
        if (route == null || route.polyline.isEmpty()) {
            webView.evaluateJavascript("window.setRoute && window.setRoute([], '');", null)
            return
        }
        val pts = JSONArray()
        // Downsample very long routes lightly for snappy WebView redraws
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

    private fun pushVehicleToJs(pos: LatLng, bearing: Double) {
        webView.evaluateJavascript(
            "window.setVehicle && window.setVehicle(${pos.lat}, ${pos.lng}, ${bearing});",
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

    private inner class MapBridge {
        @JavascriptInterface
        fun onPickDestination(lat: Double, lng: Double) {
            post { onMapLongPressOrTapRoute(lat, lng) }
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
                .tap-btn { background:#1A73E8; color:#fff; border:none; border-radius:6px; padding:6px 10px; font-weight:600; font-size:12px; cursor:pointer; }
              </style>
            </head>
            <body>
              <div id="map"></div>
              <script>
                const map = L.map('map', { zoomControl: false, attributionControl: true }).setView([21.0285, 105.8542], 15);
                L.tileLayer('https://' + 'mt{s}' + '.google.com/' + 'vt?lyrs=m&hl=vi&x={x}&y={y}&z={z}', {
                  maxZoom: 20,
                  subdomains: ['0','1','2','3'],
                  attribution: '© Google Maps'
                }).addTo(map);

                let followVehicle = true;
                let lastPos = [21.0285, 105.8542];
                let routeOutline = null;
                let routeLine = null;
                let destMarker = null;

                const vehIcon = L.divIcon({
                  className: 'veh-wrap',
                  iconSize: [32, 32],
                  iconAnchor: [16, 16],
                  html: '<svg id="vehSvg" class="veh-arrow" viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" fill="#ffffff" stroke="#1A73E8" stroke-width="2.5"/><path d="M16 5 L23 23 L16 19 L9 23 Z" fill="#1A73E8"/></svg>'
                });
                const vehicleMarker = L.marker(lastPos, { icon: vehIcon, zIndexOffset: 1000 }).addTo(map);

                map.on('dragstart', () => { followVehicle = false; });

                map.on('click', (e) => {
                  const lat = e.latlng.lat;
                  const lng = e.latlng.lng;
                  L.popup()
                    .setLatLng(e.latlng)
                    .setContent('<button class="tap-btn" onclick="window.pickPoint(' + lat + ',' + lng + ')">Dẫn đường tới điểm này</button>')
                    .openOn(map);
                });

                window.pickPoint = function(lat, lng) {
                  map.closePopup();
                  if (window.AndroidMap && window.AndroidMap.onPickDestination) {
                    window.AndroidMap.onPickDestination(lat, lng);
                  }
                };

                window.setVehicle = function(lat, lng, bearing) {
                  lastPos = [lat, lng];
                  vehicleMarker.setLatLng(lastPos);
                  const svg = document.getElementById('vehSvg');
                  if (svg) svg.style.transform = 'rotate(' + (bearing || 0) + 'deg)';
                  if (followVehicle) {
                    map.panTo(lastPos, { animate: true, duration: 0.35 });
                  }
                };

                window.setRoute = function(pts, destName) {
                  if (routeOutline) { map.removeLayer(routeOutline); routeOutline = null; }
                  if (routeLine) { map.removeLayer(routeLine); routeLine = null; }
                  if (destMarker) { map.removeLayer(destMarker); destMarker = null; }
                  if (!pts || pts.length < 2) return;
                  routeOutline = L.polyline(pts, { color: '#0B57D0', weight: 8, opacity: 0.9, lineCap: 'round', lineJoin: 'round' }).addTo(map);
                  routeLine = L.polyline(pts, { color: '#4285F4', weight: 5, opacity: 1.0, lineCap: 'round', lineJoin: 'round' }).addTo(map);
                  const endPt = pts[pts.length - 1];
                  destMarker = L.circleMarker(endPt, { radius: 8, color: '#ffffff', weight: 2.5, fillColor: '#EA4335', fillOpacity: 1 }).addTo(map);
                  if (destName) destMarker.bindTooltip(destName, { direction: 'top' });
                  followVehicle = false;
                  map.fitBounds(routeLine.getBounds(), { padding: [36, 42] });
                };

                window.recenterMap = function() {
                  followVehicle = true;
                  map.setView(lastPos, Math.max(map.getZoom(), 16), { animate: true });
                };
              </script>
            </body>
            </html>
        """.trimIndent()
    }
}
