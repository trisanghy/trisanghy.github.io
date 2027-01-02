package io.github.trisanghy.einknav.net

import android.content.Context
import io.github.trisanghy.einknav.model.LatLng
import io.github.trisanghy.einknav.model.RoadSegmentMeta
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.LinkedHashMap
import kotlin.math.floor

/**
 * Persistent grid-cell cache for nearby minimap roads (100% free, offline-friendly).
 * Smart weekly purge:
 * - Infrequent cells (hits < 3) expire and are deleted after 7 days without access.
 * - Frequent cells (hits >= 3, e.g. home/work) stay cached up to 30 days.
 */
class NearbyRoadCache(context: Context) {
    private data class CacheEntry(
        val key: String,
        val createdMs: Long,
        var lastAccessMs: Long,
        var hits: Int,
        val roads: List<RoadSegmentMeta>
    )

    private val dir = File(context.cacheDir, "road_cache_v1").apply { mkdirs() }
    private val metaFile = File(dir, "_index.json")
    private val ramCache = object : LinkedHashMap<String, CacheEntry>(24, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, CacheEntry>?): Boolean {
            return size > MAX_RAM_CELLS
        }
    }
    private val lock = Any()
    @Volatile private var lastPruneMs: Long = 0L

    companion object {
        private const val CELL_DEG = 0.005 // ~550m grid
        private const val SEVEN_DAYS_MS = 7L * 24L * 60L * 60L * 1000L
        private const val THIRTY_DAYS_MS = 30L * 24L * 60L * 60L * 1000L
        private const val PRUNE_INTERVAL_MS = 6L * 60L * 60L * 1000L
        private const val FREQUENT_HIT_THRESHOLD = 3
        private const val MAX_DISK_CELLS = 120
        private const val MAX_RAM_CELLS = 24
    }

    private fun tierFor(radiusMeters: Int): Int = when {
        radiusMeters <= 1000 -> 0
        radiusMeters <= 2600 -> 1
        else -> 2
    }

    private fun cellKey(pos: LatLng, radiusMeters: Int): String {
        val latCell = floor(pos.lat / CELL_DEG).toInt()
        val lngCell = floor(pos.lng / CELL_DEG).toInt()
        return "${latCell}_${lngCell}_t${tierFor(radiusMeters)}"
    }

    fun get(pos: LatLng, radiusMeters: Int): List<RoadSegmentMeta>? {
        val now = System.currentTimeMillis()
        maybePrune(now)
        val key = cellKey(pos, radiusMeters)
        synchronized(lock) {
            ramCache[key]?.let { entry ->
                val ttl = if (entry.hits >= FREQUENT_HIT_THRESHOLD) THIRTY_DAYS_MS else SEVEN_DAYS_MS
                if (now - entry.lastAccessMs <= ttl && entry.roads.isNotEmpty()) {
                    entry.hits += 1
                    entry.lastAccessMs = now
                    saveMetaQuietly(entry)
                    return entry.roads
                }
            }
        }
        val file = File(dir, "$key.json")
        if (!file.exists()) return null
        return try {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            val createdMs = root.optLong("c", now)
            val lastAccessMs = root.optLong("a", createdMs)
            val hits = root.optInt("h", 1)
            val ttl = if (hits >= FREQUENT_HIT_THRESHOLD) THIRTY_DAYS_MS else SEVEN_DAYS_MS
            if (now - lastAccessMs > ttl) {
                file.delete()
                return null
            }
            val arr = root.optJSONArray("r") ?: return null
            val roads = ArrayList<RoadSegmentMeta>(arr.length())
            for (i in 0 until arr.length()) {
                val item = arr.optJSONArray(i) ?: continue
                if (item.length() < 5) continue
                val maxSpd = if (item.isNull(0)) null else item.optInt(0)
                val inRes = item.optInt(1, 0) == 1
                val rc = item.optString(2, "")
                val oneWay = item.optInt(3, 0) == 1
                val coords = item.optJSONArray(4) ?: continue
                val pts = ArrayList<LatLng>(coords.length() / 2)
                var j = 0
                while (j + 1 < coords.length()) {
                    pts.add(LatLng(coords.optDouble(j), coords.optDouble(j + 1)))
                    j += 2
                }
                if (pts.size >= 2) {
                    roads.add(RoadSegmentMeta(pts, maxSpd, inRes, rc, oneWay))
                }
            }
            if (roads.isEmpty()) return null
            val entry = CacheEntry(key, createdMs, now, hits + 1, roads)
            synchronized(lock) { ramCache[key] = entry }
            saveMetaQuietly(entry)
            roads
        } catch (_: Exception) {
            try { file.delete() } catch (_: Exception) {}
            null
        }
    }

    fun put(pos: LatLng, radiusMeters: Int, roads: List<RoadSegmentMeta>) {
        if (roads.isEmpty()) return
        val now = System.currentTimeMillis()
        val key = cellKey(pos, radiusMeters)
        val prev = synchronized(lock) { ramCache[key] }
        val entry = CacheEntry(
            key = key,
            createdMs = prev?.createdMs ?: now,
            lastAccessMs = now,
            hits = (prev?.hits ?: 0) + 1,
            roads = roads
        )
        synchronized(lock) { ramCache[key] = entry }
        try {
            val root = JSONObject()
            root.put("c", entry.createdMs)
            root.put("a", entry.lastAccessMs)
            root.put("h", entry.hits)
            val arr = JSONArray()
            for (r in roads) {
                val item = JSONArray()
                if (r.maxSpeedKmh != null) item.put(r.maxSpeedKmh) else item.put(JSONObject.NULL)
                item.put(if (r.inResidentialZone) 1 else 0)
                item.put(r.roadClass)
                item.put(if (r.isOneWay) 1 else 0)
                val coords = JSONArray()
                for (p in r.points) {
                    coords.put(p.lat)
                    coords.put(p.lng)
                }
                item.put(coords)
                arr.put(item)
            }
            root.put("r", arr)
            val tmp = File(dir, "$key.tmp")
            val dst = File(dir, "$key.json")
            tmp.writeText(root.toString(), Charsets.UTF_8)
            tmp.renameTo(dst)
            saveMetaQuietly(entry)
            maybePrune(now)
        } catch (_: Exception) {
        }
    }

    private fun loadIndex(): JSONObject {
        return try {
            if (metaFile.exists()) JSONObject(metaFile.readText(Charsets.UTF_8)) else JSONObject()
        } catch (_: Exception) {
            JSONObject()
        }
    }

    private fun saveMetaQuietly(entry: CacheEntry) {
        try {
            val idx = loadIndex()
            val row = JSONObject()
            row.put("a", entry.lastAccessMs)
            row.put("h", entry.hits)
            idx.put(entry.key, row)
            metaFile.writeText(idx.toString(), Charsets.UTF_8)
        } catch (_: Exception) {
        }
    }

    private fun maybePrune(now: Long) {
        if (now - lastPruneMs < PRUNE_INTERVAL_MS) return
        lastPruneMs = now
        try {
            val idx = loadIndex()
            val keys = ArrayList<String>()
            val it = idx.keys()
            while (it.hasNext()) keys.add(it.next())
            data class Row(val key: String, val lastAccessMs: Long, val hits: Int)
            val alive = ArrayList<Row>()
            for (k in keys) {
                val f = File(dir, "$k.json")
                val row = idx.optJSONObject(k)
                if (!f.exists() || row == null) {
                    idx.remove(k)
                    continue
                }
                val a = row.optLong("a", 0L)
                val h = row.optInt("h", 0)
                val ttl = if (h >= FREQUENT_HIT_THRESHOLD) THIRTY_DAYS_MS else SEVEN_DAYS_MS
                if (now - a > ttl) {
                    f.delete()
                    idx.remove(k)
                    synchronized(lock) { ramCache.remove(k) }
                } else {
                    alive.add(Row(k, a, h))
                }
            }
            if (alive.size > MAX_DISK_CELLS) {
                alive.sortWith(compareBy<Row> { it.hits >= FREQUENT_HIT_THRESHOLD }.thenBy { it.lastAccessMs })
                val toDrop = alive.size - MAX_DISK_CELLS
                for (i in 0 until toDrop) {
                    val drop = alive[i]
                    File(dir, "${drop.key}.json").delete()
                    idx.remove(drop.key)
                    synchronized(lock) { ramCache.remove(drop.key) }
                }
            }
            metaFile.writeText(idx.toString(), Charsets.UTF_8)
        } catch (_: Exception) {
        }
    }
}
