package io.github.trisanghy.einknav.update

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.github.trisanghy.einknav.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL

data class ReleaseUpdateInfo(
    val version: String,
    val tagName: String,
    val apkDownloadUrl: String,
    val apkSizeBytes: Long
)

sealed class UpdateProgress {
    data object Idle : UpdateProgress()
    data class Checking(val message: String = "Đang kiểm tra bản mới...") : UpdateProgress()
    data class UpToDate(val currentVersion: String) : UpdateProgress()
    data class Downloading(val version: String, val percent: Int) : UpdateProgress()
    data class ReadyToInstall(val version: String, val apkFile: File) : UpdateProgress()
    data class NeedsInstallPermission(val version: String, val apkFile: File) : UpdateProgress()
    data class Error(val message: String) : UpdateProgress()
}

/**
 * Fast In-App Self-Updater:
 * - Checks CDN android-latest.json on app startup & automatically downloads APK (< 10s).
 * - Immediately triggers the Android Package Installer with FileProvider URI (same permanent signature!).
 */
object SelfUpdater {
    private val LATEST_JSON_URL = listOf("https://github.com", "trisanghy/trisanghy.github.io", "releases", "download", "eink-nav-latest", "android-latest.json").joinToString("/")
    private const val TAG_PREFIX = "eink-nav-v"
    private const val APK_ASSET_NAME = "eink-nav-android.apk"
    private const val PREFS_NAME = "eink_nav_updater"
    private const val KEY_AUTO_UPDATE = "auto_update_enabled"

    @Volatile
    private var cachedEtag: String? = null

    fun isAutoUpdateEnabled(context: Context): Boolean {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_AUTO_UPDATE, true)
    }

    fun setAutoUpdateEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_AUTO_UPDATE, enabled)
            .apply()
    }

    /**
     * Compare two semver strings (e.g. "1.0.4" vs "1.0.3"). Returns > 0 if remote > local.
     */
    fun compareSemver(remote: String, local: String): Int {
        val r = remote.removePrefix("v").split(".").map { it.toIntOrNull() ?: 0 }
        val l = local.removePrefix("v").split(".").map { it.toIntOrNull() ?: 0 }
        val maxLen = maxOf(r.size, l.size)
        for (i in 0 until maxLen) {
            val rv = r.getOrElse(i) { 0 }
            val lv = l.getOrElse(i) { 0 }
            if (rv != lv) return rv - lv
        }
        return 0
    }

    /**
     * Parse CDN android-latest.json object or legacy GitHub releases JSON array
     * and return the newest eink-nav-v* release > currentVersion.
     */
    fun findNewestApkRelease(releasesJson: String, currentVersion: String): ReleaseUpdateInfo? {
        val trimmed = releasesJson.trim()
        if (trimmed.startsWith("{")) {
            val obj = JSONObject(trimmed)
            val ver = obj.optString("version", "").removePrefix("v").trim()
            val tag = obj.optString("tagName", "")
            val apkUrl = obj.optString("apkDownloadUrl", "")
            val apkSize = obj.optLong("apkSizeBytes", 0L)
            return if (compareSemver(ver, currentVersion) > 0 && apkUrl.isNotBlank()) {
                ReleaseUpdateInfo(ver, tag, apkUrl, apkSize)
            } else {
                null
            }
        }
        if (!trimmed.startsWith("[")) return null
        val arr = JSONArray(trimmed)
        var best: ReleaseUpdateInfo? = null
        for (i in 0 until arr.length()) {
            val rel = arr.getJSONObject(i)
            if (rel.optBoolean("draft", false)) continue
            val tag = rel.optString("tag_name", "")
            if (!tag.startsWith(TAG_PREFIX)) continue
            val ver = tag.removePrefix(TAG_PREFIX).trim()
            if (compareSemver(ver, currentVersion) <= 0) continue

            val assets = rel.optJSONArray("assets") ?: continue
            var apkUrl = ""
            var apkSize = 0L
            for (j in 0 until assets.length()) {
                val a = assets.getJSONObject(j)
                if (a.optString("name") == APK_ASSET_NAME) {
                    apkUrl = a.optString("browser_download_url", "")
                    apkSize = a.optLong("size", 0L)
                    break
                }
            }
            if (apkUrl.isBlank()) continue
            if (best == null || compareSemver(ver, best.version) > 0) {
                best = ReleaseUpdateInfo(ver, tag, apkUrl, apkSize)
            }
        }
        return best
    }

    suspend fun checkAndAutoDownload(
        context: Context,
        forceFresh: Boolean = false,
        onProgress: (UpdateProgress) -> Unit
    ): UpdateProgress = withContext(Dispatchers.IO) {
        val currentVersion = BuildConfig.VERSION_NAME
        onProgress(UpdateProgress.Checking())

        val latest = try {
            val baseUrl = if (forceFresh) {
                "$LATEST_JSON_URL?t=${System.currentTimeMillis()}"
            } else {
                LATEST_JSON_URL
            }
            var currentUrl = baseUrl
            var activeConn: HttpURLConnection? = null
            for (hop in 0..5) {
                val c = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = false
                    connectTimeout = 5000
                    readTimeout = 6000
                    setRequestProperty("Accept", "application/json")
                    setRequestProperty("User-Agent", "EinkNav-Android/$currentVersion")
                    if (hop == 0 && !forceFresh && !cachedEtag.isNullOrBlank()) {
                        setRequestProperty("If-None-Match", cachedEtag)
                    }
                }
                val rc = c.responseCode
                if (rc == 301 || rc == 302 || rc == 303 || rc == 307 || rc == 308) {
                    val next = c.getHeaderField("Location")
                    c.disconnect()
                    if (next.isNullOrBlank()) {
                        val err = UpdateProgress.Error("Không kiểm tra được bản mới (Redirect rỗng)")
                        onProgress(err)
                        return@withContext err
                    }
                    currentUrl = next
                } else {
                    activeConn = c
                    break
                }
            }
            val conn = activeConn
            if (conn == null) {
                val err = UpdateProgress.Error("Không kiểm tra được bản mới (Quá nhiều redirect)")
                onProgress(err)
                return@withContext err
            }
            val code = conn.responseCode
            if (code == HttpURLConnection.HTTP_NOT_MODIFIED) {
                conn.disconnect()
                val ok = UpdateProgress.UpToDate(currentVersion)
                onProgress(ok)
                return@withContext ok
            }
            val newEtag = conn.getHeaderField("ETag")
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.let { BufferedReader(InputStreamReader(it, Charsets.UTF_8)).use { r -> r.readText() } } ?: ""
            conn.disconnect()
            if (code !in 200..299) {
                val err = UpdateProgress.Error("Không kiểm tra được bản mới (HTTP $code)")
                onProgress(err)
                return@withContext err
            }
            if (!newEtag.isNullOrBlank()) cachedEtag = newEtag
            findNewestApkRelease(body, currentVersion)
        } catch (e: Exception) {
            val err = UpdateProgress.Error("Không kết nối được GitHub: ${e.message}")
            onProgress(err)
            return@withContext err
        }

        if (latest == null) {
            val ok = UpdateProgress.UpToDate(currentVersion)
            onProgress(ok)
            return@withContext ok
        }

        // Clear ETag when an update is found so future checks stay fresh if user cancels install
        cachedEtag = null

        // Auto-download immediately into cache/updates/
        val updatesDir = File(context.cacheDir, "updates").apply { mkdirs() }
        val targetFile = File(updatesDir, "eink-nav-v${latest.version}.apk")
        val tmpFile = File(updatesDir, "eink-nav-v${latest.version}.apk.part")

        // Reuse already downloaded complete APK if size matches
        if (!targetFile.exists() || (latest.apkSizeBytes > 0 && targetFile.length() != latest.apkSizeBytes)) {
            onProgress(UpdateProgress.Downloading(latest.version, 0))
            try {
                downloadWithRedirects(latest.apkDownloadUrl, tmpFile, latest.apkSizeBytes) { pct ->
                    onProgress(UpdateProgress.Downloading(latest.version, pct))
                }
                if (targetFile.exists()) targetFile.delete()
                tmpFile.renameTo(targetFile)
            } catch (e: Exception) {
                tmpFile.delete()
                val err = UpdateProgress.Error("Tải bản v${latest.version} thất bại: ${e.message}")
                onProgress(err)
                return@withContext err
            }
        }

        val state = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
            UpdateProgress.NeedsInstallPermission(latest.version, targetFile)
        } else {
            UpdateProgress.ReadyToInstall(latest.version, targetFile)
        }
        onProgress(state)
        state
    }

    private fun downloadWithRedirects(
        startUrl: String,
        dest: File,
        expectedSize: Long,
        onPercent: (Int) -> Unit
    ) {
        var currentUrl = startUrl
        var conn: HttpURLConnection? = null
        for (hop in 0..5) {
            val c = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 7000
                readTimeout = 15000
                setRequestProperty("User-Agent", "EinkNav-Android/${BuildConfig.VERSION_NAME}")
            }
            val code = c.responseCode
            if (code in 300..399) {
                val next = c.getHeaderField("Location")
                c.disconnect()
                if (next.isNullOrBlank()) throw IllegalStateException("Redirect rỗng")
                currentUrl = next
            } else {
                conn = c
                break
            }
        }
        val activeConn = conn ?: throw IllegalStateException("Quá nhiều redirect")
        try {
            if (activeConn.responseCode !in 200..299) {
                throw IllegalStateException("HTTP ${activeConn.responseCode}")
            }
            val total = activeConn.contentLengthLong.takeIf { it > 0 } ?: expectedSize
            var downloaded = 0L
            var lastPct = -1
            activeConn.inputStream.use { input ->
                FileOutputStream(dest).use { out ->
                    val buf = ByteArray(16 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        out.write(buf, 0, n)
                        downloaded += n
                        if (total > 0) {
                            val pct = ((downloaded * 100) / total).toInt().coerceIn(0, 100)
                            if (pct != lastPct) {
                                lastPct = pct
                                onPercent(pct)
                            }
                        }
                    }
                }
            }
            onPercent(100)
        } finally {
            activeConn.disconnect()
        }
    }

    fun launchApkInstaller(context: Context, apkFile: File) {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    fun openInstallPermissionSettings(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }
    }
}
