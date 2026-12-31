package io.github.trisanghy.einknav

import io.github.trisanghy.einknav.epd.EpdCodec
import io.github.trisanghy.einknav.model.LatLng
import io.github.trisanghy.einknav.nav.GeoMath
import io.github.trisanghy.einknav.nav.NavRefreshScheduler
import io.github.trisanghy.einknav.nav.OffRouteDetector
import io.github.trisanghy.einknav.nav.PolylineDecoder
import org.junit.Assert.*
import org.junit.Test

class EpdCodecAndGeoTest {

    @Test
    fun rleRoundTripAndMtuChunks() {
        val raw = ByteArray(4000) { i ->
            if (i % 40 < 30) 0xFF.toByte() else (i and 0xFF).toByte()
        }
        val compressed = EpdCodec.rleCompress(raw)
        assertTrue(compressed.size < raw.size)
        assertArrayEquals(raw, EpdCodec.rleDecompress(compressed))

        val batch = EpdCodec.buildWriteImagePackets(raw, mtu = 244, rleSupport = true)
        assertTrue(batch.usedRle)
        assertEquals(EpdCodec.CMD_WRITE_IMG, batch.packets[0][0])
        assertEquals(0x06.toByte(), batch.packets[0][1])
        batch.packets.forEach { assertTrue(it.size <= 244) }

        val rawBwBatch = EpdCodec.buildWriteImagePackets(raw, mtu = 244, rleSupport = false, isBlack = true)
        assertFalse(rawBwBatch.usedRle)
        assertEquals(0x0F.toByte(), rawBwBatch.packets[0][1]) // Pre-RLE BW RAM1 begin
        assertEquals(0xFF.toByte(), rawBwBatch.packets[1][1]) // Pre-RLE BW RAM1 cont

        val rawRedBatch = EpdCodec.buildWriteImagePackets(raw, mtu = 244, rleSupport = false, isBlack = false)
        assertEquals(0x00.toByte(), rawRedBatch.packets[0][1]) // Pre-RLE RED RAM2 begin
        assertEquals(0xF0.toByte(), rawRedBatch.packets[1][1]) // Pre-RLE RED RAM2 cont

        val rleRedBatch = EpdCodec.buildWriteImagePackets(raw, mtu = 244, rleSupport = true, isBlack = false)
        assertEquals(0x07.toByte(), rleRedBatch.packets[0][1]) // RLE RED RAM2 begin (0x01|0x02|0x04)
    }

    @Test
    fun pack250x128RotatesTo4000Bytes() {
        val pixels = IntArray(250 * 128) { 0xFFFFFFFF.toInt() }
        val packed = EpdCodec.packArgbTo1BitBw(pixels, 250, 128, rotationDeg = 90)
        assertEquals(4000, packed.size)
        assertEquals(0xFF.toByte(), packed[0])
    }

    @Test
    fun polylineDecoderAndOffRouteDetectorWork() {
        val pts = PolylineDecoder.decode("_p~iF~ps|U_ulLnnqC_mqNvxq`@")
        assertEquals(3, pts.size)
        assertEquals(38.5, pts[0].lat, 0.001)
        assertEquals(-120.2, pts[0].lng, 0.001)

        val detector = OffRouteDetector(thresholdMeters = 40.0, sustainedMs = 5000L)
        assertFalse(detector.update(55.0, 1000L))
        assertFalse(detector.update(55.0, 5000L))
        assertTrue(detector.update(55.0, 6100L))
    }

    @Test
    fun refreshSchedulerInsertsPeriodicAntiGhostFullRefresh() {
        val sched = NavRefreshScheduler(preferPartial = true, fullRefreshEveryN = 5)
        // Initial frame -> Full
        assertTrue(sched.evaluate(0, 600, 30, false, 1000L).fullRefresh)
        // 5 stepped updates while far from turn -> Partial distance-only (left map stays frozen!)
        var now = 4000L
        val dists = listOf(500, 400, 300, 200, 150)
        for (d in dists) {
            val dec = sched.evaluate(0, d, 30, false, now)
            assertTrue(dec.shouldSend)
            assertFalse(dec.fullRefresh)
            assertFalse(dec.updateMap)
            now += 3000L
        }
        // 6th partial attempt triggers anti-ghost Full Refresh (and refreshes map)
        val clean = sched.evaluate(0, 90, 30, false, now)
        assertTrue(clean.shouldSend)
        assertTrue(clean.fullRefresh)
        assertTrue(clean.updateMap)
        assertEquals("150m", GeoMath.formatDistanceCompact(148))
    }

    @Test
    fun gmapsNotificationParserExtractsVietnameseDistanceRoadAndManeuver() {
        val parsed = io.github.trisanghy.einknav.service.GoogleMapsNotificationListener.parseNotificationText(
            title = "150 m",
            text = "Rẽ phải vào Đường Trần Hưng Đạo",
            subText = "12 phút · 3,4 km · 16:15"
        )
        assertNotNull(parsed)
        assertEquals("150m", parsed!!.distanceText)
        assertEquals(150, parsed.distanceMetersEstimate)
        assertEquals("TURN_RIGHT", parsed.inferredManeuver)
        assertEquals("Rẽ phải vào Đường Trần Hưng Đạo", parsed.roadOrInstruction)
        assertEquals("12 phút · 3,4 km · 16:15", parsed.etaSubtext)
    }

    @Test
    fun selfUpdaterDetectsNewerRelease() {
        assertTrue(io.github.trisanghy.einknav.update.SelfUpdater.compareSemver("1.0.4", "1.0.3") > 0)
        assertEquals(0, io.github.trisanghy.einknav.update.SelfUpdater.compareSemver("1.0.3", "1.0.3"))
        assertTrue(io.github.trisanghy.einknav.update.SelfUpdater.compareSemver("1.0.2", "1.0.3") < 0)

        val sampleJson = """
            [
              {"tag_name": "xiaoxin-kbd-light-v1.0.9", "draft": false, "assets": [{"name": "eink-nav-android.apk", "browser_download_url": "https://wrong", "size": 100}]},
              {"tag_name": "eink-nav-v1.0.3", "draft": false, "assets": [{"name": "eink-nav-android.apk", "browser_download_url": "https://example.com/103.apk", "size": 4800000}]},
              {"tag_name": "eink-nav-v1.0.5", "draft": false, "assets": [{"name": "eink-nav-android.apk", "browser_download_url": "https://example.com/105.apk", "size": 4900000}]}
            ]
        """.trimIndent()
        val found = io.github.trisanghy.einknav.update.SelfUpdater.findNewestApkRelease(sampleJson, "1.0.3")
        assertNotNull(found)
        assertEquals("1.0.5", found!!.version)
        assertEquals("https://example.com/105.apk", found.apkDownloadUrl)
    }
}
