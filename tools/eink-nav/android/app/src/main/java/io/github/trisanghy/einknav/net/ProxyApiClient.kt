package io.github.trisanghy.einknav.net

import android.content.Context
import android.location.Geocoder
import java.util.Locale

import io.github.trisanghy.einknav.nav.GeoMath

import io.github.trisanghy.einknav.model.*
import io.github.trisanghy.einknav.nav.PolylineDecoder
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Zero-config Navigation API Client:
 * - Works 100% out of the box with FREE built-in search (Photon + Nominatim VN + Google Maps Share Link resolver)
 *   and FREE OSRM turn-by-turn routing (Vietnamese instructions + real road geometry).
 * - Automatically upgrades to Cloudflare Worker Google Maps Proxy whenever an advanced user configures a Worker URL.
 */
class ProxyApiClient(
    private val context: Context? = null,
    private val settingsProvider: () -> AppSettings
) {
    private fun hasCustomProxy(cfg: AppSettings): Boolean {
        val base = cfg.proxyBaseUrl.trim()
        return base.startsWith("http") && !base.contains("YOUR-SUBDOMAIN")
    }

    suspend fun searchPlaces(query: String, bias: LatLng?): Result<List<PlaceResult>> =
        withContext(Dispatchers.IO) {
            runCatching {
                val cleaned = query.trim()

                // 1. Direct coordinates or pasted Google Maps link (maps.app.goo.gl / google.com/maps)
                resolveGoogleMapsLinkOrCoords(cleaned)?.let { return@runCatching listOf(it) }

                // 2. Gather results from native OS geocoder (free), optional proxy worker, Photon & Nominatim VN
                //    NEVER short-circuit on proxy alone because the default Cloud Run proxy returns OSM Nominatim without house numbers.
                val cfg = settingsProvider()
                val normalizedQuery = normalizeVietnameseTypo(cleaned)
                val houseNum = extractLeadingHouseNumber(normalizedQuery)
                val arcGisResults = runCatching { searchViaArcGis(normalizedQuery, bias) }.getOrDefault(emptyList())
                val geoResults = runCatching { searchViaAndroidGeocoder(normalizedQuery, bias) }.getOrDefault(emptyList())
                val workerResults = if (hasCustomProxy(cfg)) {
                    runCatching { searchViaWorker(cleaned, bias, cfg) }.getOrDefault(emptyList())
                } else emptyList()
                val baseList = arcGisResults + geoResults + workerResults
                val photonResults = if (baseList.size < 6 ||
                    (houseNum != null && baseList.none { hasRealHouseNumber(it, foldVi(houseNum)) })
                ) {
                    runCatching { searchViaPhoton(normalizedQuery, bias) }.getOrDefault(emptyList())
                } else emptyList()
                val combinedSoFar = baseList + photonResults
                val shouldQueryNom = combinedSoFar.size < 6 ||
                    (houseNum != null && combinedSoFar.none { hasRealHouseNumber(it, foldVi(houseNum)) })
                val nomResults = if (shouldQueryNom) {
                    runCatching { searchViaNominatim(normalizedQuery) }.getOrDefault(emptyList())
                } else emptyList()
                mergeAndRankSearchResults(normalizedQuery, houseNum, combinedSoFar + nomResults, bias)
            }
        }

    suspend fun computeRoute(
        origin: LatLng,
        destination: LatLng,
        destinationName: String,
        travelMode: String,
        waypoints: List<LatLng> = emptyList()
    ): Result<NavRoute> = withContext(Dispatchers.IO) {
        runCatching {
            val cfg = settingsProvider()
            if (waypoints.isEmpty() && hasCustomProxy(cfg)) {
                runCatching { routeViaWorker(origin, destination, destinationName, travelMode, cfg) }
                    .getOrNull()
                    ?.let { return@runCatching it }
            }
            // Built-in ZERO-CONFIG Valhalla routing (free, separates motorcycle vs auto cleanly, supports multi-stop)
            runCatching { routeViaValhalla(origin, destination, destinationName, travelMode, cfg, waypoints) }
                .getOrNull()
                ?.let { return@runCatching it }
            // Fallback: OSRM turn-by-turn routing
            routeViaOsrm(origin, destination, destinationName, travelMode)
        }
    }

    private fun normalizeVietnameseTypo(q: String): String {
        return q
            .replace(Regex("\\bthhpt\\b", RegexOption.IGNORE_CASE), "THPT")
            .replace(Regex("\\bthhcs\\b", RegexOption.IGNORE_CASE), "THCS")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun extractLeadingHouseNumber(q: String): String? {
        val m = Regex("^(\\d+[a-zA-Z]?(?:/\\d+[a-zA-Z]?)?)\\s+").find(q.trim()) ?: return null
        return m.groupValues[1].trim().ifBlank { null }
    }

    private fun foldVi(s: String): String {
        val nfd = java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD)
        return nfd.replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .replace('đ', 'd')
            .replace('Đ', 'd')
            .lowercase(Locale.ROOT)
    }

    private fun hasRealHouseNumber(item: PlaceResult, hnFold: String): Boolean {
        val hay = foldVi("${item.name} ${item.address}")
        val rx = Regex("(^|[\\s,;:/-])${Regex.escape(hnFold)}([\\s,;:/-]|$)")
        return rx.containsMatchIn(hay)
    }

    private fun mergeAndRankSearchResults(
        query: String,
        houseNum: String?,
        raw: List<PlaceResult>,
        bias: LatLng?
    ): List<PlaceResult> {
        if (raw.isEmpty()) return emptyList()
        val hnFold = houseNum?.let { foldVi(it) }
        val seen = HashSet<String>()
        val deduped = ArrayList<PlaceResult>(raw.size)
        for (item in raw) {
            val key = String.format(Locale.US, "%.4f,%.4f", item.lat, item.lng)
            if (seen.add(key)) {
                val fixedAddr = if (hnFold != null && !hasRealHouseNumber(item, hnFold)) {
                    if (item.address.isBlank()) "Tâm đường" else "Tâm đường · ${item.address}"
                } else {
                    item.address
                }
                deduped.add(item.copy(address = fixedAddr))
            }
        }
        val queryTokens = foldVi(query)
            .split(Regex("[\\s,.;/]+"))
            .filter { it.length >= 2 }
        return deduped.sortedWith(
            compareBy<PlaceResult>(
                { p ->
                    if (hnFold != null && hasRealHouseNumber(p, hnFold)) 0 else 1
                },
                { p ->
                    if (p.placeId.startsWith("arcgis:PointAddress:") || p.placeId.startsWith("arcgis:Subaddress:")) 0
                    else if (p.placeId.startsWith("geo:") || p.placeId.startsWith("arcgis:")) 1
                    else 2
                },
                { p ->
                    val hay = foldVi("${p.name} ${p.address}")
                    -queryTokens.count { hay.contains(it) }
                },
                { p ->
                    if (bias != null) GeoMath.distanceMeters(bias, LatLng(p.lat, p.lng)) else 0.0
                }
            )
        ).take(8)
    }

    private fun searchViaArcGis(query: String, bias: LatLng?): List<PlaceResult> {
        val encoded = URLEncoder.encode(query, "UTF-8")
        val locParam = if (bias != null) "&location=${bias.lng},${bias.lat}" else ""
        val url = URL(
            "https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates" +
                "?f=json&singleLine=$encoded&countryCode=VNM&maxLocations=6&outFields=Match_addr,Addr_type,StAddr,City,Region$locParam"
        )
        val body = httpGet(url, mapOf("User-Agent" to "EinkNavApp/1.0", "Accept" to "application/json"))
        val cands = JSONObject(body).optJSONArray("candidates") ?: return emptyList()
        return buildList {
            for (i in 0 until cands.length()) {
                val c = cands.optJSONObject(i) ?: continue
                val score = c.optDouble("score", 0.0)
                if (score < 60.0) continue
                val loc = c.optJSONObject("location") ?: continue
                val lng = loc.optDouble("x", Double.NaN)
                val lat = loc.optDouble("y", Double.NaN)
                if (lat.isNaN() || lng.isNaN()) continue
                val attrs = c.optJSONObject("attributes")
                val addrType = attrs?.optString("Addr_type", "").orEmpty()
                val fullAddr = c.optString("address", "").trim()
                val stAddr = attrs?.optString("StAddr", "").orEmpty().trim()
                val name = stAddr.ifBlank { fullAddr.substringBefore(",").trim().ifBlank { query } }
                val addr = if (fullAddr.startsWith(name, ignoreCase = true)) {
                    fullAddr.removePrefix(name).trimStart(',', ' ').ifBlank { fullAddr }
                } else fullAddr
                add(PlaceResult(name, addr, lat, lng, "arcgis:$addrType:$i:$lat,$lng"))
            }
        }
    }

    @Suppress("DEPRECATION")
    private suspend fun searchViaAndroidGeocoder(query: String, bias: LatLng?): List<PlaceResult> {
        val ctx = context ?: return emptyList()
        if (!Geocoder.isPresent()) return emptyList()
        val geocoder = Geocoder(ctx, Locale("vi", "VN"))
        val qVn = if (foldVi(query).contains("viet nam")) query else "$query, Việt Nam"
        val addresses = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            withTimeoutOrNull(4500L) {
                val def = CompletableDeferred<List<android.location.Address>>()
                val listener = object : Geocoder.GeocodeListener {
                    override fun onGeocode(addrs: MutableList<android.location.Address>) {
                        def.complete(addrs)
                    }
                    override fun onError(errorMessage: String?) {
                        def.complete(emptyList())
                    }
                }
                if (bias != null) {
                    geocoder.getFromLocationName(
                        qVn, 6,
                        (bias.lat - 1.5).coerceAtLeast(8.18),
                        (bias.lng - 1.5).coerceAtLeast(102.14),
                        (bias.lat + 1.5).coerceAtMost(23.39),
                        (bias.lng + 1.5).coerceAtMost(109.46),
                        listener
                    )
                } else {
                    geocoder.getFromLocationName(qVn, 6, 8.18, 102.14, 23.39, 109.46, listener)
                }
                def.await()
            }.orEmpty()
        } else {
            runCatching { geocoder.getFromLocationName(qVn, 6, 8.18, 102.14, 23.39, 109.46) }.getOrNull().orEmpty()
        }
        return addresses.mapIndexedNotNull { idx, a ->
            if (!a.hasLatitude() || !a.hasLongitude()) return@mapIndexedNotNull null
            val line0 = a.getAddressLine(0)?.trim().orEmpty()
            val num = a.subThoroughfare?.trim().orEmpty()
            val street = a.thoroughfare?.trim().orEmpty()
            val feature = a.featureName?.trim().orEmpty()
            val name = when {
                num.isNotBlank() && street.isNotBlank() -> "$num $street"
                feature.isNotBlank() && feature != num && !feature.contains(",") -> feature
                line0.isNotBlank() -> line0.substringBefore(",").trim()
                else -> query
            }
            val addr = if (line0.isNotBlank() && !line0.equals(name, ignoreCase = true)) {
                line0.replaceFirst(Regex("^\\Q$name\\E\\s*,?\\s*", RegexOption.IGNORE_CASE), "").trim().ifBlank { line0 }
            } else {
                listOfNotNull(a.subLocality, a.subAdminArea, a.adminArea, a.countryName).filter { it.isNotBlank() }.joinToString(", ")
            }
            PlaceResult(name, addr, a.latitude, a.longitude, "geo:$idx:${a.latitude},${a.longitude}")
        }
    }

    private fun decodeUrlPart(raw: String): String =
        runCatching { java.net.URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw)

    private fun extractGooglePlaceLabel(url: String, fallbackInput: String, urlMatch: String): String {
        Regex("/maps/place/([^/@?#]+)").find(url)?.groupValues?.getOrNull(1)?.let { raw ->
            val decoded = decodeUrlPart(raw.replace('+', ' ')).trim()
            if (decoded.isNotBlank() && !decoded.matches(Regex("^[-0-9.,\\s]+$"))) return decoded
        }
        Regex("[?&]q=([^&#]+)").find(url)?.groupValues?.getOrNull(1)?.let { raw ->
            val decoded = decodeUrlPart(raw.replace('+', ' ')).trim()
            val paren = Regex("\\(([^)]+)\\)$").find(decoded)?.groupValues?.getOrNull(1)?.trim()
            if (!paren.isNullOrBlank()) return paren
            if (decoded.isNotBlank() && !decoded.matches(Regex("^[-0-9.,\\s]+$")) && !decoded.startsWith("loc:")) return decoded
        }
        val cleanedInput = fallbackInput.replace(urlMatch, "")
            .lines()
            .map { it.trim() }
            .firstOrNull { it.isNotBlank() && !it.startsWith("http") }
        return cleanedInput?.take(80)?.ifBlank { "Điểm từ Google Maps" } ?: "Điểm từ Google Maps"
    }

    private fun resolveGoogleMapsLinkOrCoords(input: String): PlaceResult? {
        // Direct geo: URI (e.g. geo:22.4856,103.9707?q=22.4856,103.9707(221+Minh+Khai))
        if (input.startsWith("geo:", ignoreCase = true)) {
            extractCoords(input)?.let { (lat, lng) ->
                val label = extractGooglePlaceLabel(input, input, input)
                return PlaceResult(
                    name = if (label == input) "Vị trí Google Maps" else label,
                    address = String.format(Locale.US, "%.5f, %.5f", lat, lng),
                    lat = lat,
                    lng = lng,
                    placeId = "geo:$lat,$lng"
                )
            }
        }

        // Direct coordinates "20.7017, 106.1195"
        extractCoords(input)?.let { (lat, lng) ->
            return PlaceResult(
                name = "Vị trí Google Maps",
                address = String.format(Locale.US, "%.5f, %.5f", lat, lng),
                lat = lat,
                lng = lng,
                placeId = "coords:$lat,$lng"
            )
        }

        // Resolve shortened Google Maps share link (maps.app.goo.gl / goo.gl/maps)
        val urlMatch = Regex("https?://\\S+").find(input)?.value ?: return null
        if (!urlMatch.contains("goo.gl") && !urlMatch.contains("google.com/maps") && !urlMatch.contains("maps.apple.com")) {
            return null
        }

        var currentUrl = urlMatch
        for (hop in 0..5) {
            extractCoords(currentUrl)?.let { (lat, lng) ->
                val title = extractGooglePlaceLabel(currentUrl, input, urlMatch)
                return PlaceResult(title, String.format(Locale.US, "%.5f, %.5f", lat, lng), lat, lng, "gmaps:$lat,$lng")
            }
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 8000
                readTimeout = 8000
                setRequestProperty("User-Agent", "Mozilla/5.0")
            }
            val code = conn.responseCode
            val loc = conn.getHeaderField("Location")
            conn.disconnect()
            if (code in 300..399 && !loc.isNullOrBlank()) {
                currentUrl = if (loc.startsWith("http")) loc else URL(URL(currentUrl), loc).toString()
            } else {
                break
            }
        }
        extractCoords(currentUrl)?.let { (lat, lng) ->
            val title = extractGooglePlaceLabel(currentUrl, input, urlMatch)
            return PlaceResult(title, String.format(Locale.US, "%.5f, %.5f", lat, lng), lat, lng, "gmaps:$lat,$lng")
        }
        // Fallback: fetch HTML body once to catch !3d...!4d... / @lat,lng / og:title embedded in page
        runCatching {
            val html = httpGet(URL(currentUrl), mapOf("User-Agent" to "Mozilla/5.0"))
            extractCoords(html)?.let { (lat, lng) ->
                val ogTitle = Regex("property=[\"']og:title[\"'][^>]*content=[\"']([^\"']+)[\"']", RegexOption.IGNORE_CASE)
                    .find(html)?.groupValues?.getOrNull(1)
                    ?.replace(" - Google Maps", "")
                    ?.trim()
                val title = ogTitle?.takeIf { it.isNotBlank() && !it.equals("Google Maps", ignoreCase = true) }
                    ?: extractGooglePlaceLabel(currentUrl, input, urlMatch)
                return PlaceResult(title, String.format(Locale.US, "%.5f, %.5f", lat, lng), lat, lng, "gmaps:$lat,$lng")
            }
        }
        return null
    }

    private fun extractCoords(text: String): Pair<Double, Double>? {
        val patterns = listOf(
            Regex("!3d(-?\\d{1,2}\\.\\d{3,})!4d(-?\\d{1,3}\\.\\d{3,})"),
            Regex("@(-?\\d{1,2}\\.\\d{3,}),(-?\\d{1,3}\\.\\d{3,})"),
            Regex("[?&](?:q|ll|destination)=(-?\\d{1,2}\\.\\d{3,}),(-?\\d{1,3}\\.\\d{3,})"),
            Regex("(-?\\d{1,2}\\.\\d{3,})\\s*,\\s*(-?\\d{1,3}\\.\\d{3,})")
        )
        for (re in patterns) {
            val m = re.find(text) ?: continue
            val lat = m.groupValues[1].toDoubleOrNull() ?: continue
            val lng = m.groupValues[2].toDoubleOrNull() ?: continue
            if (lat in -90.0..90.0 && lng in -180.0..180.0) return Pair(lat, lng)
        }
        return null
    }

    private fun searchViaPhoton(query: String, bias: LatLng?): List<PlaceResult> {
        val encoded = URLEncoder.encode(query, "UTF-8")
        val biasQuery = if (bias != null) "&lat=${bias.lat}&lon=${bias.lng}" else "&lat=21.0285&lon=105.8542"
        val url = URL("https://photon.komoot.io/api/?q=$encoded&limit=8$biasQuery")
        val body = httpGet(url, mapOf("User-Agent" to "EinkNavApp/1.0"))
        val features = JSONObject(body).optJSONArray("features") ?: return emptyList()
        return buildList {
            for (i in 0 until features.length()) {
                val f = features.getJSONObject(i)
                val props = f.optJSONObject("properties") ?: continue
                val coords = f.optJSONObject("geometry")?.optJSONArray("coordinates") ?: continue
                if (coords.length() < 2) continue
                val lng = coords.getDouble(0)
                val lat = coords.getDouble(1)
                val house = props.optString("housenumber").trim()
                val street = props.optString("street").trim()
                val rawName = props.optString("name").trim()
                val name = when {
                    rawName.isNotBlank() && house.isNotBlank() && !rawName.contains(house, ignoreCase = true) -> "$house $rawName"
                    rawName.isNotBlank() -> rawName
                    house.isNotBlank() && street.isNotBlank() -> "$house $street"
                    street.isNotBlank() -> street
                    else -> "Địa điểm"
                }
                val addrParts = listOf(
                    if (house.isNotBlank() && street.isNotBlank() && rawName.isNotBlank()) "$house $street" else street,
                    props.optString("district"),
                    props.optString("city"),
                    props.optString("state"),
                    props.optString("country")
                ).filter { it.isNotBlank() && it != name }
                add(PlaceResult(name, addrParts.joinToString(", "), lat, lng, "photon:$i:$lat,$lng"))
            }
        }
    }

    private fun searchViaNominatim(query: String): List<PlaceResult> {
        val encoded = URLEncoder.encode(query, "UTF-8")
        val url = URL("https://nominatim.openstreetmap.org/search?q=$encoded&format=jsonv2&countrycodes=vn&accept-language=vi&limit=8")
        val body = httpGet(url, mapOf("User-Agent" to "EinkNavApp/1.0 (github.com/trisanghy)"))
        val arr = JSONArray(body)
        return buildList {
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val full = o.optString("display_name", "Địa điểm")
                val parts = full.split(",").map { it.trim() }
                val name = o.optString("name").ifBlank { parts.firstOrNull() ?: full }
                val addr = parts.drop(1).take(3).joinToString(", ")
                add(
                    PlaceResult(
                        name = name,
                        address = addr,
                        lat = o.optString("lat").toDoubleOrNull() ?: 0.0,
                        lng = o.optString("lon").toDoubleOrNull() ?: 0.0,
                        placeId = "nom:${o.optString("place_id")}"
                    )
                )
            }
        }
    }

    private fun decodePolyline6(encoded: String): List<LatLng> {
        val poly = ArrayList<LatLng>()
        var index = 0
        val len = encoded.length
        var lat = 0
        var lng = 0
        while (index < len) {
            var b: Int
            var shift = 0
            var result = 0
            do {
                b = encoded[index++].code - 63
                result = result or ((b and 0x1f) shl shift)
                shift += 5
            } while (b >= 0x20 && index < len)
            lat += if ((result and 1) != 0) (result shr 1).inv() else (result shr 1)

            shift = 0
            result = 0
            do {
                b = encoded[index++].code - 63
                result = result or ((b and 0x1f) shl shift)
                shift += 5
            } while (b >= 0x20 && index < len)
            lng += if ((result and 1) != 0) (result shr 1).inv() else (result shr 1)

            poly.add(LatLng(lat / 1e6, lng / 1e6))
        }
        return poly
    }

    private fun mapValhallaManeuver(type: Int, roundaboutExit: Int): Pair<String, String> = when (type) {
        4, 5, 6 -> "ARRIVE" to "Đến đích"
        9 -> "TURN_SLIGHT_RIGHT" to "Chếch phải"
        10 -> "TURN_RIGHT" to "Rẽ phải"
        11 -> "TURN_SHARP_RIGHT" to "Rẽ gắt phải"
        12 -> "UTURN_RIGHT" to "Quay đầu"
        13 -> "UTURN_LEFT" to "Quay đầu"
        14 -> "TURN_SHARP_LEFT" to "Rẽ gắt trái"
        15 -> "TURN_LEFT" to "Rẽ trái"
        16 -> "TURN_SLIGHT_LEFT" to "Chếch trái"
        18, 20, 23 -> "RAMP_RIGHT" to "Đi nhánh phải"
        19, 21, 24 -> "RAMP_LEFT" to "Đi nhánh trái"
        25 -> "MERGE" to "Nhập làn"
        26, 27 -> "ROUNDABOUT_RIGHT" to (if (roundaboutExit > 0) "Vòng xuyến $roundaboutExit" else "Vòng xuyến")
        else -> "STRAIGHT" to "Đi thẳng"
    }

    private fun routeViaValhalla(
        origin: LatLng,
        destination: LatLng,
        destinationName: String,
        travelMode: String,
        cfg: AppSettings,
        waypoints: List<LatLng> = emptyList()
    ): NavRoute {
        val isDrive = travelMode.equals("DRIVE", ignoreCase = true)
        val costing = if (isDrive) "auto" else "motorcycle"
        val reqJson = JSONObject().apply {
            put(
                "locations",
                JSONArray().apply {
                    put(JSONObject().put("lat", origin.lat).put("lon", origin.lng))
                    waypoints.forEach { wp ->
                        put(JSONObject().put("lat", wp.lat).put("lon", wp.lng))
                    }
                    put(JSONObject().put("lat", destination.lat).put("lon", destination.lng))
                }
            )
            put("costing", costing)
            if (waypoints.isEmpty()) put("alternates", 2)
            val opt = JSONObject().apply {
                put("use_highways", if (isDrive && !cfg.avoidHighways) 1.0 else 0.0)
                put("use_tolls", if (isDrive && !cfg.avoidTolls) 1.0 else 0.0)
                put("use_ferry", if (cfg.avoidFerries) 0.0 else 0.5)
            }
            put("costing_options", JSONObject().put(costing, opt))
            put(
                "directions_options",
                JSONObject().put("units", "kilometers").put("language", "vi-VN")
            )
        }
        val url = URL("https://valhalla1.openstreetmap.de/route")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 9000
            readTimeout = 12000
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("User-Agent", "EinkNavApp/1.0")
        }
        conn.outputStream.use { it.write(reqJson.toString().toByteArray(Charsets.UTF_8)) }
        val code = conn.responseCode
        val body = readBody(conn, code in 200..299)
        conn.disconnect()
        if (code !in 200..299) throw IllegalStateException("Valhalla HTTP $code")

        val root = JSONObject(body)
        val trip = root.optJSONObject("trip") ?: throw IllegalStateException("Valhalla missing trip")
        fun parseValhallaTrip(tripObj: JSONObject): NavRoute {
            val legsArr = tripObj.optJSONArray("legs") ?: throw IllegalStateException("Valhalla missing leg")
            if (legsArr.length() == 0) throw IllegalStateException("Valhalla missing leg")

            fun extractStreet(obj: JSONObject?): String {
                val arr = obj?.optJSONArray("street_names") ?: return ""
                val parts = mutableListOf<String>()
                for (k in 0 until arr.length()) {
                    val s = arr.optString(k, "").trim()
                    if (s.isNotBlank() && !parts.contains(s)) parts.add(s)
                }
                return parts.take(2).joinToString(" · ")
            }

            val fullPoly = mutableListOf<LatLng>()
            val steps = mutableListOf<RouteStep>()
            for (legIdx in 0 until legsArr.length()) {
                val leg = legsArr.optJSONObject(legIdx) ?: continue
                val shape = leg.optString("shape", "")
                val legPoly = if (shape.isNotBlank()) decodePolyline6(shape) else listOf(origin, destination)
                val offset = if (fullPoly.isNotEmpty() && legPoly.isNotEmpty()) fullPoly.size - 1 else fullPoly.size
                if (fullPoly.isNotEmpty() && legPoly.isNotEmpty()) {
                    fullPoly.addAll(legPoly.drop(1))
                } else {
                    fullPoly.addAll(legPoly)
                }
                val rawManeuvers = leg.optJSONArray("maneuvers") ?: JSONArray()
                val isLastLeg = legIdx == legsArr.length() - 1
                for (i in 0 until rawManeuvers.length()) {
                    val m = rawManeuvers.getJSONObject(i)
                    val bIdx = (offset + m.optInt("begin_shape_index", 0)).coerceIn(0, (fullPoly.size - 1).coerceAtLeast(0))
                    val eIdx = (offset + m.optInt("end_shape_index", m.optInt("begin_shape_index", 0))).coerceIn(bIdx, (fullPoly.size - 1).coerceAtLeast(0))
                    val startPt = fullPoly.getOrElse(bIdx) { origin }
                    val endPt = fullPoly.getOrElse(eIdx) { destination }
                    val curStreet = extractStreet(m)
                    val distMeters = (m.optDouble("length", 0.0) * 1000.0).toInt().coerceAtLeast(0)

                    val nextM = if (i + 1 < rawManeuvers.length()) rawManeuvers.getJSONObject(i + 1) else null
                    val (maneuverCode, labelVi) = if (nextM != null) {
                        mapValhallaManeuver(nextM.optInt("type", 8), nextM.optInt("roundabout_exit_count", 0))
                    } else if (isLastLeg) {
                        "ARRIVE" to "Đến đích"
                    } else {
                        "STRAIGHT" to "Đi tiếp"
                    }
                    val nextStreet = extractStreet(nextM)
                    val displayStreet = nextStreet.ifBlank { curStreet }

                    steps.add(
                        RouteStep(
                            index = steps.size,
                            maneuver = maneuverCode,
                            instruction = if (displayStreet.isNotBlank()) "$labelVi · $displayStreet" else labelVi,
                            shortLabel = labelVi,
                            streetName = displayStreet,
                            distanceMeters = distMeters,
                            currentRoadName = curStreet,
                            start = startPt,
                            end = endPt
                        )
                    )
                }
            }
            val summary = tripObj.optJSONObject("summary")
            return NavRoute(
                destinationName = destinationName,
                distanceMeters = ((summary?.optDouble("length", 0.0) ?: 0.0) * 1000.0).toInt(),
                durationSeconds = (summary?.optDouble("time", 0.0) ?: 0.0).toInt(),
                travelMode = if (isDrive) "DRIVE" else "TWO_WHEELER",
                polyline = fullPoly,
                steps = steps
            )
        }

        val primary = parseValhallaTrip(trip)
        val altRoutes = mutableListOf<NavRoute>()
        val altsArr = root.optJSONArray("alternates")
        if (altsArr != null) {
            for (k in 0 until altsArr.length()) {
                val altTrip = altsArr.optJSONObject(k)?.optJSONObject("trip") ?: continue
                runCatching { parseValhallaTrip(altTrip) }.getOrNull()?.let { altRoutes.add(it) }
            }
        }
        val sorted = (listOf(primary) + altRoutes).sortedWith(
            compareBy<NavRoute> { it.durationSeconds }.thenBy { it.distanceMeters }
        )
        val best = sorted.first()
        return best.copy(alternatives = sorted.drop(1).take(2))
    }

    private fun routeViaOsrm(
        origin: LatLng,
        destination: LatLng,
        destinationName: String,
        travelMode: String
    ): NavRoute {
        val url = URL(
            "https://router.project-osrm.org/route/v1/driving/" +
                "${origin.lng},${origin.lat};${destination.lng},${destination.lat}" +
                "?alternatives=true&steps=true&geometries=polyline&overview=full"
        )
        val body = httpGet(url, mapOf("User-Agent" to "EinkNavApp/1.0"))
        val json = JSONObject(body)
        val routes = json.optJSONArray("routes")
        if (routes == null || routes.length() == 0) {
            throw IllegalStateException("Không tìm thấy tuyến đường tới $destinationName.")
        }
        val routeObj = routes.getJSONObject(0)
        val polyStr = routeObj.optString("geometry", "")
        val fullPoly = if (polyStr.isNotBlank()) PolylineDecoder.decode(polyStr) else listOf(origin, destination)
        val legs = routeObj.optJSONArray("legs")
        val rawSteps = legs?.optJSONObject(0)?.optJSONArray("steps") ?: JSONArray()

        val steps = mutableListOf<RouteStep>()
        for (i in 0 until rawSteps.length()) {
            val s = rawSteps.getJSONObject(i)
            val m = s.optJSONObject("maneuver") ?: JSONObject()
            val type = m.optString("type", "continue")
            val mod = m.optString("modifier", "straight")
            val exitNum = m.optInt("exit", 0)
            val rawName = s.optString("name", "").trim()
            val rawRef = s.optString("ref", "").trim()
            val street = when {
                rawName.isNotBlank() && rawRef.isNotBlank() && !rawName.contains(rawRef, ignoreCase = true) -> "$rawRef · $rawName"
                rawName.isNotBlank() -> rawName
                rawRef.isNotBlank() -> rawRef
                else -> ""
            }
            val dist = s.optDouble("distance", 0.0).toInt()
            val loc = m.optJSONArray("location")
            val startPt = if (loc != null && loc.length() >= 2) LatLng(loc.getDouble(1), loc.getDouble(0)) else origin

            // End point of step i is start location of step i+1 (or destination for final step)
            val endPt = if (i + 1 < rawSteps.length()) {
                val nextLoc = rawSteps.getJSONObject(i + 1).optJSONObject("maneuver")?.optJSONArray("location")
                if (nextLoc != null && nextLoc.length() >= 2) LatLng(nextLoc.getDouble(1), nextLoc.getDouble(0)) else destination
            } else {
                destination
            }

            // Use next step's maneuver & road name so the HUD tells you what turn is coming AT THE END of this segment!
            val nextStepObj = if (i + 1 < rawSteps.length()) rawSteps.getJSONObject(i + 1) else null
            val upcomingManeuverObj = nextStepObj?.optJSONObject("maneuver")
            val (maneuverCode, labelVi) = if (upcomingManeuverObj != null) {
                val uType = upcomingManeuverObj.optString("type", "continue")
                val uMod = upcomingManeuverObj.optString("modifier", "")
                val uExit = upcomingManeuverObj.optInt("exit", 0)
                mapOsrmManeuver(uType, uMod, uExit)
            } else {
                "ARRIVE" to "Đến đích"
            }
            val nextStreetRaw = nextStepObj?.let { ns ->
                val nr = ns.optString("ref", "").trim()
                val nn = ns.optString("name", "").trim()
                when {
                    nr.isNotBlank() && nn.isNotBlank() && !nn.contains(nr, ignoreCase = true) -> "$nr · $nn"
                    nn.isNotBlank() -> nn
                    nr.isNotBlank() -> nr
                    else -> ""
                }
            }.orEmpty()
            val displayStreet = nextStreetRaw.ifBlank { street }

            steps.add(
                RouteStep(
                    index = i,
                    maneuver = maneuverCode,
                    instruction = if (displayStreet.isNotBlank()) "$labelVi · $displayStreet" else labelVi,
                    shortLabel = labelVi,
                    streetName = displayStreet,
                    distanceMeters = dist,
                    currentRoadName = street,
                    start = startPt,
                    end = endPt
                )
            )
        }

        return NavRoute(
            destinationName = destinationName,
            distanceMeters = routeObj.optDouble("distance", 0.0).toInt(),
            durationSeconds = routeObj.optDouble("duration", 0.0).toInt(),
            travelMode = travelMode,
            polyline = fullPoly,
            steps = steps
        )
    }

    private fun mapOsrmManeuver(type: String, modifier: String, exit: Int): Pair<String, String> {
        val t = type.lowercase()
        val m = modifier.lowercase()
        if (t == "arrive") return Pair("ARRIVE", "Đến đích")
        if (t == "roundabout" || t == "rotary" || t == "roundabout turn") {
            val lbl = if (exit > 0) "Vòng xuyến $exit" else "Vòng xuyến"
            return Pair("ROUNDABOUT_RIGHT", lbl)
        }
        return when (m) {
            "uturn" -> Pair("UTURN_LEFT", "Quay đầu")
            "sharp left" -> Pair("TURN_SHARP_LEFT", "Rẽ gấp trái")
            "sharp right" -> Pair("TURN_SHARP_RIGHT", "Rẽ gấp phải")
            "left" -> Pair("TURN_LEFT", "Rẽ trái")
            "right" -> Pair("TURN_RIGHT", "Rẽ phải")
            "slight left" -> Pair("TURN_SLIGHT_LEFT", "Chếch trái")
            "slight right" -> Pair("TURN_SLIGHT_RIGHT", "Chếch phải")
            else -> Pair("STRAIGHT", "Đi thẳng")
        }
    }

    private fun searchViaWorker(query: String, bias: LatLng?, cfg: AppSettings): List<PlaceResult> {
        val base = cfg.proxyBaseUrl.trimEnd('/')
        val encodedQ = URLEncoder.encode(query, "UTF-8")
        val biasParams = if (bias != null) "&lat=${bias.lat}&lng=${bias.lng}" else ""
        val body = httpGet(
            URL("$base/search?q=$encodedQ$biasParams"),
            mapOf("X-App-Token" to cfg.appToken, "Accept" to "application/json")
        )
        val arr = JSONObject(body).optJSONArray("results") ?: return emptyList()
        return buildList {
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

    private fun routeViaWorker(
        origin: LatLng,
        destination: LatLng,
        destinationName: String,
        travelMode: String,
        cfg: AppSettings
    ): NavRoute {
        val base = cfg.proxyBaseUrl.trimEnd('/')
        val payload = JSONObject().apply {
            put("origin", JSONObject().put("lat", origin.lat).put("lng", origin.lng))
            put("destination", JSONObject().put("lat", destination.lat).put("lng", destination.lng))
            put("travelMode", travelMode)
        }
        val conn = (URL("$base/route").openConnection() as HttpURLConnection).apply {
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
        if (code !in 200..299) throw IllegalStateException("Worker HTTP $code")

        val json = JSONObject(body)
        val provider = json.optString("provider", "").lowercase()
        if (provider.contains("osrm")) {
            throw IllegalStateException("Skip OSRM proxy fallback so Valhalla motorcycle/auto runs")
        }
        val polyStr = json.optString("encodedPolyline", "")
        val fullPoly = if (polyStr.isNotBlank()) PolylineDecoder.decode(polyStr) else listOf(origin, destination)
        val stepsArr = json.optJSONArray("steps") ?: JSONArray()
        val steps = buildList {
            for (i in 0 until stepsArr.length()) {
                val s = stepsArr.getJSONObject(i)
                val stepPolyStr = s.optString("encodedPolyline", "")
                val stepPoly = if (stepPolyStr.isNotBlank()) PolylineDecoder.decode(stepPolyStr) else emptyList()
                val startObj = s.optJSONObject("start")
                val endObj = s.optJSONObject("end")
                val startLat = s.optDouble("startLat", startObj?.optDouble("lat", 0.0) ?: 0.0)
                val startLng = s.optDouble("startLng", startObj?.optDouble("lng", 0.0) ?: 0.0)
                val resolvedStart = if (kotlin.math.abs(startLat) < 0.001 && kotlin.math.abs(startLng) < 0.001) stepPoly.firstOrNull() ?: if (i == 0) origin else fullPoly.firstOrNull() ?: origin else LatLng(startLat, startLng)
                val endLat = s.optDouble("endLat", endObj?.optDouble("lat", 0.0) ?: 0.0)
                val endLng = s.optDouble("endLng", endObj?.optDouble("lng", 0.0) ?: 0.0)
                val resolvedEnd = if (kotlin.math.abs(endLat) < 0.001 && kotlin.math.abs(endLng) < 0.001) stepPoly.lastOrNull() ?: if (i == stepsArr.length() - 1) (fullPoly.lastOrNull() ?: destination) else fullPoly.getOrNull(((i + 1) * fullPoly.lastIndex) / stepsArr.length().coerceAtLeast(1)) ?: destination else LatLng(endLat, endLng)
                val instr = s.optString("instruction", "Đi thẳng")
                val rawStreet = s.optString("streetName", "").trim()
                val parsedStreet = extractStreetName(rawStreet, instr)
                add(
                    RouteStep(
                        index = s.optInt("index", i),
                        maneuver = s.optString("maneuver", "STRAIGHT"),
                        instruction = instr,
                        shortLabel = s.optString("shortLabel", "Đi thẳng"),
                        streetName = parsedStreet,
                        distanceMeters = s.optInt("distanceMeters", 0),
                        start = resolvedStart,
                        end = resolvedEnd,
                        encodedPolyline = s.optString("encodedPolyline", "")
                    )
                )
            }
        }.let { rawList ->
            // Google Routes steps[i].maneuver is the turn at the START of segment i.
            // Shift by +1 so step[i] displays the UPCOMING turn at the END of segment i (matching OSRM & Google Maps HUD).
            if (rawList.size <= 1) {
                rawList.map { it.copy(maneuver = "ARRIVE", shortLabel = "Đến đích") }
            } else {
                val shifted = mutableListOf<RouteStep>()
                for (idx in rawList.indices) {
                    val cur = rawList[idx]
                    val next = rawList.getOrNull(idx + 1)
                    if (next != null) {
                        val nextIsArrive = next.maneuver.equals("ARRIVE", ignoreCase = true) ||
                            next.shortLabel.contains("Đến đích", ignoreCase = true)
                        shifted.add(
                            cur.copy(
                                index = shifted.size,
                                maneuver = if (nextIsArrive) "ARRIVE" else next.maneuver,
                                shortLabel = if (nextIsArrive) "Đến đích" else next.shortLabel,
                                streetName = next.streetName.ifBlank { cur.streetName },
                                currentRoadName = cur.streetName,
                                instruction = next.instruction.ifBlank { cur.instruction }
                            )
                        )
                        // Skip redundant 0m trailing ARRIVE stub
                        if (nextIsArrive && idx + 1 == rawList.lastIndex && next.distanceMeters <= 15) {
                            break
                        }
                    } else {
                        shifted.add(
                            cur.copy(
                                index = shifted.size,
                                maneuver = "ARRIVE",
                                shortLabel = "Đến đích"
                            )
                        )
                    }
                }
                shifted
            }
        }
        return NavRoute(
            destinationName = destinationName,
            distanceMeters = json.optInt("distanceMeters", 0),
            durationSeconds = json.optInt("durationSeconds", 0),
            travelMode = json.optString("travelMode", travelMode),
            polyline = fullPoly,
            steps = steps
        )
    }

    private fun cleanStreetCandidate(raw: String): String {
        var c = raw.replace(Regex("<[^>]+>"), " ").replace(Regex("\\s+"), " ").trim()
        c = c.replace(Regex("^(?:vào|ra|theo|trên|tại|qua|về hướng|hướng|lối ra(?:\\s+thứ)?\\s+\\d+\\s+vào)\\s+", RegexOption.IGNORE_CASE), "").trim()
        c = c.replace(Regex("\\s+(?:về hướng|đi qua|tiếp tục|tại|vào Đi|rồi).*$", RegexOption.IGNORE_CASE), "").trim()
        if (c.length < 2) return ""
        val lower = c.lowercase()
        if (lower == "đường phía trước" || lower == "vòng xuyến" || lower == "bùng binh" ||
            lower.startsWith("vòng xuyến vào") || lower.startsWith("lối ra") || lower == "đi" || lower == "đi thẳng") {
            return ""
        }
        return c
    }

    private fun extractStreetName(rawStreet: String, instruction: String): String {
        val direct = cleanStreetCandidate(rawStreet)
        if (direct.isNotBlank()) return direct
        val clean = instruction.replace(Regex("<[^>]+>"), " ").replace(Regex("\\s+"), " ").trim()
        if (clean.isBlank()) return ""
        val patterns = listOf(
            Regex("(?:lối ra(?:\\s+thứ)?\\s+\\d+\\s+(?:vào|sang|theo|về hướng)|vào|trên|theo|về hướng|qua)\\s+([^,.;/]+)", RegexOption.IGNORE_CASE),
            Regex("(?:onto|on|toward|via)\\s+([^,.;/]+)", RegexOption.IGNORE_CASE)
        )
        for (rx in patterns) {
            for (m in rx.findAll(clean)) {
                val candidate = cleanStreetCandidate(m.groupValues[1])
                if (candidate.isNotBlank()) return candidate
            }
        }
        return ""
    }

    private fun httpGet(url: URL, headers: Map<String, String>): String {
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 10000
            readTimeout = 18000
            headers.forEach { (k, v) -> setRequestProperty(k, v) }
        }
        val code = conn.responseCode
        val body = readBody(conn, code in 200..299)
        conn.disconnect()
        if (code !in 200..299) throw IllegalStateException("HTTP $code")
        return body
    }

    private fun readBody(conn: HttpURLConnection, success: Boolean): String {
        val stream = (if (success) conn.inputStream else conn.errorStream) ?: return ""
        return BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
    }

    /**
     * Fetches real nearby side streets / branch roads around the route corridor from OpenStreetMap Overpass API.
     * Lightweight, zero API key, cached per route for 100% offline/screen-off E-Ink rendering.
     */
    suspend fun fetchNearbyBranchRoads(
        polyline: List<LatLng>,
        centerHint: LatLng? = null,
        radiusMeters: Int = 600
    ): List<List<LatLng>> = fetchNearbyRoadsWithMeta(polyline, centerHint, radiusMeters).map { it.points }

    suspend fun fetchNearbyRoadsWithMeta(
        polyline: List<LatLng>,
        centerHint: LatLng? = null,
        radiusMeters: Int = 600
    ): List<RoadSegmentMeta> =
        withContext(Dispatchers.IO) {
            val center = centerHint ?: polyline.firstOrNull() ?: return@withContext emptyList()
            val clampedRad = radiusMeters.coerceIn(150, 5500)
            // Cover full minimap diagonals with tighter bbox at small radii for faster Overpass response
            val scale = if (clampedRad <= 1000) 1.20 else 1.45
            val coverMeters = (clampedRad * scale).coerceIn(420.0, 6800.0)
            val degHalfLat = coverMeters / 111132.0
            val cosLat = kotlin.math.cos(Math.toRadians(center.lat)).coerceAtLeast(0.25)
            val degHalfLng = degHalfLat / cosLat
            val s = center.lat - degHalfLat
            val n = center.lat + degHalfLat
            val w = center.lng - degHalfLng
            val e = center.lng + degHalfLng

            val highwayFilter = when {
                clampedRad <= 450 -> "^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|road|pedestrian|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$"
                clampedRad <= 1000 -> "^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|road|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$"
                clampedRad <= 2600 -> "^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|motorway_link|trunk_link|primary_link|secondary_link)$"
                else -> "^(motorway|trunk|primary|secondary|tertiary)$"
            }
            val alleyClause = if (clampedRad <= 450) {
                "way[\"highway\"~\"^(footway|path|track)$\"][\"footway\"!~\"^(sidewalk|crossing)$\"][\"access\"!=\"private\"]($s,$w,$n,$e);"
            } else ""
            val query = "[out:json][timeout:6];(way[\"highway\"~\"$highwayFilter\"]($s,$w,$n,$e);$alleyClause);out tags geom qt;"
            val endpoints = listOf(
                "https://overpass-api.de/api/interpreter",
                "https://overpass.kumi.systems/api/interpreter",
                "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
            )
            // Race all 3 Overpass mirrors in parallel — disconnect losing sockets immediately
            val payload = "data=" + URLEncoder.encode(query, "UTF-8")
            val result = CompletableDeferred<List<RoadSegmentMeta>>()
            val activeConns = java.util.Collections.synchronizedList(mutableListOf<HttpURLConnection>())
            val jobs = endpoints.map { ep ->
                launch(Dispatchers.IO) {
                    var conn: HttpURLConnection? = null
                    try {
                        conn = (URL(ep).openConnection() as HttpURLConnection).apply {
                            requestMethod = "POST"
                            connectTimeout = 2500
                            readTimeout = 5500
                            doOutput = true
                            setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                            setRequestProperty("User-Agent", "EinkNav/1.0 (Android)")
                        }
                        activeConns.add(conn)
                        conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                        if (conn.responseCode in 200..299) {
                            val body = conn.inputStream.bufferedReader().use { it.readText() }
                            val root = JSONObject(body)
                            val elements = root.optJSONArray("elements")
                            if (elements != null) {
                                val roads = ArrayList<RoadSegmentMeta>(minOf(elements.length(), 4000))
                                for (i in 0 until elements.length()) {
                                    if (roads.size >= 4000) break
                                    val el = elements.optJSONObject(i) ?: continue
                                    val geom = el.optJSONArray("geometry") ?: continue
                                    if (geom.length() < 2) continue
                                    val pts = ArrayList<LatLng>(geom.length())
                                    for (j in 0 until geom.length()) {
                                        val pt = geom.optJSONObject(j) ?: continue
                                        pts.add(LatLng(pt.optDouble("lat"), pt.optDouble("lon")))
                                    }
                                    if (pts.size >= 2) {
                                        roads.add(parseRoadMeta(pts, el.optJSONObject("tags")))
                                    }
                                }
                                if (roads.isNotEmpty()) {
                                    result.complete(roads)
                                    return@launch
                                }
                            }
                        }
                    } catch (_: Exception) {
                    } finally {
                        try { conn?.disconnect() } catch (_: Exception) {}
                        if (conn != null) activeConns.remove(conn)
                    }
                }
            }
            val winner = withTimeoutOrNull(6500L) {
                while (!result.isCompleted && jobs.any { it.isActive }) {
                    delay(40L)
                }
                if (result.isCompleted) result.await() else emptyList()
            } ?: emptyList()
            synchronized(activeConns) {
                activeConns.forEach { c -> try { c.disconnect() } catch (_: Exception) {} }
                activeConns.clear()
            }
            jobs.forEach { it.cancel() }
            winner
        }

    private fun parseRoadMeta(pts: List<LatLng>, tags: JSONObject?): RoadSegmentMeta {
        if (tags == null) return RoadSegmentMeta(points = pts)
        val hw = tags.optString("highway", "").lowercase(Locale.ROOT)
        val zoneTraffic = tags.optString("zone:traffic", "").lowercase(Locale.ROOT)
        val srcMax = tags.optString("source:maxspeed", "").lowercase(Locale.ROOT)
        val trafficSign = tags.optString("traffic_sign", "").uppercase(Locale.ROOT)
        val rawMax = tags.optString("maxspeed", "").trim()
        val owTag = tags.optString("oneway", "").lowercase(Locale.ROOT)
        val juncTag = tags.optString("junction", "").lowercase(Locale.ROOT)
        val oneway = owTag == "yes" || owTag == "1" || owTag == "-1" || juncTag == "roundabout" || hw == "motorway" || hw == "motorway_link" || hw == "trunk_link"
        val dualCarriage = tags.optString("dual_carriageway", "").equals("yes", ignoreCase = true)
        val lanes = tags.optString("lanes", "").toIntOrNull() ?: 0

        val inResidential = zoneTraffic.contains("urban") ||
            srcMax.contains("urban") ||
            trafficSign.contains("R.420") ||
            trafficSign.contains("CITY_LIMIT") ||
            hw == "residential" ||
            hw == "living_street"

        var maxSpeed: Int? = parseSpeedNumber(rawMax)
        if (maxSpeed == null && rawMax.isNotEmpty()) {
            val lower = rawMax.lowercase(Locale.ROOT)
            maxSpeed = when {
                lower.contains("urban") -> if (oneway || dualCarriage || lanes >= 4) 60 else 50
                lower.contains("rural") -> 80
                else -> null
            }
        }
        if (maxSpeed == null && inResidential) {
            maxSpeed = if (oneway || dualCarriage || lanes >= 4) 60 else 50
        }
        return RoadSegmentMeta(
            points = pts,
            maxSpeedKmh = maxSpeed,
            inResidentialZone = inResidential,
            roadClass = hw,
            isOneWay = oneway
        )
    }

    private fun parseSpeedNumber(raw: String): Int? {
        if (raw.isBlank()) return null
        val m = Regex("(\\d{2,3})").find(raw) ?: return null
        val v = m.groupValues[1].toIntOrNull() ?: return null
        return if (v in 10..140) v else null
    }

    suspend fun fetchTrafficCameras(
        center: LatLng,
        radiusMeters: Int = 2500
    ): List<io.github.trisanghy.einknav.model.TrafficCamera> = withContext(Dispatchers.IO) {
        val rad = radiusMeters.coerceIn(1000, 4500)
        val degHalfLat = rad / 111132.0
        val cosLat = kotlin.math.cos(Math.toRadians(center.lat)).coerceAtLeast(0.25)
        val degHalfLng = degHalfLat / cosLat
        val s = center.lat - degHalfLat
        val n = center.lat + degHalfLat
        val w = center.lng - degHalfLng
        val e = center.lng + degHalfLng
        val query = "[out:json][timeout:12];(node[\"highway\"=\"speed_camera\"]($s,$w,$n,$e);node[\"enforcement\"~\"^(maxspeed|traffic_signals|red_light)$\"]($s,$w,$n,$e););out tags;"
        val endpoints = listOf(
            "https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
        )
        for (ep in endpoints) {
            try {
                val conn = (URL(ep).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 5000
                    readTimeout = 12000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                    setRequestProperty("User-Agent", "EinkNav/1.0 (Android)")
                }
                val payload = "data=" + URLEncoder.encode(query, "UTF-8")
                conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                if (conn.responseCode in 200..299) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val root = JSONObject(body)
                    val elements = root.optJSONArray("elements") ?: continue
                    val out = ArrayList<io.github.trisanghy.einknav.model.TrafficCamera>(minOf(elements.length(), 100))
                    for (i in 0 until elements.length()) {
                        val el = elements.optJSONObject(i) ?: continue
                        val lat = el.optDouble("lat", Double.NaN)
                        val lon = el.optDouble("lon", Double.NaN)
                        if (lat.isNaN() || lon.isNaN()) continue
                        val tags = el.optJSONObject("tags")
                        val enf = tags?.optString("enforcement", "")?.lowercase(Locale.ROOT) ?: ""
                        val type = if (enf == "traffic_signals" || enf == "red_light") "red_light" else "speed"
                        val spd = tags?.optString("maxspeed", "")?.let { parseSpeedNumber(it) }
                        out.add(io.github.trisanghy.einknav.model.TrafficCamera(LatLng(lat, lon), type, spd))
                    }
                    return@withContext out
                }
            } catch (_: Exception) {
            }
        }
        emptyList()
    }

    suspend fun searchNearbyPoi(
        categoryKey: String,
        center: LatLng,
        radiusMeters: Int = 4500
    ): Result<List<PlaceResult>> = withContext(Dispatchers.IO) {
        val (overpassFilter, fallbackLabel, fallbackQuery) = when (categoryKey) {
            "charging" -> Triple(
                """nwr["amenity"="charging_station"](around:$radiusMeters,${center.lat},${center.lng});""",
                "Trạm sạc xe điện",
                "trạm sạc"
            )
            "fuel" -> Triple(
                """nwr["amenity"="fuel"](around:$radiusMeters,${center.lat},${center.lng});""",
                "Trạm xăng",
                "trạm xăng"
            )
            "food" -> Triple(
                """nwr["amenity"~"^(restaurant|cafe|fast_food)$"](around:$radiusMeters,${center.lat},${center.lng});""",
                "Quán ăn",
                "quán ăn"
            )
            "market" -> Triple(
                """nwr["amenity"="marketplace"](around:$radiusMeters,${center.lat},${center.lng});nwr["shop"~"^(supermarket|convenience)$"](around:$radiusMeters,${center.lat},${center.lng});""",
                "Chợ / Siêu thị",
                "chợ"
            )
            "school" -> Triple(
                """nwr["amenity"~"^(school|university|college|kindergarten)$"](around:$radiusMeters,${center.lat},${center.lng});""",
                "Trường học",
                "trường học"
            )
            else -> Triple(
                """nwr["amenity"="fuel"](around:$radiusMeters,${center.lat},${center.lng});""",
                "Địa điểm gần đây",
                categoryKey
            )
        }
        val query = "[out:json][timeout:10];($overpassFilter);out center 30;"
        val endpoints = listOf(
            "https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
        )
        for (ep in endpoints) {
            try {
                val conn = (URL(ep).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 5000
                    readTimeout = 12000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                    setRequestProperty("User-Agent", "EinkNav/1.0 (Android)")
                }
                val payload = "data=" + URLEncoder.encode(query, "UTF-8")
                conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                if (conn.responseCode in 200..299) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val elements = JSONObject(body).optJSONArray("elements") ?: continue
                    val found = ArrayList<Pair<Double, PlaceResult>>()
                    for (i in 0 until elements.length()) {
                        val el = elements.optJSONObject(i) ?: continue
                        val lat = if (el.has("lat")) el.optDouble("lat", Double.NaN) else el.optJSONObject("center")?.optDouble("lat", Double.NaN) ?: Double.NaN
                        val lng = if (el.has("lon")) el.optDouble("lon", Double.NaN) else el.optJSONObject("center")?.optDouble("lon", Double.NaN) ?: Double.NaN
                        if (lat.isNaN() || lng.isNaN()) continue
                        val tags = el.optJSONObject("tags")
                        val rawName = tags?.optString("name", "")?.trim().orEmpty()
                        val brand = tags?.optString("brand", "")?.trim().orEmpty()
                        val operatorName = tags?.optString("operator", "")?.trim().orEmpty()
                        val name = when {
                            rawName.isNotEmpty() -> rawName
                            brand.isNotEmpty() -> "$fallbackLabel $brand"
                            operatorName.isNotEmpty() -> "$fallbackLabel $operatorName"
                            else -> fallbackLabel
                        }
                        val street = tags?.optString("addr:street", "")?.trim().orEmpty()
                        val house = tags?.optString("addr:housenumber", "")?.trim().orEmpty()
                        val distM = GeoMath.distanceMeters(center, LatLng(lat, lng))
                        val distText = GeoMath.formatDistanceCompact(distM.toInt())
                        val streetFull = listOf(house, street).filter { it.isNotEmpty() }.joinToString(" ")
                        val addr = if (streetFull.isNotEmpty()) "$distText · $streetFull" else "$distText · $fallbackLabel"
                        found.add(distM to PlaceResult(name = name, address = addr, lat = lat, lng = lng, placeId = "osm_${el.optLong("id")}"))
                    }
                    if (found.isNotEmpty()) {
                        val sorted = found.sortedBy { it.first }.take(12).map { it.second }
                        return@withContext Result.success(sorted)
                    }
                }
            } catch (_: Exception) {
            }
        }
        searchPlaces(fallbackQuery, center)
    }
}
