package io.github.trisanghy.einknav.ui

import android.Manifest
import android.annotation.SuppressLint
import android.app.Dialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import java.util.Calendar
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.lifecycleScope
import io.github.trisanghy.einknav.BuildConfig
import io.github.trisanghy.einknav.model.PlaceResult
import io.github.trisanghy.einknav.nav.GeoMath
import io.github.trisanghy.einknav.service.GmapsNotificationData
import io.github.trisanghy.einknav.service.GoogleMapsNotificationListener
import io.github.trisanghy.einknav.service.NavigationForegroundService
import io.github.trisanghy.einknav.update.SelfUpdater
import io.github.trisanghy.einknav.update.UpdateProgress
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.hypot
import kotlin.math.pow
import kotlin.math.roundToInt

class MainActivity : AppCompatActivity() {

    // Main full-screen map & floating overlays
    private lateinit var phoneMapView: PhoneMapView
    private lateinit var topOverlayContainer: LinearLayout
    private lateinit var searchPill: LinearLayout
    private lateinit var etSearch: EditText
    private lateinit var btnClearSearch: TextView
    private lateinit var tvBlePill: TextView
    private lateinit var updateCard: LinearLayout
    private lateinit var tvUpdateBanner: TextView
    private lateinit var btnUpdateAction: Button
    private lateinit var resultsCard: ScrollView
    private lateinit var resultsContainer: LinearLayout

    // Translucent top-notch notification pill (replaces dark system Android Toast)
    private lateinit var tvFloatingNotice: TextView
    private var noticeHideJob: Job? = null
    private var liveSearchJob: Job? = null
    private var suppressLiveSearch = false

    // Google Maps Navigation Mode top banner ("về hướng ..." + "Sau đó ↰")
    private lateinit var navTopContainer: LinearLayout
    private lateinit var tvNavBannerArrow: TextView
    private lateinit var tvNavBannerDist: TextView
    private lateinit var tvNavBannerRoad: TextView
    private lateinit var tvThenBadge: TextView

    // Floating E-Ink LiveView PiP (tap = full width, 2-finger pinch anywhere on card = 100m..5km)
    private lateinit var einkPipCard: LinearLayout
    private lateinit var previewImage: ImageView
    private lateinit var tvPipRadius: TextView
    private lateinit var tvPipMode: TextView
    private var pipExpanded = false
    private var isPinching = false
    private var pinchStartSpan = 1f
    private var pinchStartRadius = 260f
    private var lastAppliedPinchRadius = 260
    private var touchDownX = 0f
    private var touchDownY = 0f
    private var touchDownTime = 0L
    private var touchMovedFar = false

    // Speedometer circle (Navigation Mode bottom-left)
    private lateinit var speedBadge: LinearLayout
    private lateinit var tvSpeedVal: TextView

    // Bottom sheets: Explore mode vs Google Maps Navigation mode
    private lateinit var bottomContainer: LinearLayout
    private lateinit var exploreSheet: LinearLayout
    private lateinit var tvNavStatus: TextView
    private lateinit var tvTransferInfo: TextView
    private lateinit var btnPrimaryStart: TextView
    private lateinit var btnMockNav: TextView
    private lateinit var btnSendTag: TextView
    private lateinit var btnCancelNav: TextView

    private lateinit var navBottomBar: LinearLayout
    private lateinit var tvEtaDuration: TextView
    private lateinit var tvEtaDetail: TextView
    private lateinit var btnNavMock: TextView
    private lateinit var btnNavSend: TextView
    private var navExitBtnRef: TextView? = null
    private var appRootRef: FrameLayout? = null
    private var currentIsDark = false
    private lateinit var mockSpeedBox: LinearLayout
    private lateinit var tvMockSpeed: TextView

    // Settings dialog live references
    private var settingsDialog: Dialog? = null
    private var tvSettingsBleStatus: TextView? = null
    private var btnSettingsSpeedTest: Button? = null
    private var tvSettingsGmapsStatus: TextView? = null
    private var tvSettingsAutoUpdateHint: TextView? = null
    private var tvSettingsRadiusVal: TextView? = null
    private var sbSettingsRadius: SeekBar? = null
    private var modeChipViews: List<TextView> = emptyList()

    private val fullRefreshOptions = listOf(0, 5, 6, 7, 8, 10, 15, 20, 30, 50, 75, 100)
    private val etaTimeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())
    private var topBarInsetPx = 0
    private var navBarInsetPx = 0
    private var lastIsNavigating = false

    private var pendingInstallApk: File? = null
    private var isUpdateCheckRunning = false
    private var autoUpdateJob: Job? = null
    private var lastLaunchedVersion: String? = null

    private val permLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) {
        startAndBindService()
        NavigationForegroundService.instance?.refreshForegroundNotification()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        supportActionBar?.hide()
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = true
            isAppearanceLightNavigationBars = true
        }

        buildUi()
        refreshTheme()
        requestRequiredPermissions()
        startAndBindService()
        observeServiceState()
        handleIncomingShareIntent(intent)
        syncAutoUpdateListener()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingShareIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        refreshTheme()
        refreshGmapsPermissionBadge()
        NavigationForegroundService.instance?.refreshInitialLocation()
        val pending = pendingInstallApk
        if (pending != null && pending.exists() &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
        ) {
            pendingInstallApk = null
            SelfUpdater.launchApkInstaller(this, pending)
        }
    }

    override fun onDestroy() {
        autoUpdateJob?.cancel()
        noticeHideJob?.cancel()
        settingsDialog?.dismiss()
        super.onDestroy()
    }

    /**
     * Translucent top-notch pill notification replacing the bulky dark Android system Toast.
     */
    private fun showFloatingNotice(message: String, durationMs: Long = 2200L) {
        if (!::tvFloatingNotice.isInitialized) return
        runOnUiThread {
            noticeHideJob?.cancel()
            tvFloatingNotice.text = message
            tvFloatingNotice.alpha = 0f
            tvFloatingNotice.visibility = View.VISIBLE
            tvFloatingNotice.animate().alpha(1f).setDuration(160).start()
            noticeHideJob = lifecycleScope.launch {
                delay(durationMs)
                tvFloatingNotice.animate().alpha(0f).setDuration(220).withEndAction {
                    tvFloatingNotice.visibility = View.GONE
                }.start()
            }
        }
    }

    private fun syncAutoUpdateListener() {
        autoUpdateJob?.cancel()
        val enabled = SelfUpdater.isAutoUpdateEnabled(this)
        updateAutoUpdateHintText(enabled)
        if (!enabled) return

        autoUpdateJob = lifecycleScope.launch {
            delay(1000)
            while (isActive && SelfUpdater.isAutoUpdateEnabled(this@MainActivity)) {
                triggerAutoUpdateCheck(silentIfUpToDate = true, forceFresh = false)
                delay(8_000L)
            }
        }
    }

    private fun updateAutoUpdateHintText(enabled: Boolean) {
        tvSettingsAutoUpdateHint?.text = if (enabled) {
            "Đang tự nghe bản mới mỗi 8s · Bản hiện tại: v${BuildConfig.VERSION_NAME}"
        } else {
            "Đang tắt tự động cập nhật · Bản hiện tại: v${BuildConfig.VERSION_NAME}"
        }
    }

    private fun triggerAutoUpdateCheck(silentIfUpToDate: Boolean, forceFresh: Boolean = false) {
        if (isUpdateCheckRunning) return
        isUpdateCheckRunning = true
        lifecycleScope.launch {
            try {
                SelfUpdater.checkAndAutoDownload(this@MainActivity, forceFresh = forceFresh) { progress ->
                    runOnUiThread { renderUpdateProgress(progress, silentIfUpToDate) }
                }
            } finally {
                isUpdateCheckRunning = false
            }
        }
    }

    private fun renderUpdateProgress(progress: UpdateProgress, silentIfUpToDate: Boolean) {
        when (progress) {
            is UpdateProgress.Idle -> updateCard.visibility = View.GONE
            is UpdateProgress.Checking -> {
                if (!silentIfUpToDate) {
                    updateCard.visibility = View.VISIBLE
                    tvUpdateBanner.text = progress.message
                    btnUpdateAction.visibility = View.GONE
                    tvSettingsAutoUpdateHint?.text = progress.message
                }
            }
            is UpdateProgress.UpToDate -> {
                if (!silentIfUpToDate) {
                    val msg = "✓ Đang dùng bản mới nhất (v${progress.currentVersion})"
                    showFloatingNotice(msg)
                    tvSettingsAutoUpdateHint?.text = msg
                    updateCard.visibility = View.GONE
                } else {
                    updateCard.visibility = View.GONE
                    updateAutoUpdateHintText(SelfUpdater.isAutoUpdateEnabled(this))
                }
            }
            is UpdateProgress.Downloading -> {
                updateCard.visibility = View.VISIBLE
                val msg = "⬇ Đang tải bản mới v${progress.version}... ${progress.percent}%"
                tvUpdateBanner.text = msg
                tvSettingsAutoUpdateHint?.text = msg
                btnUpdateAction.visibility = View.GONE
            }
            is UpdateProgress.ReadyToInstall -> {
                updateCard.visibility = View.VISIBLE
                val msg = "✓ Đã tải xong v${progress.version} — Đang mở trình cài đặt..."
                tvUpdateBanner.text = msg
                tvSettingsAutoUpdateHint?.text = msg
                btnUpdateAction.visibility = View.VISIBLE
                btnUpdateAction.text = "Cài ngay v${progress.version}"
                btnUpdateAction.setOnClickListener { SelfUpdater.launchApkInstaller(this, progress.apkFile) }
                if (!silentIfUpToDate || lastLaunchedVersion != progress.version) {
                    lastLaunchedVersion = progress.version
                    SelfUpdater.launchApkInstaller(this, progress.apkFile)
                }
            }
            is UpdateProgress.NeedsInstallPermission -> {
                pendingInstallApk = progress.apkFile
                updateCard.visibility = View.VISIBLE
                val msg = "✓ Đã tải xong v${progress.version}! Bật quyền cài đặt 1 lần:"
                tvUpdateBanner.text = msg
                tvSettingsAutoUpdateHint?.text = msg
                btnUpdateAction.visibility = View.VISIBLE
                btnUpdateAction.text = "Cấp quyền & Cài v${progress.version}"
                btnUpdateAction.setOnClickListener { SelfUpdater.openInstallPermissionSettings(this) }
                if (!silentIfUpToDate || lastLaunchedVersion != progress.version) {
                    lastLaunchedVersion = progress.version
                    SelfUpdater.openInstallPermissionSettings(this)
                }
            }
            is UpdateProgress.Error -> {
                if (!silentIfUpToDate) {
                    updateCard.visibility = View.VISIBLE
                    tvUpdateBanner.text = "⚠ ${progress.message}"
                    tvSettingsAutoUpdateHint?.text = "⚠ ${progress.message}"
                    btnUpdateAction.visibility = View.VISIBLE
                    btnUpdateAction.text = "Thử lại"
                    btnUpdateAction.setOnClickListener {
                        triggerAutoUpdateCheck(silentIfUpToDate = false, forceFresh = true)
                    }
                }
            }
        }
    }

    private fun handleIncomingShareIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: return
            if (shared.isNotBlank()) {
                etSearch.setText(shared)
                lifecycleScope.launch {
                    delay(450)
                    performSearch(autoStartIfSingle = true)
                }
            }
        }
    }

    private fun startAndBindService() {
        val intent = Intent(this, NavigationForegroundService::class.java)
        ContextCompat.startForegroundService(this, intent)
        lifecycleScope.launch {
            delay(250)
            refreshGmapsPermissionBadge()
            NavigationForegroundService.instance?.let { svc ->
                val r = svc.getSettings().minimapRadiusMeters
                lastAppliedPinchRadius = r
                tvPipRadius.text = formatRadius(r)
                tvPipMode.text = svc.getFastRefreshModeShortLabel()
                refreshTheme()
            }
        }
    }

    private fun requestRequiredPermissions() {
        val perms = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms += Manifest.permission.BLUETOOTH_SCAN
            perms += Manifest.permission.BLUETOOTH_CONNECT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms += Manifest.permission.POST_NOTIFICATIONS
        }
        permLauncher.launch(perms.toTypedArray())
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun buildUi() {
        val root = FrameLayout(this).apply {
            appRootRef = this
            setBackgroundColor(Color.parseColor("#EEF2F6"))
        }

        // LAYER 1: Full-screen interactive Google Maps view
        phoneMapView = PhoneMapView(
            context = this,
            onMapLongPressOrTapRoute = { lat, lng ->
                val picked = PlaceResult(
                    name = "Điểm ghim trên bản đồ",
                    address = "%.5f, %.5f".format(lat, lng),
                    lat = lat,
                    lng = lng
                )
                startNavToPlace(picked)
            },
            onRequestMyLocation = {
                NavigationForegroundService.instance?.refreshInitialLocation()
            }
        ).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            setShowBuiltInBanner(false)
        }
        root.addView(phoneMapView)

        // LAYER 2: Top overlay (Explore Search Pill OR Google Maps Emerald Navigation Banner + Auto-update + Search Dropdown)
        topOverlayContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            elevation = dp(12).toFloat()
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.TOP
            }
            setPadding(dp(12), dp(10), dp(12), 0)
        }

        // 2A. Explore Mode Search Pill
        searchPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadius = dp(28).toFloat()
                setStroke(dp(1), Color.parseColor("#E0E3E7"))
            }
            elevation = dp(6).toFloat()
            setPadding(dp(14), dp(4), dp(8), dp(4))
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52))
        }

        val searchIcon = TextView(this).apply {
            text = "🔍"
            textSize = 16f
            setPadding(0, 0, dp(8), 0)
            setOnClickListener { performSearch(autoStartIfSingle = false) }
        }
        searchPill.addView(searchIcon)

        etSearch = EditText(this).apply {
            hint = "Tìm kiếm trên bản đồ..."
            setTextColor(Color.parseColor("#1F1F1F"))
            setHintTextColor(Color.parseColor("#70757A"))
            setBackgroundColor(Color.TRANSPARENT)
            isSingleLine = true
            textSize = 15f
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            setOnEditorActionListener { _, actionId, _ ->
                if (actionId == EditorInfo.IME_ACTION_SEARCH || actionId == EditorInfo.IME_ACTION_DONE) {
                    performSearch(autoStartIfSingle = false)
                    true
                } else false
            }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                    val text = s?.toString()?.trim() ?: ""
                    btnClearSearch.visibility = if (text.isEmpty()) View.GONE else View.VISIBLE
                    if (suppressLiveSearch) return
                    liveSearchJob?.cancel()
                    if (text.length < 2) {
                        hideSearchResults()
                        return
                    }
                    liveSearchJob = lifecycleScope.launch {
                        delay(420L)
                        performSearch(autoStartIfSingle = false, silent = true)
                    }
                }
                override fun afterTextChanged(s: Editable?) {}
            })
        }
        searchPill.addView(etSearch)

        btnClearSearch = TextView(this).apply {
            text = "✕"
            textSize = 15f
            setTextColor(Color.parseColor("#5F6368"))
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(dp(8), dp(6), dp(8), dp(6))
            setOnClickListener {
                etSearch.setText("")
                hideSearchResults()
                hideKeyboard()
            }
        }
        searchPill.addView(btnClearSearch)

        tvBlePill = TextView(this).apply {
            text = "E-Ink"
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#5F6368"))
            background = pillDrawable("#F1F3F4", "#DADCE0", 16)
            setPadding(dp(9), dp(5), dp(9), dp(5))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.marginStart = dp(4)
            lp.marginEnd = dp(4)
            layoutParams = lp
            setOnClickListener { openBlePickerDialog() }
        }
        searchPill.addView(tvBlePill)

        val btnGear = TextView(this).apply {
            text = "⚙"
            textSize = 20f
            setTextColor(Color.parseColor("#3C4043"))
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#F1F3F4"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(38))
            setOnClickListener { openSettingsDialog() }
        }
        searchPill.addView(btnGear)
        topOverlayContainer.addView(searchPill)

        // 2B. Google Maps Emerald Navigation Banner (shown automatically when navigating)
        navTopContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        val primaryTurnBanner = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#005B4F"))
                cornerRadii = floatArrayOf(
                    dp(18).toFloat(), dp(18).toFloat(),
                    dp(18).toFloat(), dp(18).toFloat(),
                    dp(6).toFloat(), dp(6).toFloat(),
                    dp(6).toFloat(), dp(6).toFloat()
                )
            }
            elevation = dp(7).toFloat()
            setPadding(dp(14), dp(11), dp(12), dp(11))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        tvNavBannerArrow = TextView(this).apply {
            text = "↑"
            textSize = 30f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#33000000"))
                cornerRadius = dp(12).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(42), dp(42)).apply {
                marginEnd = dp(12)
            }
        }
        val turnTextCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        tvNavBannerDist = TextView(this).apply {
            text = "150m · Rẽ phải"
            textSize = 18.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        tvNavBannerRoad = TextView(this).apply {
            text = "Phố Tràng Tiền"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#D1FAE5"))
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
            setPadding(0, dp(2), 0, 0)
        }
        turnTextCol.addView(tvNavBannerDist)
        turnTextCol.addView(tvNavBannerRoad)

        val btnNavGear = TextView(this).apply {
            text = "⚙"
            textSize = 19f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#33FFFFFF"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(36)).apply {
                marginStart = dp(8)
            }
            setOnClickListener { openSettingsDialog() }
        }
        primaryTurnBanner.addView(tvNavBannerArrow)
        primaryTurnBanner.addView(turnTextCol)
        primaryTurnBanner.addView(btnNavGear)
        navTopContainer.addView(primaryTurnBanner)

        tvThenBadge = TextView(this).apply {
            text = "↱ Phố Tràng Tiền"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#004037"))
                cornerRadii = floatArrayOf(
                    dp(6).toFloat(), dp(6).toFloat(),
                    dp(6).toFloat(), dp(6).toFloat(),
                    dp(16).toFloat(), dp(16).toFloat(),
                    dp(16).toFloat(), dp(16).toFloat()
                )
            }
            elevation = dp(6).toFloat()
            setPadding(dp(14), dp(6), dp(14), dp(7))
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(2)
            }
        }
        navTopContainer.addView(tvThenBadge)
        topOverlayContainer.addView(navTopContainer)

        // Auto-Update Banner
        updateCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = pillDrawable("#ECFDF5", "#10B981", 16)
            elevation = dp(5).toFloat()
            setPadding(dp(12), dp(8), dp(12), dp(8))
            visibility = View.GONE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(8)
            layoutParams = lp
        }
        tvUpdateBanner = TextView(this).apply {
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#065F46"))
        }
        btnUpdateAction = Button(this).apply {
            isAllCaps = false
            textSize = 12f
            setTextColor(Color.WHITE)
            background = pillDrawable("#059669", "#059669", 10)
            visibility = View.GONE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(6)
            layoutParams = lp
        }
        updateCard.addView(tvUpdateBanner)
        updateCard.addView(btnUpdateAction)
        topOverlayContainer.addView(updateCard)

        // Search Results Dropdown Card
        resultsCard = ScrollView(this).apply {
            background = pillDrawable("#FAFFFFFF", "#DADCE0", 18)
            elevation = dp(8).toFloat()
            visibility = View.GONE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(8)
            layoutParams = lp
        }
        resultsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), dp(8), dp(10), dp(10))
        }
        resultsCard.addView(resultsContainer)
        topOverlayContainer.addView(resultsCard)

        // LAYER 3: Floating E-Ink LiveView PiP Card
        // - Tap anywhere on screen -> expands to FULL WIDTH (MATCH_PARENT)
        // - 2-finger pinch anywhere on the entire black/white E-Ink card -> zooms 100m..5km effortlessly!
        einkPipCard = object : LinearLayout(this) {
            override fun onInterceptTouchEvent(ev: MotionEvent): Boolean {
                // Immediately intercept whenever 2 fingers touch ANY part of the E-Ink card!
                if (ev.pointerCount >= 2 || isPinching) {
                    parent?.requestDisallowInterceptTouchEvent(true)
                    return true
                }
                return super.onInterceptTouchEvent(ev)
            }
        }.apply {
            orientation = LinearLayout.VERTICAL
            background = pillDrawable("#FAFFFFFF", "#DADCE0", 14)
            elevation = dp(8).toFloat()
            setPadding(dp(6), dp(6), dp(6), dp(5))
            layoutParams = FrameLayout.LayoutParams(dp(186), FrameLayout.LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.START
                setMargins(dp(12), 0, dp(12), dp(156))
            }
        }

        val bezel = FrameLayout(this).apply {
            background = pillDrawable("#1F2937", "#111827", 9)
            setPadding(dp(4), dp(4), dp(4), dp(4))
        }
        previewImage = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.WHITE)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                dp(88)
            )
        }
        bezel.addView(previewImage)
        einkPipCard.addView(bezel)

        val pipFooter = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), dp(4), dp(2), 0)
        }
        tvPipRadius = TextView(this).apply {
            text = "260m"
            textSize = 10.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1A73E8"))
            background = pillDrawable("#E8F0FE", "#D2E3FC", 10)
            setPadding(dp(6), dp(2), dp(6), dp(2))
        }
        val tvPinchHint = TextView(this).apply {
            text = " Mở rộng"
            textSize = 9.5f
            setTextColor(Color.parseColor("#5F6368"))
            maxLines = 1
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        tvPipMode = TextView(this).apply {
            text = "0.35s"
            textSize = 10.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            background = pillDrawable("#F1F3F4", "#DADCE0", 10)
            setPadding(dp(6), dp(2), dp(6), dp(2))
            setOnClickListener {
                val svc = NavigationForegroundService.instance ?: return@setOnClickListener
                svc.cycleFastRefreshMode()
                tvPipMode.text = svc.getFastRefreshModeShortLabel()
                showFloatingNotice(svc.getFastRefreshModeLabel())
            }
        }
        pipFooter.addView(tvPipRadius)
        pipFooter.addView(tvPinchHint)
        pipFooter.addView(tvPipMode)
        einkPipCard.addView(pipFooter)

        // Direct, ultra-responsive 2-finger pinch-to-zoom across the ENTIRE E-Ink card (black bezel + white screen + footer)
        val pipTouchHandler = View.OnTouchListener { v, event ->
            val action = event.actionMasked
            if (event.pointerCount >= 2) {
                v.parent?.requestDisallowInterceptTouchEvent(true)
                val dx = event.getX(1) - event.getX(0)
                val dy = event.getY(1) - event.getY(0)
                val span = hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(dp(18).toFloat())

                if (!isPinching || action == MotionEvent.ACTION_POINTER_DOWN) {
                    isPinching = true
                    touchMovedFar = true
                    pinchStartSpan = span
                    val cur = NavigationForegroundService.instance?.getSettings()?.minimapRadiusMeters ?: lastAppliedPinchRadius
                    pinchStartRadius = cur.toFloat()
                    lastAppliedPinchRadius = cur
                } else if (action == MotionEvent.ACTION_MOVE) {
                    val rawRatio = (span / pinchStartSpan).coerceIn(0.15f, 6.0f)
                    val boostedRatio = rawRatio.toDouble().pow(1.3).toFloat()
                    val target = (pinchStartRadius / boostedRatio).coerceIn(100f, 5000f)
                    val step = if (target < 1000f) 10 else 50
                    val snapped = ((target / step).roundToInt() * step).coerceIn(100, 5000)
                    if (snapped != lastAppliedPinchRadius) {
                        lastAppliedPinchRadius = snapped
                        val label = formatRadius(snapped)
                        tvPipRadius.text = label
                        tvSettingsRadiusVal?.text = label
                        sbSettingsRadius?.progress = ((snapped - 100) / 50).coerceIn(0, 98)
                        NavigationForegroundService.instance?.setMinimapRadiusMeters(snapped, pushToTag = false)
                    }
                }
                return@OnTouchListener true
            }

            when (action) {
                MotionEvent.ACTION_DOWN -> {
                    touchDownX = event.x
                    touchDownY = event.y
                    touchDownTime = System.currentTimeMillis()
                    touchMovedFar = false
                }
                MotionEvent.ACTION_MOVE -> {
                    if (hypot((event.x - touchDownX).toDouble(), (event.y - touchDownY).toDouble()) > dp(12)) {
                        touchMovedFar = true
                    }
                }
                MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (isPinching) {
                        if (event.pointerCount <= 2) {
                            isPinching = false
                            val finalRadius = lastAppliedPinchRadius.coerceIn(100, 5000)
                            NavigationForegroundService.instance?.setMinimapRadiusMeters(finalRadius, pushToTag = true)
                            showFloatingNotice("Bán kính bản đồ mini: ${formatRadius(finalRadius)}", 1500L)
                        }
                        return@OnTouchListener true
                    }
                    if (action == MotionEvent.ACTION_UP && !touchMovedFar && (System.currentTimeMillis() - touchDownTime) < 350L) {
                        toggleEinkPipSize()
                    }
                }
            }
            true
        }
        einkPipCard.setOnTouchListener(pipTouchHandler)
        bezel.setOnTouchListener(pipTouchHandler)
        previewImage.setOnTouchListener(pipTouchHandler)

        root.addView(einkPipCard)
        root.addView(topOverlayContainer)

        // LAYER 4: Speedometer Badge (Navigation Mode bottom-left above bottom bar)
        speedBadge = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#E61F2937"))
                setStroke(dp(2), Color.parseColor("#4B5563"))
            }
            elevation = dp(6).toFloat()
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(dp(56), dp(56)).apply {
                gravity = Gravity.BOTTOM or Gravity.START
                setMargins(dp(12), 0, 0, dp(120))
            }
        }
        tvSpeedVal = TextView(this).apply {
            text = "0"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        }
        val tvSpeedUnit = TextView(this).apply {
            text = "km/h"
            textSize = 9.5f
            setTextColor(Color.parseColor("#D1D5DB"))
            gravity = Gravity.CENTER
        }
        speedBadge.addView(tvSpeedVal)
        speedBadge.addView(tvSpeedUnit)
        root.addView(speedBadge)

        // LAYER 5: Bottom Sheet Container (Explore Sheet + Google Maps Navigation Bottom Bar)
        bottomContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadii = floatArrayOf(
                    dp(24).toFloat(), dp(24).toFloat(),
                    dp(24).toFloat(), dp(24).toFloat(),
                    0f, 0f, 0f, 0f
                )
            }
            elevation = dp(12).toFloat()
            setPadding(dp(22), dp(12), dp(22), dp(50))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.BOTTOM
            }
        }

        val handle = View(this).apply {
            background = pillDrawable("#DADCE0", "#DADCE0", 4)
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(4)).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                bottomMargin = dp(8)
            }
        }
        bottomContainer.addView(handle)

        // 5A. Explore Mode Sheet
        exploreSheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        tvNavStatus = TextView(this).apply {
            text = "Sẵn sàng dẫn đường"
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            maxLines = 1
        }
        exploreSheet.addView(tvNavStatus)

        tvTransferInfo = TextView(this).apply {
            text = "Chạm bản đồ hoặc tìm địa điểm để bắt đầu"
            textSize = 12f
            setTextColor(Color.parseColor("#5F6368"))
            maxLines = 2
            setPadding(0, dp(2), 0, dp(10))
        }
        exploreSheet.addView(tvTransferInfo)

        val actionRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        btnPrimaryStart = makeActionPill("▶ Bắt đầu", "#1A73E8", "#FFFFFF", weight = 1.2f) {
            val q = etSearch.text.toString().trim()
            val st = NavigationForegroundService.state.value
            when {
                st.activeRoute != null && !st.isNavigating -> {
                    NavigationForegroundService.instance?.startActiveRouteReal()
                }
                q.length >= 2 -> performSearch(autoStartIfSingle = true)
                else -> {
                    etSearch.requestFocus()
                    showFloatingNotice("Nhập điểm đến hoặc chạm trực tiếp lên bản đồ")
                }
            }
        }
        btnMockNav = makeActionPill("Chạy thử", "#E8F0FE", "#1967D2", weight = 1f) {
            liveSearchJob?.cancel()
            hideSearchResults()
            hideKeyboard()
            etSearch.clearFocus()
            if (NavigationForegroundService.state.value.activeRoute == null) {
                showFloatingNotice("Đang tải tuyến mẫu ~3km Phố cổ Hà Nội...")
            }
            NavigationForegroundService.instance?.startMockNavigation()
        }
        btnSendTag = TextView(this).apply {
            text = "🕐"
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#1F1F1F"))
            background = pillDrawable("#F1F3F4", "#DADCE0", 22)
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44)).apply { marginStart = dp(6) }
            setOnClickListener {
                NavigationForegroundService.instance?.returnTagToClock()
                showFloatingNotice("Đã chuyển thẻ E-Ink về Đồng hồ")
            }
        }
        btnCancelNav = TextView(this).apply {
            text = "✕"
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#C5221F"))
            background = pillDrawable("#FCE8E6", "#F6AEA9", 22)
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44)).apply { marginStart = dp(6) }
            visibility = View.GONE
            setOnClickListener {
                etSearch.setText("")
                hideSearchResults()
                NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
            }
        }

        actionRow.addView(btnPrimaryStart)
        actionRow.addView(btnMockNav)
        actionRow.addView(btnSendTag)
        actionRow.addView(btnCancelNav)
        exploreSheet.addView(actionRow)
        bottomContainer.addView(exploreSheet)

        // 5B. Google Maps Navigation Bottom Bar (✕ | ETA green + km · arrival | Gửi thẻ)
        navBottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            setPadding(0, dp(2), 0, dp(2))
        }
        val btnExitNav = TextView(this).apply {
            navExitBtnRef = this
            text = "✕"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#1F1F1F"))
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#F1F3F4"))
                setStroke(dp(1), Color.parseColor("#DADCE0"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
            setOnClickListener {
                etSearch.setText("")
                hideSearchResults()
                NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
            }
        }
        val etaCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(16)
                marginEnd = dp(12)
            }
        }
        tvEtaDuration = TextView(this).apply {
            text = "5 phút"
            textSize = 21f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#137333"))
            setPadding(0, 0, 0, dp(2))
        }
        tvEtaDetail = TextView(this).apply {
            text = "1,4 km · 02:45"
            textSize = 13f
            setTextColor(Color.parseColor("#5F6368"))
        }
        etaCol.addView(tvEtaDuration)
        etaCol.addView(tvEtaDetail)

        btnNavMock = TextView(this).apply {
            text = "▶ Thử"
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#1967D2"))
            background = pillDrawable("#E8F0FE", "#D2E3FC", 18)
            setPadding(dp(10), dp(9), dp(10), dp(9))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.marginEnd = dp(6)
            layoutParams = lp
            setOnClickListener {
                NavigationForegroundService.instance?.startMockNavigation()
                showFloatingNotice("Đang chạy thử trên tuyến này")
            }
        }
        btnNavSend = TextView(this).apply {
            text = "🕐"
            textSize = 19f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#1F1F1F"))
            background = pillDrawable("#F1F3F4", "#DADCE0", 22)
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
            visibility = View.GONE
            setOnClickListener {
                NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
                NavigationForegroundService.instance?.returnTagToClock()
                showFloatingNotice("Kết thúc hành trình · Đã về Đồng hồ")
            }
        }
        navBottomBar.addView(btnExitNav)
        navBottomBar.addView(etaCol)
        navBottomBar.addView(btnNavMock)
        navBottomBar.addView(btnNavSend)
        bottomContainer.addView(navBottomBar)

        // Collapsible Mock Speed slider (shown cleanly when running Mock GPS)
        mockSpeedBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(0, dp(10), 0, dp(6))
        }
        tvMockSpeed = TextView(this).apply {
            text = "Tốc độ chạy thử: 40 km/h"
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#3C4043"))
        }
        val sbMockSpeed = SeekBar(this).apply {
            max = 19
            progress = 3
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, fromUser: Boolean) {
                    val kmh = (p + 1) * 10
                    tvMockSpeed.text = "Tốc độ chạy thử: $kmh km/h"
                    NavigationForegroundService.instance?.setMockSpeedKmh(kmh)
                }
                override fun onStartTrackingTouch(s: SeekBar?) {}
                override fun onStopTrackingTouch(s: SeekBar?) {}
            })
        }
        mockSpeedBox.addView(tvMockSpeed)
        mockSpeedBox.addView(sbMockSpeed)
        bottomContainer.addView(mockSpeedBox)
        root.addView(bottomContainer)

        // LAYER 6 (Top-most): Translucent Top-Notch Notification Pill
        tvFloatingNotice = TextView(this).apply {
            text = ""
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#CCFFFFFF")) // Translucent frosted white glass
                setStroke(dp(1), Color.parseColor("#44111827"))
                cornerRadius = dp(20).toFloat()
            }
            elevation = dp(14).toFloat()
            setPadding(dp(14), dp(7), dp(14), dp(7))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                setMargins(dp(20), dp(14), dp(20), 0)
            }
        }
        root.addView(tvFloatingNotice)

        // Android 15 edge-to-edge safe insets
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            topBarInsetPx = bars.top
            navBarInsetPx = bars.bottom

            topOverlayContainer.setPadding(dp(12), bars.top + dp(10), dp(12), 0)
            (tvFloatingNotice.layoutParams as FrameLayout.LayoutParams).topMargin = bars.top + dp(6)
            tvFloatingNotice.requestLayout()

            bottomContainer.setPadding(dp(22), dp(12), dp(22), maxOf(bars.bottom, dp(16)) + dp(34))
            updateOverlayPositions()
            insets
        }

        topOverlayContainer.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            updateOverlayPositions()
        }
        bottomContainer.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            updateOverlayPositions()
        }

        setContentView(root)
    }

    private fun updateOverlayPositions() {
        val topBarH = if (lastIsNavigating) {
            val h = navTopContainer.height
            topBarInsetPx + (if (h > 0) h + dp(18) else dp(108))
        } else {
            topBarInsetPx + dp(70)
        }

        val sheetH = if (bottomContainer.height > 0) bottomContainer.height else (navBarInsetPx + dp(170))
        (einkPipCard.layoutParams as FrameLayout.LayoutParams).bottomMargin = sheetH + dp(16)
        einkPipCard.requestLayout()

        val pipH = if (einkPipCard.height > 0) einkPipCard.height else dp(126)
        (speedBadge.layoutParams as FrameLayout.LayoutParams).bottomMargin = sheetH + pipH + dp(24)
        speedBadge.requestLayout()

        phoneMapView.setSafeInsets(topBarH, sheetH + dp(16))
    }

    private fun toggleEinkPipSize() {
        pipExpanded = !pipExpanded
        val lp = einkPipCard.layoutParams as FrameLayout.LayoutParams
        if (pipExpanded) {
            // Full screen width!
            lp.width = FrameLayout.LayoutParams.MATCH_PARENT
            lp.marginStart = dp(10)
            lp.marginEnd = dp(10)
        } else {
            lp.width = dp(186)
            lp.marginStart = dp(12)
            lp.marginEnd = dp(12)
        }
        einkPipCard.layoutParams = lp
        val imgLp = previewImage.layoutParams as FrameLayout.LayoutParams
        imgLp.height = if (pipExpanded) dp(184) else dp(88)
        previewImage.layoutParams = imgLp
        einkPipCard.post { updateOverlayPositions() }
    }

    private fun openSettingsDialog() {
        val svc = NavigationForegroundService.instance
        val cfg = svc?.getSettings() ?: io.github.trisanghy.einknav.model.AppSettings()

        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#121417" else "#F1F3F4")
        val cBar = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (dark) "#9AA0A6" else "#5F6368")
        val cAccent = Color.parseColor(if (dark) "#8AB4F8" else "#1A73E8")
        val cGreen = Color.parseColor(if (dark) "#81C995" else "#137333")

        val dialog = Dialog(
            this,
            if (dark) android.R.style.Theme_Material_NoActionBar else android.R.style.Theme_Material_Light_NoActionBar
        )
        dialog.window?.let { w ->
            WindowCompat.setDecorFitsSystemWindows(w, false)
            w.statusBarColor = Color.TRANSPARENT
            w.navigationBarColor = Color.TRANSPARENT
            WindowInsetsControllerCompat(w, w.decorView).apply {
                isAppearanceLightStatusBars = !dark
                isAppearanceLightNavigationBars = !dark
            }
        }
        settingsDialog = dialog

        val outer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
        }

        val appBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(cBar)
            elevation = dp(3).toFloat()
            setPadding(dp(12), topBarInsetPx + dp(12), dp(16), dp(12))
        }
        val btnBack = TextView(this).apply {
            text = "←"
            textSize = 22f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(dp(6), dp(4), dp(14), dp(4))
            setOnClickListener { dialog.dismiss() }
        }
        val tvTitle = TextView(this).apply {
            text = "Cài đặt"
            textSize = 19f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val tvVer = TextView(this).apply {
            text = "v${BuildConfig.VERSION_NAME}"
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cAccent)
            background = pillDrawable(if (dark) "#1B3252" else "#E8F0FE", if (dark) "#2B4C7E" else "#D2E3FC", 12)
            setPadding(dp(8), dp(3), dp(8), dp(3))
        }
        appBar.addView(btnBack)
        appBar.addView(tvTitle)
        appBar.addView(tvVer)
        outer.addView(appBar)

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
            clipToPadding = false
        }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(8), dp(14), navBarInsetPx + dp(28))
        }
        scroll.addView(col)
        outer.addView(scroll)

        // CARD 0: Theme Switcher (Sáng / Tối / Tự động) right at top of Settings
        val themeCard = makeSettingsCard("Giao diện (Sáng / Tối / Tự động)")
        themeCard.addView(TextView(this).apply {
            text = "Chế độ Tự động theo giao diện tối của máy hoặc ban đêm (18:00 – 06:00)."
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, 0, 0, dp(8))
        })
        val themeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        }
        val themeOptions = listOf(
            "LIGHT" to "☀ Sáng",
            "DARK" to "🌙 Tối",
            "AUTO" to "⚡ Tự động"
        )
        val curThemeMode = cfg.themeMode.uppercase()
        themeOptions.forEachIndexed { idx, (key, label) ->
            val active = (key == curThemeMode) || (key == "AUTO" && curThemeMode !in listOf("LIGHT", "DARK"))
            val chip = TextView(this).apply {
                text = label
                textSize = 13f
                setTypeface(null, Typeface.BOLD)
                gravity = Gravity.CENTER
                setPadding(dp(8), dp(10), dp(8), dp(10))
                setTextColor(if (active) Color.WHITE else cText)
                background = pillDrawable(
                    if (active) "#1A73E8" else if (dark) "#2F343D" else "#F1F3F4",
                    if (active) "#1A73E8" else if (dark) "#444A56" else "#DADCE0",
                    18
                )
                val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                if (idx < themeOptions.lastIndex) lp.marginEnd = dp(8)
                layoutParams = lp
                setOnClickListener {
                    getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).edit().putString("theme_mode", key).apply()
                    NavigationForegroundService.instance?.let { s ->
                        s.updateSettings(s.getSettings().copy(themeMode = key))
                    }
                    refreshTheme()
                    dialog.dismiss()
                    openSettingsDialog()
                }
            }
            themeRow.addView(chip)
        }
        themeCard.addView(themeRow)
        col.addView(themeCard)

        // CARD 1: BLE Tag
        val bleCard = makeSettingsCard("Thẻ E-Ink (NRF_EPD)")
        val bleState = NavigationForegroundService.state.value.ble
        tvSettingsBleStatus = TextView(this).apply {
            text = if (bleState.isConnected) "✓ Đã nối: ${bleState.connectedName} (MTU ${bleState.mtu})" else "Chưa kết nối thẻ BLE"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(if (bleState.isConnected) cGreen else cSub)
        }
        bleCard.addView(tvSettingsBleStatus)

        val bleRow1 = makeButtonRow()
        bleRow1.addView(makeSettingsButton("Quét thẻ", primary = true) { openBlePickerDialog() })
        bleRow1.addView(makeSettingsButton("Gửi test") {
            NavigationForegroundService.instance?.sendTestFrameNow()
            showFloatingNotice("Đã gửi ảnh test lên thẻ")
        })
        bleRow1.addView(makeSettingsButton("Về Đồng hồ") {
            NavigationForegroundService.instance?.returnTagToClock()
            showFloatingNotice("Đã chuyển thẻ về chế độ Đồng hồ")
        })
        bleCard.addView(bleRow1)

        val bleRow2 = makeButtonRow()
        val speedBtn = makeSettingsButton(
            if (svc?.isSpeedTestRunning() == true) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
        ) {
            val running = NavigationForegroundService.instance?.toggleMeterSpeedTest() == true
            btnSettingsSpeedTest?.text = if (running) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
        }
        btnSettingsSpeedTest = speedBtn
        bleRow2.addView(speedBtn)
        bleCard.addView(bleRow2)
        col.addView(bleCard)

        // CARD 2: 6 E-Ink Refresh Modes
        val modeCard = makeSettingsCard("Chế độ làm mới E-Ink")
        modeCard.addView(TextView(this).apply {
            text = "Các mức dưới 5s không chớp đảo màu; từ 5s trở lên tự khử bóng mờ nhẹ."
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, 0, 0, dp(8))
        })

        val modeLabels = listOf(
            "Siêu tốc 0.25s",
            "Cục bộ 0.35s",
            "Rõ nét 0.55s",
            "Đậm 0.9s",
            "Khử mờ 5s",
            "Full 0x05"
        )
        val chips = mutableListOf<TextView>()
        val activeMode = svc?.getFastRefreshMode() ?: 1

        fun styleModeChips(selectedIdx: Int) {
            chips.forEachIndexed { idx, tv ->
                val active = idx == selectedIdx
                tv.setTextColor(if (active) Color.WHITE else cText)
                tv.background = pillDrawable(
                    if (active) "#1A73E8" else if (dark) "#2F343D" else "#F1F3F4",
                    if (active) "#1A73E8" else if (dark) "#444A56" else "#DADCE0",
                    18
                )
            }
        }

        for (rowIdx in 0..1) {
            val chipRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
                if (rowIdx > 0) lp.topMargin = dp(8)
                layoutParams = lp
            }
            for (c in 0..2) {
                val modeIdx = rowIdx * 3 + c
                val chip = TextView(this).apply {
                    text = modeLabels[modeIdx]
                    textSize = 12f
                    setTypeface(null, Typeface.BOLD)
                    gravity = Gravity.CENTER
                    setPadding(dp(6), dp(9), dp(6), dp(9))
                    val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                    if (c < 2) lp.marginEnd = dp(6)
                    layoutParams = lp
                    setOnClickListener {
                        NavigationForegroundService.instance?.let { s ->
                            s.setFastRefreshMode(modeIdx)
                            tvPipMode.text = s.getFastRefreshModeShortLabel()
                        }
                        styleModeChips(modeIdx)
                    }
                }
                chips += chip
                chipRow.addView(chip)
            }
            modeCard.addView(chipRow)
        }
        modeChipViews = chips
        styleModeChips(activeMode)
        col.addView(modeCard)

        // CARD 3: Minimap Radius (100m-5km) + Display Settings
        val mapCard = makeSettingsCard("Bản đồ mini & Hiển thị thẻ")

        val radiusHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        radiusHeader.addView(TextView(this).apply {
            text = "Bán kính bản đồ mini"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        })
        val tvRadVal = TextView(this).apply {
            text = formatRadius(cfg.minimapRadiusMeters)
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cAccent)
        }
        tvSettingsRadiusVal = tvRadVal
        radiusHeader.addView(tvRadVal)
        mapCard.addView(radiusHeader)

        mapCard.addView(TextView(this).apply {
            text = "100m (gần, rõ hẻm) — 5km (toàn vùng). Có thể chụm/phóng 2 ngón trực tiếp trên toàn khung E-Ink."
            textSize = 11.5f
            setTextColor(cSub)
            setPadding(0, dp(2), 0, dp(4))
        })

        val sbRad = SeekBar(this).apply {
            max = 98
            progress = ((cfg.minimapRadiusMeters - 100) / 50).coerceIn(0, 98)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, fromUser: Boolean) {
                    val m = (100 + p * 50).coerceIn(100, 5000)
                    val label = formatRadius(m)
                    tvRadVal.text = label
                    tvPipRadius.text = label
                    lastAppliedPinchRadius = m
                    if (fromUser) {
                        NavigationForegroundService.instance?.setMinimapRadiusMeters(m, pushToTag = false)
                    }
                }
                override fun onStartTrackingTouch(s: SeekBar?) {}
                override fun onStopTrackingTouch(s: SeekBar?) {
                    val m = (100 + (s?.progress ?: 3) * 50).coerceIn(100, 5000)
                    NavigationForegroundService.instance?.setMinimapRadiusMeters(m, pushToTag = true)
                }
            })
        }
        sbSettingsRadius = sbRad
        mapCard.addView(sbRad)

        val tvInterval = makeLabel("Nhịp cập nhật nhanh: ${String.format("%.1f", cfg.partialIntervalMs / 1000.0)} giây")
        val sbInterval = SeekBar(this).apply {
            max = 19
            progress = ((cfg.partialIntervalMs / 500L) - 1L).toInt().coerceIn(0, 19)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, fromUser: Boolean) {
                    val ms = (p + 1) * 500L
                    tvInterval.text = "Nhịp cập nhật nhanh: ${String.format("%.1f", ms / 1000.0)} giây"
                    if (fromUser) NavigationForegroundService.instance?.setPartialIntervalMs(ms)
                }
                override fun onStartTrackingTouch(s: SeekBar?) {}
                override fun onStopTrackingTouch(s: SeekBar?) {}
            })
        }
        mapCard.addView(tvInterval)
        mapCard.addView(sbInterval)

        val swFast = Switch(this).apply {
            text = "Làm mới nhanh không chớp (Fast Partial)"
            textSize = 13.5f
            setTextColor(cText)
            isChecked = cfg.fastPartialRefresh
            setPadding(0, dp(8), 0, dp(6))
            setOnCheckedChangeListener { _, checked ->
                NavigationForegroundService.instance?.let { s ->
                    s.updateSettings(s.getSettings().copy(fastPartialRefresh = checked))
                }
            }
        }
        mapCard.addView(swFast)

        mapCard.addView(makeLabel("Khử bóng mờ (Full Refresh) sau mỗi:"))
        val spFull = Spinner(this).apply {
            adapter = ArrayAdapter(
                this@MainActivity,
                android.R.layout.simple_spinner_dropdown_item,
                fullRefreshOptions.map { n ->
                    when (n) {
                        0 -> "Không khử bóng mờ (Tắt)"
                        6 -> "6 lần (khuyên dùng)"
                        else -> "$n lần"
                    }
                }
            )
            setSelection(fullRefreshOptions.indexOf(cfg.fullRefreshEveryN).let { if (it >= 0) it else 2 })
            onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent: AdapterView<*>?, view: View?, pos: Int, id: Long) {
                    val n = fullRefreshOptions.getOrElse(pos) { 6 }
                    NavigationForegroundService.instance?.let { s ->
                        if (s.getSettings().fullRefreshEveryN != n) {
                            s.updateSettings(s.getSettings().copy(fullRefreshEveryN = n))
                        }
                    }
                }
                override fun onNothingSelected(parent: AdapterView<*>?) {}
            }
        }
        mapCard.addView(spFull)

        mapCard.addView(makeLabel("Hướng xoay màn hình thẻ 2.13\":"))
        val spRot = Spinner(this).apply {
            adapter = ArrayAdapter(
                this@MainActivity,
                android.R.layout.simple_spinner_dropdown_item,
                listOf("270° (Đúng chiều chuẩn thẻ)", "90° (Đảo ngược 180°)", "0°", "180°")
            )
            setSelection(when (cfg.rotationDeg) { 270 -> 0; 90 -> 1; 0 -> 2; 180 -> 3; else -> 0 })
            onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent: AdapterView<*>?, view: View?, pos: Int, id: Long) {
                    val rot = when (pos) { 0 -> 270; 1 -> 90; 2 -> 0; 3 -> 180; else -> 270 }
                    NavigationForegroundService.instance?.let { s ->
                        if (s.getSettings().rotationDeg != rot) {
                            s.updateSettings(s.getSettings().copy(rotationDeg = rot))
                        }
                    }
                }
                override fun onNothingSelected(parent: AdapterView<*>?) {}
            }
        }
        mapCard.addView(spRot)

        mapCard.addView(makeLabel("Phương tiện:"))
        val spMode = Spinner(this).apply {
            adapter = ArrayAdapter(
                this@MainActivity,
                android.R.layout.simple_spinner_dropdown_item,
                listOf("Xe máy", "Ô tô")
            )
            setSelection(if (cfg.travelMode == "DRIVE") 1 else 0)
            onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent: AdapterView<*>?, view: View?, pos: Int, id: Long) {
                    val tm = if (pos == 1) "DRIVE" else "TWO_WHEELER"
                    NavigationForegroundService.instance?.let { s ->
                        if (s.getSettings().travelMode != tm) {
                            s.updateSettings(s.getSettings().copy(travelMode = tm))
                        }
                    }
                }
                override fun onNothingSelected(parent: AdapterView<*>?) {}
            }
        }
        mapCard.addView(spMode)
        col.addView(mapCard)

        // CARD 4: Official Google Maps Notification Bridge
        val gmapsCard = makeSettingsCard("Cầu nối Google Maps gốc (0đ)")
        gmapsCard.addView(TextView(this).apply {
            text = "Mở app Google Maps bình thường và bấm Bắt đầu — thẻ E-Ink tự hiện mũi tên rẽ, số mét, tên đường và giờ đến."
            textSize = 12f
            setTextColor(cSub)
        })
        tvSettingsGmapsStatus = TextView(this).apply {
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(0, dp(6), 0, dp(4))
        }
        gmapsCard.addView(tvSettingsGmapsStatus)
        refreshGmapsPermissionBadge()

        val swGmaps = Switch(this).apply {
            text = "Tự động đẩy chỉ dẫn từ Google Maps"
            textSize = 13.5f
            setTextColor(cText)
            isChecked = NavigationForegroundService.state.value.gmapsBridgeEnabled
            setOnCheckedChangeListener { _, checked ->
                NavigationForegroundService.instance?.setGmapsBridgeEnabled(checked)
            }
        }
        gmapsCard.addView(swGmaps)

        val gmapsRow = makeButtonRow()
        gmapsRow.addView(makeSettingsButton("Bật quyền thông báo", primary = true) {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        })
        gmapsRow.addView(makeSettingsButton("Test giao diện rẽ") {
            NavigationForegroundService.instance?.onGoogleMapsNotification(
                GmapsNotificationData(
                    distanceText = "150m",
                    distanceMetersEstimate = 150,
                    roadOrInstruction = "Rẽ phải vào Đường Trần Hưng Đạo",
                    etaSubtext = "12 phút · 3,4 km · 16:15",
                    inferredManeuver = "TURN_RIGHT",
                    turnIconBitmap = null
                )
            )
            showFloatingNotice("Đã gửi giao diện rẽ mẫu lên thẻ")
        })
        gmapsCard.addView(gmapsRow)
        col.addView(gmapsCard)

        // CARD 5: Auto-Update, Battery & Advanced Proxy
        val sysCard = makeSettingsCard("Cập nhật & Hệ thống")
        val swAutoUpd = Switch(this).apply {
            text = "Cập nhật tự động (tự nghe bản mới & tải ngay)"
            textSize = 13.5f
            setTextColor(cText)
            isChecked = SelfUpdater.isAutoUpdateEnabled(this@MainActivity)
            setOnCheckedChangeListener { _, checked ->
                SelfUpdater.setAutoUpdateEnabled(this@MainActivity, checked)
                syncAutoUpdateListener()
                showFloatingNotice(if (checked) "Đã bật tự động cập nhật" else "Đã tắt tự động cập nhật")
            }
        }
        sysCard.addView(swAutoUpd)

        tvSettingsAutoUpdateHint = TextView(this).apply {
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, dp(2), 0, dp(8))
        }
        updateAutoUpdateHintText(SelfUpdater.isAutoUpdateEnabled(this))
        sysCard.addView(tvSettingsAutoUpdateHint)

        val sysRow = makeButtonRow()
        sysRow.addView(makeSettingsButton("Quét bản mới", primary = true) {
            triggerAutoUpdateCheck(silentIfUpToDate = false, forceFresh = true)
        })
        sysRow.addView(makeSettingsButton("Tắt tối ưu pin") { requestBatteryExemption() })
        sysCard.addView(sysRow)

        val advBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(0, dp(6), 0, 0)
        }
        val etProxy = EditText(this).apply {
            hint = "https://eink-nav-proxy.xxx.workers.dev"
            setHintTextColor(cSub)
            setText(cfg.proxyBaseUrl)
            setTextColor(cText)
            isSingleLine = true
            textSize = 13f
        }
        val etToken = EditText(this).apply {
            setHintTextColor(cSub)
            setText(cfg.appToken)
            setTextColor(cText)
            isSingleLine = true
            textSize = 13f
        }
        advBox.addView(makeLabel("URL Proxy (tùy chọn):"))
        advBox.addView(etProxy)
        advBox.addView(makeLabel("X-App-Token (tùy chọn):"))
        advBox.addView(etToken)
        advBox.addView(TextView(this).apply {
            text = "Để trống URL Proxy = dùng Photon + OSRM 100% miễn phí (không giới hạn số người dùng). Dùng Proxy riêng = Google Places/Routes API (10.000 lượt/tháng miễn phí)."
            textSize = 11.5f
            setTextColor(cSub)
            setPadding(0, dp(4), 0, dp(4))
        })
        val advBtnRow = makeButtonRow()
        advBtnRow.addView(makeSettingsButton("Lưu Proxy", primary = true) {
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(
                    s.getSettings().copy(
                        proxyBaseUrl = etProxy.text.toString().trim(),
                        appToken = etToken.text.toString().trim()
                    )
                )
                showFloatingNotice("Đã lưu cấu hình Proxy")
            }
        })
        advBtnRow.addView(makeSettingsButton("Dùng 100% Free") {
            etProxy.setText("")
            etToken.setText("")
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(proxyBaseUrl = "", appToken = ""))
            }
            showFloatingNotice("Đã chuyển sang chế độ 100% miễn phí")
        })
        advBox.addView(advBtnRow)

        val advBtnRow2 = makeButtonRow()
        advBtnRow2.addView(makeSettingsButton("📖 Hướng dẫn & Lệnh tạo Proxy") {
            openProxySetupGuideDialog()
        })
        advBtnRow2.addView(makeSettingsButton("Quyền GPS nền") { requestBackgroundLocation() })
        advBox.addView(advBtnRow2)

        val btnToggleAdv = TextView(this).apply {
            text = "▸ Cài đặt nâng cao (Proxy & GPS nền)"
            textSize = 12.5f
            setTextColor(cSub)
            setPadding(0, dp(10), 0, dp(4))
            setOnClickListener {
                val open = advBox.visibility == View.GONE
                advBox.visibility = if (open) View.VISIBLE else View.GONE
                text = if (open) "▾ Ẩn cài đặt nâng cao" else "▸ Cài đặt nâng cao (Proxy & GPS nền)"
            }
        }
        sysCard.addView(btnToggleAdv)
        sysCard.addView(advBox)
        col.addView(sysCard)

        dialog.setContentView(outer)
        dialog.setOnDismissListener {
            settingsDialog = null
            tvSettingsBleStatus = null
            btnSettingsSpeedTest = null
            tvSettingsGmapsStatus = null
            tvSettingsAutoUpdateHint = null
            tvSettingsRadiusVal = null
            sbSettingsRadius = null
            modeChipViews = emptyList()
        }
        dialog.show()
    }

    private fun refreshGmapsPermissionBadge() {
        val tv = tvSettingsGmapsStatus ?: return
        val granted = GoogleMapsNotificationListener.isEnabled(this)
        tv.text = if (granted) {
            "✓ Đã bật quyền đọc thông báo Google Maps"
        } else {
            "⚠ Chưa bật quyền đọc thông báo"
        }
        tv.setTextColor(
            if (granted) Color.parseColor(if (currentIsDark) "#81C995" else "#137333")
            else Color.parseColor(if (currentIsDark) "#FDD663" else "#B06000")
        )
    }

    private fun observeServiceState() {
        lifecycleScope.launch {
            NavigationForegroundService.state.collect { st ->
                NavigationForegroundService.instance?.let { svc ->
                    tvPipMode.text = svc.getFastRefreshModeShortLabel()
                    val r = st.frameState.minimapRadiusMeters
                    if (!isPinching) tvPipRadius.text = formatRadius(r)
                    btnSettingsSpeedTest?.text = if (svc.isSpeedTestRunning()) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
                }

                st.previewBitmap?.let { previewImage.setImageBitmap(it) }
                phoneMapView.updateState(st.isNavigating, st.activeRoute, st.frameState, st.gpsAccuracyMeters, st.hasGpsFix)

                val ble = st.ble
                if (ble.isConnected) {
                    tvBlePill.text = "● E-Ink"
                    tvBlePill.setTextColor(Color.parseColor(if (currentIsDark) "#81C995" else "#137333"))
                    tvBlePill.background = pillDrawable(if (currentIsDark) "#173322" else "#E6F4EA", if (currentIsDark) "#275A3A" else "#CEEAD6", 16)
                    tvSettingsBleStatus?.text = "✓ Đã nối: ${ble.connectedName} (MTU ${ble.mtu})"
                    tvSettingsBleStatus?.setTextColor(Color.parseColor(if (currentIsDark) "#81C995" else "#137333"))
                } else {
                    tvBlePill.text = "E-Ink"
                    tvBlePill.setTextColor(Color.parseColor(if (currentIsDark) "#BDC1C6" else "#5F6368"))
                    tvBlePill.background = pillDrawable(if (currentIsDark) "#2B2F36" else "#F1F3F4", if (currentIsDark) "#3C414B" else "#DADCE0", 16)
                    tvSettingsBleStatus?.text = "Chưa kết nối thẻ BLE — bấm Quét thẻ"
                    tvSettingsBleStatus?.setTextColor(Color.parseColor(if (currentIsDark) "#9AA0A6" else "#5F6368"))
                }

                // Switch seamlessly between Explore Mode & Google Maps Navigation Mode
                if (st.isNavigating != lastIsNavigating) {
                    lastIsNavigating = st.isNavigating
                    searchPill.visibility = if (st.isNavigating) View.GONE else View.VISIBLE
                    navTopContainer.visibility = if (st.isNavigating) View.VISIBLE else View.GONE
                    exploreSheet.visibility = if (st.isNavigating) View.GONE else View.VISIBLE
                    navBottomBar.visibility = if (st.isNavigating) View.VISIBLE else View.GONE
                    speedBadge.visibility = if (st.isNavigating) View.VISIBLE else View.GONE
                    if (st.isNavigating) hideSearchResults()
                    updateOverlayPositions()
                }

                if (st.isNavigating) {
                    val isArrived = st.frameState.maneuver.equals("ARRIVE", ignoreCase = true) &&
                        st.frameState.distanceToTurnMeters <= 35 &&
                        st.frameState.remainingTotalMeters <= 35
                    val dist = GeoMath.formatDistanceCompact(st.frameState.distanceToTurnMeters)
                    tvNavBannerArrow.text = maneuverArrow(st.frameState.maneuver)
                    btnNavMock.visibility = if (st.isMockMode || isArrived) View.GONE else View.VISIBLE
                    btnNavSend.visibility = if (isArrived) View.VISIBLE else View.GONE
                    val curRoad = st.frameState.currentRoadName.ifBlank { st.frameState.streetName }
                    val targetRoad = st.frameState.streetName
                    val nextStep = st.activeRoute?.steps?.getOrNull(st.frameState.stepIndex + 1)
                    if (isArrived) {
                        tvNavBannerDist.text = "Bạn đã đến nơi"
                        tvNavBannerRoad.text = st.activeRoute?.destinationName ?: ""
                        tvThenBadge.visibility = View.GONE
                    } else {
                        tvNavBannerDist.text = "$dist · ${st.frameState.shortLabel}"
                        tvNavBannerRoad.text = curRoad.ifBlank { st.activeRoute?.destinationName ?: "" }
                        tvNavBannerRoad.visibility = if (tvNavBannerRoad.text.isNotBlank()) View.VISIBLE else View.GONE

                        val useTarget = targetRoad.isNotBlank() && !targetRoad.equals(curRoad, ignoreCase = true)
                        val cmd2Text = when {
                            useTarget -> "${maneuverArrow(st.frameState.maneuver)} $targetRoad"
                            nextStep != null && nextStep.streetName.isNotBlank() ->
                                "${maneuverArrow(nextStep.maneuver)} ${nextStep.streetName}"
                            nextStep != null ->
                                "${maneuverArrow(nextStep.maneuver)} ${nextStep.shortLabel}"
                            else -> ""
                        }
                        if (cmd2Text.isNotBlank()) {
                            tvThenBadge.text = cmd2Text
                            tvThenBadge.visibility = View.VISIBLE
                        } else {
                            tvThenBadge.visibility = View.GONE
                        }
                    }

                    // Speedometer & ETA bar
                    tvSpeedVal.text = "${st.frameState.speedKmh.coerceAtLeast(0)}"
                    val remMeters = st.frameState.remainingTotalMeters.coerceAtLeast(0)
                    val avgKmh = when {
                        st.isMockMode -> st.frameState.speedKmh.coerceIn(15, 120)
                        st.frameState.speedKmh >= 12 -> st.frameState.speedKmh
                        else -> 32
                    }
                    val etaMins = ((remMeters / 1000.0) / avgKmh * 60.0).roundToInt().coerceAtLeast(1)
                    tvEtaDuration.text = if (etaMins >= 60) {
                        "${etaMins / 60} giờ ${etaMins % 60} phút"
                    } else {
                        "$etaMins phút"
                    }
                    val arrivalMs = System.currentTimeMillis() + etaMins * 60_000L
                    val remText = GeoMath.formatDistanceCompact(remMeters)
                    tvEtaDetail.text = "$remText · ${etaTimeFmt.format(Date(arrivalMs))}"
                } else if (st.activeRoute != null) {
                    tvNavStatus.text = st.activeRoute.destinationName
                    val total = GeoMath.formatDistanceCompact(st.activeRoute.distanceMeters)
                    val mins = (st.activeRoute.durationSeconds / 60).coerceAtLeast(1)
                    tvTransferInfo.text = "$mins phút ($total) · ${ble.lastTransferInfo}"
                } else {
                    tvNavStatus.text = st.statusMessage
                    tvTransferInfo.text = "${ble.lastTransferInfo} · ${st.lastRefreshReason}"
                }

                val showCancel = st.isNavigating || st.activeRoute != null
                btnCancelNav.visibility = if (showCancel) View.VISIBLE else View.GONE
                mockSpeedBox.visibility = if (st.isMockMode) View.VISIBLE else View.GONE
            }
        }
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

    private fun openBlePickerDialog() {
        val svc = NavigationForegroundService.instance ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val needScan = ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_SCAN) != android.content.pm.PackageManager.PERMISSION_GRANTED
            val needConn = ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != android.content.pm.PackageManager.PERMISSION_GRANTED
            if (needScan || needConn) {
                requestRequiredPermissions()
            }
        }
        svc.startBleScan()

        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (dark) "#9AA0A6" else "#5F6368")

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(cBg)
            setPadding(dp(16), dp(14), dp(16), dp(8))
        }
        val tvTitle = TextView(this).apply {
            text = "Chọn thẻ E-Ink (NRF_EPD)"
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(0, 0, 0, dp(10))
        }
        container.addView(tvTitle)

        val connectedBox = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pillDrawable(if (dark) "#173322" else "#E6F4EA", if (dark) "#275A3A" else "#CEEAD6", 14)
            setPadding(dp(12), dp(10), dp(10), dp(10))
            visibility = View.GONE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.bottomMargin = dp(8)
            layoutParams = lp
        }
        val tvConnInfo = TextView(this).apply {
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor(if (dark) "#81C995" else "#137333"))
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val btnDisconnect = TextView(this).apply {
            text = "Ngắt kết nối"
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = pillDrawable("#D93025", "#D93025", 12)
            setPadding(dp(10), dp(7), dp(10), dp(7))
            setOnClickListener {
                svc.disconnectBle()
                showFloatingNotice("Đã ngắt kết nối thẻ E-Ink")
            }
        }
        connectedBox.addView(tvConnInfo)
        connectedBox.addView(btnDisconnect)
        container.addView(connectedBox)

        val listView = ListView(this).apply {
            setBackgroundColor(cBg)
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(260))
        }
        val items = mutableListOf("Đang quét thẻ NRF_EPD...")
        val adapter = object : ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, items) {
            override fun getView(position: Int, convertView: View?, parent: android.view.ViewGroup): View {
                val v = super.getView(position, convertView, parent) as TextView
                v.setTextColor(cText)
                v.textSize = 14f
                v.setPadding(dp(6), dp(10), dp(6), dp(10))
                return v
            }
        }
        listView.adapter = adapter
        container.addView(listView)

        val btnBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, dp(10), 0, dp(4))
        }
        val btnRescan = TextView(this).apply {
            text = "Quét lại"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor(if (dark) "#8AB4F8" else "#1A73E8"))
            setPadding(dp(14), dp(8), dp(14), dp(8))
            setOnClickListener {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val needScan = ContextCompat.checkSelfPermission(this@MainActivity, Manifest.permission.BLUETOOTH_SCAN) != android.content.pm.PackageManager.PERMISSION_GRANTED
                    if (needScan) requestRequiredPermissions()
                }
                svc.startBleScan()
            }
        }
        val btnClose = TextView(this).apply {
            text = "Đóng"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cSub)
            setPadding(dp(14), dp(8), dp(10), dp(8))
        }
        btnBar.addView(btnRescan)
        btnBar.addView(btnClose)
        container.addView(btnBar)

        val dialog = AlertDialog.Builder(this)
            .setView(container)
            .create()
        btnClose.setOnClickListener { dialog.dismiss() }

        var currentList = emptyList<io.github.trisanghy.einknav.epd.ScannedEpdDevice>()
        val job = lifecycleScope.launch {
            NavigationForegroundService.state.collect { st ->
                if (st.ble.isConnected) {
                    connectedBox.visibility = View.VISIBLE
                    tvConnInfo.text = "● Đang nối: ${st.ble.connectedName ?: "Thẻ E-Ink"}\nMTU ${st.ble.mtu}"
                } else {
                    connectedBox.visibility = View.GONE
                }
                currentList = st.ble.devices
                adapter.clear()
                if (currentList.isEmpty()) {
                    val msg = st.ble.scanError
                        ?: if (st.ble.isScanning) "Đang quét Bluetooth..." else "Không thấy thẻ nào gần đây (thử bật Bluetooth/Vị trí rồi bấm Quét lại)"
                    adapter.add(msg)
                } else {
                    currentList.forEach { d ->
                        val tag = if (d.isNrfEpd) "★ " else ""
                        adapter.add("$tag${d.name} (${d.rssi} dBm)\n${d.address}")
                    }
                }
                adapter.notifyDataSetChanged()
            }
        }

        listView.setOnItemClickListener { _, _, position, _ ->
            val picked = currentList.getOrNull(position) ?: return@setOnItemClickListener
            svc.connectBle(picked.address)
            dialog.dismiss()
        }
        dialog.setOnDismissListener { job.cancel() }
        dialog.show()
    }

    private fun performSearch(autoStartIfSingle: Boolean, silent: Boolean = false) {
        val q = etSearch.text.toString().trim()
        if (q.length < 2) {
            if (!silent) showFloatingNotice("Nhập ít nhất 2 ký tự để tìm")
            return
        }
        if (!silent) {
            liveSearchJob?.cancel()
            hideKeyboard()
        }
        val svc = NavigationForegroundService.instance ?: return
        if (!silent) {
            resultsCard.visibility = View.VISIBLE
            resultsContainer.removeAllViews()
            resultsContainer.addView(makeLabel("Đang tìm \"$q\"..."))
        }

        lifecycleScope.launch {
            val res = svc.searchPlaces(q)
            // Drop stale live results if user already typed something else
            if (silent && etSearch.text.toString().trim() != q) return@launch
            resultsContainer.removeAllViews()
            res.onSuccess { places ->
                if (places.isEmpty()) {
                    if (!silent) {
                        resultsCard.visibility = View.VISIBLE
                        resultsContainer.addView(makeLabel("Không tìm thấy địa điểm. Thử ghi rõ tên huyện/tỉnh hoặc dán link Google Maps."))
                    } else {
                        resultsCard.visibility = View.GONE
                    }
                } else if (NavigationForegroundService.state.value.isNavigating) {
                    hideSearchResults()
                } else {
                    if (autoStartIfSingle && places.size == 1) {
                        hideSearchResults()
                        svc.startRealNavigation(places[0]) { msg ->
                            showFloatingNotice(msg, 3000L)
                        }
                    } else {
                        resultsCard.visibility = View.VISIBLE
                        places.take(5).forEach { place -> addPlaceRow(place) }
                    }
                }
            }.onFailure { err ->
                if (!silent && !NavigationForegroundService.state.value.isNavigating) {
                    resultsCard.visibility = View.VISIBLE
                    resultsContainer.addView(makeLabel("Lỗi mạng tìm kiếm: ${err.message}"))
                }
            }
        }
    }

    private fun addPlaceRow(place: PlaceResult) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = pillDrawable(if (currentIsDark) "#2B2F36" else "#F8F9FA", if (currentIsDark) "#3C414B" else "#E8EAED", 12)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            isClickable = true
            isFocusable = true
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
            lp.topMargin = dp(6)
            layoutParams = lp
            setOnClickListener { startNavToPlace(place) }
        }
        row.addView(TextView(this).apply {
            text = "📍 ${place.name}"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F"))
        })
        if (place.address.isNotBlank()) {
            row.addView(TextView(this).apply {
                text = place.address
                textSize = 12f
                setTextColor(Color.parseColor(if (currentIsDark) "#9AA0A6" else "#5F6368"))
                setPadding(0, dp(2), 0, 0)
            })
        }
        resultsContainer.addView(row)
    }

    private fun startNavToPlace(place: PlaceResult) {
        liveSearchJob?.cancel()
        suppressLiveSearch = true
        etSearch.setText(place.name)
        suppressLiveSearch = false
        hideSearchResults()
        hideKeyboard()
        showFloatingNotice("Đang tính đường tới ${place.name}...")
        NavigationForegroundService.instance?.previewRoute(place) { msg ->
            showFloatingNotice(msg, 3000L)
        }
    }

    private fun hideSearchResults() {
        liveSearchJob?.cancel()
        resultsContainer.removeAllViews()
        resultsCard.visibility = View.GONE
    }

    private fun hideKeyboard() {
        val imm = getSystemService(INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.hideSoftInputFromWindow(etSearch.windowToken, 0)
    }

    @SuppressLint("BatteryLife")
    private fun requestBatteryExemption() {
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        if (!pm.isIgnoringBatteryOptimizations(packageName)) {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
        } else {
            showFloatingNotice("App đã được miễn tối ưu pin nền!")
        }
    }

    private fun requestBackgroundLocation() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            permLauncher.launch(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
        }
    }

    private fun pillDrawable(fillHex: String, strokeHex: String, radiusDp: Int): GradientDrawable =
        GradientDrawable().apply {
            setColor(Color.parseColor(fillHex))
            setStroke(dp(1), Color.parseColor(strokeHex))
            cornerRadius = dp(radiusDp).toFloat()
        }

    private fun makeActionPill(
        label: String,
        bgHex: String,
        textHex: String,
        weight: Float,
        onClick: () -> Unit
    ): TextView = TextView(this).apply {
        text = label
        textSize = 13f
        setTypeface(null, Typeface.BOLD)
        gravity = Gravity.CENTER
        setTextColor(Color.parseColor(textHex))
        background = GradientDrawable().apply {
            setColor(Color.parseColor(bgHex))
            cornerRadius = dp(22).toFloat()
        }
        setPadding(dp(8), dp(11), dp(8), dp(11))
        val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, weight)
        lp.marginEnd = dp(6)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun resolveEffectiveDarkMode(mode: String): Boolean = when (mode.uppercase()) {
        "DARK" -> true
        "LIGHT" -> false
        else -> {
            val sysNight = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
            val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
            sysNight || hour >= 18 || hour < 6
        }
    }

    private fun refreshTheme() {
        val mode = NavigationForegroundService.instance?.getSettings()?.themeMode
            ?: getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).getString("theme_mode", "AUTO")
            ?: "AUTO"
        applyTheme(resolveEffectiveDarkMode(mode))
    }

    private fun applyTheme(isDark: Boolean) {
        currentIsDark = isDark
        WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = !isDark
            isAppearanceLightNavigationBars = !isDark
        }
        phoneMapView.setDarkMode(isDark)

        val surface = if (isDark) "#1F2227" else "#FFFFFF"
        val surfaceAlt = if (isDark) "#2B2F36" else "#F1F3F4"
        val border = if (isDark) "#353942" else "#E0E3E7"
        val textPrimary = Color.parseColor(if (isDark) "#E8EAED" else "#1F1F1F")
        val textSecondary = Color.parseColor(if (isDark) "#9AA0A6" else "#5F6368")

        appRootRef?.setBackgroundColor(Color.parseColor(if (isDark) "#121212" else "#EEF2F6"))
        searchPill.background = GradientDrawable().apply { setColor(Color.parseColor(surface)); cornerRadius = dp(28).toFloat(); setStroke(dp(1), Color.parseColor(border)) }
        etSearch.setTextColor(textPrimary)
        etSearch.setHintTextColor(textSecondary)
        btnClearSearch.setTextColor(textSecondary)
        tvPipMode.background = pillDrawable(surfaceAlt, border, 10)
        tvPipMode.setTextColor(textSecondary)
        bottomContainer.background = GradientDrawable().apply { setColor(Color.parseColor(surface)); cornerRadii = floatArrayOf(dp(24).toFloat(), dp(24).toFloat(), dp(24).toFloat(), dp(24).toFloat(), 0f, 0f, 0f, 0f) }
        tvNavStatus.setTextColor(textPrimary)
        tvTransferInfo.setTextColor(textSecondary)
        btnMockNav.background = pillDrawable(if (isDark) "#1B3252" else "#E8F0FE", if (isDark) "#2B4C7E" else "#D2E3FC", 22)
        btnMockNav.setTextColor(Color.parseColor(if (isDark) "#8AB4F8" else "#1967D2"))
        btnSendTag.background = pillDrawable(surfaceAlt, border, 22)
        btnSendTag.setTextColor(textPrimary)
        btnCancelNav.background = pillDrawable(if (isDark) "#4A1F21" else "#FCE8E6", if (isDark) "#6E2B2F" else "#F6AEA9", 22)
        btnCancelNav.setTextColor(Color.parseColor(if (isDark) "#F28B82" else "#C5221F"))
        navExitBtnRef?.background = pillDrawable(surfaceAlt, border, 22)
        navExitBtnRef?.setTextColor(textPrimary)
        tvEtaDuration.setTextColor(Color.parseColor(if (isDark) "#81C995" else "#137333"))
        tvEtaDetail.setTextColor(textSecondary)
        btnNavMock.background = pillDrawable(if (isDark) "#1B3252" else "#E8F0FE", if (isDark) "#2B4C7E" else "#D2E3FC", 18)
        btnNavMock.setTextColor(Color.parseColor(if (isDark) "#8AB4F8" else "#1967D2"))
        btnNavSend.background = pillDrawable(surfaceAlt, border, 22)
        btnNavSend.setTextColor(textPrimary)
        tvMockSpeed.setTextColor(textSecondary)
        einkPipCard.background = pillDrawable(if (isDark) "#EE1F2227" else "#FAFFFFFF", border, 14)
        resultsCard.background = pillDrawable(if (isDark) "#FA1F2227" else "#FAFFFFFF", border, 18)
        tvFloatingNotice.setTextColor(Color.parseColor(if (isDark) "#E8EAED" else "#111827"))
        tvFloatingNotice.background = GradientDrawable().apply {
            setColor(Color.parseColor(if (isDark) "#E6242830" else "#CCFFFFFF"))
            setStroke(dp(1), Color.parseColor(if (isDark) "#55E8EAED" else "#44111827"))
            cornerRadius = dp(20).toFloat()
        }
    }

    private fun makeSettingsCard(title: String): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = pillDrawable(if (currentIsDark) "#1E222A" else "#FFFFFF", if (currentIsDark) "#303640" else "#E0E3E7", 18)
        setPadding(dp(14), dp(14), dp(14), dp(14))
        val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        lp.topMargin = dp(12)
        layoutParams = lp
        addView(TextView(this@MainActivity).apply {
            text = title
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F"))
            setPadding(0, 0, 0, dp(8))
        })
    }

    private fun makeButtonRow(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        lp.topMargin = dp(8)
        layoutParams = lp
    }

    private fun makeSettingsButton(text: String, primary: Boolean = false, onClick: () -> Unit): Button = Button(this).apply {
        this.text = text
        isAllCaps = false
        textSize = 12.5f
        setTextColor(if (primary) Color.WHITE else Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F"))
        background = pillDrawable(
            if (primary) "#1A73E8" else if (currentIsDark) "#2F343D" else "#F1F3F4",
            if (primary) "#1A73E8" else if (currentIsDark) "#444A56" else "#DADCE0",
            12
        )
        setPadding(dp(8), dp(6), dp(8), dp(6))
        val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        lp.marginEnd = dp(6)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makeLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        textSize = 12.5f
        setTextColor(Color.parseColor(if (currentIsDark) "#BDC1C6" else "#3C4043"))
        setPadding(0, dp(8), 0, dp(2))
    }

    private fun formatRadius(meters: Int): String {
        val clamped = meters.coerceIn(100, 5000)
        return if (clamped >= 1000) {
            val km = clamped / 1000.0
            if (clamped % 1000 == 0) "${clamped / 1000}km" else String.format("%.1fkm", km)
        } else {
            "${clamped}m"
        }
    }

    private fun openProxySetupGuideDialog() {
        val cmd = "curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/eink-nav/tools/eink-nav/scripts/setup-proxy.sh | bash"
        val guide = """
            App hỗ trợ 2 chế độ bản đồ:
            • Chế độ 100% Miễn phí (Để trống URL Proxy): dùng Photon + Nominatim + OSRM + bản đồ nền Google Tiles — KHÔNG cần API key, KHÔNG giới hạn số người dùng.
            • Chế độ Proxy riêng (Google Maps Places + Routes API): định tuyến chuẩn Google, miễn phí ~10.000 lượt/tháng.

            Cách tạo Proxy & X-App-Token tự động bằng 1 lệnh Terminal (macOS / Linux / Termux / Git Bash):
            1. Vào Google Cloud Console → bật "Places API (New)" và "Routes API" → tạo API Key.
            2. Mở Terminal trên máy tính (cần Node.js 18+) và chạy đúng 1 lệnh sau:

            $cmd

            3. Script sẽ tự tải module Cloudflare Worker trong mã nguồn, đăng nhập Cloudflare (miễn phí 100.000 req/ngày), tự tạo X-App-Token và in ra URL Proxy.
            4. Dán URL Proxy và X-App-Token vào 2 ô ở mục Cài đặt nâng cao rồi bấm "Lưu Proxy".
        """.trimIndent()

        AlertDialog.Builder(this)
            .setTitle("Hướng dẫn tạo Proxy & App Token")
            .setMessage(guide)
            .setPositiveButton("📋 Copy lệnh Terminal") { _, _ ->
                val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                cm.setPrimaryClip(ClipData.newPlainText("E-Ink Nav Proxy Setup", cmd))
                showFloatingNotice("Đã copy lệnh cài Proxy vào clipboard!")
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
