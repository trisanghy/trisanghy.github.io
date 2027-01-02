package io.github.trisanghy.einknav.service

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Icon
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

        fun isEnabled(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners"
            ) ?: return false
            val target = ComponentName(context, GoogleMapsNotificationListener::class.java).flattenToString()
            return enabled.contains(target) || enabled.contains(context.packageName)
        }

        /**
         * Pure parser exposed for JUnit testing across Vietnamese & English Google Maps formats.
         */
        fun parseNotificationText(
            title: String,
            text: String,
            subText: String
        ): GmapsNotificationData? {
            val cleanTitle = title.replace("\u00A0", " ").trim()
            val cleanText = text.replace("\u00A0", " ").trim()
            val cleanSub = subText.replace("\u00A0", " ").trim()
            if (cleanTitle.isBlank() && cleanText.isBlank()) return null

            val combined = "$cleanTitle | $cleanText"
            // Ignore non-navigation Google Maps notifications (e.g., review prompts, photo alerts)
            val distRegex = Regex("(\\d+(?:[.,]\\d+)?)\\s*(km|m|mi|ft)\\b", RegexOption.IGNORE_CASE)
            val titleDist = distRegex.find(cleanTitle)
            val textDist = distRegex.find(cleanText)
            val match = titleDist ?: textDist

            // Must look like a navigation notification (has distance OR maneuver keyword OR ETA subtext)
            val inferred = inferManeuverFromText("$cleanTitle $cleanText")
            if (match == null && inferred == "UNKNOWN" && !cleanSub.contains("·")) {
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
                s.contains("quay đầu") || s.contains("u-turn") || s.contains("uturn") -> "UTURN_LEFT"
                s.contains("vòng xuyến") || s.contains("vòng xoay") || s.contains("roundabout") -> "ROUNDABOUT_RIGHT"
                s.contains("rẽ gấp trái") || s.contains("sharp left") -> "TURN_SHARP_LEFT"
                s.contains("rẽ gấp phải") || s.contains("sharp right") -> "TURN_SHARP_RIGHT"
                s.contains("chếch trái") || s.contains("slight left") || s.contains("keep left") -> "TURN_SLIGHT_LEFT"
                s.contains("chếch phải") || s.contains("slight right") || s.contains("keep right") -> "TURN_SLIGHT_RIGHT"
                s.contains("rẽ trái") || s.contains("bên trái") || s.contains("turn left") || s.contains("left") -> "TURN_LEFT"
                s.contains("rẽ phải") || s.contains("bên phải") || s.contains("turn right") || s.contains("right") -> "TURN_RIGHT"
                s.contains("đích") || s.contains("arrive") || s.contains("destination") -> "ARRIVE"
                s.contains("đi thẳng") || s.contains("tiếp tục") || s.contains("hướng về") || s.contains("về hướng") || s.contains("khởi hành") || s.contains("head ") || s.contains("toward") || s.contains("continue") -> "STRAIGHT"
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

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null || sbn.packageName != GMAPS_PKG) return
        val notif = sbn.notification ?: return
        // Only intercept ongoing active navigation notifications
        if ((notif.flags and Notification.FLAG_ONGOING_EVENT) == 0) return

        val extras = notif.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
            ?: extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
            ?: ""
        val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString() ?: ""

        val parsed = parseNotificationText(title, text, subText) ?: return
        val iconBmp = extractLargeIconBitmap(notif)
        val enriched = parsed.copy(turnIconBitmap = iconBmp)

        NavigationForegroundService.instance?.onGoogleMapsNotification(enriched)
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
