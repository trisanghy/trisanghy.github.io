package io.github.trisanghy.einknav.net

import io.github.trisanghy.einknav.model.*
import io.github.trisanghy.einknav.nav.PolylineDecoder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * HTTP client for Cloudflare Worker Google Maps Proxy (/search & /route).
 */
class ProxyApiClient(
    private val settingsProvider: () -> AppSettings
) {
    suspend fun searchPlaces(query: String, bias: LatLng?): Result<List<PlaceResult>> =
        withContext(Dispatchers.IO) {
            runCatching {
                val cfg = settingsProvider()
                val base = cfg.proxyBaseUrl.trimEnd('/')
                if (base.contains("YOUR-SUBDOMAIN") || base.isBlank()) {
                    throw IllegalStateException("Chưa cấu hình URL Cloudflare Worker trong Cài đặt (có thể dùng ngay Giả lập GPS tại bàn).")
                }
                val encodedQ = URLEncoder.encode(query.trim(), "UTF-8")
                val biasParams = if (bias != null) "&lat=${bias.lat}&lng=${bias.lng}" else ""
                val url = URL("$base/search?q=$encodedQ$biasParams")
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 10000
                    readTimeout = 12000
                    setRequestProperty("X-App-Token", cfg.appToken)
                    setRequestProperty("Accept", "application/json")
                }
                val code = conn.responseCode
                val body = readBody(conn, code in 200..299)
                conn.disconnect()
                if (code !in 200..299) {
                    throw IllegalStateException("Proxy /search lỗi HTTP $code: $body")
                }
                val json = JSONObject(body)
                val arr = json.optJSONArray("results") ?: return@runCatching emptyList()
                buildList {
                    for (i in 0 until arr.length()) {
                        val obj = arr.getJSONObject(i)
                        add(
                            PlaceResult(
                                name = obj.optString("name", "Địa điểm"),
                                address = obj.optString("address", ""),
                                lat = obj.optDouble("lat", 0.0),
                                lng = obj.optDouble("lng", 0.0),
                                placeId = obj.optString("placeId", "")
                            )
                        )
                    }
                }
            }
        }

    suspend fun computeRoute(
        origin: LatLng,
        destination: LatLng,
        destinationName: String,
        travelMode: String
    ): Result<NavRoute> = withContext(Dispatchers.IO) {
        runCatching {
            val cfg = settingsProvider()
            val base = cfg.proxyBaseUrl.trimEnd('/')
            if (base.contains("YOUR-SUBDOMAIN") || base.isBlank()) {
                throw IllegalStateException("Chưa cấu hình URL Cloudflare Worker trong Cài đặt.")
            }
            val url = URL("$base/route")
            val payload = JSONObject().apply {
                put("origin", JSONObject().put("lat", origin.lat).put("lng", origin.lng))
                put("destination", JSONObject().put("lat", destination.lat).put("lng", destination.lng))
                put("travelMode", travelMode)
            }
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                connectTimeout = 10000
                readTimeout = 15000
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                setRequestProperty("X-App-Token", cfg.appToken)
            }
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(payload.toString()) }
            val code = conn.responseCode
            val body = readBody(conn, code in 200..299)
            conn.disconnect()
            if (code !in 200..299) {
                throw IllegalStateException("Proxy /route lỗi HTTP $code: $body")
            }

            val json = JSONObject(body)
            val polyStr = json.optString("encodedPolyline", "")
            val fullPolyline = if (polyStr.isNotBlank()) PolylineDecoder.decode(polyStr) else emptyList()
            val stepsArr = json.optJSONArray("steps")
            val steps = buildList {
                if (stepsArr != null) {
                    for (i in 0 until stepsArr.length()) {
                        val s = stepsArr.getJSONObject(i)
                        add(
                            RouteStep(
                                index = s.optInt("index", i),
                                maneuver = s.optString("maneuver", "STRAIGHT"),
                                instruction = s.optString("instruction", "Đi thẳng"),
                                shortLabel = s.optString("shortLabel", "Đi thẳng"),
                                streetName = s.optString("streetName", ""),
                                distanceMeters = s.optInt("distanceMeters", 0),
                                start = LatLng(s.optDouble("startLat", 0.0), s.optDouble("startLng", 0.0)),
                                end = LatLng(s.optDouble("endLat", 0.0), s.optDouble("endLng", 0.0)),
                                encodedPolyline = s.optString("encodedPolyline", "")
                            )
                        )
                    }
                }
            }
            NavRoute(
                destinationName = destinationName,
                distanceMeters = json.optInt("distanceMeters", 0),
                durationSeconds = json.optInt("durationSeconds", 0),
                travelMode = json.optString("travelMode", travelMode),
                polyline = fullPolyline,
                steps = steps
            )
        }
    }

    private fun readBody(conn: HttpURLConnection, success: Boolean): String {
        val stream = (if (success) conn.inputStream else conn.errorStream) ?: return ""
        return BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
    }
}
