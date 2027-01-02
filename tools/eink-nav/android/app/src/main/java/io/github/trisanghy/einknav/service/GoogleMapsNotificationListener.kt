package io.github.trisanghy.einknav.service

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Icon
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

data class GmapsNotificationData(
    val distanceText: String,
    val distanceMetersEstimate: Int,
    val roadOrInstruction: String,
    val etaSubtext: String,
    val inferredManeuver: String,
    val turnIconBitmap: Bitmap?
)

/**
 * Intercepts live turn-by-turn ongoing notifications from the official Google Maps Android app
 * (com.google.android.apps.maps) — $0 API cost, full Vietnam motorbike & traffic support!
 */
class GoogleMapsNotificationListener : NotificationListenerService() {

    companion object {
        private const val GMAPS_PKG = "com.google.android.apps.maps"

        @Volatile
        var pendingGmapsData: GmapsNotificationData? = null

        @Volatile
        var lastDebugStatus: String = "Chưa nhận thông báo nào từ Google Maps"

        @Volatile
        var isListenerBound: Boolean = false

        @Volatile
        var instance: GoogleMapsNotificationListener? = null

        fun isEnabled(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners"
            ) ?: return false
            val target = ComponentName(context, GoogleMapsNotificationListener::class.java).flattenToString()
            return enabled.contains(target) || enabled.contains(context.packageName)
        }

        fun requestRebindIfEnabled(context: Context) {
            if (!isEnabled(context)) return
            val cur = instance
            if (cur != null && isListenerBound) {
                cur.scanActiveNow()
                return
            }
            runCatching {
                val cn = ComponentName(context, GoogleMapsNotificationListener::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    requestRebind(cn)
                }
                if (lastDebugStatus.startsWith("Chưa nhận")) {
                    lastDebugStatus = "Chưa bind listener (đã gọi requestRebind)"
                }
            }.onFailure { err ->
                lastDebugStatus = "Lỗi requestRebind: ${err.message?.take(48)}"
            }
        }

        /**
         * Pure parser exposed for JUnit testing across Vietnamese & English Google Maps formats.
         */
        fun parseNotificationText(
            title: String,
            text: String,
            subText: String,
            forceAcceptNav: Boolean = false
        ): GmapsNotificationData? {
            val cleanTitle = title.replace("\u00A0", " ").trim()
            val cleanText = text.replace("\u00A0", " ").trim()
            val cleanSub = subText.replace("\u00A0", " ").trim()
            if (cleanTitle.isBlank() && cleanText.isBlank()) return null

            // Ignore non-navigation Google Maps notifications (e.g., review prompts, photo alerts)
            val distRegex = Regex("(\\d+(?:[.,]\\d+)?)\\s*(km|m|mét|mi|ft)\\b", RegexOption.IGNORE_CASE)
            val titleDist = distRegex.find(cleanTitle)
            val textDist = distRegex.find(cleanText)
            val match = titleDist ?: textDist

            // Must look like a navigation notification (structural CATEGORY_NAVIGATION/turn-icon OR distance OR maneuver keyword OR ETA/nav subtext)
            val inferred = inferManeuverFromText("$cleanTitle $cleanText")
            val navSubRegex = Regex("(đến nơi|dự kiến|giờ|phút|hr|min|eta|arriving|arrival|gmt|·|\\b\\d{1,2}:\\d{2}\\b)", RegexOption.IGNORE_CASE)
            val hasNavSub = cleanSub.isNotBlank() && navSubRegex.containsMatchIn(cleanSub)
            if (!forceAcceptNav && match == null && inferred == "UNKNOWN" && !hasNavSub) {
                return null
            }

            val distanceText: String
            val distanceMeters: Int
            if (match != null) {
                val rawNum = match.groupValues[1].replace(",", ".").toDoubleOrNull() ?: 0.0
                val unit = match.groupValues[2].lowercase()
                distanceMeters = when (unit) {
                    "km" -> (rawNum * 1000.0).toInt()
                    "mi" -> (rawNum * 1609.0).toInt()
                    "ft" -> (rawNum * 0.3048).toInt()
                    else -> rawNum.toInt()
                }
                distanceText = if (unit == "km") {
                    String.format("%.1fkm", rawNum).replace(".0km", "km")
                } else {
                    "${distanceMeters}m"
                }
            } else {
                distanceMeters = 0
                distanceText = "NGAY"
            }

            // Extract clean street/instruction text (prefer the line that is NOT just the distance)
            val roadLine = when {
                cleanText.isNotBlank() && titleDist != null -> cleanText
                cleanTitle.isNotBlank() && titleDist == null -> cleanTitle
                cleanText.isNotBlank() -> cleanText.replace(distRegex, "").trim(' ', '-', '·', ':')
                else -> cleanTitle.replace(distRegex, "").trim(' ', '-', '·', ':')
            }.ifBlank { maneuverLabelVi(if (inferred == "UNKNOWN") "STRAIGHT" else inferred) }

            return GmapsNotificationData(
                distanceText = distanceText,
                distanceMetersEstimate = distanceMeters,
                roadOrInstruction = roadLine,
                etaSubtext = cleanSub,
                inferredManeuver = if (inferred == "UNKNOWN") "STRAIGHT" else inferred,
                turnIconBitmap = null
            )
        }

        fun inferManeuverFromText(raw: String): String {
            val s = raw.lowercase()
            return when {
                s.contains("quay đầu") || s.contains("u-turn") || s.contains("uturn") || s.contains("đi ngược lại") -> "UTURN_LEFT"
                s.contains("vòng xuyến") || s.contains("vòng xoay") || s.contains("bùng binh") ||
                    s.contains("nút giao vòng") || s.contains("lối ra thứ") || s.contains("roundabout") ||
                    s.contains("rotary") || s.contains("traffic circle") || s.contains("take exit") -> "ROUNDABOUT_RIGHT"
                s.contains("rẽ gấp trái") || s.contains("rẽ gắt trái") || s.contains("ngoặt trái") ||
                    s.contains("ngoặt gắt trái") || s.contains("sharp left") -> "TURN_SHARP_LEFT"
                s.contains("rẽ gấp phải") || s.contains("rẽ gắt phải") || s.contains("ngoặt phải") ||
                    s.contains("ngoặt gắt phải") || s.contains("sharp right") -> "TURN_SHARP_RIGHT"
                s.contains("chếch trái") || s.contains("rẽ nhẹ trái") || s.contains("bám trái") ||
                    s.contains("giữ làn trái") || s.contains("đi làn trái") || s.contains("sang làn trái") ||
                    s.contains("phía trái") || s.contains("nhánh trái") || s.contains("slight left") ||
                    s.contains("keep left") || s.contains("bear left") || s.contains("stay left") ||
                    s.contains("left lane") || s.contains("fork left") || s.contains("ramp left") ||
                    s.contains("exit left") -> "TURN_SLIGHT_LEFT"
                s.contains("chếch phải") || s.contains("rẽ nhẹ phải") || s.contains("bám phải") ||
                    s.contains("giữ làn phải") || s.contains("đi làn phải") || s.contains("sang làn phải") ||
                    s.contains("phía phải") || s.contains("nhánh phải") || s.contains("slight right") ||
                    s.contains("keep right") || s.contains("bear right") || s.contains("stay right") ||
                    s.contains("right lane") || s.contains("fork right") || s.contains("ramp right") ||
                    s.contains("exit right") -> "TURN_SLIGHT_RIGHT"
                s.contains("rẽ trái") || s.contains("quẹo trái") || s.contains("sang trái") ||
                    s.contains("bên trái") || s.contains("turn left") || s.contains("left onto") ||
                    s.contains("left toward") || s.contains("on the left") || Regex("\\bleft\\b").containsMatchIn(s) -> "TURN_LEFT"
                s.contains("rẽ phải") || s.contains("quẹo phải") || s.contains("sang phải") ||
                    s.contains("bên phải") || s.contains("turn right") || s.contains("right onto") ||
                    s.contains("right toward") || s.contains("on the right") || Regex("\\bright\\b").containsMatchIn(s) -> "TURN_RIGHT"
                s.contains("đích") || s.contains("đến nơi") || s.contains("đã đến") ||
                    s.contains("điểm đến") || s.contains("về đến") || s.contains("arrive") ||
                    s.contains("destination") -> "ARRIVE"
                s.contains("đi thẳng") || s.contains("tiếp tục") || s.contains("hướng về") ||
                    s.contains("về hướng") || s.contains("theo hướng") || s.contains("khởi hành") ||
                    s.contains("đi theo") || s.contains("đi dọc") || s.contains("đi qua") ||
                    s.contains("nhập làn") || s.contains("hợp nhất") || s.contains("nhập vào") ||
                    s.contains("đi vào") || s.contains("vào đường") || s.contains("vào cao tốc") ||
                    s.contains("lên cầu") || s.contains("qua cầu") || s.contains("qua hầm") ||
                    s.contains("chui hầm") || s.contains("tính lại") || s.contains("tìm đường") ||
                    s.contains("head ") || s.contains("toward") || s.contains("continue") ||
                    s.contains("proceed") || s.contains("follow") || s.contains("stay on") ||
                    s.contains("merge") || s.contains("straight") || s.contains("rerout") ||
                    s.contains("recalculat") -> "STRAIGHT"
                else -> "UNKNOWN"
            }
        }

        fun maneuverLabelVi(maneuver: String): String = when (maneuver) {
            "TURN_RIGHT" -> "Rẽ phải"
            "TURN_LEFT" -> "Rẽ trái"
            "TURN_SLIGHT_RIGHT" -> "Chếch phải"
            "TURN_SLIGHT_LEFT" -> "Chếch trái"
            "TURN_SHARP_RIGHT" -> "Rẽ gấp phải"
            "TURN_SHARP_LEFT" -> "Rẽ gấp trái"
            "UTURN_LEFT", "UTURN_RIGHT" -> "Quay đầu"
            "ROUNDABOUT_RIGHT", "ROUNDABOUT_LEFT" -> "Vòng xuyến"
            "ARRIVE" -> "Đến đích"
            else -> "Đi thẳng"
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        instance = this
        isListenerBound = true
        scanActiveNow()
    }

    fun scanActiveNow() {
        runCatching {
            val mapsNotifs = activeNotifications?.filter { it?.packageName == GMAPS_PKG }.orEmpty()
            if (mapsNotifs.isNotEmpty() || lastDebugStatus.startsWith("Chưa")) {
                lastDebugStatus = "Listener OK · ${mapsNotifs.size} thông báo Maps"
            }
            mapsNotifs.forEach { sbn ->
                onNotificationPosted(sbn)
            }
        }.onFailure { err ->
            lastDebugStatus = "Listener lỗi quét: ${err.message?.take(60)}"
        }
    }

    override fun onListenerDisconnected() {
        isListenerBound = false
        instance = null
        lastDebugStatus = "Listener bị ngắt kết nối (đang chờ bind lại)"
        super.onListenerDisconnected()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null || sbn.packageName != GMAPS_PKG) return
        val notif = sbn.notification ?: return
        val isOngoing = (notif.flags and Notification.FLAG_ONGOING_EVENT) != 0
        val isNavCategory = notif.category == Notification.CATEGORY_NAVIGATION
        val hasNavAction = notif.actions?.any { act ->
            val t = act.title?.toString()?.lowercase().orEmpty()
            t.contains("thoát") || t.contains("dừng") || t.contains("exit") || t.contains("stop")
        } == true
        val iconBmp = extractLargeIconBitmap(notif)
        // Accept any ongoing Google Maps notification OR structural nav notification (HyperOS/Android 16 Live Updates)
        if (!isOngoing && !isNavCategory && !hasNavAction && iconBmp == null) {
            lastDebugStatus = "Bỏ qua: ong=$isOngoing cat=${notif.category} act=$hasNavAction ico=false"
            return
        }

        val extras = notif.extras
        if (extras == null) {
            lastDebugStatus = "Bỏ qua: extras=null (cat=${notif.category})"
            return
        }
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
            ?: extras.getCharSequence(Notification.EXTRA_TITLE_BIG)?.toString()
            ?: extras.getCharSequence("android.shortCriticalText")?.toString()
            ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
            ?: extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
            ?: extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.firstOrNull()?.toString()
            ?: ""
        val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()
            ?: extras.getCharSequence(Notification.EXTRA_INFO_TEXT)?.toString()
            ?: ""

        // Update-proof structural detection: Android CATEGORY_NAVIGATION, exit action, or live turn-arrow icon
        val forceAccept = isNavCategory || hasNavAction || (iconBmp != null)

        val parsed = parseNotificationText(title, text, subText, forceAcceptNav = forceAccept)
        if (parsed == null) {
            lastDebugStatus = "Parse=null | t=${title.take(28)} | x=${text.take(28)} | s=${subText.take(20)}"
            return
        }
        val enriched = parsed.copy(turnIconBitmap = iconBmp)

        val svc = NavigationForegroundService.instance
        if (svc != null) {
            pendingGmapsData = null
            lastDebugStatus = "OK: ${enriched.distanceText} · ${enriched.roadOrInstruction.take(32)} | cat=${notif.category} ico=${iconBmp != null}"
            svc.onGoogleMapsNotification(enriched)
        } else {
            pendingGmapsData = enriched
            lastDebugStatus = "Chờ service: ${enriched.roadOrInstruction.take(32)}"
            runCatching {
                val intent = Intent(applicationContext, NavigationForegroundService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    applicationContext.startForegroundService(intent)
                } else {
                    applicationContext.startService(intent)
                }
            }
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null || sbn.packageName != GMAPS_PKG) return
        if ((sbn.notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) {
            NavigationForegroundService.instance?.onGoogleMapsNotificationCleared()
        }
    }

    private fun extractLargeIconBitmap(notif: Notification): Bitmap? {
        return try {
            val icon: Icon = notif.getLargeIcon() ?: return null
            val drawable = icon.loadDrawable(this) ?: return null
            if (drawable is BitmapDrawable && drawable.bitmap != null) {
                drawable.bitmap.copy(Bitmap.Config.ARGB_8888, false)
            } else {
                val w = drawable.intrinsicWidth.coerceIn(32, 128)
                val h = drawable.intrinsicHeight.coerceIn(32, 128)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, w, h)
                drawable.draw(canvas)
                bmp
            }
        } catch (_: Exception) {
            null
        }
    }
}
