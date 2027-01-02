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
import android.speech.RecognizerIntent
import android.text.Editable
import android.text.TextWatcher
import android.util.TypedValue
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
import io.github.trisanghy.einknav.model.NavRoute
import io.github.trisanghy.einknav.model.PlaceResult
import io.github.trisanghy.einknav.model.SavedPlace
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
    private lateinit var searchIconIv: ImageView
    private lateinit var etSearch: EditText
    private lateinit var btnVoiceSearch: ImageView
    private lateinit var btnClearSearch: ImageView
    private lateinit var tvBlePill: TextView
    private lateinit var btnGearIv: ImageView
    private lateinit var nearbyChipsScroll: HorizontalScrollView
    private lateinit var nearbyChipsRow: LinearLayout
    private data class PendingAddressPick(val existing: SavedPlace?, val name: String, val category: String)
    private var pendingAddressPick: PendingAddressPick? = null
    private var selectedSavedCategoryFilter: String = "all"
    private val placeCategories = listOf(
        "saved" to "Đã lưu",
        "home" to "Nhà riêng",
        "work" to "Nơi làm việc",
        "food" to "Quán ăn / Cafe",
        "family" to "Gia đình / Bạn bè",
        "shopping" to "Mua sắm",
        "health" to "Y tế",
        "travel" to "Du lịch",
        "parking" to "Gửi xe / Sạc"
    )
    private fun categoryLabel(cat: String): String = placeCategories.firstOrNull { it.first == cat }?.second ?: "Đã lưu"
    private lateinit var addressBook: AddressBookStore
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
    private lateinit var tvPipStatusText: TextView
    private lateinit var tvPipRadius: TextView
    private lateinit var ivPipBatteryIcon: ImageView
    private lateinit var tvPipBattery: TextView
    private lateinit var tvPipMode: TextView
    private lateinit var navStatusStrip: LinearLayout
    private lateinit var navTagPill: LinearLayout
    private lateinit var tvNavTagDot: TextView
    private lateinit var ivNavTagBattery: ImageView
    private lateinit var tvNavTagLabel: TextView
    private lateinit var tvNavGpsPill: TextView
    private lateinit var navSettingsPill: LinearLayout
    private var navExitBtnRef: ImageView? = null
    private var showMockSpeedDrawer = false
    private var pipExpanded = false
    private var showMiniPip = true
    private var lastImeVisible = false
    private var isPinching = false
    private var pinchStartSpan = 1f
    private var pinchStartRadius = 260f
    private var lastAppliedPinchRadius = 260
    private var touchDownX = 0f
    private var touchDownY = 0f
    private var touchDownTime = 0L
    private var touchMovedFar = false
    private var pipDragStartRawX = 0f
    private var pipDragStartRawY = 0f
    private var pipStartTransX = 0f
    private var pipStartTransY = 0f
    private var pipMovedWhileDrag = false

    // Speedometer + Traffic Signs row (Navigation Mode bottom-left)
    private lateinit var speedHudRow: LinearLayout
    private lateinit var speedBadge: LinearLayout
    private lateinit var tvSpeedVal: TextView
    private lateinit var ivSpeedLimitSign: ImageView
    private lateinit var ivResidentialSign: ImageView
    private lateinit var nextSpeedBadge: LinearLayout
    private lateinit var ivNextSpeedLimitSign: ImageView
    private lateinit var tvNextSpeedDist: TextView
    private lateinit var cameraHudBadge: LinearLayout
    private lateinit var tvCameraDist: TextView
    private var lastShownSpeedLimit: Int? = null
    private var lastShownNextSpeedLimit: Int? = null

    // Bottom sheets: Explore mode vs Google Maps Navigation mode
    private lateinit var bottomContainer: LinearLayout
    private lateinit var exploreSheet: LinearLayout
    private lateinit var tvNavStatus: TextView
    private lateinit var pbRoutingSpinner: ProgressBar
    private lateinit var tvTransferInfo: TextView
    private lateinit var btnModeMoto: TextView
    private lateinit var btnModeCar: TextView
    private lateinit var btnPrimaryStart: TextView
    private lateinit var btnMockNav: TextView
    private lateinit var btnSendTag: ImageView
    private lateinit var btnCancelNav: ImageView
    private var showMultiStopPlanner = false
    private var routeOriginPlace: PlaceResult? = null
    private val routeStopPlaces = mutableListOf<PlaceResult?>(null)
    private var editingRouteSlot: Int? = null
    private lateinit var multiStopCard: LinearLayout
    private lateinit var multiStopRowsContainer: LinearLayout
    private var btnMultiStopToggle: TextView? = null

    private lateinit var navBottomBar: LinearLayout
    private lateinit var tvEtaDuration: TextView
    private lateinit var tvEtaDetail: TextView
    private lateinit var btnNavMock: TextView
    private lateinit var btnNavSend: ImageView
    private var btnNavMockRef: TextView? = null
    private var appRootRef: FrameLayout? = null
    private var currentIsDark = false
    private lateinit var mockSpeedBox: LinearLayout
    private lateinit var tvMockSpeed: TextView
    private lateinit var sbMockSpeed: SeekBar

    // Settings dialog live references
    private var settingsDialog: Dialog? = null
    private var tvSettingsBleStatus: TextView? = null
    private var tvSettingsBleSub: TextView? = null
    private var vSettingsBleDot: View? = null
    private var tvSettingsPinBadge: TextView? = null
    private var ivSettingsPreview: ImageView? = null
    private var tvSettingsClockLabel: TextView? = null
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

    private val voiceSearchLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { res ->
        if (res.resultCode == RESULT_OK) {
            val matches = res.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            val spoken = matches?.firstOrNull()?.trim().orEmpty()
            if (spoken.isNotEmpty()) {
                suppressLiveSearch = true
                etSearch.setText(spoken)
                etSearch.setSelection(spoken.length)
                suppressLiveSearch = false
                performSearch(autoStartIfSingle = false)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        supportActionBar?.hide()
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = true
            isAppearanceLightNavigationBars = true
        }

        addressBook = AddressBookStore(this)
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
                    val msg = "Đang dùng bản mới nhất (v${progress.currentVersion})"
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
                val msg = "Đang tải bản mới v${progress.version}... ${progress.percent}%"
                tvUpdateBanner.text = msg
                tvSettingsAutoUpdateHint?.text = msg
                btnUpdateAction.visibility = View.GONE
            }
            is UpdateProgress.ReadyToInstall -> {
                updateCard.visibility = View.VISIBLE
                val msg = "Đã tải xong v${progress.version} — Đang mở trình cài đặt..."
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
                val msg = "Đã tải xong v${progress.version}! Bật quyền cài đặt 1 lần:"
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
                    tvUpdateBanner.text = "Lỗi cập nhật: ${progress.message}"
                    tvSettingsAutoUpdateHint?.text = "Lỗi cập nhật: ${progress.message}"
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
        val rawShared = when (intent?.action) {
            Intent.ACTION_SEND -> {
                if (intent.type?.startsWith("text/") != true) return
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
                val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim().orEmpty()
                when {
                    subject.isNotBlank() && text.isNotBlank() && !text.contains(subject, ignoreCase = true) -> "$subject\n$text"
                    text.isNotBlank() -> text
                    else -> subject
                }
            }
            Intent.ACTION_VIEW -> intent.dataString?.trim().orEmpty()
            else -> return
        }
        if (rawShared.isBlank()) return
        etSearch.setText(rawShared.lines().firstOrNull()?.take(120) ?: rawShared)
        showFloatingNotice("Đang nhận vị trí từ Google Maps...", 2000L)
        lifecycleScope.launch {
            var svc = NavigationForegroundService.instance
            var waits = 0
            while (svc == null && waits < 30) {
                delay(100)
                svc = NavigationForegroundService.instance
                waits++
            }
            if (svc == null) return@launch
            val res = svc.searchPlaces(rawShared)
            res.onSuccess { places ->
                val target = places.firstOrNull()
                if (target != null) {
                    etSearch.setText(target.name)
                    addressBook.recordRecent(target)
                    hideSearchResults()
                    hideKeyboard()
                    showFloatingNotice("Đã nhận: ${target.name}", 2500L)
                    svc.previewRoute(target) { msg -> showFloatingNotice(msg, 3000L) }
                } else {
                    performSearch(autoStartIfSingle = false)
                }
            }.onFailure {
                performSearch(autoStartIfSingle = false)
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
                val cfg = svc.getSettings()
                lastAppliedPinchRadius = cfg.minimapRadiusMeters
                tvPipRadius.text = formatRadius(cfg.minimapRadiusMeters)
                tvPipMode.text = svc.getFastRefreshModeShortLabel()
                refreshTravelModePills(cfg.travelMode)
                val savedMock = svc.getMockSpeedKmh()
                tvMockSpeed.text = "Tốc độ chạy thử: $savedMock km/h"
                sbMockSpeed.progress = if (savedMock <= 200) {
                    (((savedMock - 10) * 200.0) / 190.0).toInt().coerceIn(0, 200)
                } else {
                    (200 + ((savedMock - 200) / 18.0)).toInt().coerceIn(200, 300)
                }
                phoneMapView.setMapLayers(cfg.composeMapLyrs())
                val savedMapEngine = getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).getString("map_engine", "google") ?: "google"
                phoneMapView.setMapEngine(savedMapEngine)
                val savedShowSigns = getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).getBoolean("show_road_signs", true)
                phoneMapView.setShowRoadSigns(savedShowSigns)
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
                val pending = pendingAddressPick
                if (pending != null) {
                    pendingAddressPick = null
                    phoneMapView.setPinMode(false)
                    openAddressEditorDialog(
                        existing = pending.existing,
                        defaultCategory = pending.category,
                        overrideName = pending.name,
                        overrideLat = lat,
                        overrideLng = lng
                    )
                } else {
                    val picked = PlaceResult(
                        name = "Điểm ghim trên bản đồ",
                        address = "%.5f, %.5f".format(lat, lng),
                        lat = lat,
                        lng = lng
                    )
                    startNavToPlace(picked)
                }
            },
            onRequestMyLocation = {
                NavigationForegroundService.instance?.refreshInitialLocation()
            },
            onOpenMapLayers = {
                openMapLayersDialog()
            },
            onSelectAlternativeRoute = { idx ->
                NavigationForegroundService.instance?.selectAlternativeRoute(idx)
            },
            onToggleVoiceAlerts = {
                NavigationForegroundService.instance?.let { s ->
                    val next = !s.getSettings().voiceAlertsEnabled
                    s.updateSettings(s.getSettings().copy(voiceAlertsEnabled = next))
                    phoneMapView.updateVoiceIcon(next)
                    showFloatingNotice(if (next) "Đã bật âm thanh dẫn đường" else "Đã tắt âm thanh dẫn đường")
                }
            },
            onOpenVoiceSettings = {
                showAudioAlertsPopup()
            }
        ).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            setShowBuiltInBanner(false)
            updateVoiceIcon(NavigationForegroundService.instance?.getSettings()?.voiceAlertsEnabled ?: true)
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

        searchIconIv = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "search", 19, Color.parseColor("#5F6368")))
            scaleType = ImageView.ScaleType.CENTER
            layoutParams = LinearLayout.LayoutParams(dp(28), dp(28)).apply { marginEnd = dp(6) }
            setOnClickListener { performSearch(autoStartIfSingle = false) }
        }
        searchPill.addView(searchIconIv)

        etSearch = EditText(this).apply {
            hint = "Bạn muốn đi đâu?"
            setTextColor(Color.parseColor("#1F1F1F"))
            setHintTextColor(Color.parseColor("#70757A"))
            setBackgroundColor(Color.TRANSPARENT)
            setPadding(dp(4), 0, dp(4), 0)
            isSingleLine = true
            textSize = 15f
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            setOnFocusChangeListener { _, hasFocus ->
                if (hasFocus) {
                    if (text.toString().trim().isEmpty()) {
                        showAddressBookDropdown()
                    }
                } else {
                    hideSearchResults()
                }
            }
            setOnClickListener {
                if (text.toString().trim().isEmpty() && resultsCard.visibility != View.VISIBLE) {
                    showAddressBookDropdown()
                }
            }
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
                    btnVoiceSearch.visibility = if (text.isEmpty()) View.VISIBLE else View.GONE
                    if (suppressLiveSearch) return
                    liveSearchJob?.cancel()
                    if (text.isEmpty()) {
                        if (hasFocus()) showAddressBookDropdown() else hideSearchResults()
                        return
                    }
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

        btnVoiceSearch = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "mic", 19, Color.parseColor("#5F6368")))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Tìm kiếm bằng giọng nói"
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
            setOnClickListener { launchVoiceSearch() }
        }
        searchPill.addView(btnVoiceSearch)

        btnClearSearch = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "close", 17, Color.parseColor("#5F6368")))
            scaleType = ImageView.ScaleType.CENTER
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
            setOnClickListener {
                etSearch.setText("")
                hideSearchResults()
                hideKeyboard()
                etSearch.clearFocus()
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
            visibility = View.VISIBLE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.marginStart = dp(4)
            lp.marginEnd = dp(4)
            layoutParams = lp
            attachPressFeedback(this)
            setOnClickListener { openBlePickerDialog() }
        }
        searchPill.addView(tvBlePill)

        btnGearIv = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "gear", 20, Color.parseColor("#3C4043")))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Cài đặt"
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#F1F3F4"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(38))
            attachPressFeedback(this)
            setOnClickListener { openSettingsDialog() }
        }
        searchPill.addView(btnGearIv)
        topOverlayContainer.addView(searchPill)

        multiStopCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadius = dp(18).toFloat()
                setStroke(dp(1), Color.parseColor("#DADCE0"))
            }
            elevation = dp(6).toFloat()
            setPadding(dp(12), dp(10), dp(12), dp(10))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(8)
            }
        }
        multiStopRowsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        multiStopCard.addView(multiStopRowsContainer)
        val msActionRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8), 0, 0)
        }
        fun makeMsChip(label: String, bg: String, fg: String, onClick: () -> Unit): TextView = TextView(this).apply {
            text = label
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor(fg))
            background = pillDrawable(bg, bg, 14)
            setPadding(dp(10), dp(6), dp(10), dp(6))
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginEnd = dp(6)
            }
            attachPressFeedback(this)
            setOnClickListener { onClick() }
        }
        msActionRow.addView(makeMsChip("+ Điểm đến", "#F1F3F4", "#1F1F1F") {
            routeStopPlaces.add(null)
            editingRouteSlot = routeStopPlaces.lastIndex
            etSearch.hint = "Chọn điểm đến ${routeStopPlaces.size}..."
            etSearch.setText("")
            etSearch.requestFocus()
            rebuildMultiStopUi()
        })
        msActionRow.addView(makeMsChip("⇅ Đảo", "#F1F3F4", "#1F1F1F") {
            if (routeStopPlaces.size >= 2) {
                routeStopPlaces.reverse()
            } else if (routeStopPlaces.size == 1) {
                val oldOrigin = routeOriginPlace
                routeOriginPlace = routeStopPlaces[0]
                routeStopPlaces[0] = oldOrigin
            }
            rebuildMultiStopUi()
        })
        msActionRow.addView(View(this).apply {
            layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
        })
        msActionRow.addView(makeMsChip("Tìm đường", "#1A73E8", "#FFFFFF") {
            runMultiStopRoute()
        })
        msActionRow.addView(makeMsChip("Ẩn", "#F1F3F4", "#5F6368") {
            showMultiStopPlanner = false
            editingRouteSlot = null
            etSearch.hint = "Bạn muốn đi đâu?"
            multiStopCard.visibility = View.GONE
            btnMultiStopToggle?.text = "+"
        })
        multiStopCard.addView(msActionRow)
        topOverlayContainer.addView(multiStopCard)

        // 2A-2. Horizontal Google Maps Nearby & Quick Chips Bar
        nearbyChipsScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            clipToPadding = false
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(8)
            }
        }
        nearbyChipsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), dp(2), dp(8), dp(2))
        }
        nearbyChipsScroll.addView(nearbyChipsRow)
        rebuildNearbyChips()
        topOverlayContainer.addView(nearbyChipsScroll)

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

        val btnNavGear = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "gear", 20, Color.WHITE))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Cài đặt"
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#33FFFFFF"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(36)).apply {
                marginStart = dp(6)
            }
            setOnClickListener { openSettingsDialog() }
        }
        primaryTurnBanner.addView(tvNavBannerArrow)
        primaryTurnBanner.addView(turnTextCol)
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

        // Status strip below turn banner: ● [batt] Thẻ xx% | GPS ±Xm | ⚙ Cài đặt
        navStatusStrip = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(7) }
        }
        navTagPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pillDrawable("#EE1F2227", "#353942", 16)
            elevation = dp(4).toFloat()
            setPadding(dp(10), dp(6), dp(10), dp(6))
            setOnClickListener { openBlePickerDialog() }
        }
        tvNavTagDot = TextView(this).apply {
            text = "●"
            textSize = 10f
            setTextColor(Color.parseColor("#9AA0A6"))
            setPadding(0, 0, dp(4), 0)
        }
        ivNavTagBattery = ImageView(this).apply {
            setImageDrawable(makeBatteryIconDrawable(80, Color.parseColor("#34D399")))
            layoutParams = LinearLayout.LayoutParams(dp(18), dp(11)).apply { marginEnd = dp(4) }
        }
        tvNavTagLabel = TextView(this).apply {
            text = "Thẻ --%"
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#E8EAED"))
        }
        navTagPill.addView(tvNavTagDot)
        navTagPill.addView(ivNavTagBattery)
        navTagPill.addView(tvNavTagLabel)

        tvNavGpsPill = TextView(this).apply {
            text = "GPS --"
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#E8EAED"))
            background = pillDrawable("#EE1F2227", "#353942", 16)
            elevation = dp(4).toFloat()
            setPadding(dp(11), dp(6), dp(11), dp(6))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginStart = dp(6) }
        }

        val navSpacer = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
        }

        navSettingsPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pillDrawable("#EE1F2227", "#353942", 16)
            elevation = dp(4).toFloat()
            setPadding(dp(10), dp(6), dp(11), dp(6))
            setOnClickListener { openSettingsDialog() }
            addView(ImageView(this@MainActivity).apply {
                setImageDrawable(UiIcons.icon(this@MainActivity, "gear", 14, Color.parseColor("#E8EAED")))
                layoutParams = LinearLayout.LayoutParams(dp(14), dp(14)).apply { marginEnd = dp(5) }
            })
            addView(TextView(this@MainActivity).apply {
                text = "Cài đặt"
                textSize = 11.5f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#E8EAED"))
            })
        }
        navStatusStrip.addView(navTagPill)
        navStatusStrip.addView(tvNavGpsPill)
        navStatusStrip.addView(navSpacer)
        navStatusStrip.addView(navSettingsPill)
        navTopContainer.addView(navStatusStrip)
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
            layoutParams = FrameLayout.LayoutParams(dp(212), FrameLayout.LayoutParams.WRAP_CONTENT).apply {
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
            setPadding(dp(3), dp(5), dp(3), dp(1))
        }
        tvPipStatusText = TextView(this).apply {
            text = "Đồng hồ chờ · "
            textSize = 10f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#9AA0A6"))
            maxLines = 1
        }
        tvPipRadius = TextView(this).apply {
            text = "260m"
            textSize = 10f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#9AA0A6"))
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        ivPipBatteryIcon = ImageView(this).apply {
            setImageDrawable(makeBatteryIconDrawable(80, Color.parseColor("#34D399")))
            layoutParams = LinearLayout.LayoutParams(dp(15), dp(9)).apply {
                marginStart = dp(4)
                marginEnd = dp(3)
            }
        }
        tvPipBattery = TextView(this).apply {
            text = "--%"
            textSize = 10f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#34D399"))
            maxLines = 1
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(5) }
        }
        tvPipMode = TextView(this).apply {
            text = "0.5s"
            textSize = 10f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#38BDF8"))
            background = pillDrawable("#17333A", "#255863", 10)
            setPadding(dp(6), dp(2), dp(6), dp(2))
            setOnClickListener {
                val svc = NavigationForegroundService.instance ?: return@setOnClickListener
                svc.cycleFastRefreshMode()
                tvPipMode.text = svc.getFastRefreshModeShortLabel()
                showFloatingNotice(svc.getFastRefreshModeLabel())
            }
        }
        pipFooter.addView(tvPipStatusText)
        pipFooter.addView(tvPipRadius)
        ivPipBatteryIcon.visibility = View.GONE
        tvPipBattery.visibility = View.GONE
        pipFooter.addView(tvPipMode)
        einkPipCard.addView(pipFooter)

        // Direct, ultra-responsive 2-finger pinch-to-zoom across the ENTIRE E-Ink card (black bezel + white screen + footer)
        val pipHoldHandler = android.os.Handler(android.os.Looper.getMainLooper())
        var pipLongPressTriggered = false
        val pipHoldRunnable = Runnable {
            if (!touchMovedFar && !pipMovedWhileDrag && !isPinching) {
                pipLongPressTriggered = true
                einkPipCard.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                showMiniPipToggleDialog()
            }
        }
        val pipTouchHandler = View.OnTouchListener { v, event ->
            val action = event.actionMasked
            if (event.pointerCount >= 2) {
                pipHoldHandler.removeCallbacks(pipHoldRunnable)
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
                    pipDragStartRawX = event.rawX
                    pipDragStartRawY = event.rawY
                    pipStartTransX = einkPipCard.translationX
                    pipStartTransY = einkPipCard.translationY
                    pipMovedWhileDrag = false
                    pipLongPressTriggered = false
                    pipHoldHandler.removeCallbacks(pipHoldRunnable)
                    pipHoldHandler.postDelayed(pipHoldRunnable, 650L)
                }
                MotionEvent.ACTION_MOVE -> {
                    val dxRaw = event.rawX - pipDragStartRawX
                    val dyRaw = event.rawY - pipDragStartRawY
                    if (hypot(dxRaw.toDouble(), dyRaw.toDouble()) > dp(10)) {
                        pipHoldHandler.removeCallbacks(pipHoldRunnable)
                        touchMovedFar = true
                        pipMovedWhileDrag = true
                        val p = einkPipCard.parent as? View
                        if (p != null) {
                            val minTx = -einkPipCard.left.toFloat()
                            val maxTx = (p.width - einkPipCard.right).toFloat().coerceAtLeast(minTx)
                            val minTy = (topBarInsetPx - einkPipCard.top).toFloat()
                            val maxTy = ((p.height - navBarInsetPx) - einkPipCard.bottom).toFloat().coerceAtLeast(minTy)
                            einkPipCard.translationX = if (pipExpanded) 0f else (pipStartTransX + dxRaw).coerceIn(minTx, maxTx)
                            einkPipCard.translationY = (pipStartTransY + dyRaw).coerceIn(minTy, maxTy)
                        }
                    }
                }
                MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    pipHoldHandler.removeCallbacks(pipHoldRunnable)
                    if (pipLongPressTriggered) {
                        pipLongPressTriggered = false
                        return@OnTouchListener true
                    }
                    if (isPinching) {
                        if (event.pointerCount <= 2) {
                            isPinching = false
                            val finalRadius = lastAppliedPinchRadius.coerceIn(100, 5000)
                            NavigationForegroundService.instance?.setMinimapRadiusMeters(finalRadius, pushToTag = true)
                            showFloatingNotice("Bán kính bản đồ mini: ${formatRadius(finalRadius)}", 1500L)
                        }
                        return@OnTouchListener true
                    }
                    if (action == MotionEvent.ACTION_UP && pipMovedWhileDrag && !pipExpanded) {
                        getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).edit()
                            .putFloat("pip_trans_x", einkPipCard.translationX)
                            .putFloat("pip_trans_y", einkPipCard.translationY)
                            .apply()
                    }
                    if (action == MotionEvent.ACTION_UP && !touchMovedFar && !pipMovedWhileDrag && (System.currentTimeMillis() - touchDownTime) < 350L) {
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

        // LAYER 4: Speedometer + Traffic Signs Row (Navigation Mode bottom-left above E-Ink card)
        speedHudRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            elevation = dp(6).toFloat()
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.BOTTOM or Gravity.START
                setMargins(dp(12), 0, 0, dp(120))
            }
        }
        speedBadge = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#E61F2937"))
                setStroke(dp(2), Color.parseColor("#4B5563"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(56), dp(56))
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

        ivSpeedLimitSign = ImageView(this).apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(dp(46), dp(46)).apply { marginStart = dp(8) }
        }
        ivResidentialSign = ImageView(this).apply {
            setImageDrawable(UiIcons.residentialZoneSign(this@MainActivity, 52, 38))
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(dp(52), dp(38)).apply { marginStart = dp(6) }
        }
        nextSpeedBadge = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            setPadding(dp(4), dp(4), dp(8), dp(4))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(20).toFloat()
                setColor(Color.parseColor("#CC141A24"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginStart = dp(6) }
        }
        ivNextSpeedLimitSign = ImageView(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(30), dp(30))
        }
        tvNextSpeedDist = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginStart = dp(5) }
        }
        nextSpeedBadge.addView(ivNextSpeedLimitSign)
        nextSpeedBadge.addView(tvNextSpeedDist)
        cameraHudBadge = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginStart = dp(8) }
        }
        val ivCameraIcon = ImageView(this).apply {
            setImageDrawable(object : android.graphics.drawable.Drawable() {
                private val fill = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.WHITE
                    style = android.graphics.Paint.Style.FILL
                    setShadowLayer(4f, 0f, 1.5f, Color.parseColor("#CC000000"))
                }
                private val lens = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.parseColor("#FF1F2937")
                    style = android.graphics.Paint.Style.FILL
                }
                override fun draw(canvas: android.graphics.Canvas) {
                    val b = bounds
                    val w = b.width().toFloat()
                    val h = b.height().toFloat()
                    val body = android.graphics.RectF(w * 0.08f, h * 0.18f, w * 0.68f, h * 0.82f)
                    canvas.drawRoundRect(body, w * 0.12f, w * 0.12f, fill)
                    val hood = android.graphics.Path().apply {
                        moveTo(w * 0.68f, h * 0.36f)
                        lineTo(w * 0.94f, h * 0.22f)
                        lineTo(w * 0.94f, h * 0.78f)
                        lineTo(w * 0.68f, h * 0.64f)
                        close()
                    }
                    canvas.drawPath(hood, fill)
                    canvas.drawCircle(body.centerX(), body.centerY(), h * 0.14f, lens)
                }
                override fun setAlpha(alpha: Int) { fill.alpha = alpha; lens.alpha = alpha }
                override fun setColorFilter(cf: android.graphics.ColorFilter?) { fill.colorFilter = cf; lens.colorFilter = cf }
                @Deprecated("Deprecated in Java")
                override fun getOpacity(): Int = android.graphics.PixelFormat.TRANSLUCENT
            })
            setLayerType(View.LAYER_TYPE_SOFTWARE, null)
            layoutParams = LinearLayout.LayoutParams(dp(24), dp(18))
        }
        tvCameraDist = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setShadowLayer(4f, 0f, 1.5f, Color.parseColor("#EE000000"))
        }
        cameraHudBadge.addView(ivCameraIcon)
        cameraHudBadge.addView(tvCameraDist)
        speedHudRow.addView(speedBadge)
        speedHudRow.addView(ivSpeedLimitSign)
        speedHudRow.addView(ivResidentialSign)
        speedHudRow.addView(nextSpeedBadge)
        speedHudRow.addView(cameraHudBadge)
        root.addView(speedHudRow)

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
            setPadding(dp(18), dp(10), dp(18), dp(14))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.BOTTOM
            }
        }

        // 5A. Explore Mode Sheet (matches approved commercial demo 1000332603.jpg)
        exploreSheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        val grabHandle = View(this).apply {
            background = pillDrawable(if (currentIsDark) "#4B5563" else "#CBD5E1", "#00000000", 3)
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(4)).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                topMargin = dp(2)
                bottomMargin = dp(10)
            }
        }
        exploreSheet.addView(grabHandle)
        // Header row: shown only when a route is previewed before starting navigation
        val sheetHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(10) }
        }
        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val statusRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        pbRoutingSpinner = ProgressBar(this).apply {
            isIndeterminate = true
            visibility = View.GONE
            indeterminateTintList = android.content.res.ColorStateList.valueOf(Color.parseColor("#1A73E8"))
            layoutParams = LinearLayout.LayoutParams(dp(18), dp(18)).apply { marginEnd = dp(8) }
        }
        tvNavStatus = TextView(this).apply {
            text = "Sẵn sàng dẫn đường"
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            maxLines = 1
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        statusRow.addView(pbRoutingSpinner)
        statusRow.addView(tvNavStatus)
        tvTransferInfo = TextView(this).apply {
            text = "Chạm bản đồ hoặc tìm địa điểm để bắt đầu"
            textSize = 12f
            setTextColor(Color.parseColor("#5F6368"))
            maxLines = 1
            setPadding(0, dp(2), 0, 0)
        }
        titleCol.addView(statusRow)
        titleCol.addView(tvTransferInfo)

        btnSendTag = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "clock", 18, Color.parseColor("#1F1F1F")))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Về đồng hồ"
            background = pillDrawable("#F1F3F4", "#DADCE0", 19)
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(38)).apply { marginStart = dp(8) }
            setOnClickListener {
                NavigationForegroundService.instance?.returnTagToClock()
                showFloatingNotice("Đã chuyển thẻ E-Ink về Đồng hồ")
            }
        }
        btnCancelNav = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "close", 18, Color.parseColor("#C5221F")))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Hủy tuyến"
            background = pillDrawable("#FCE8E6", "#F6AEA9", 19)
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(38)).apply { marginStart = dp(6) }
            visibility = View.GONE
            setOnClickListener {
                etSearch.setText("")
                hideSearchResults()
                NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
            }
        }
        sheetHeader.addView(titleCol)
        sheetHeader.addView(btnSendTag)
        sheetHeader.addView(btnCancelNav)
        exploreSheet.addView(sheetHeader)

        // Unified Segmented Control: Xe máy | Ô tô (shown when a route is previewed)
        val modeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            background = pillDrawable("#EBEFF4", "#DADCE0", 20)
            setPadding(dp(3), dp(3), dp(3), dp(3))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(40)
            ).apply { bottomMargin = dp(10) }
        }
        btnModeMoto = TextView(this).apply {
            text = "Xe máy"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f).apply { marginEnd = dp(3) }
            setOnClickListener {
                it.animate().scaleX(0.92f).scaleY(0.92f).setDuration(80).withEndAction {
                    it.animate().scaleX(1f).scaleY(1f).setDuration(140).start()
                }.start()
                NavigationForegroundService.instance?.setTravelMode("TWO_WHEELER")
                refreshTravelModePills("TWO_WHEELER")
            }
        }
        btnModeCar = TextView(this).apply {
            text = "Ô tô"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            setOnClickListener {
                it.animate().scaleX(0.92f).scaleY(0.92f).setDuration(80).withEndAction {
                    it.animate().scaleX(1f).scaleY(1f).setDuration(140).start()
                }.start()
                NavigationForegroundService.instance?.setTravelMode("DRIVE")
                refreshTravelModePills("DRIVE")
            }
        }
        modeRow.addView(btnModeMoto)
        modeRow.addView(btnModeCar)
        exploreSheet.addView(modeRow)
        refreshTravelModePills(NavigationForegroundService.instance?.getSettings()?.travelMode ?: "TWO_WHEELER")

        // Approved Demo Action Row: big blue primary CTA + compact "Đồng hồ" pill
        val actionRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        btnPrimaryStart = makeActionPill("Bắt đầu dẫn đường", "#2563EB", "#FFFFFF", weight = 1f, iconName = "play") {
            val q = etSearch.text.toString().trim()
            val st = NavigationForegroundService.state.value
            when {
                st.activeRoute != null && !st.isNavigating -> {
                    setEinkPipExpanded(false)
                    phoneMapView.locateNorthUp()
                    NavigationForegroundService.instance?.startActiveRouteReal()
                }
                q.length >= 2 -> performSearch(autoStartIfSingle = true)
                else -> {
                    etSearch.requestFocus()
                    etSearch.postDelayed({
                        val imm = getSystemService(INPUT_METHOD_SERVICE) as? InputMethodManager
                        imm?.showSoftInput(etSearch, InputMethodManager.SHOW_IMPLICIT)
                    }, 100L)
                    showFloatingNotice("Nhập điểm đến hoặc chạm trực tiếp lên bản đồ")
                }
            }
        }
        btnPrimaryStart.layoutParams = LinearLayout.LayoutParams(0, dp(46), 1f).apply { marginEnd = dp(8) }
        btnPrimaryStart.textSize = 14.5f
        btnPrimaryStart.background = pillDrawable("#2563EB", "#3B82F6", 14)
        attachPressFeedback(btnPrimaryStart)
        run {
            val holdHandler = android.os.Handler(android.os.Looper.getMainLooper())
            var longPressTriggered = false
            val holdRunnable = Runnable {
                longPressTriggered = true
                btnPrimaryStart.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                setEinkPipExpanded(false)
                phoneMapView.locateNorthUp()
                showFloatingNotice("Chạy thử Phố cổ ~5km (3 điểm dừng)")
                NavigationForegroundService.instance?.startOldQuarterDemo5km()
            }
            btnPrimaryStart.setOnTouchListener { v, event ->
                when (event.actionMasked) {
                    android.view.MotionEvent.ACTION_DOWN -> {
                        longPressTriggered = false
                        v.animate().scaleX(0.97f).scaleY(0.97f).setDuration(90L).start()
                        holdHandler.removeCallbacks(holdRunnable)
                        holdHandler.postDelayed(holdRunnable, 3000L)
                        false
                    }
                    android.view.MotionEvent.ACTION_UP, android.view.MotionEvent.ACTION_CANCEL -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(120L).start()
                        holdHandler.removeCallbacks(holdRunnable)
                        longPressTriggered
                    }
                    else -> false
                }
            }
        }

        btnMockNav = makeActionPill("Đồng hồ", if (currentIsDark) "#1F2227" else "#F1F3F4", if (currentIsDark) "#E8EAED" else "#1F1F1F", weight = 0f) {
            val sent = NavigationForegroundService.instance?.returnTagToClock() == true
            if (sent) {
                showFloatingNotice("Đã gửi Đồng hồ chờ (Refresh B/W)")
            } else {
                showFloatingNotice("Chưa kết nối thẻ E-Ink · Đang thử kết nối lại...")
            }
        }
        btnMockNav.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(46))
        btnMockNav.textSize = 14f
        btnMockNav.setPadding(dp(18), 0, dp(18), 0)
        btnMockNav.background = pillDrawable(if (currentIsDark) "#1F2227" else "#F1F3F4", if (currentIsDark) "#353942" else "#DADCE0", 14)
        attachPressFeedback(btnMockNav)
        run {
            val h = android.os.Handler(android.os.Looper.getMainLooper())
            var holdStage = 0
            val r3 = Runnable {
                holdStage = 1
                btnMockNav.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                showFloatingNotice("Thả tay để Refresh 3 màu (BWR) · Giữ tiếp 5s về Đồng hồ gốc")
            }
            val r5 = Runnable {
                holdStage = 2
                btnMockNav.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                NavigationForegroundService.instance?.returnToNativeClock()
                showFloatingNotice("Đang chuyển thẻ về Đồng hồ gốc...")
            }
            btnMockNav.setOnTouchListener { v, event ->
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        holdStage = 0
                        v.animate().scaleX(0.97f).scaleY(0.97f).setDuration(90L).start()
                        h.removeCallbacks(r3)
                        h.removeCallbacks(r5)
                        h.postDelayed(r3, 3000L)
                        h.postDelayed(r5, 5000L)
                        false
                    }
                    MotionEvent.ACTION_UP -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(120L).start()
                        h.removeCallbacks(r3)
                        h.removeCallbacks(r5)
                        if (holdStage == 1) {
                            NavigationForegroundService.instance?.returnTagToClockFullRefresh()
                            showFloatingNotice("Đang Full Refresh 3 màu (BWR)...")
                            true
                        } else {
                            holdStage >= 2
                        }
                    }
                    MotionEvent.ACTION_CANCEL -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(120L).start()
                        h.removeCallbacks(r3)
                        h.removeCallbacks(r5)
                        true
                    }
                    else -> false
                }
            }
        }
        actionRow.addView(btnPrimaryStart)
        actionRow.addView(btnMockNav)
        exploreSheet.addView(actionRow)
        bottomContainer.addView(exploreSheet)

        // 5B. Google Maps Navigation Bottom Bar (✕ | ETA green + km · arrival | Gửi thẻ)
        navBottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            setPadding(0, dp(2), 0, dp(2))
        }
        val btnExitNav = ImageView(this).apply {
            navExitBtnRef = this
            setImageDrawable(UiIcons.icon(this@MainActivity, "close", 20, Color.parseColor("#EF4444")))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Thoát dẫn đường"
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#2A181B"))
                setStroke(dp(1), Color.parseColor("#7F1D1D"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
            setOnClickListener {
                etSearch.setText("")
                hideSearchResults()
                showMockSpeedDrawer = false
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
            btnNavMockRef = this
            text = "Mô phỏng"
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#E8EAED"))
            background = pillDrawable("#2B2F36", "#3C414B", 18)
            setPadding(dp(14), dp(9), dp(14), dp(9))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.marginEnd = dp(6)
            layoutParams = lp
            setOnClickListener {
                val svc = NavigationForegroundService.instance ?: return@setOnClickListener
                if (!NavigationForegroundService.state.value.isMockMode) {
                    svc.startMockNavigation()
                    showMockSpeedDrawer = true
                    mockSpeedBox.visibility = View.VISIBLE
                    showFloatingNotice("Đang chạy mô phỏng trên tuyến này")
                } else {
                    showMockSpeedDrawer = !showMockSpeedDrawer
                    mockSpeedBox.visibility = if (showMockSpeedDrawer) View.VISIBLE else View.GONE
                }
            }
        }
        btnNavSend = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "clock", 20, Color.parseColor("#1F1F1F")))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Về đồng hồ"
            background = pillDrawable("#F1F3F4", "#DADCE0", 22)
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
            visibility = View.GONE
            setOnClickListener {
                NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
                NavigationForegroundService.instance?.returnTagToClock()
                showFloatingNotice("Kết thúc hành trình · Đã về Đồng hồ")
            }
            run {
                val h = android.os.Handler(android.os.Looper.getMainLooper())
                var lpDone = false
                val r = Runnable {
                    lpDone = true
                    performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                    NavigationForegroundService.instance?.returnTagToClockFullRefresh()
                    showFloatingNotice("Đang Full Refresh khử bóng mờ...")
                }
                setOnTouchListener { v, event ->
                    when (event.actionMasked) {
                        MotionEvent.ACTION_DOWN -> {
                            lpDone = false
                            v.animate().scaleX(0.94f).scaleY(0.94f).setDuration(90L).start()
                            h.removeCallbacks(r)
                            h.postDelayed(r, 2000L)
                            false
                        }
                        MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                            v.animate().scaleX(1f).scaleY(1f).setDuration(120L).start()
                            h.removeCallbacks(r)
                            lpDone
                        }
                        else -> false
                    }
                }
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
        sbMockSpeed = SeekBar(this).apply {
            max = 300
            progress = 32
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, fromUser: Boolean) {
                    val kmh = if (p <= 200) {
                        ((10.0 + (p * 190.0) / 200.0) / 5.0).toInt().coerceAtLeast(2) * 5
                    } else {
                        ((200.0 + (p - 200) * 18.0) / 10.0).toInt() * 10
                    }.coerceIn(10, 2000)
                    tvMockSpeed.text = "Tốc độ chạy thử: $kmh km/h"
                    if (fromUser) {
                        NavigationForegroundService.instance?.setMockSpeedKmh(kmh)
                    }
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

            bottomContainer.setPadding(dp(18), dp(10), dp(18), maxOf(bars.bottom, dp(10)) + dp(4))
            val imeVisible = insets.isVisible(WindowInsetsCompat.Type.ime())
            if (lastImeVisible && !imeVisible && ::etSearch.isInitialized && etSearch.text.toString().trim().isEmpty()) {
                etSearch.clearFocus()
                hideSearchResults()
            }
            lastImeVisible = imeVisible
            updateOverlayPositions()
            insets
        }

        topOverlayContainer.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            updateOverlayPositions()
        }
        bottomContainer.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            updateOverlayPositions()
        }

        val spInit = getSharedPreferences("eink_nav_prefs", MODE_PRIVATE)
        showMiniPip = spInit.getBoolean("show_mini_pip", true)
        einkPipCard.visibility = if (showMiniPip) View.VISIBLE else View.GONE
        val savedPipX = spInit.getFloat("pip_trans_x", 0f)
        val savedPipY = spInit.getFloat("pip_trans_y", 0f)
        einkPipCard.post {
            val p = einkPipCard.parent as? View ?: return@post
            val minTx = -einkPipCard.left.toFloat()
            val maxTx = (p.width - einkPipCard.right).toFloat().coerceAtLeast(minTx)
            val minTy = (topBarInsetPx - einkPipCard.top).toFloat()
            val maxTy = ((p.height - navBarInsetPx) - einkPipCard.bottom).toFloat().coerceAtLeast(minTy)
            einkPipCard.translationX = savedPipX.coerceIn(minTx, maxTx)
            einkPipCard.translationY = savedPipY.coerceIn(minTy, maxTy)
        }
        setContentView(root)
        onBackPressedDispatcher.addCallback(this, object : androidx.activity.OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (::resultsCard.isInitialized && (resultsCard.visibility == View.VISIBLE || etSearch.hasFocus())) {
                    etSearch.clearFocus()
                    hideKeyboard()
                    hideSearchResults()
                } else {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                    isEnabled = true
                }
            }
        })
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (ev.actionMasked == MotionEvent.ACTION_DOWN && ::resultsCard.isInitialized && resultsCard.visibility == View.VISIBLE) {
            val x = ev.rawX.toInt()
            val y = ev.rawY.toInt()
            val searchLoc = IntArray(2)
            val cardLoc = IntArray(2)
            searchPill.getLocationOnScreen(searchLoc)
            resultsCard.getLocationOnScreen(cardLoc)
            val inSearch = x >= searchLoc[0] && x <= searchLoc[0] + searchPill.width &&
                y >= searchLoc[1] && y <= searchLoc[1] + searchPill.height
            val inCard = x >= cardLoc[0] && x <= cardLoc[0] + resultsCard.width &&
                y >= cardLoc[1] && y <= cardLoc[1] + resultsCard.height
            if (!inSearch && !inCard) {
                etSearch.clearFocus()
                hideKeyboard()
                hideSearchResults()
            }
        }
        return super.dispatchTouchEvent(ev)
    }

    private fun updateOverlayPositions() {
        val topBarH = if (lastIsNavigating) {
            val h = navTopContainer.height
            topBarInsetPx + (if (h > 0) h + dp(18) else dp(108))
        } else {
            topBarInsetPx + dp(116)
        }

        val sheetH = if (bottomContainer.height > 0) bottomContainer.height else (navBarInsetPx + dp(170))
        (speedHudRow.layoutParams as FrameLayout.LayoutParams).bottomMargin = sheetH + dp(14)
        speedHudRow.requestLayout()

        val speedRowH = if (lastIsNavigating) {
            (if (speedHudRow.height > 0) speedHudRow.height else dp(52)) + dp(10)
        } else {
            0
        }
        (einkPipCard.layoutParams as FrameLayout.LayoutParams).bottomMargin = sheetH + speedRowH + dp(14)
        einkPipCard.requestLayout()

        phoneMapView.setSafeInsets(topBarH, sheetH + dp(16))
    }

    private fun refreshTravelModePills(travelMode: String) {
        if (!::btnModeMoto.isInitialized || !::btnModeCar.isInitialized) return
        val isMoto = travelMode != "DRIVE"
        val activeBg = if (currentIsDark) "#1A73E8" else "#1A73E8"
        val activeStroke = if (currentIsDark) "#4D90FE" else "#1558B0"
        val activeFg = "#FFFFFF"
        val inactiveFg = if (currentIsDark) "#9AA0A6" else "#5F6368"
        btnModeMoto.background = if (isMoto) pillDrawable(activeBg, activeStroke, 17) else null
        btnModeMoto.setTextColor(Color.parseColor(if (isMoto) activeFg else inactiveFg))
        btnModeMoto.animate().alpha(if (isMoto) 1f else 0.72f).setDuration(150).start()
        btnModeCar.background = if (!isMoto) pillDrawable(activeBg, activeStroke, 17) else null
        btnModeCar.setTextColor(Color.parseColor(if (!isMoto) activeFg else inactiveFg))
        btnModeCar.animate().alpha(if (!isMoto) 1f else 0.72f).setDuration(150).start()
    }

    private fun toggleEinkPipSize() {
        setEinkPipExpanded(!pipExpanded)
    }

    private fun setEinkPipExpanded(expanded: Boolean) {
        if (pipExpanded == expanded) return
        pipExpanded = expanded
        val lp = einkPipCard.layoutParams as FrameLayout.LayoutParams
        if (pipExpanded) {
            lp.width = FrameLayout.LayoutParams.MATCH_PARENT
            lp.marginStart = dp(10)
            lp.marginEnd = dp(10)
            einkPipCard.translationX = 0f
        } else {
            lp.width = dp(186)
            lp.marginStart = dp(12)
            lp.marginEnd = dp(12)
            einkPipCard.translationX = getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).getFloat("pip_trans_x", 0f)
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
        val cSurfaceAlt = if (dark) "#2B2F36" else "#F1F3F4"
        val cBorder = if (dark) "#3C414B" else "#DADCE0"

        fun showUnifiedPopup(title: String, buildContent: (LinearLayout, AlertDialog) -> Unit) {
            val dBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
            val dContainer = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL
                background = roundedDialogBg(dBg, dark)
                setPadding(dp(18), dp(16), dp(18), dp(12))
            }
            dContainer.addView(TextView(this@MainActivity).apply {
                text = title
                textSize = 17f
                setTypeface(null, Typeface.BOLD)
                setTextColor(cText)
                setPadding(0, 0, 0, dp(10))
            })
            val body = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(0, dp(2), 0, dp(6))
            }
            dContainer.addView(ScrollView(this@MainActivity).apply {
                addView(body)
            })
            val dBtnBar = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.END
                setPadding(0, dp(10), 0, dp(2))
            }
            val dBtnDone = TextView(this@MainActivity).apply {
                text = "Đóng"
                textSize = 14f
                setTypeface(null, Typeface.BOLD)
                setTextColor(cAccent)
                setPadding(dp(16), dp(8), dp(8), dp(8))
            }
            dBtnBar.addView(dBtnDone)
            dContainer.addView(dBtnBar)
            val dlg = AlertDialog.Builder(this@MainActivity).setView(dContainer).create()
            dlg.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
            dBtnDone.setOnClickListener { dlg.dismiss() }
            buildContent(body, dlg)
            dlg.show()
        }

        // Commercial Settings UI helpers matching approved demo (1000332604.jpg)
        val cCardBg = if (dark) "#181C24" else "#FFFFFF"
        val cTrackBg = if (dark) "#10141B" else "#ECEFF3"
        val cDivider = Color.parseColor(if (dark) "#232833" else "#EAECEF")
        val cBlueSolid = "#2563EB"
        val cBlueBg = if (dark) "#172A46" else "#E8F0FE"
        val cBlueBorder = if (dark) "#2B4C7E" else "#D2E3FC"

        fun makeSectionHeader(title: String, rightBadge: TextView? = null): LinearLayout =
            LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    topMargin = dp(16)
                    bottomMargin = dp(7)
                }
                setPadding(dp(4), 0, dp(4), 0)
                addView(TextView(this@MainActivity).apply {
                    text = title.uppercase(Locale.getDefault())
                    textSize = 11.5f
                    setTypeface(null, Typeface.BOLD)
                    letterSpacing = 0.06f
                    setTextColor(cSub)
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                })
                if (rightBadge != null) addView(rightBadge)
            }

        fun makeGroupedCard(): LinearLayout = LinearLayout(this@MainActivity).apply {
            orientation = LinearLayout.VERTICAL
            background = pillDrawable(cCardBg, cBorder, 16)
            setPadding(dp(14), dp(12), dp(14), dp(12))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        fun makeDivider(): View = View(this@MainActivity).apply {
            setBackgroundColor(cDivider)
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(1)).apply {
                topMargin = dp(4)
                bottomMargin = dp(4)
            }
        }

        fun makeNavRow(label: String, value: String? = null, onClick: () -> Unit): LinearLayout =
            LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                minimumHeight = dp(44)
                setPadding(dp(2), dp(10), dp(2), dp(10))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
                addView(TextView(this@MainActivity).apply {
                    text = label
                    textSize = 14f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(cText)
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                })
                if (!value.isNullOrEmpty()) {
                    addView(TextView(this@MainActivity).apply {
                        text = value
                        textSize = 13f
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(cAccent)
                        setPadding(dp(8), 0, dp(6), 0)
                    })
                }
                addView(TextView(this@MainActivity).apply {
                    text = "›"
                    textSize = 18f
                    setTextColor(cSub)
                })
                setOnClickListener { onClick() }
            }

        fun makePillToggleRow(label: String, initialChecked: Boolean, onToggle: (Boolean) -> Unit): LinearLayout {
            var checked = initialChecked
            val track = FrameLayout(this@MainActivity).apply {
                layoutParams = LinearLayout.LayoutParams(dp(44), dp(24))
            }
            val thumb = View(this@MainActivity).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.WHITE)
                }
                layoutParams = FrameLayout.LayoutParams(dp(18), dp(18)).apply {
                    gravity = Gravity.CENTER_VERTICAL
                }
            }
            fun applyToggleStyle(animated: Boolean) {
                track.background = pillDrawable(
                    if (checked) cBlueSolid else (if (dark) "#374151" else "#CBD5E1"),
                    if (checked) cBlueSolid else (if (dark) "#4B5563" else "#94A3B8"),
                    12
                )
                val targetX = if (checked) dp(23).toFloat() else dp(3).toFloat()
                if (animated) {
                    thumb.animate().translationX(targetX).setDuration(140L).start()
                } else {
                    thumb.translationX = targetX
                }
            }
            track.addView(thumb)
            applyToggleStyle(false)
            return LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                minimumHeight = dp(44)
                setPadding(dp(2), dp(8), dp(2), dp(8))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
                addView(TextView(this@MainActivity).apply {
                    text = label
                    textSize = 14f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(cText)
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                        marginEnd = dp(10)
                    }
                })
                addView(track)
                setOnClickListener {
                    checked = !checked
                    applyToggleStyle(true)
                    onToggle(checked)
                }
            }
        }

        fun makeSegmentedControl(
            labels: List<String>,
            initialIndex: Int,
            onSelect: (Int) -> Unit
        ): Pair<LinearLayout, List<TextView>> {
            val container = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                background = pillDrawable(cTrackBg, cBorder, 12)
                setPadding(dp(3), dp(3), dp(3), dp(3))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    topMargin = dp(5)
                    bottomMargin = dp(10)
                }
            }
            val items = mutableListOf<TextView>()
            fun styleAll(activeIdx: Int) {
                items.forEachIndexed { i, tv ->
                    val active = i == activeIdx
                    tv.setTextColor(if (active) Color.WHITE else cSub)
                    tv.background = if (active) pillDrawable(cBlueSolid, cBlueSolid, 9) else null
                }
            }
            labels.forEachIndexed { i, lbl ->
                val tv = TextView(this@MainActivity).apply {
                    text = lbl
                    textSize = 12.5f
                    setTypeface(null, Typeface.BOLD)
                    gravity = Gravity.CENTER
                    maxLines = 1
                    setPadding(dp(4), dp(8), dp(4), dp(8))
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                    setOnClickListener {
                        styleAll(i)
                        onSelect(i)
                    }
                }
                items += tv
                container.addView(tv)
            }
            styleAll(initialIndex.coerceIn(0, (labels.size - 1).coerceAtLeast(0)))
            return container to items
        }

        fun openUrlSafe(url: String) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
            } catch (_: Exception) {
                showFloatingNotice("Không thể mở liên kết")
            }
        }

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
        val btnBack = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "back", 22, cText))
            scaleType = ImageView.ScaleType.CENTER
            setPadding(dp(4), dp(4), dp(12), dp(4))
            layoutParams = LinearLayout.LayoutParams(dp(40), dp(36))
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
            background = pillDrawable(cBlueBg, cBlueBorder, 14)
            setPadding(dp(10), dp(4), dp(10), dp(4))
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
            setPadding(dp(14), dp(4), dp(14), navBarInsetPx + dp(28))
        }
        scroll.addView(col)
        outer.addView(scroll)

        fun clockStyleLabel(s: Int): String = when (s) {
            1 -> "Lớn + GPS"
            2 -> "Giờ + Thời tiết"
            3 -> "7 ngày"
            else -> "Cơ bản"
        }

        // SECTION 1: THIẾT BỊ E-INK (header with right-aligned PIN xx%)
        val bleState = NavigationForegroundService.state.value.ble
        val batPct = svc?.readTagBatteryPercent()
        val pinBadge = TextView(this).apply {
            text = if (batPct != null) "PIN $batPct%" else "PIN --%"
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(if (dark) Color.parseColor("#8AB4F8") else Color.parseColor("#1A73E8"))
            background = pillDrawable(if (dark) "#1E293B" else "#E8F0FE", if (dark) "#334155" else "#C2D7FA", 10)
            setPadding(dp(9), dp(4), dp(9), dp(4))
            setOnClickListener {
                val activeSvc = NavigationForegroundService.instance
                if (activeSvc == null || !NavigationForegroundService.state.value.ble.isConnected) {
                    showFloatingNotice("Chưa kết nối thẻ E-Ink")
                    return@setOnClickListener
                }
                showFloatingNotice("Đang đọc pin thẻ (0x180F + VN 0x17)...")
                activeSvc.readTagBatteryNow()
            }
        }
        tvSettingsPinBadge = pinBadge
        col.addView(makeSectionHeader("Thiết bị E-Ink", pinBadge))

        val bleCard = makeGroupedCard()
        val bleTopRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val bleDot = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (bleState.isConnected) Color.parseColor("#22C55E") else cSub)
            }
            layoutParams = LinearLayout.LayoutParams(dp(9), dp(9)).apply { marginEnd = dp(8) }
        }
        vSettingsBleDot = bleDot
        val bleInfoCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = dp(8) }
        }
        tvSettingsBleStatus = TextView(this).apply {
            text = if (bleState.isConnected) (bleState.connectedName ?: "").ifBlank { "Thẻ E-Ink" } else "Chưa kết nối thẻ"
            textSize = 15.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        tvSettingsBleSub = TextView(this).apply {
            text = svc?.getTagBatterySubtitle() ?: "Bấm Quét để tìm thẻ E-Ink"
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, dp(2), 0, 0)
        }
        bleInfoCol.addView(tvSettingsBleStatus)
        bleInfoCol.addView(tvSettingsBleSub)
        val btnScanCompact = TextView(this).apply {
            text = "Quét"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            background = pillDrawable(cBlueSolid, cBlueSolid, 12)
            setPadding(dp(18), dp(9), dp(18), dp(9))
            setOnClickListener { openBlePickerDialog() }
        }
        bleTopRow.addView(bleDot)
        bleTopRow.addView(bleInfoCol)
        bleTopRow.addView(btnScanCompact)
        bleCard.addView(bleTopRow)

        // Inset live E-Ink preview sub-card
        val previewBox = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pillDrawable(cTrackBg, cBorder, 12)
            setPadding(dp(9), dp(9), dp(12), dp(9))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(12) }
        }
        val thumbWrap = FrameLayout(this).apply {
            background = pillDrawable("#FFFFFF", if (dark) "#3C414B" else "#CBD5E1", 6)
            setPadding(dp(2), dp(2), dp(2), dp(2))
        }
        val ivPrev = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.WHITE)
            NavigationForegroundService.state.value.previewBitmap?.let { setImageBitmap(it) }
            layoutParams = FrameLayout.LayoutParams(dp(116), dp(59))
        }
        ivSettingsPreview = ivPrev
        thumbWrap.addView(ivPrev)
        val prevInfo = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) }
        }
        val tvClockLbl = TextView(this).apply {
            text = "Đồng hồ: ${clockStyleLabel(cfg.smartClockStyle)}"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
        }
        tvSettingsClockLabel = tvClockLbl
        prevInfo.addView(tvClockLbl)
        prevInfo.addView(TextView(this).apply {
            text = "B&W nhanh · 250×128"
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, dp(3), 0, 0)
        })
        prevInfo.addView(TextView(this).apply {
            text = "Xoay ${cfg.rotationDeg}°"
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, dp(1), 0, 0)
        })
        previewBox.addView(thumbWrap)
        previewBox.addView(prevInfo)
        bleCard.addView(previewBox)
        col.addView(bleCard)

        // SECTION 2: GIAO DIỆN & MÀN HÌNH
        col.addView(makeSectionHeader("Giao diện & Màn hình"))
        val displayCard = makeGroupedCard()

        displayCard.addView(makeLabel("Chủ đề").apply { setTextColor(cText); textSize = 14f; setTypeface(null, Typeface.BOLD) })
        val themeKeys = listOf("LIGHT", "DARK", "AUTO")
        val themeLabels = listOf("Sáng", "Tối", "Tự động")
        val curThemeIdx = themeKeys.indexOf(cfg.themeMode.uppercase()).let { if (it >= 0) it else 2 }
        displayCard.addView(makeSegmentedControl(themeLabels, curThemeIdx) { idx ->
            val key = themeKeys[idx]
            getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).edit().putString("theme_mode", key).apply()
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(themeMode = key))
            }
            refreshTheme()
            dialog.dismiss()
            openSettingsDialog()
        }.first)

        displayCard.addView(makeLabel("Mặt đồng hồ chờ").apply { setTextColor(cText); textSize = 14f; setTypeface(null, Typeface.BOLD) })
        val clockLabels = listOf("Cơ bản", "Lớn", "Giờ", "7 ngày")
        displayCard.addView(makeSegmentedControl(clockLabels, cfg.smartClockStyle.coerceIn(0, 3)) { styleVal ->
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(smartClockStyle = styleVal))
                s.sendSmartStandbyClock(fullRefresh = false, bwClearRefresh = true)
            }
            tvSettingsClockLabel?.text = "Đồng hồ: ${clockStyleLabel(styleVal)}"
            showFloatingNotice("Đã gửi mặt đồng hồ: ${clockLabels[styleVal]} (Refresh B/W)")
        }.first)

        displayCard.addView(makeLabel("Tốc độ làm mới").apply { setTextColor(cText); textSize = 14f; setTypeface(null, Typeface.BOLD) })
        val modeLabels = listOf("0.2s", "0.5s", "1.0s", "3.0s", "5.0s")
        val activeMode = svc?.getFastRefreshMode() ?: 1
        val (modeSeg, modeItems) = makeSegmentedControl(modeLabels, activeMode) { modeIdx ->
            NavigationForegroundService.instance?.let { s ->
                s.setFastRefreshMode(modeIdx)
                tvPipMode.text = s.getFastRefreshModeShortLabel()
            }
        }
        modeChipViews = modeItems
        displayCard.addView(modeSeg)

        displayCard.addView(makeDivider())
        displayCard.addView(makePillToggleRow("Làm mới nhanh", cfg.fastPartialRefresh) { checked ->
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(fastPartialRefresh = checked))
            }
        })
        displayCard.addView(makeDivider())
        displayCard.addView(makePillToggleRow("Màn hình nổi", showMiniPip) { checked ->
            showMiniPip = checked
            getSharedPreferences("eink_nav_prefs", MODE_PRIVATE)
                .edit().putBoolean("show_mini_pip", checked).apply()
            einkPipCard.visibility = if (checked) View.VISIBLE else View.GONE
            if (!checked) showFloatingNotice("Đã ẩn màn hình mini E-Ink")
        })
        displayCard.addView(makeDivider())

        val curFullVal = (NavigationForegroundService.instance?.getSettings() ?: cfg).fullRefreshEveryN
        var fullRowValTv: TextView? = null
        val fullRow = makeNavRow("Khử bóng mờ (Full)", if (curFullVal == 0) "Tắt" else "$curFullVal lần") {
            showUnifiedPopup("Khử bóng mờ sau mỗi") { body, dlg ->
                val cur = (NavigationForegroundService.instance?.getSettings() ?: cfg).fullRefreshEveryN
                fullRefreshOptions.forEach { n ->
                    val label = if (n == 0) "Tắt (không khử)" else "$n lần cập nhật"
                    val active = n == cur
                    body.addView(TextView(this@MainActivity).apply {
                        text = if (active) "●  $label" else label
                        textSize = 14f
                        setTypeface(null, if (active) Typeface.BOLD else Typeface.NORMAL)
                        setTextColor(if (active) cAccent else cText)
                        background = pillDrawable(if (active) cBlueBg else cSurfaceAlt, if (active) "#2563EB" else cBorder, 12)
                        setPadding(dp(14), dp(12), dp(14), dp(12))
                        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(6) }
                        setOnClickListener {
                            NavigationForegroundService.instance?.let { s ->
                                s.updateSettings(s.getSettings().copy(fullRefreshEveryN = n))
                            }
                            fullRowValTv?.text = if (n == 0) "Tắt" else "$n lần"
                            dlg.dismiss()
                        }
                    })
                }
            }
        }
        fullRowValTv = fullRow.getChildAt(1) as? TextView
        displayCard.addView(fullRow)
        displayCard.addView(makeDivider())

        val curRot = (NavigationForegroundService.instance?.getSettings() ?: cfg).rotationDeg
        var rotRowValTv: TextView? = null
        val rotRow = makeNavRow("Hướng xoay thẻ", "${curRot}°") {
            val rotOptions = listOf(270 to "270° (Chuẩn thẻ)", 90 to "90° (Đảo ngược 180°)", 0 to "0°", 180 to "180°")
            showUnifiedPopup("Hướng xoay màn hình thẻ 2.13\"") { body, dlg ->
                val cur = (NavigationForegroundService.instance?.getSettings() ?: cfg).rotationDeg
                rotOptions.forEach { (deg, label) ->
                    val active = deg == cur
                    body.addView(TextView(this@MainActivity).apply {
                        text = if (active) "●  $label" else label
                        textSize = 14f
                        setTypeface(null, if (active) Typeface.BOLD else Typeface.NORMAL)
                        setTextColor(if (active) cAccent else cText)
                        background = pillDrawable(if (active) cBlueBg else cSurfaceAlt, if (active) "#2563EB" else cBorder, 12)
                        setPadding(dp(14), dp(12), dp(14), dp(12))
                        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(6) }
                        setOnClickListener {
                            NavigationForegroundService.instance?.let { s ->
                                s.updateSettings(s.getSettings().copy(rotationDeg = deg))
                            }
                            rotRowValTv?.text = "${deg}°"
                            dlg.dismiss()
                        }
                    })
                }
            }
        }
        rotRowValTv = rotRow.getChildAt(1) as? TextView
        displayCard.addView(rotRow)
        col.addView(displayCard)

        // SECTION 3: BẢN ĐỒ & CHUYẾN ĐI
        col.addView(makeSectionHeader("Bản đồ & Chuyến đi"))
        val mapCard = makeGroupedCard()
        mapCard.addView(makeLabel("Bản đồ điện thoại").apply { setTextColor(cText); textSize = 14f; setTypeface(null, Typeface.BOLD) })
        val engineKeys = listOf("google", "vector")
        val engineLabels = listOf("Google Maps", "OpenMap")
        val savedMapEngine = getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).getString("map_engine", "google") ?: "google"
        val curEngineIdx = engineKeys.indexOf(savedMapEngine).let { if (it >= 0) it else 0 }
        mapCard.addView(makeSegmentedControl(engineLabels, curEngineIdx) { idx ->
            val key = engineKeys[idx]
            getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).edit().putString("map_engine", key).apply()
            if (key == "vector") {
                NavigationForegroundService.instance?.setMapLayers("m", false, false, false)
            }
            phoneMapView.setMapEngine(key)
            showFloatingNotice("Đã chọn bản đồ: ${engineLabels[idx]}")
        }.first)
        mapCard.addView(makeDivider())
        val savedShowRoadSigns = getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).getBoolean("show_road_signs", true)
        mapCard.addView(makePillToggleRow("Biển báo & ETC trên bản đồ", savedShowRoadSigns) { checked ->
            getSharedPreferences("eink_nav_prefs", MODE_PRIVATE).edit().putBoolean("show_road_signs", checked).apply()
            phoneMapView.setShowRoadSigns(checked)
            showFloatingNotice(if (checked) "Đã bật biển báo, camera & ETC" else "Đã tắt lớp biển báo trên bản đồ")
        })
        mapCard.addView(makeDivider())
        val radiusHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), dp(4), dp(2), dp(2))
        }
        radiusHeader.addView(TextView(this).apply {
            text = "Bán kính minimap"
            textSize = 14f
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
        mapCard.addView(makeDivider())
        mapCard.addView(makePillToggleRow("Smart Zoom minimap", cfg.smartZoomEnabled) { checked ->
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(smartZoomEnabled = checked))
            }
        })
        mapCard.addView(makeDivider())

        val clockDelayOptions = listOf(0 to "Tắt", 10 to "10s", 20 to "20s", 30 to "30s", 60 to "1p", 120 to "2p", 300 to "5p")
        fun delaySummary(on: Boolean, sec: Int): String =
            if (!on) "Tắt" else clockDelayOptions.firstOrNull { it.first == sec }?.second ?: "${sec}s"
        var autoClockValTv: TextView? = null
        val curCfgForClock = NavigationForegroundService.instance?.getSettings() ?: cfg
        val autoClockRow = makeNavRow("Tự về đồng hồ khi dừng", delaySummary(curCfgForClock.autoClockOnArrive, curCfgForClock.autoClockDelaySec)) {
            showUnifiedPopup("Tự về đồng hồ khi dừng") { body, dlg ->
                val cur = NavigationForegroundService.instance?.getSettings() ?: cfg
                body.addView(TextView(this@MainActivity).apply {
                    text = "Tự chuyển thẻ về mặt đồng hồ chờ sau khi dừng hoặc đến nơi."
                    textSize = 12.5f
                    setTextColor(cSub)
                    setPadding(0, 0, 0, dp(6))
                })
                clockDelayOptions.forEach { (sec, lbl) ->
                    val active = if (sec == 0) !cur.autoClockOnArrive else (cur.autoClockOnArrive && cur.autoClockDelaySec == sec)
                    body.addView(TextView(this@MainActivity).apply {
                        text = if (active) "●  $lbl" else lbl
                        textSize = 14f
                        setTypeface(null, if (active) Typeface.BOLD else Typeface.NORMAL)
                        setTextColor(if (active) cAccent else cText)
                        background = pillDrawable(if (active) cBlueBg else cSurfaceAlt, if (active) "#2563EB" else cBorder, 12)
                        setPadding(dp(14), dp(12), dp(14), dp(12))
                        layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(6) }
                        setOnClickListener {
                            NavigationForegroundService.instance?.let { s ->
                                val st = s.getSettings()
                                if (sec == 0) {
                                    s.updateSettings(st.copy(autoClockOnArrive = false))
                                } else {
                                    s.updateSettings(st.copy(autoClockOnArrive = true, autoClockDelaySec = sec))
                                }
                            }
                            autoClockValTv?.text = if (sec == 0) "Tắt" else lbl
                            dlg.dismiss()
                        }
                    })
                }
            }
        }
        autoClockValTv = autoClockRow.getChildAt(1) as? TextView
        mapCard.addView(autoClockRow)
        mapCard.addView(makeDivider())
        mapCard.addView(makePillToggleRow("Ghi nhật ký chuyến đi", cfg.tripHistoryEnabled) { checked ->
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(tripHistoryEnabled = checked))
            }
        })
        val tripsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        mapCard.addView(tripsContainer)
        fun rebuildTripsList() {
            tripsContainer.removeAllViews()
            val trips = NavigationForegroundService.instance?.getTripHistory() ?: emptyList()
            if (trips.isEmpty()) {
                tripsContainer.addView(makeLabel("Chưa có chuyến đi nào."))
                return
            }
            val headerRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { topMargin = dp(2); bottomMargin = dp(2) }
            }
            headerRow.addView(makeLabel("${trips.size} chuyến gần đây").apply {
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            })
            val btnClearAll = TextView(this).apply {
                text = "Xoá tất cả"
                textSize = 12f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#E53935"))
                setPadding(dp(8), dp(4), dp(4), dp(4))
                setOnClickListener {
                    NavigationForegroundService.instance?.clearTripHistory()
                    showFloatingNotice("Đã xoá toàn bộ nhật ký chuyến đi")
                    rebuildTripsList()
                }
            }
            headerRow.addView(btnClearAll)
            tripsContainer.addView(headerRow)
            for (t in trips.take(10)) {
                val km = String.format(Locale.US, "%.1f", t.distanceMeters / 1000.0)
                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { topMargin = dp(6) }
                }
                val btn = makeSettingsButton("${t.endLabel} · ${km}km · TB ${t.avgSpeedKmh}km/h") {
                    NavigationForegroundService.instance?.previewRoute(
                        PlaceResult(name = t.endLabel, address = "", lat = t.destLat, lng = t.destLng, placeId = "")
                    ) {}
                    showFloatingNotice("Đã chọn chạy lại: ${t.endLabel}")
                }.apply {
                    gravity = Gravity.CENTER_VERTICAL or Gravity.START
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                        marginEnd = dp(6)
                    }
                }
                val btnDel = TextView(this).apply {
                    text = "Xoá"
                    textSize = 12f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(Color.parseColor("#E53935"))
                    background = pillDrawable(if (currentIsDark) "#3A2326" else "#FCE8E6", if (currentIsDark) "#5C2E33" else "#F6AEA9", 10)
                    gravity = Gravity.CENTER
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    setOnClickListener {
                        NavigationForegroundService.instance?.deleteTripRecord(t.id)
                        showFloatingNotice("Đã xoá chuyến: ${t.endLabel}")
                        rebuildTripsList()
                    }
                }
                row.addView(btn)
                row.addView(btnDel)
                tripsContainer.addView(row)
            }
        }
        rebuildTripsList()
        col.addView(mapCard)

        // SECTION 4: CẢNH BÁO & TÍCH HỢP
        col.addView(makeSectionHeader("Cảnh báo & Tích hợp"))
        val alertCard = makeGroupedCard()
        alertCard.addView(makeNavRow("Âm thanh & cảnh báo") {
            showAudioAlertsPopup()
        })
        alertCard.addView(makeDivider())
        alertCard.addView(makePillToggleRow("Cầu nối Google Maps gốc", NavigationForegroundService.state.value.gmapsBridgeEnabled) { checked ->
            NavigationForegroundService.instance?.setGmapsBridgeEnabled(checked)
        })
        tvSettingsGmapsStatus = TextView(this).apply {
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(2), 0, dp(2), dp(6))
        }
        alertCard.addView(tvSettingsGmapsStatus)
        refreshGmapsPermissionBadge()
        alertCard.addView(makeDivider())
        alertCard.addView(makeNavRow("Quyền đọc thông báo Google Maps") {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        })
        col.addView(alertCard)

        // SECTION 5: HỆ THỐNG
        col.addView(makeSectionHeader("Hệ thống"))
        val sysCard = makeGroupedCard()
        sysCard.addView(makePillToggleRow("Cập nhật tự động", SelfUpdater.isAutoUpdateEnabled(this@MainActivity)) { checked ->
            SelfUpdater.setAutoUpdateEnabled(this@MainActivity, checked)
            syncAutoUpdateListener()
            showFloatingNotice(if (checked) "Đã bật tự động cập nhật" else "Đã tắt tự động cập nhật")
        })
        tvSettingsAutoUpdateHint = TextView(this).apply {
            textSize = 12f
            setTextColor(cSub)
            setPadding(dp(2), 0, dp(2), dp(8))
        }
        updateAutoUpdateHintText(SelfUpdater.isAutoUpdateEnabled(this))
        sysCard.addView(tvSettingsAutoUpdateHint)

        val sysRow = makeButtonRow()
        sysRow.addView(makeSettingsButton("Kiểm tra bản mới", primary = true) {
            triggerAutoUpdateCheck(silentIfUpToDate = false, forceFresh = true)
        })
        sysRow.addView(makeSettingsButton("Tối ưu pin nền") { requestBatteryExemption() }.apply {
            (layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0
        })
        sysCard.addView(sysRow)
        sysCard.addView(makeDivider())

        sysCard.addView(makeNavRow("Nâng cao (Proxy & GPS nền)") {
            showUnifiedPopup("Nâng cao (Proxy & GPS nền)") { body, dlg ->
                val cur = NavigationForegroundService.instance?.getSettings() ?: cfg
                val etProxy = EditText(this@MainActivity).apply {
                    hint = "https://eink-nav-proxy.xxx.workers.dev"
                    setHintTextColor(cSub)
                    setText(cur.proxyBaseUrl)
                    setTextColor(cText)
                    isSingleLine = true
                    textSize = 13f
                }
                val etToken = EditText(this@MainActivity).apply {
                    setHintTextColor(cSub)
                    setText(cur.appToken)
                    setTextColor(cText)
                    isSingleLine = true
                    textSize = 13f
                }
                body.addView(makeLabel("URL Proxy (để trống = 100% Free):"))
                body.addView(etProxy)
                body.addView(makeLabel("X-App-Token (tùy chọn):"))
                body.addView(etToken)
                val r1 = makeButtonRow()
                r1.addView(makeSettingsButton("Lưu Proxy", primary = true) {
                    NavigationForegroundService.instance?.let { s ->
                        s.updateSettings(
                            s.getSettings().copy(
                                proxyBaseUrl = etProxy.text.toString().trim(),
                                appToken = etToken.text.toString().trim()
                            )
                        )
                        showFloatingNotice("Đã lưu cấu hình Proxy")
                    }
                    dlg.dismiss()
                })
                r1.addView(makeSettingsButton("Dùng 100% Free") {
                    etProxy.setText("")
                    etToken.setText("")
                    NavigationForegroundService.instance?.let { s ->
                        s.updateSettings(s.getSettings().copy(proxyBaseUrl = "", appToken = ""))
                    }
                    showFloatingNotice("Đã chuyển sang chế độ 100% miễn phí")
                }.apply { (layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0 })
                body.addView(r1)
                val r2 = makeButtonRow()
                r2.addView(makeSettingsButton("Hướng dẫn cài đặt Proxy") {
                    openProxySetupGuideDialog()
                })
                r2.addView(makeSettingsButton("Quyền GPS nền") {
                    requestBackgroundLocation()
                }.apply { (layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0 })
                body.addView(r2)
            }
        })
        col.addView(sysCard)

        // SECTION 6: CHẨN ĐOÁN
        col.addView(makeSectionHeader("Chẩn đoán"))
        val diagCard = makeGroupedCard()
        diagCard.addView(makeNavRow("Công cụ thử nghiệm thẻ") {
            showUnifiedPopup("Công cụ thử nghiệm thẻ") { body, _ ->
                val r1 = makeButtonRow()
                r1.addView(makeSettingsButton("Gửi ảnh thử", primary = true) {
                    NavigationForegroundService.instance?.sendTestFrameNow()
                    showFloatingNotice("Đã gửi ảnh thử lên thẻ")
                })
                r1.addView(makeSettingsButton("Về đồng hồ") {
                    NavigationForegroundService.instance?.returnTagToClock()
                    showFloatingNotice("Đã chuyển thẻ về chế độ Đồng hồ")
                }.apply { (layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0 })
                body.addView(r1)

                val r2 = makeButtonRow()
                val speedBtn = makeSettingsButton(
                    if (NavigationForegroundService.instance?.isSpeedTestRunning() == true) "Dừng 00–100m" else "Chạy số 00–100m"
                ) {
                    val running = NavigationForegroundService.instance?.toggleMeterSpeedTest() == true
                    btnSettingsSpeedTest?.text = if (running) "Dừng 00–100m" else "Chạy số 00–100m"
                }
                btnSettingsSpeedTest = speedBtn
                r2.addView(speedBtn)
                r2.addView(makeSettingsButton("Thử giao diện rẽ") {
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
                }.apply { (layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0 })
                body.addView(r2)
            }
        })
        col.addView(diagCard)

        // SECTION 7: THÔNG TIN & ỨNG DỤNG KHÁC
        col.addView(makeSectionHeader("Thông tin & Ứng dụng khác"))
        val infoCard = makeGroupedCard()
        infoCard.addView(TextView(this).apply {
            text = "E-Ink Nav · v${BuildConfig.VERSION_NAME}"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
        })
        infoCard.addView(TextView(this).apply {
            text = "Thiết kế & phát triển bởi Nguyễn Trí Sang · trisanghy"
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, dp(2), 0, dp(6))
        })
        infoCard.addView(makeDivider())

        data class CreditApp(val name: String, val desc: String, val url: String, val badge: String)
        val creditApps = listOf(
            CreditApp("Open Car Auto", "Thay thế Android Auto toàn diện (Banking Shield, OEM Coach, đa màn hình)", "https://github.com/trisanghy/open-car-auto", "Mới"),
            CreditApp("Netspeed", "Theo dõi tốc độ mạng, phần cứng, quạt PWM & Firewall (Windows 11 / macOS)", "https://github.com/trisanghy/netspeed", "Mới"),
            CreditApp("Android Deep Optimizer", "Tối ưu sâu Android qua ADB không cần root (macOS & Windows)", "https://trisanghy.github.io/#du-an", "Công cụ"),
            CreditApp("Open Media Player", "Trình phát nhạc, video & IPTV đa nền tảng đồng bộ lời LRCLIB", "https://trisanghy.github.io/#du-an", "Media"),
            CreditApp("Open IPTV Pro", "Xem truyền hình IPTV hiện đại, nhẹ và mượt mà", "https://trisanghy.github.io/projects/open-iptv-pro/", "TV"),
            CreditApp("Keep Screen On", "Giữ sáng màn hình thông minh theo ứng dụng & lịch hẹn", "https://trisanghy.github.io/projects/open-awake/", "Tiện ích"),
            CreditApp("UE BOOM Control", "Điều khiển loa UE BOOM / MEGABOOM & tinh chỉnh EQ", "https://trisanghy.github.io/ue/", "Âm thanh"),
            CreditApp("Open Clipboard Pro", "Quản lý lịch sử clipboard & đồng bộ thông minh", "https://trisanghy.github.io/projects/open-clipboard-pro/", "Tiện ích")
        )
        infoCard.addView(makeNavRow("Credits & Khám phá ứng dụng", "8 ứng dụng") {
            showUnifiedPopup("Hệ sinh thái trisanghy") { body, _ ->
                creditApps.forEach { app ->
                    val item = LinearLayout(this@MainActivity).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                        background = pillDrawable(cSurfaceAlt, cBorder, 12)
                        setPadding(dp(12), dp(10), dp(12), dp(10))
                        layoutParams = LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT,
                            LinearLayout.LayoutParams.WRAP_CONTENT
                        ).apply { topMargin = dp(6) }
                        val left = LinearLayout(this@MainActivity).apply {
                            orientation = LinearLayout.VERTICAL
                            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = dp(8) }
                            addView(TextView(this@MainActivity).apply {
                                text = "${app.name}  ·  ${app.badge}"
                                textSize = 13.5f
                                setTypeface(null, Typeface.BOLD)
                                setTextColor(cText)
                            })
                            addView(TextView(this@MainActivity).apply {
                                text = app.desc
                                textSize = 11.5f
                                setTextColor(cSub)
                                setPadding(0, dp(2), 0, 0)
                            })
                        }
                        addView(left)
                        addView(TextView(this@MainActivity).apply {
                            text = "Mở"
                            textSize = 12f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(cAccent)
                            setPadding(dp(8), dp(6), dp(4), dp(6))
                        })
                        setOnClickListener { openUrlSafe(app.url) }
                    }
                    body.addView(item)
                }
            }
        })

        infoCard.addView(makeLabel("Liên kết dự án"))
        val prRow = makeButtonRow()
        prRow.addView(makeSettingsButton("Website") { openUrlSafe("https://trisanghy.github.io/") })
        prRow.addView(makeSettingsButton("GitHub") { openUrlSafe("https://github.com/trisanghy/trisanghy.github.io") })
        prRow.addView(makeSettingsButton("PR") { openUrlSafe("https://github.com/trisanghy/trisanghy.github.io/pulls") })
        prRow.addView(makeSettingsButton("Chia sẻ") {
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, "E-Ink Nav - trisanghy")
                putExtra(Intent.EXTRA_TEXT, "E-Ink Nav: Dẫn đường Google Maps cho thẻ E-Ink BLE\nhttps://trisanghy.github.io/")
            }
            startActivity(Intent.createChooser(shareIntent, "Chia sẻ E-Ink Nav"))
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0 })
        infoCard.addView(prRow)

        infoCard.addView(TextView(this).apply {
            text = "© 2027 trisanghy · trisanghy.github.io"
            textSize = 11.5f
            gravity = Gravity.CENTER
            setTextColor(cSub)
            setPadding(0, dp(10), 0, dp(2))
        })
        col.addView(infoCard)

        dialog.setContentView(outer)
        dialog.setOnDismissListener {
            settingsDialog = null
            tvSettingsBleStatus = null
            tvSettingsBleSub = null
            vSettingsBleDot = null
            tvSettingsPinBadge = null
            ivSettingsPreview = null
            tvSettingsClockLabel = null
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
        if (granted) GoogleMapsNotificationListener.requestRebindIfEnabled(this)
        val diag = GoogleMapsNotificationListener.lastDebugStatus
        tv.text = if (granted) {
            "Đã bật quyền đọc thông báo Google Maps\n$diag"
        } else {
            "Chưa bật quyền đọc thông báo\n$diag"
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
                    btnSettingsSpeedTest?.text = if (svc.isSpeedTestRunning()) "Dừng test 00-100m" else "Test chạy số 00-100m"
                }

                st.previewBitmap?.let {
                    previewImage.setImageBitmap(it)
                    ivSettingsPreview?.setImageBitmap(it)
                }
                phoneMapView.updateState(st.isNavigating, st.activeRoute, st.frameState, st.gpsAccuracyMeters, st.hasGpsFix)

                val ble = st.ble
                val tagBatPct = ble.batteryPercent
                val batColor = Color.parseColor(
                    if (tagBatPct != null) (if (currentIsDark) "#34D399" else "#059669")
                    else (if (currentIsDark) "#9AA0A6" else "#5F6368")
                )
                val dotColor = if (ble.isConnected) Color.parseColor("#22C55E") else Color.parseColor(if (currentIsDark) "#9AA0A6" else "#5F6368")
                tvPipBattery.text = if (tagBatPct != null) "$tagBatPct%" else "--%"
                tvPipBattery.setTextColor(batColor)
                ivPipBatteryIcon.setImageDrawable(makeBatteryIconDrawable(tagBatPct ?: 0, batColor))
                tvPipStatusText.text = if (st.isNavigating) "Dẫn đường · " else "Đồng hồ chờ · "

                tvNavTagDot.setTextColor(dotColor)
                ivNavTagBattery.setImageDrawable(makeBatteryIconDrawable(tagBatPct ?: 0, batColor))
                tvNavTagLabel.text = if (ble.isConnected && tagBatPct != null) "Thẻ $tagBatPct%" else "Thẻ"
                tvNavGpsPill.text = if (st.hasGpsFix && st.gpsAccuracyMeters > 0f) {
                    "GPS ±${st.gpsAccuracyMeters.roundToInt()}m"
                } else {
                    "GPS --"
                }
                tvSettingsPinBadge?.text = if (tagBatPct != null) "PIN $tagBatPct%" else "PIN --%"
                vSettingsBleDot?.background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(dotColor)
                }
                NavigationForegroundService.instance?.let { s ->
                    tvSettingsBleSub?.text = s.getTagBatterySubtitle()
                }
                if (ble.isConnected) {
                    tvBlePill.text = "● E-Ink"
                    tvBlePill.setTextColor(Color.parseColor(if (currentIsDark) "#81C995" else "#137333"))
                    tvBlePill.background = pillDrawable(if (currentIsDark) "#173322" else "#E6F4EA", if (currentIsDark) "#275A3A" else "#CEEAD6", 16)
                    tvSettingsBleStatus?.text = (ble.connectedName ?: "").ifBlank { "Thẻ E-Ink" }
                    tvSettingsBleStatus?.setTextColor(Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F"))
                } else {
                    tvBlePill.text = "E-Ink"
                    tvBlePill.setTextColor(Color.parseColor(if (currentIsDark) "#BDC1C6" else "#5F6368"))
                    tvBlePill.background = pillDrawable(if (currentIsDark) "#2B2F36" else "#F1F3F4", if (currentIsDark) "#3C414B" else "#DADCE0", 16)
                    tvSettingsBleStatus?.text = "Chưa kết nối thẻ"
                    tvSettingsBleStatus?.setTextColor(Color.parseColor(if (currentIsDark) "#9AA0A6" else "#5F6368"))
                }

                // Switch seamlessly between Explore Mode & Google Maps Navigation Mode
                if (st.isNavigating != lastIsNavigating) {
                    lastIsNavigating = st.isNavigating
                    searchPill.visibility = if (st.isNavigating) View.GONE else View.VISIBLE
                    nearbyChipsScroll.visibility = if (st.isNavigating) View.GONE else View.VISIBLE
                    navTopContainer.visibility = if (st.isNavigating) View.VISIBLE else View.GONE
                    exploreSheet.visibility = if (st.isNavigating) View.GONE else View.VISIBLE
                    navBottomBar.visibility = if (st.isNavigating) View.VISIBLE else View.GONE
                    speedHudRow.visibility = if (st.isNavigating) View.VISIBLE else View.GONE
                    if (st.isNavigating) {
                        showMultiStopPlanner = false
                        editingRouteSlot = null
                        etSearch.hint = "Bạn muốn đi đâu?"
                        multiStopCard.visibility = View.GONE
                        btnMultiStopToggle?.text = "+"
                        hideSearchResults()
                        phoneMapView.setPinMode(false)
                        // Keep E-Ink card compact & zoom map in close on vehicle (same as location button)
                        setEinkPipExpanded(false)
                        phoneMapView.locateNorthUp()
                    }
                    updateOverlayPositions()
                }

                if (!st.isNavigating && exploreSheet.childCount >= 3) {
                    val hasPreview = st.activeRoute != null
                    exploreSheet.getChildAt(1).visibility = if (hasPreview) View.VISIBLE else View.GONE
                    exploreSheet.getChildAt(2).visibility = if (hasPreview) View.VISIBLE else View.GONE
                }

                if (st.isNavigating) {
                    val isArrived = st.frameState.maneuver.equals("ARRIVE", ignoreCase = true) &&
                        st.frameState.distanceToTurnMeters <= 35 &&
                        st.frameState.remainingTotalMeters <= 35
                    val dist = GeoMath.formatDistanceCompact(st.frameState.distanceToTurnMeters)
                    tvNavBannerArrow.text = maneuverArrow(st.frameState.maneuver)
                    btnNavMock.visibility = if (isArrived) View.GONE else View.VISIBLE
                    btnNavMock.text = if (st.isMockMode && showMockSpeedDrawer) "Ẩn thanh" else "Mô phỏng"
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
                    val spd = st.frameState.speedKmh.coerceAtLeast(0)
                    tvSpeedVal.text = "$spd"
                    val spdLim = st.frameState.speedLimitKmh
                    if (spdLim != null) {
                        if (lastShownSpeedLimit != spdLim) {
                            lastShownSpeedLimit = spdLim
                            ivSpeedLimitSign.setImageDrawable(UiIcons.speedLimitSign(this@MainActivity, spdLim, 46))
                        }
                        ivSpeedLimitSign.visibility = View.VISIBLE
                    } else {
                        ivSpeedLimitSign.visibility = View.GONE
                    }
                    ivResidentialSign.visibility = if (st.frameState.inResidentialZone) View.VISIBLE else View.GONE
                    val nextLim = st.frameState.nextSpeedLimitKmh
                    val nextDist = st.frameState.nextSpeedLimitDistanceMeters
                    if (nextLim != null && nextDist != null && nextDist > 0) {
                        if (lastShownNextSpeedLimit != nextLim) {
                            lastShownNextSpeedLimit = nextLim
                            ivNextSpeedLimitSign.setImageDrawable(UiIcons.speedLimitSign(this@MainActivity, nextLim, 30))
                        }
                        tvNextSpeedDist.text = GeoMath.formatDistanceCompact(nextDist)
                        nextSpeedBadge.visibility = View.VISIBLE
                    } else {
                        nextSpeedBadge.visibility = View.GONE
                    }
                    val camDist = st.frameState.nextCameraDistanceMeters
                    if (camDist != null && camDist > 0) {
                        tvCameraDist.text = GeoMath.formatDistanceCompact(camDist)
                        cameraHudBadge.visibility = View.VISIBLE
                    } else {
                        cameraHudBadge.visibility = View.GONE
                    }
                    val isOverspeed = spdLim != null && spd > spdLim
                    speedBadge.background = GradientDrawable().apply {
                        shape = GradientDrawable.OVAL
                        setColor(Color.parseColor(if (isOverspeed) "#E6D93025" else "#E61F2937"))
                        setStroke(dp(2), Color.parseColor(if (isOverspeed) "#FCA5A5" else "#4B5563"))
                    }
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
                } else if (st.isRouting) {
                    pbRoutingSpinner.visibility = View.VISIBLE
                    tvNavStatus.text = st.statusMessage
                    tvTransferInfo.text = "Vui lòng đợi trong giây lát..."
                } else if (st.activeRoute != null) {
                    pbRoutingSpinner.visibility = View.GONE
                    tvNavStatus.text = st.activeRoute.destinationName
                    val total = GeoMath.formatDistanceCompact(st.activeRoute.distanceMeters)
                    val mins = (st.activeRoute.durationSeconds / 60).coerceAtLeast(1)
                    tvTransferInfo.text = "$mins phút ($total) · ${ble.lastTransferInfo}"
                } else {
                    pbRoutingSpinner.visibility = View.GONE
                    tvNavStatus.text = st.statusMessage
                    tvTransferInfo.text = "${ble.lastTransferInfo} · ${st.lastRefreshReason}"
                }

                val showCancel = st.isNavigating || st.activeRoute != null
                btnCancelNav.visibility = if (showCancel) View.VISIBLE else View.GONE
                val isArrivedNow = st.frameState.maneuver.equals("ARRIVE", ignoreCase = true) &&
                    st.frameState.distanceToTurnMeters <= 35 &&
                    st.frameState.remainingTotalMeters <= 35
                if (isArrivedNow) {
                    showMockSpeedDrawer = false
                    mockSpeedBox.visibility = View.GONE
                    navBottomBar.visibility = View.GONE
                    exploreSheet.visibility = View.VISIBLE
                    if (exploreSheet.childCount >= 3) {
                        exploreSheet.getChildAt(1).visibility = View.GONE
                        exploreSheet.getChildAt(2).visibility = View.GONE
                    }
                } else {
                    if (st.isNavigating) {
                        navBottomBar.visibility = View.VISIBLE
                        exploreSheet.visibility = View.GONE
                    }
                    mockSpeedBox.visibility = if (st.isMockMode && showMockSpeedDrawer) View.VISIBLE else View.GONE
                }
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
            background = roundedDialogBg(cBg, dark)
            setPadding(dp(18), dp(16), dp(18), dp(12))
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
                        val tag = if (d.isNrfEpd) "★ [E-Ink] " else ""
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
        dialog.setOnDismissListener {
            job.cancel()
            svc.stopBleScan()
        }
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        dialog.show()
        dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.90).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
    }

    private fun foldSearchVi(text: String): String {
        val nfd = java.text.Normalizer.normalize(text, java.text.Normalizer.Form.NFD)
        return nfd.replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .replace('đ', 'd')
            .replace('Đ', 'd')
            .lowercase(java.util.Locale.ROOT)
    }

    private fun formatSearchDistance(meters: Double): String {
        return when {
            meters < 1000.0 -> "${meters.toInt().coerceAtLeast(1)} m"
            meters < 10000.0 -> String.format(java.util.Locale.US, "%.1f km", meters / 1000.0)
            else -> "${(meters / 1000.0).toInt()} km"
        }
    }

    private fun matchingLocalPlaces(query: String): List<Pair<PlaceResult, String>> {
        val tokens = foldSearchVi(query)
            .split(Regex("[\\s,.;/]+"))
            .filter { it.length >= 2 }
        if (tokens.isEmpty()) return emptyList()
        val candidates = mutableListOf<Triple<SavedPlace, String, Int>>()
        addressBook.getSpecial("home")?.let { candidates.add(Triple(it, "home", 0)) }
        addressBook.getSpecial("work")?.let { candidates.add(Triple(it, "work", 1)) }
        listOf("saved", "food", "family", "shopping", "health", "travel", "parking").forEach { cat ->
            addressBook.getByCategory(cat).forEach { sp ->
                candidates.add(Triple(sp, "bookmark_filled", 2))
            }
        }
        addressBook.getByCategory("recent").forEach { rp ->
            candidates.add(Triple(rp, "history", 3))
        }
        val seen = HashSet<String>()
        val matched = mutableListOf<Pair<Int, Pair<PlaceResult, String>>>()
        for ((sp, icon, priority) in candidates) {
            val hay = foldSearchVi("${sp.label} ${sp.name} ${sp.address} ${categoryLabel(sp.category)}")
            if (tokens.all { hay.contains(it) }) {
                val key = String.format(java.util.Locale.US, "%.4f,%.4f", sp.lat, sp.lng)
                if (seen.add(key)) {
                    val displayName = when (sp.category) {
                        "home" -> "Nhà riêng"
                        "work" -> "Nơi làm việc"
                        else -> sp.name.ifBlank { sp.label }
                    }
                    val displayAddr = if (sp.category == "home" || sp.category == "work") {
                        listOf(sp.name, sp.address).filter { it.isNotBlank() && !it.equals(displayName, ignoreCase = true) }.distinct().joinToString(" · ")
                    } else sp.address
                    matched.add(priority to (PlaceResult(displayName, displayAddr, sp.lat, sp.lng, sp.id) to icon))
                }
            }
        }
        return matched.sortedBy { it.first }.take(3).map { it.second }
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
        val pinnedMatches = matchingLocalPlaces(q)
        if (!silent) {
            resultsCard.visibility = View.VISIBLE
            resultsContainer.removeAllViews()
            pinnedMatches.forEach { (place, icon) -> addPlaceRow(place, leadingIcon = icon) }
            resultsContainer.addView(makeLabel("Đang tìm \"$q\"..."))
        }

        lifecycleScope.launch {
            val res = svc.searchPlaces(q)
            // Drop stale live results if user already typed something else
            if (silent && etSearch.text.toString().trim() != q) return@launch
            resultsContainer.removeAllViews()
            res.onSuccess { places ->
                val pinnedKeys = pinnedMatches.map { (p, _) ->
                    String.format(java.util.Locale.US, "%.4f,%.4f", p.lat, p.lng)
                }.toSet()
                val filteredOnline = places.filter { p ->
                    val k = String.format(java.util.Locale.US, "%.4f,%.4f", p.lat, p.lng)
                    k !in pinnedKeys
                }
                if (pinnedMatches.isEmpty() && filteredOnline.isEmpty()) {
                    if (!silent) {
                        resultsCard.visibility = View.VISIBLE
                        resultsContainer.addView(makeLabel("Không tìm thấy địa điểm. Thử ghi rõ tên huyện/tỉnh hoặc dán link Google Maps."))
                    } else {
                        resultsCard.visibility = View.GONE
                    }
                } else if (NavigationForegroundService.state.value.isNavigating) {
                    hideSearchResults()
                } else {
                    if (autoStartIfSingle && pinnedMatches.isEmpty() && filteredOnline.size == 1) {
                        hideSearchResults()
                        svc.startRealNavigation(filteredOnline[0]) { msg ->
                            showFloatingNotice(msg, 3000L)
                        }
                    } else {
                        resultsCard.visibility = View.VISIBLE
                        pinnedMatches.forEach { (place, icon) -> addPlaceRow(place, leadingIcon = icon) }
                        val remain = (7 - pinnedMatches.size).coerceAtLeast(3)
                        filteredOnline.take(remain).forEach { place -> addPlaceRow(place) }
                    }
                }
            }.onFailure { err ->
                if (pinnedMatches.isNotEmpty() && !NavigationForegroundService.state.value.isNavigating) {
                    resultsCard.visibility = View.VISIBLE
                    pinnedMatches.forEach { (place, icon) -> addPlaceRow(place, leadingIcon = icon) }
                } else if (!silent && !NavigationForegroundService.state.value.isNavigating) {
                    resultsCard.visibility = View.VISIBLE
                    resultsContainer.addView(makeLabel("Lỗi mạng tìm kiếm: ${err.message}"))
                }
            }
        }
    }

    private fun addPlaceRow(place: PlaceResult, leadingIcon: String = "pin") {
        val cText = Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (currentIsDark) "#9AA0A6" else "#5F6368")
        val cAccent = Color.parseColor(if (currentIsDark) "#8AB4F8" else "#1A73E8")
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pillDrawable(if (currentIsDark) "#2B2F36" else "#F8F9FA", if (currentIsDark) "#3C414B" else "#E8EAED", 12)
            setPadding(dp(10), dp(10), dp(8), dp(10))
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
        val leadCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(dp(46), LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginEnd = dp(6) }
        }
        val ivLead = ImageView(this).apply {
            val iconTint = if (leadingIcon == "home" || leadingIcon == "work") cAccent else cSub
            setImageDrawable(UiIcons.icon(this@MainActivity, leadingIcon, 18, iconTint))
            scaleType = ImageView.ScaleType.CENTER
            layoutParams = LinearLayout.LayoutParams(dp(24), dp(24))
        }
        leadCol.addView(ivLead)
        val userPos = NavigationForegroundService.instance?.getLastKnownLocation()
        if (userPos != null && kotlin.math.abs(place.lat) > 0.001 && kotlin.math.abs(place.lng) > 0.001) {
            val distM = GeoMath.distanceMeters(userPos, io.github.trisanghy.einknav.model.LatLng(place.lat, place.lng))
            leadCol.addView(TextView(this).apply {
                text = formatSearchDistance(distM)
                textSize = 10f
                setTextColor(cSub)
                maxLines = 1
                gravity = Gravity.CENTER
                setPadding(0, dp(1), 0, 0)
            })
        }
        val textCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        textCol.addView(TextView(this).apply {
            text = place.name
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        })
        if (place.address.isNotBlank()) {
            textCol.addView(TextView(this).apply {
                text = place.address
                textSize = 12f
                setTextColor(cSub)
                maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
                setPadding(0, dp(2), 0, 0)
            })
        }
        var saved = addressBook.isBookmarked(place)
        val btnSave = ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, if (saved) "bookmark_filled" else "bookmark", 19, if (saved) cAccent else cSub))
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Lưu địa chỉ"
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
            setOnClickListener {
                saved = addressBook.toggleBookmark(place)
                setImageDrawable(UiIcons.icon(this@MainActivity, if (saved) "bookmark_filled" else "bookmark", 19, if (saved) cAccent else cSub))
                showFloatingNotice(if (saved) "Đã lưu ${place.name}" else "Đã bỏ lưu ${place.name}")
            }
        }
        row.addView(leadCol)
        row.addView(textCol)
        row.addView(btnSave)
        resultsContainer.addView(row)
    }

    private fun rebuildMultiStopUi() {
        multiStopRowsContainer.removeAllViews()
        val isDark = currentIsDark
        multiStopCard.background = GradientDrawable().apply {
            setColor(Color.parseColor(if (isDark) "#1F242D" else "#FFFFFF"))
            cornerRadius = dp(18).toFloat()
            setStroke(dp(1), Color.parseColor(if (isDark) "#334155" else "#DADCE0"))
        }
        val textPrimary = if (isDark) "#F1F5F9" else "#1F1F1F"
        val textHint = if (isDark) "#94A3B8" else "#70757A"
        val rowBg = if (isDark) "#2A313C" else "#F1F3F4"
        val rowActiveStroke = "#1A73E8"

        fun addSlotRow(dot: String, dotColor: String, label: String, hasValue: Boolean, isActive: Boolean, onTap: () -> Unit, extraButtons: List<Pair<String, () -> Unit>>) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = GradientDrawable().apply {
                    setColor(Color.parseColor(rowBg))
                    cornerRadius = dp(12).toFloat()
                    if (isActive) setStroke(dp(2), Color.parseColor(rowActiveStroke))
                }
                setPadding(dp(10), dp(7), dp(6), dp(7))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = dp(5) }
                setOnClickListener { onTap() }
            }
            row.addView(TextView(this).apply {
                text = dot
                textSize = 13f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor(dotColor))
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(dp(22), dp(22)).apply { marginEnd = dp(6) }
            })
            row.addView(TextView(this).apply {
                text = label
                textSize = 13f
                maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
                setTextColor(Color.parseColor(if (hasValue) textPrimary else textHint))
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            })
            extraButtons.forEach { (sym, action) ->
                row.addView(TextView(this).apply {
                    text = sym
                    textSize = 13f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(Color.parseColor(textHint))
                    gravity = Gravity.CENTER
                    layoutParams = LinearLayout.LayoutParams(dp(26), dp(26)).apply { marginStart = dp(2) }
                    setOnClickListener { action() }
                })
            }
            multiStopRowsContainer.addView(row)
        }

        val originExtras = if (routeOriginPlace != null) {
            listOf("×" to {
                routeOriginPlace = null
                rebuildMultiStopUi()
            })
        } else emptyList()
        addSlotRow(
            dot = "○",
            dotColor = "#1A73E8",
            label = routeOriginPlace?.name ?: "Vị trí hiện tại (GPS)",
            hasValue = routeOriginPlace != null,
            isActive = editingRouteSlot == -1,
            onTap = {
                editingRouteSlot = -1
                etSearch.hint = "Chọn điểm xuất phát..."
                etSearch.setText("")
                etSearch.requestFocus()
                rebuildMultiStopUi()
            },
            extraButtons = originExtras
        )

        routeStopPlaces.forEachIndexed { idx, place ->
            val extras = mutableListOf<Pair<String, () -> Unit>>()
            if (routeStopPlaces.size > 1 && idx > 0) {
                extras.add("↑" to {
                    val tmp = routeStopPlaces[idx - 1]
                    routeStopPlaces[idx - 1] = routeStopPlaces[idx]
                    routeStopPlaces[idx] = tmp
                    rebuildMultiStopUi()
                })
            }
            if (routeStopPlaces.size > 1 && idx < routeStopPlaces.lastIndex) {
                extras.add("↓" to {
                    val tmp = routeStopPlaces[idx + 1]
                    routeStopPlaces[idx + 1] = routeStopPlaces[idx]
                    routeStopPlaces[idx] = tmp
                    rebuildMultiStopUi()
                })
            }
            extras.add("×" to {
                if (routeStopPlaces.size > 1) {
                    routeStopPlaces.removeAt(idx)
                } else {
                    routeStopPlaces[0] = null
                }
                if (editingRouteSlot == idx) editingRouteSlot = null
                rebuildMultiStopUi()
            })
            val dotText = if (idx == routeStopPlaces.lastIndex) "●" else "${idx + 1}"
            addSlotRow(
                dot = dotText,
                dotColor = if (idx == routeStopPlaces.lastIndex) "#EA4335" else "#F59E0B",
                label = place?.name ?: "Chọn điểm đến ${idx + 1}...",
                hasValue = place != null,
                isActive = editingRouteSlot == idx,
                onTap = {
                    editingRouteSlot = idx
                    etSearch.hint = "Chọn điểm đến ${idx + 1}..."
                    etSearch.setText("")
                    etSearch.requestFocus()
                    rebuildMultiStopUi()
                },
                extraButtons = extras
            )
        }
    }

    private fun runMultiStopRoute() {
        val validStops = routeStopPlaces.filterNotNull()
        if (validStops.isEmpty()) {
            showFloatingNotice("Hãy chọn ít nhất 1 điểm đến", 2200L)
            return
        }
        val dest = validStops.last()
        val wps = validStops.dropLast(1)
        val label = if (wps.isEmpty()) dest.name else "${dest.name} (${validStops.size} điểm)"
        showFloatingNotice("Đang tính đường tới $label...")
        NavigationForegroundService.instance?.previewRoute(
            destination = dest,
            originOverride = routeOriginPlace,
            waypoints = wps,
            displayTitle = label
        ) { msg ->
            showFloatingNotice(msg, 3000L)
        }
    }

    private fun startNavToPlace(place: PlaceResult) {
        addressBook.recordRecent(place)
        liveSearchJob?.cancel()
        val slot = editingRouteSlot
        if (slot != null) {
            if (slot == -1) {
                routeOriginPlace = place
            } else if (slot in routeStopPlaces.indices) {
                routeStopPlaces[slot] = place
            }
            editingRouteSlot = null
            suppressLiveSearch = true
            etSearch.setText("")
            etSearch.hint = "Bạn muốn đi đâu?"
            suppressLiveSearch = false
            hideSearchResults()
            hideKeyboard()
            rebuildMultiStopUi()
            if (routeStopPlaces.any { it != null }) {
                runMultiStopRoute()
            }
            return
        }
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

    private fun attachPressFeedback(v: View) {
        v.setOnTouchListener { view, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> view.animate().scaleX(0.93f).scaleY(0.93f).alpha(0.82f).setDuration(75L).start()
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> view.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(140L).start()
            }
            false
        }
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
        iconName: String? = null,
        onClick: () -> Unit
    ): TextView = TextView(this).apply {
        text = label
        textSize = 13f
        setTypeface(null, Typeface.BOLD)
        gravity = Gravity.CENTER
        val tc = Color.parseColor(textHex)
        setTextColor(tc)
        if (iconName != null) {
            setCompoundDrawablesWithIntrinsicBounds(UiIcons.icon(this@MainActivity, iconName, 15, tc), null, null, null)
            compoundDrawablePadding = dp(5)
        }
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
        searchIconIv.setImageDrawable(UiIcons.icon(this, "search", 19, textSecondary))
        btnVoiceSearch.setImageDrawable(UiIcons.icon(this, "mic", 19, textSecondary))
        btnClearSearch.setImageDrawable(UiIcons.icon(this, "close", 17, textSecondary))
        phoneMapView.updateVoiceIcon(NavigationForegroundService.instance?.getSettings()?.voiceAlertsEnabled ?: true)
        btnGearIv.background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.parseColor(surfaceAlt)) }
        btnGearIv.setImageDrawable(UiIcons.icon(this, "gear", 20, textPrimary))
        rebuildNearbyChips()
        tvPipMode.background = pillDrawable(if (isDark) "#17333A" else "#E0F2FE", if (isDark) "#255863" else "#BAE6FD", 10)
        tvPipMode.setTextColor(Color.parseColor(if (isDark) "#38BDF8" else "#0369A1"))
        tvPipStatusText.setTextColor(textSecondary)
        tvPipRadius.setTextColor(textSecondary)
        val stripBg = if (isDark) "#EE1F2227" else "#FAFFFFFF"
        navTagPill.background = pillDrawable(stripBg, border, 16)
        tvNavTagLabel.setTextColor(textPrimary)
        tvNavGpsPill.background = pillDrawable(stripBg, border, 16)
        tvNavGpsPill.setTextColor(textPrimary)
        navSettingsPill.background = pillDrawable(stripBg, border, 16)
        (navSettingsPill.getChildAt(0) as? ImageView)?.setImageDrawable(UiIcons.icon(this, "gear", 14, textPrimary))
        (navSettingsPill.getChildAt(1) as? TextView)?.setTextColor(textPrimary)
        bottomContainer.background = GradientDrawable().apply { setColor(Color.parseColor(surface)); cornerRadii = floatArrayOf(dp(24).toFloat(), dp(24).toFloat(), dp(24).toFloat(), dp(24).toFloat(), 0f, 0f, 0f, 0f) }
        tvNavStatus.setTextColor(textPrimary)
        tvTransferInfo.setTextColor(textSecondary)
        if (::btnModeMoto.isInitialized) {
            (btnModeMoto.parent as? LinearLayout)?.background = pillDrawable(surfaceAlt, border, 20)
            refreshTravelModePills(NavigationForegroundService.instance?.getSettings()?.travelMode ?: "TWO_WHEELER")
        }
        btnMockNav.background = pillDrawable(surfaceAlt, border, 22)
        btnMockNav.setTextColor(textPrimary)
        btnSendTag.background = pillDrawable(surfaceAlt, border, 22)
        btnSendTag.setImageDrawable(UiIcons.icon(this, "clock", 20, textPrimary))
        btnCancelNav.background = pillDrawable(if (isDark) "#4A1F21" else "#FCE8E6", if (isDark) "#6E2B2F" else "#F6AEA9", 22)
        btnCancelNav.setImageDrawable(UiIcons.icon(this, "close", 19, Color.parseColor(if (isDark) "#F28B82" else "#C5221F")))
        navExitBtnRef?.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor(if (isDark) "#2A181B" else "#FEF2F2"))
            setStroke(dp(1), Color.parseColor(if (isDark) "#7F1D1D" else "#FCA5A5"))
        }
        navExitBtnRef?.setImageDrawable(UiIcons.icon(this, "close", 20, Color.parseColor("#EF4444")))
        tvEtaDuration.setTextColor(Color.parseColor(if (isDark) "#81C995" else "#137333"))
        tvEtaDetail.setTextColor(textSecondary)
        btnNavMock.background = pillDrawable(surfaceAlt, border, 18)
        btnNavMock.setTextColor(textPrimary)
        btnNavSend.background = pillDrawable(surfaceAlt, border, 22)
        btnNavSend.setImageDrawable(UiIcons.icon(this, "clock", 20, textPrimary))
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

    private fun makeBatteryIconDrawable(percent: Int, color: Int): android.graphics.drawable.Drawable {
        val pct = percent.coerceIn(0, 100)
        return object : android.graphics.drawable.Drawable() {
            private val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
            override fun draw(canvas: android.graphics.Canvas) {
                val b = bounds
                val w = b.width().toFloat()
                val h = b.height().toFloat()
                val capW = (w * 0.11f).coerceAtLeast(1.5f)
                val bodyW = w - capW - 1f
                val stroke = (h * 0.14f).coerceAtLeast(1.2f)
                paint.color = color
                paint.style = android.graphics.Paint.Style.STROKE
                paint.strokeWidth = stroke
                val r = h * 0.18f
                canvas.drawRoundRect(stroke / 2f, stroke / 2f, bodyW, h - stroke / 2f, r, r, paint)
                paint.style = android.graphics.Paint.Style.FILL
                val capTop = h * 0.28f
                val capBot = h * 0.72f
                canvas.drawRoundRect(bodyW + 0.5f, capTop, w, capBot, 1.5f, 1.5f, paint)
                val pad = stroke + 1f
                val fillMax = (bodyW - pad * 2f).coerceAtLeast(0f)
                val fillW = fillMax * (pct / 100f)
                if (fillW > 0.5f) {
                    canvas.drawRoundRect(pad, pad, pad + fillW, h - pad, 1f, 1f, paint)
                }
            }
            override fun setAlpha(alpha: Int) {}
            override fun setColorFilter(cf: android.graphics.ColorFilter?) {}
            @Deprecated("Deprecated in Java")
            override fun getOpacity(): Int = android.graphics.PixelFormat.TRANSLUCENT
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

        val guideDialog = AlertDialog.Builder(this)
            .setTitle("Hướng dẫn tạo Proxy & App Token")
            .setMessage(guide)
            .setPositiveButton("Copy lệnh Terminal") { _, _ ->
                val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                cm.setPrimaryClip(ClipData.newPlainText("E-Ink Nav Proxy Setup", cmd))
                showFloatingNotice("Đã copy lệnh cài Proxy vào clipboard!")
            }
            .setNegativeButton("Đóng", null)
            .create()
        guideDialog.window?.setBackgroundDrawable(
            android.graphics.drawable.InsetDrawable(
                roundedDialogBg(Color.parseColor(if (currentIsDark) "#1F2227" else "#FFFFFF"), currentIsDark),
                dp(18), 0, dp(18), 0
            )
        )
        guideDialog.show()
    }


    private fun launchVoiceSearch() {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Nói tên địa điểm cần tìm...")
        }
        try {
            voiceSearchLauncher.launch(intent)
        } catch (_: Exception) {
            showFloatingNotice("Thiết bị chưa bật dịch vụ nhận diện giọng nói Google")
        }
    }

    private fun rebuildNearbyChips() {
        if (!::nearbyChipsRow.isInitialized) return
        nearbyChipsRow.removeAllViews()
        val bg = if (currentIsDark) "#EE1F2227" else "#FAFFFFFF"
        val stroke = if (currentIsDark) "#353942" else "#E0E3E7"
        val fg = Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F")
        val accent = Color.parseColor(if (currentIsDark) "#8AB4F8" else "#1A73E8")

        // First chip: "Chọn điểm đến" per user preference
        val pinChip = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = pillDrawable(bg, stroke, 20)
            elevation = dp(4).toFloat()
            setPadding(dp(11), dp(7), dp(12), dp(7))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(7) }
            attachPressFeedback(this)
            setOnClickListener { handleChipClick("pin", "Chọn điểm đến") }
        }
        pinChip.addView(ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "pin", 15, accent))
            layoutParams = LinearLayout.LayoutParams(dp(15), dp(15)).apply { marginEnd = dp(5) }
        })
        pinChip.addView(TextView(this).apply {
            text = "Chọn điểm đến"
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(fg)
        })
        nearbyChipsRow.addView(pinChip)

        val primaryChips = listOf(
            "Nhà riêng" to "home",
            "Cơ quan" to "work",
            "Đã lưu" to "saved"
        )
        primaryChips.forEach { (label, actionKey) ->
            val chip = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = pillDrawable(bg, stroke, 20)
                elevation = dp(4).toFloat()
                setPadding(dp(12), dp(7), dp(12), dp(7))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { marginEnd = dp(7) }
                attachPressFeedback(this)
                setOnClickListener { handleChipClick(actionKey, label) }
            }
            chip.addView(TextView(this).apply {
                text = label
                textSize = 12.5f
                setTypeface(null, Typeface.BOLD)
                setTextColor(fg)
            })
            nearbyChipsRow.addView(chip)
        }

        val chips = listOf(
            Triple("ev_charge", "Trạm sạc", "charging"),
            Triple("gas", "Trạm xăng", "fuel"),
            Triple("food", "Quán ăn", "food"),
            Triple("market", "Chợ", "market"),
            Triple("school", "Trường học", "school")
        )

        chips.forEach { (iconName, label, actionKey) ->
            val chip = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = pillDrawable(bg, stroke, 20)
                elevation = dp(4).toFloat()
                setPadding(dp(11), dp(7), dp(12), dp(7))
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
                lp.marginEnd = dp(7)
                layoutParams = lp
                setOnClickListener { handleChipClick(actionKey, label) }
            }
            val iv = ImageView(this).apply {
                val icColor = if (actionKey in listOf("pin", "home", "saved")) accent else fg
                setImageDrawable(UiIcons.icon(this@MainActivity, iconName, 16, icColor))
                layoutParams = LinearLayout.LayoutParams(dp(16), dp(16)).apply { marginEnd = dp(6) }
            }
            val tv = TextView(this).apply {
                text = label
                textSize = 12.5f
                setTypeface(null, Typeface.BOLD)
                setTextColor(fg)
            }
            chip.addView(iv)
            chip.addView(tv)
            nearbyChipsRow.addView(chip)
        }
    }

    private fun handleChipClick(actionKey: String, label: String) {
        when (actionKey) {
            "pin" -> {
                hideSearchResults()
                val active = phoneMapView.togglePinMode()
                showFloatingNotice(if (active) "Kéo bản đồ để chọn điểm đến" else "Đã tắt chọn điểm đến")
            }
            "home" -> {
                val home = addressBook.getSpecial("home")
                if (home != null) {
                    startNavToPlace(PlaceResult(home.name, home.address, home.lat, home.lng))
                } else {
                    openAddressBookDialog()
                    showFloatingNotice("Chưa lưu Nhà riêng — bấm lưu ngay")
                }
            }
            "work" -> {
                val work = addressBook.getSpecial("work")
                if (work != null) {
                    startNavToPlace(PlaceResult(work.name, work.address, work.lat, work.lng))
                } else {
                    openAddressBookDialog()
                    showFloatingNotice("Chưa lưu Cơ quan — bấm lưu ngay")
                }
            }
            "saved" -> openAddressBookDialog()
            else -> performNearbySearch(actionKey, label)
        }
    }

    private fun performNearbySearch(categoryKey: String, label: String) {
        val svc = NavigationForegroundService.instance ?: return
        hideKeyboard()
        etSearch.clearFocus()
        resultsCard.visibility = View.VISIBLE
        resultsContainer.removeAllViews()
        resultsContainer.addView(makeLabel("Đang tìm $label gần đây..."))
        lifecycleScope.launch {
            val res = svc.searchNearbyPoi(categoryKey)
            resultsContainer.removeAllViews()
            res.onSuccess { places ->
                if (places.isEmpty()) {
                    resultsContainer.addView(makeLabel("Chưa thấy $label nào trong bán kính 4,5km."))
                } else if (!NavigationForegroundService.state.value.isNavigating) {
                    resultsCard.visibility = View.VISIBLE
                    val iconName = when (categoryKey) {
                        "charging" -> "ev_charge"
                        "fuel" -> "gas"
                        "food" -> "food"
                        "market" -> "market"
                        "school" -> "school"
                        else -> "pin"
                    }
                    places.take(8).forEach { addPlaceRow(it, leadingIcon = iconName) }
                }
            }.onFailure { err ->
                resultsContainer.addView(makeLabel("Không tải được $label gần đây: ${err.message}"))
            }
        }
    }

    private fun showAddressBookDropdown() {
        if (!etSearch.hasFocus()) {
            resultsCard.visibility = View.GONE
            return
        }
        val home = addressBook.getSpecial("home")
        val work = addressBook.getSpecial("work")
        val saved = listOf("saved", "food", "family", "shopping", "health", "travel", "parking").flatMap { addressBook.getByCategory(it) }
        val recents = addressBook.getByCategory("recent")
        if (home == null && work == null && saved.isEmpty() && recents.isEmpty()) {
            resultsCard.visibility = View.GONE
            return
        }
        resultsContainer.removeAllViews()
        resultsCard.visibility = View.VISIBLE

        val cText = Color.parseColor(if (currentIsDark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (currentIsDark) "#9AA0A6" else "#5F6368")
        val cAccent = Color.parseColor(if (currentIsDark) "#8AB4F8" else "#1A73E8")

        // Quick Home / Work / Manage row
        val quickRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(2), 0, dp(6))
        }
        fun addQuickCard(icon: String, title: String, sub: String, onClick: () -> Unit) {
            val card = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = pillDrawable(if (currentIsDark) "#2B2F36" else "#F1F3F4", if (currentIsDark) "#3C414B" else "#E0E3E7", 14)
                setPadding(dp(10), dp(8), dp(10), dp(8))
                val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                lp.marginEnd = dp(6)
                layoutParams = lp
                setOnClickListener { onClick() }
            }
            card.addView(ImageView(this).apply {
                setImageDrawable(UiIcons.icon(this@MainActivity, icon, 18, cAccent))
                layoutParams = LinearLayout.LayoutParams(dp(20), dp(20)).apply { marginEnd = dp(7) }
            })
            val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            col.addView(TextView(this).apply {
                text = title; textSize = 12.5f; setTypeface(null, Typeface.BOLD); setTextColor(cText); maxLines = 1
            })
            col.addView(TextView(this).apply {
                text = sub; textSize = 11f; setTextColor(cSub); maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
            })
            card.addView(col)
            quickRow.addView(card)
        }
        addQuickCard("home", "Nhà riêng", home?.name ?: "Chạm để đặt") {
            if (home != null) startNavToPlace(PlaceResult(home.name, home.address, home.lat, home.lng))
            else openAddressBookDialog()
        }
        addQuickCard("work", "Nơi làm việc", work?.name ?: "Chạm để đặt") {
            if (work != null) startNavToPlace(PlaceResult(work.name, work.address, work.lat, work.lng))
            else openAddressBookDialog()
        }
        val btnQuickMulti = TextView(this).apply {
            text = if (showMultiStopPlanner) "−" else "+"
            textSize = 20f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor(if (currentIsDark) "#93C5FD" else "#1A73E8"))
            background = pillDrawable(
                if (currentIsDark) "#1E3A5F" else "#E8F0FE",
                if (currentIsDark) "#2B568F" else "#C5D9F8",
                14
            )
            contentDescription = "Chọn điểm đầu và nhiều điểm đến"
            layoutParams = LinearLayout.LayoutParams(dp(50), LinearLayout.LayoutParams.MATCH_PARENT)
            attachPressFeedback(this)
            setOnClickListener {
                showMultiStopPlanner = !showMultiStopPlanner
                if (!showMultiStopPlanner) {
                    editingRouteSlot = null
                    etSearch.hint = "Bạn muốn đi đâu?"
                } else if (routeStopPlaces.isEmpty()) {
                    routeStopPlaces.add(null)
                }
                multiStopCard.visibility = if (showMultiStopPlanner) View.VISIBLE else View.GONE
                text = if (showMultiStopPlanner) "−" else "+"
                rebuildMultiStopUi()
                if (showMultiStopPlanner) {
                    hideSearchResults()
                    hideKeyboard()
                    etSearch.clearFocus()
                }
            }
        }
        btnMultiStopToggle = btnQuickMulti
        quickRow.addView(btnQuickMulti)
        resultsContainer.addView(quickRow)

        if (saved.isNotEmpty()) {
            resultsContainer.addView(makeLabel("Đã lưu"))
            saved.take(4).forEach { sp ->
                addPlaceRow(PlaceResult(sp.name, sp.address, sp.lat, sp.lng), leadingIcon = "bookmark_filled")
            }
        }
        if (recents.isNotEmpty()) {
            resultsContainer.addView(makeLabel("Gần đây"))
            recents.take(5).forEach { rp ->
                addPlaceRow(PlaceResult(rp.name, rp.address, rp.lat, rp.lng), leadingIcon = "history")
            }
        }
    }

    private fun openAddressBookDialog(multiSelectInitial: Boolean = false) {
        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (dark) "#9AA0A6" else "#5F6368")
        val cAccent = Color.parseColor(if (dark) "#8AB4F8" else "#1A73E8")
        val cDanger = Color.parseColor(if (dark) "#F28B82" else "#D93025")

        var multiSelect = multiSelectInitial
        val selectedIds = LinkedHashSet<String>()

        val dialog = Dialog(this, if (dark) android.R.style.Theme_Material_Dialog_NoActionBar else android.R.style.Theme_Material_Light_Dialog_NoActionBar)
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedDialogBg(cBg, dark)
            setPadding(dp(16), dp(14), dp(16), dp(14))
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(8))
        }
        header.addView(TextView(this).apply {
            text = "Sổ địa chỉ"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        })
        header.addView(ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "close", 20, cSub))
            scaleType = ImageView.ScaleType.CENTER
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
            setOnClickListener { dialog.dismiss() }
        })
        root.addView(header)

        // Action row: + Thêm địa chỉ | Chọn xóa nhiều
        val actionRow = makeButtonRow()
        val btnAdd = makeSettingsButton("+ Thêm địa chỉ", primary = true) {
            dialog.dismiss()
            openAddressEditorDialog(existing = null, defaultCategory = "saved")
        }
        val btnMulti = makeSettingsButton(if (multiSelect) "Xong chọn" else "Chọn xóa nhiều") {
            dialog.dismiss()
            openAddressBookDialog(multiSelectInitial = !multiSelect)
        }
        actionRow.addView(btnAdd)
        actionRow.addView(btnMulti)
        root.addView(actionRow)

        val batchDeleteBtn = makeSettingsButton("Xóa mục đã chọn", primary = true) {
            if (selectedIds.isNotEmpty()) {
                val cnt = selectedIds.size
                addressBook.deleteByIds(selectedIds)
                showFloatingNotice("Đã xóa $cnt địa điểm")
                dialog.dismiss()
                openAddressBookDialog(multiSelectInitial = false)
            }
        }.apply {
            visibility = View.GONE
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = dp(8)
        }
        root.addView(batchDeleteBtn)

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(360)).apply {
                topMargin = dp(8)
            }
        }
        val listCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        fun currentGpsPlace(defaultLabel: String): PlaceResult {
            val pos = NavigationForegroundService.instance?.getLastKnownLocation()
                ?: io.github.trisanghy.einknav.model.LatLng(21.0285, 105.8542)
            return PlaceResult(defaultLabel, "%.5f, %.5f".format(pos.lat, pos.lng), pos.lat, pos.lng)
        }

        fun addSavedEntry(
            iconName: String,
            title: String,
            subtitle: String,
            place: PlaceResult,
            savedObj: SavedPlace? = null,
            allowMulti: Boolean = false
        ) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = pillDrawable(if (dark) "#2B2F36" else "#F8F9FA", if (dark) "#3C414B" else "#E8EAED", 12)
                setPadding(dp(10), dp(9), dp(6), dp(9))
                val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
                lp.topMargin = dp(6)
                layoutParams = lp
            }

            if (multiSelect && allowMulti && savedObj != null) {
                val cb = CheckBox(this).apply {
                    isChecked = selectedIds.contains(savedObj.id)
                    setOnCheckedChangeListener { _, checked ->
                        if (checked) selectedIds.add(savedObj.id) else selectedIds.remove(savedObj.id)
                        batchDeleteBtn.visibility = if (selectedIds.isNotEmpty()) View.VISIBLE else View.GONE
                        batchDeleteBtn.text = "Xóa ${selectedIds.size} địa điểm đã chọn"
                    }
                }
                row.addView(cb)
            } else {
                row.addView(ImageView(this).apply {
                    setImageDrawable(UiIcons.icon(this@MainActivity, iconName, 18, cAccent))
                    layoutParams = LinearLayout.LayoutParams(dp(24), dp(24)).apply { marginEnd = dp(8) }
                })
            }

            val col = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                setOnClickListener {
                    if (multiSelect && allowMulti && savedObj != null) {
                        if (selectedIds.contains(savedObj.id)) selectedIds.remove(savedObj.id) else selectedIds.add(savedObj.id)
                        dialog.dismiss()
                        openAddressBookDialog(multiSelectInitial = true)
                    } else {
                        dialog.dismiss()
                        startNavToPlace(place)
                    }
                }
            }
            col.addView(TextView(this).apply { text = title; textSize = 14f; setTypeface(null, Typeface.BOLD); setTextColor(cText) })
            if (subtitle.isNotBlank()) {
                col.addView(TextView(this).apply { text = subtitle; textSize = 12f; setTextColor(cSub); maxLines = 1 })
            }
            row.addView(col)

            if (!multiSelect && savedObj != null) {
                row.addView(TextView(this).apply {
                    text = "Sửa"
                    textSize = 12f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(cAccent)
                    setPadding(dp(8), dp(6), dp(8), dp(6))
                    setOnClickListener {
                        dialog.dismiss()
                        openAddressEditorDialog(existing = savedObj, defaultCategory = savedObj.category)
                    }
                })
                row.addView(TextView(this).apply {
                    text = "Xóa"
                    textSize = 12f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(cDanger)
                    setPadding(dp(6), dp(6), dp(6), dp(6))
                    setOnClickListener {
                        addressBook.deleteById(savedObj.id)
                        dialog.dismiss()
                        openAddressBookDialog(multiSelectInitial = false)
                    }
                })
            }
            listCol.addView(row)
        }

        val home = addressBook.getSpecial("home")
        val work = addressBook.getSpecial("work")
        val allSaved = listOf("saved", "food", "family", "shopping", "health", "travel", "parking").flatMap { addressBook.getByCategory(it) }
        val saved = if (selectedSavedCategoryFilter == "all") allSaved else allSaved.filter { it.category == selectedSavedCategoryFilter }
        val recents = addressBook.getByCategory("recent")

        listCol.addView(makeLabel("Địa chỉ cố định"))
        if (home != null) {
            addSavedEntry("home", "Nhà riêng (${home.name})", home.address, PlaceResult(home.name, home.address, home.lat, home.lng), home, allowMulti = false)
        } else {
            val row = makeButtonRow().apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = dp(4) }
            row.addView(makeSettingsButton("Lưu GPS làm Nhà riêng") {
                addressBook.setSpecial("home", "Nhà riêng", currentGpsPlace("Nhà riêng"))
                showFloatingNotice("Đã lưu Nhà riêng")
                dialog.dismiss()
                openAddressBookDialog()
            })
            listCol.addView(row)
        }
        if (work != null) {
            addSavedEntry("work", "Nơi làm việc (${work.name})", work.address, PlaceResult(work.name, work.address, work.lat, work.lng), work, allowMulti = false)
        } else {
            val row = makeButtonRow().apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = dp(4) }
            row.addView(makeSettingsButton("Lưu GPS làm Nơi làm việc") {
                addressBook.setSpecial("work", "Nơi làm việc", currentGpsPlace("Nơi làm việc"))
                showFloatingNotice("Đã lưu Nơi làm việc")
                dialog.dismiss()
                openAddressBookDialog()
            })
            listCol.addView(row)
        }

        listCol.addView(makeLabel("Địa điểm đã lưu (${saved.size}/${allSaved.size})"))
        val filterScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            setPadding(0, dp(2), 0, dp(6))
        }
        val filterRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val filterOpts = listOf("all" to "Tất cả (${allSaved.size})") + placeCategories.filter { it.first != "home" && it.first != "work" }
        filterOpts.forEach { (catId, catTitle) ->
            val active = selectedSavedCategoryFilter == catId
            filterRow.addView(Button(this).apply {
                text = catTitle
                isAllCaps = false
                textSize = 11.5f
                setPadding(dp(10), 0, dp(10), 0)
                background = pillDrawable(if (active) "#1A73E8" else (if (dark) "#2B2F36" else "#F1F3F4"), if (active) "#1A73E8" else (if (dark) "#3C414B" else "#DADCE0"), 16)
                setTextColor(if (active) Color.WHITE else cText)
                layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(32)).apply { marginEnd = dp(6) }
                setOnClickListener {
                    selectedSavedCategoryFilter = catId
                    dialog.dismiss()
                    openAddressBookDialog(multiSelectInitial = multiSelect)
                }
            })
        }
        filterScroll.addView(filterRow)
        listCol.addView(filterScroll)

        if (saved.isEmpty()) {
            listCol.addView(TextView(this).apply {
                text = if (allSaved.isEmpty()) "Chưa có địa điểm nào — bấm '+ Thêm địa chỉ' để lưu nhiều địa điểm." else "Chưa có địa điểm nào trong phân loại này."
                textSize = 12.5f
                setTextColor(cSub)
                setPadding(dp(4), dp(6), dp(4), dp(6))
            })
        } else {
            saved.forEach { sp ->
                val catTag = if (sp.category != "saved") " · ${categoryLabel(sp.category)}" else ""
                addSavedEntry("bookmark_filled", "${sp.name}$catTag", sp.address, PlaceResult(sp.name, sp.address, sp.lat, sp.lng), sp, allowMulti = true)
            }
        }

        if (recents.isNotEmpty()) {
            listCol.addView(makeLabel("Tìm kiếm gần đây"))
            recents.forEach { rp ->
                addSavedEntry("history", rp.name, rp.address, PlaceResult(rp.name, rp.address, rp.lat, rp.lng), rp, allowMulti = false)
            }
        }

        scroll.addView(listCol)
        root.addView(scroll)

        dialog.setContentView(root)
        dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.94).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
        dialog.show()
    }

    private fun openAddressEditorDialog(
        existing: SavedPlace?,
        defaultCategory: String = "saved",
        overrideName: String? = null,
        overrideLat: Double? = null,
        overrideLng: Double? = null
    ) {
        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (dark) "#9AA0A6" else "#5F6368")
        val cAccent = Color.parseColor(if (dark) "#8AB4F8" else "#1A73E8")

        val curGps = NavigationForegroundService.instance?.getLastKnownLocation()
            ?: io.github.trisanghy.einknav.model.LatLng(21.0285, 105.8542)
        var selLat = overrideLat ?: existing?.lat ?: curGps.lat
        var selLng = overrideLng ?: existing?.lng ?: curGps.lng
        var selAddr = if (overrideLat != null && overrideLng != null) "%.5f, %.5f".format(overrideLat, overrideLng) else (existing?.address ?: "%.5f, %.5f".format(selLat, selLng))
        var selCat = existing?.category ?: defaultCategory

        val dialog = Dialog(this, if (dark) android.R.style.Theme_Material_Dialog_NoActionBar else android.R.style.Theme_Material_Light_Dialog_NoActionBar)
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedDialogBg(cBg, dark)
            setPadding(dp(16), dp(14), dp(16), dp(14))
        }

        root.addView(TextView(this).apply {
            text = if (existing == null) "Thêm địa chỉ mới" else "Sửa địa chỉ"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(0, 0, 0, dp(10))
        })

        val etName = EditText(this).apply {
            hint = "Tên địa điểm (VD: Nhà ngoại, Quán ăn...)"
            setText(overrideName ?: existing?.name ?: when (selCat) { "home" -> "Nhà riêng"; "work" -> "Nơi làm việc"; else -> "" })
            setTextColor(cText)
            setHintTextColor(cSub)
        }
        root.addView(etName)

        // Category pills (horizontal scrollable — 9 categories)
        val catScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            setPadding(0, dp(6), 0, dp(2))
        }
        val catRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val catBtns = mutableMapOf<String, Button>()
        fun refreshCatStyles() {
            catBtns.forEach { (cat, b) ->
                val active = cat == selCat
                b.background = pillDrawable(if (active) "#1A73E8" else (if (dark) "#2B2F36" else "#F1F3F4"), if (active) "#1A73E8" else (if (dark) "#3C414B" else "#DADCE0"), 14)
                b.setTextColor(if (active) Color.WHITE else cText)
            }
        }
        placeCategories.forEach { (cat, label) ->
            val b = Button(this).apply {
                text = label
                isAllCaps = false
                textSize = 12f
                setPadding(dp(12), 0, dp(12), 0)
                layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(34)).apply { marginEnd = dp(6) }
                setOnClickListener { selCat = cat; refreshCatStyles() }
            }
            catBtns[cat] = b
            catRow.addView(b)
        }
        refreshCatStyles()
        catScroll.addView(catRow)
        root.addView(catScroll)

        val tvCoord = TextView(this).apply {
            text = "Tọa độ: %.5f, %.5f\n%s".format(selLat, selLng, selAddr)
            textSize = 12f
            setTextColor(cSub)
            setPadding(0, dp(8), 0, dp(6))
        }
        root.addView(tvCoord)

        // Quick fill Map Pick, GPS or Active Route destination
        val quickRow = makeButtonRow()
        quickRow.addView(makeSettingsButton("Chọn trên bản đồ", primary = true) {
            pendingAddressPick = PendingAddressPick(existing, etName.text.toString().trim(), selCat)
            dialog.dismiss()
            phoneMapView.setPinMode(true)
            showFloatingNotice("Chạm bản đồ để chọn vị trí cần lưu")
        })
        quickRow.addView(makeSettingsButton("Lấy GPS hiện tại") {
            val pos = NavigationForegroundService.instance?.getLastKnownLocation() ?: curGps
            selLat = pos.lat
            selLng = pos.lng
            selAddr = "%.5f, %.5f".format(selLat, selLng)
            tvCoord.text = "Tọa độ: %.5f, %.5f\n%s".format(selLat, selLng, selAddr)
        })
        val curRoute = NavigationForegroundService.state.value.activeRoute
        val routeDest = curRoute?.polyline?.lastOrNull()
        if (curRoute != null && routeDest != null) {
            quickRow.addView(makeSettingsButton("Điểm đích hiện tại") {
                selLat = routeDest.lat
                selLng = routeDest.lng
                selAddr = curRoute.destinationName
                if (etName.text.toString().isBlank()) etName.setText(curRoute.destinationName)
                tvCoord.text = "Tọa độ: %.5f, %.5f\n%s".format(selLat, selLng, selAddr)
            })
        }
        root.addView(quickRow)

        // Search or paste lat,lng
        val searchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8), 0, dp(4))
        }
        val etSearch = EditText(this).apply {
            hint = "Tìm địa điểm hoặc dán 21.028, 105.854"
            setTextColor(cText)
            setHintTextColor(cSub)
            textSize = 13f
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val resCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val btnFind = makeSettingsButton("Tìm", primary = true) {
            val q = etSearch.text.toString().trim()
            if (q.isEmpty()) return@makeSettingsButton
            val parts = q.split(",").map { it.trim() }
            if (parts.size == 2) {
                val pLat = parts[0].toDoubleOrNull()
                val pLng = parts[1].toDoubleOrNull()
                if (pLat != null && pLng != null && kotlin.math.abs(pLat) <= 90 && kotlin.math.abs(pLng) <= 180) {
                    selLat = pLat
                    selLng = pLng
                    selAddr = "%.5f, %.5f".format(pLat, pLng)
                    tvCoord.text = "Tọa độ: %.5f, %.5f\n%s".format(selLat, selLng, selAddr)
                    resCol.removeAllViews()
                    return@makeSettingsButton
                }
            }
            resCol.removeAllViews()
            resCol.addView(TextView(this@MainActivity).apply { text = "Đang tìm..."; textSize = 12f; setTextColor(cSub) })
            lifecycleScope.launch {
                val res: List<PlaceResult> = NavigationForegroundService.instance?.searchPlaces(q)?.getOrNull() ?: emptyList()
                resCol.removeAllViews()
                if (res.isEmpty()) {
                    resCol.addView(TextView(this@MainActivity).apply { text = "Không tìm thấy kết quả."; textSize = 12f; setTextColor(cSub) })
                } else {
                    res.take(4).forEach { r ->
                        val item = TextView(this@MainActivity).apply {
                            text = "${r.name}\n${r.address}"
                            textSize = 12.5f
                            setTextColor(cText)
                            background = pillDrawable(if (dark) "#2B2F36" else "#F1F3F4", if (dark) "#3C414B" else "#DADCE0", 10)
                            setPadding(dp(10), dp(7), dp(10), dp(7))
                            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(4) }
                            setOnClickListener {
                                selLat = r.lat
                                selLng = r.lng
                                selAddr = r.address.ifBlank { r.name }
                                if (etName.text.toString().isBlank()) etName.setText(r.name)
                                tvCoord.text = "Tọa độ: %.5f, %.5f\n%s".format(selLat, selLng, selAddr)
                                resCol.removeAllViews()
                            }
                        }
                        resCol.addView(item)
                    }
                }
            }
        }
        searchRow.addView(etSearch)
        searchRow.addView(btnFind)
        root.addView(searchRow)
        root.addView(resCol)

        val footer = makeButtonRow().apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = dp(12) }
        footer.addView(makeSettingsButton("Hủy") {
            dialog.dismiss()
            openAddressBookDialog()
        })
        footer.addView(makeSettingsButton("Lưu địa chỉ", primary = true) {
            val name = etName.text.toString().trim()
            if (existing != null) {
                addressBook.updateById(existing.id, name, selAddr, selLat, selLng, selCat)
                showFloatingNotice("Đã cập nhật địa chỉ")
            } else {
                addressBook.addSavedPlace(name, selAddr, selLat, selLng, selCat)
                showFloatingNotice("Đã thêm địa chỉ mới")
            }
            dialog.dismiss()
            openAddressBookDialog()
        })
        root.addView(footer)

        dialog.setContentView(root)
        dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.94).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
        dialog.show()
    }

    private fun showMiniPipToggleDialog() {
        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val cAccent = Color.parseColor(if (dark) "#8AB4F8" else "#1A73E8")
        val dialog = Dialog(this, if (dark) android.R.style.Theme_Material_Dialog_NoActionBar else android.R.style.Theme_Material_Light_Dialog_NoActionBar)
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedDialogBg(cBg, dark)
            setPadding(dp(20), dp(18), dp(20), dp(16))
        }
        val title = TextView(this).apply {
            text = "Cài đặt màn hình mini E-Ink"
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(0, 0, 0, dp(12))
        }
        root.addView(title)
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8), 0, dp(12))
        }
        val tv = TextView(this).apply {
            text = "Màn hình mini E-Ink nổi"
            textSize = 14.5f
            setTextColor(cText)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val sw = android.widget.Switch(this).apply {
            isChecked = showMiniPip
            setOnCheckedChangeListener { _, checked ->
                showMiniPip = checked
                getSharedPreferences("eink_nav_prefs", MODE_PRIVATE)
                    .edit().putBoolean("show_mini_pip", checked).apply()
                einkPipCard.visibility = if (checked) View.VISIBLE else View.GONE
                if (!checked) showFloatingNotice("Đã ẩn màn hình mini E-Ink")
            }
        }
        row.addView(tv)
        row.addView(sw)
        root.addView(row)
        val btnDone = TextView(this).apply {
            text = "Xong"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            background = pillDrawable(if (dark) "#1A73E8" else "#1A73E8", if (dark) "#1A73E8" else "#1A73E8", 20)
            setPadding(dp(18), dp(9), dp(18), dp(9))
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(4)
            }
            setOnClickListener { dialog.dismiss() }
        }
        root.addView(btnDone)
        dialog.setContentView(root)
        dialog.show()
        dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.88).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
    }

    private fun showAudioAlertsPopup() {
        val svc = NavigationForegroundService.instance ?: return
        val cur = svc.getSettings()
        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val dialog = Dialog(this, if (dark) android.R.style.Theme_Material_Dialog_NoActionBar else android.R.style.Theme_Material_Light_Dialog_NoActionBar)
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedDialogBg(cBg, dark)
            setPadding(dp(20), dp(18), dp(20), dp(16))
        }
        val title = TextView(this).apply {
            text = "Âm thanh & cảnh báo"
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(0, 0, 0, dp(10))
        }
        root.addView(title)
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(2), 0, dp(6))
        }
        fun addAudioToggle(label: String, checked: Boolean, onToggle: (Boolean) -> Unit) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, dp(8), 0, dp(8))
            }
            val tv = TextView(this).apply {
                text = label
                textSize = 14f
                setTextColor(cText)
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            }
            val sw = android.widget.Switch(this).apply {
                isChecked = checked
                setOnCheckedChangeListener { _, isChecked -> onToggle(isChecked) }
            }
            row.addView(tv)
            row.addView(sw)
            container.addView(row)
        }
        addAudioToggle("Cảnh báo giọng nói (tổng)", cur.voiceAlertsEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(voiceAlertsEnabled = v)) }
            phoneMapView.updateVoiceIcon(v)
        }
        addAudioToggle("Cảnh báo rung", cur.vibrationAlertsEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(vibrationAlertsEnabled = v)) }
        }
        addAudioToggle("Chỉ dẫn rẽ / đến nơi / tìm lại đường", cur.alertTurnsEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(alertTurnsEnabled = v)) }
        }
        addAudioToggle("Cảnh báo quá tốc độ", cur.alertOverspeedEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(alertOverspeedEnabled = v)) }
        }
        addAudioToggle("Đọc biển tốc độ giới hạn hiện tại", cur.alertCurrentSpeedLimitEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(alertCurrentSpeedLimitEnabled = v)) }
        }
        addAudioToggle("Báo trước tốc độ giới hạn (250m)", cur.alertNextSpeedLimitEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(alertNextSpeedLimitEnabled = v)) }
        }
        addAudioToggle("Biển khu dân cư (vào / ra)", cur.alertResidentialEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(alertResidentialEnabled = v)) }
        }
        addAudioToggle("Camera phạt nguội (500m / 250m)", cur.alertTrafficCameraEnabled) { v ->
            NavigationForegroundService.instance?.let { s -> s.updateSettings(s.getSettings().copy(alertTrafficCameraEnabled = v)) }
        }
        val scroll = android.widget.ScrollView(this).apply {
            addView(container)
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        root.addView(scroll)
        val btnDone = TextView(this).apply {
            text = "Xong"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            background = pillDrawable("#1A73E8", "#1A73E8", 20)
            setPadding(dp(18), dp(9), dp(18), dp(9))
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(10)
            }
            setOnClickListener { dialog.dismiss() }
        }
        root.addView(btnDone)
        dialog.setContentView(root)
        dialog.show()
        val maxH = (resources.displayMetrics.heightPixels * 0.72).toInt()
        dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.90).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
        if (root.height > maxH) dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.90).toInt(), maxH)
    }

    private fun openMapLayersDialog() {
        val svc = NavigationForegroundService.instance
        val cfg = svc?.getSettings() ?: io.github.trisanghy.einknav.model.AppSettings()
        var selType = cfg.mapType
        var selTraffic = cfg.showTraffic
        var selTransit = cfg.showTransit
        var selBike = cfg.showBike

        val dark = currentIsDark
        val cBg = Color.parseColor(if (dark) "#1F2227" else "#FFFFFF")
        val cText = Color.parseColor(if (dark) "#E8EAED" else "#1F1F1F")
        val cSub = Color.parseColor(if (dark) "#9AA0A6" else "#5F6368")
        val cAccent = Color.parseColor(if (dark) "#8AB4F8" else "#1A73E8")

        val dialog = Dialog(this, if (dark) android.R.style.Theme_Material_Dialog_NoActionBar else android.R.style.Theme_Material_Light_Dialog_NoActionBar)
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedDialogBg(cBg, dark)
            setPadding(dp(18), dp(16), dp(18), dp(18))
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(12))
        }
        header.addView(TextView(this).apply {
            text = "Loại bản đồ"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        })
        header.addView(ImageView(this).apply {
            setImageDrawable(UiIcons.icon(this@MainActivity, "close", 20, cSub))
            scaleType = ImageView.ScaleType.CENTER
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
            setOnClickListener { dialog.dismiss() }
        })
        root.addView(header)

        val typeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        }
        val detailRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        }

        var refreshUi: () -> Unit = {}
        fun applyAndRefresh() {
            NavigationForegroundService.instance?.setMapLayers(selType, selTraffic, selTransit, selBike)
            val updated = NavigationForegroundService.instance?.getSettings()
                ?: cfg.copy(mapType = selType, showTraffic = selTraffic, showTransit = selTransit, showBike = selBike)
            phoneMapView.setMapLayers(updated.composeMapLyrs())
            refreshUi()
        }

        fun makeTileCard(kind: String, label: String, active: Boolean, onClick: () -> Unit): LinearLayout {
            return LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                setPadding(dp(4), dp(4), dp(4), dp(4))
                setOnClickListener { onClick() }

                val frame = FrameLayout(this@MainActivity).apply {
                    layoutParams = LinearLayout.LayoutParams(dp(72), dp(72))
                    background = GradientDrawable().apply {
                        setColor(Color.TRANSPARENT)
                        cornerRadius = dp(16).toFloat()
                        setStroke(dp(if (active) 3 else 1), if (active) cAccent else Color.parseColor(if (dark) "#3C414B" else "#DADCE0"))
                    }
                    setPadding(dp(4), dp(4), dp(4), dp(4))
                }
                frame.addView(ImageView(this@MainActivity).apply {
                    setImageDrawable(UiIcons.mapPreviewThumb(this@MainActivity, kind, 64, 64))
                    scaleType = ImageView.ScaleType.FIT_CENTER
                    layoutParams = FrameLayout.LayoutParams(dp(64), dp(64), Gravity.CENTER)
                })
                addView(frame)
                addView(TextView(this@MainActivity).apply {
                    text = label
                    textSize = 12.5f
                    gravity = Gravity.CENTER
                    setTypeface(null, if (active) Typeface.BOLD else Typeface.NORMAL)
                    setTextColor(if (active) cAccent else cText)
                    setPadding(0, dp(6), 0, 0)
                })
            }
        }

        fun buildCards() {
            typeRow.removeAllViews()
            listOf(
                "m" to "Mặc định",
                "y" to "Vệ tinh",
                "p" to "Địa hình"
            ).forEach { (key, label) ->
                typeRow.addView(makeTileCard(key, label, selType == key) {
                    selType = key
                    applyAndRefresh()
                })
            }

            detailRow.removeAllViews()
            detailRow.addView(makeTileCard("traffic", "Giao thông", selTraffic) {
                selTraffic = !selTraffic
                applyAndRefresh()
            })
            detailRow.addView(makeTileCard("transit", "Phương tiện\ncông cộng", selTransit) {
                selTransit = !selTransit
                applyAndRefresh()
            })
            detailRow.addView(makeTileCard("bike", "Đi xe đạp", selBike) {
                selBike = !selBike
                applyAndRefresh()
            })
        }

        refreshUi = { buildCards() }
        buildCards()
        root.addView(typeRow)

        root.addView(View(this).apply {
            setBackgroundColor(Color.parseColor(if (dark) "#303640" else "#E0E3E7"))
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(1)).apply {
                topMargin = dp(14)
                bottomMargin = dp(12)
            }
        })
        root.addView(TextView(this).apply {
            text = "Thông tin chi tiết trên bản đồ"
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(0, 0, 0, dp(10))
        })
        root.addView(detailRow)

        root.addView(View(this).apply {
            setBackgroundColor(Color.parseColor(if (dark) "#303640" else "#E0E3E7"))
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(1)).apply {
                topMargin = dp(14)
                bottomMargin = dp(12)
            }
        })
        root.addView(TextView(this).apply {
            text = "Tùy chọn tuyến đường"
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setTextColor(cText)
            setPadding(0, 0, 0, dp(10))
        })
        val avoidRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        fun refreshAvoidRow() {
            val cur = NavigationForegroundService.instance?.getSettings() ?: cfg
            avoidRow.removeAllViews()
            val items = listOf(
                Triple("highways", "Tránh cao tốc", cur.avoidHighways),
                Triple("tolls", "Tránh thu phí", cur.avoidTolls),
                Triple("ferries", "Tránh phà", cur.avoidFerries)
            )
            items.forEachIndexed { idx, (key, label, active) ->
                val bg = if (active) (if (dark) "#1D3B63" else "#E8F0FE") else (if (dark) "#2A2E35" else "#F1F3F4")
                val stroke = if (active) "#1A73E8" else (if (dark) "#3A404B" else "#DADCE0")
                val fg = if (active) cAccent else cText
                val btn = TextView(this@MainActivity).apply {
                    text = label
                    textSize = 12f
                    maxLines = 1
                    gravity = Gravity.CENTER
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(fg)
                    background = pillDrawable(bg, stroke, 12)
                    setPadding(dp(4), 0, dp(4), 0)
                    layoutParams = LinearLayout.LayoutParams(0, dp(42), 1f).apply {
                        if (idx < items.lastIndex) marginEnd = dp(8)
                    }
                    setOnClickListener {
                        NavigationForegroundService.instance?.toggleRouteOption(key)
                        refreshAvoidRow()
                    }
                }
                avoidRow.addView(btn)
            }
        }
        refreshAvoidRow()
        root.addView(avoidRow)

        dialog.setContentView(root)
        dialog.window?.setLayout((resources.displayMetrics.widthPixels * 0.92).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
        dialog.show()
    }

    private fun roundedDialogBg(fillColor: Int, dark: Boolean): GradientDrawable = GradientDrawable().apply {
        setColor(fillColor)
        cornerRadius = dp(24).toFloat()
        setStroke(dp(1), Color.parseColor(if (dark) "#303640" else "#E0E3E7"))
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
