package io.github.trisanghy.einknav.ui

import android.Manifest
import android.annotation.SuppressLint
import android.app.Dialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.text.Editable
import android.text.TextWatcher
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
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
import kotlin.math.roundToInt

class MainActivity : AppCompatActivity() {

    // Main full-screen map & floating UI
    private lateinit var phoneMapView: PhoneMapView
    private lateinit var topOverlayContainer: LinearLayout
    private lateinit var etSearch: EditText
    private lateinit var btnClearSearch: TextView
    private lateinit var tvBlePill: TextView
    private lateinit var updateCard: LinearLayout
    private lateinit var tvUpdateBanner: TextView
    private lateinit var btnUpdateAction: Button
    private lateinit var resultsCard: ScrollView
    private lateinit var resultsContainer: LinearLayout

    // Floating E-Ink LiveView PiP (supports tap expand + 2-finger pinch-to-zoom minimap radius)
    private lateinit var einkPipCard: LinearLayout
    private lateinit var previewImage: ImageView
    private lateinit var tvPipRadius: TextView
    private lateinit var tvPipMode: TextView
    private var pipExpanded = false
    private var pinchRadiusFloat = 260f
    private var lastAppliedPinchRadius = 260

    // Material 3 Bottom Sheet
    private lateinit var bottomSheetCard: LinearLayout
    private lateinit var tvNavStatus: TextView
    private lateinit var tvTransferInfo: TextView
    private lateinit var btnPrimaryStart: TextView
    private lateinit var btnMockNav: TextView
    private lateinit var btnSendTag: TextView
    private lateinit var btnCancelNav: TextView
    private lateinit var mockSpeedBox: LinearLayout
    private lateinit var tvMockSpeed: TextView

    // Settings dialog live references (nullable when dialog is closed)
    private var settingsDialog: Dialog? = null
    private var tvSettingsBleStatus: TextView? = null
    private var btnSettingsSpeedTest: Button? = null
    private var tvSettingsGmapsStatus: TextView? = null
    private var tvSettingsAutoUpdateHint: TextView? = null
    private var tvSettingsRadiusVal: TextView? = null
    private var sbSettingsRadius: SeekBar? = null
    private var modeChipViews: List<TextView> = emptyList()

    private val fullRefreshOptions = listOf(0, 5, 6, 7, 8, 10, 15, 20, 30, 50, 75, 100)
    private var topBarInsetPx = 0
    private var navBarInsetPx = 0

    private var pendingInstallApk: File? = null
    private var isUpdateCheckRunning = false
    private var autoUpdateJob: Job? = null
    private var lastLaunchedVersion: String? = null

    private val permLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) {
        startAndBindService()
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
        settingsDialog?.dismiss()
        super.onDestroy()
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
                    updateCard.visibility = View.VISIBLE
                    val msg = "✓ Đang dùng bản mới nhất (v${progress.currentVersion})"
                    tvUpdateBanner.text = msg
                    btnUpdateAction.visibility = View.GONE
                    tvSettingsAutoUpdateHint?.text = msg
                    lifecycleScope.launch {
                        delay(3000)
                        if (tvUpdateBanner.text == msg) updateCard.visibility = View.GONE
                    }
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
                pinchRadiusFloat = r.toFloat()
                lastAppliedPinchRadius = r
                tvPipRadius.text = formatRadius(r)
                tvPipMode.text = svc.getFastRefreshModeShortLabel()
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

        // LAYER 2: Top floating Google Maps Pill Search Bar + Auto-update banner + Results dropdown
        topOverlayContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.TOP
            }
            setPadding(dp(12), dp(10), dp(12), 0)
        }

        val searchPill = LinearLayout(this).apply {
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
                    btnClearSearch.visibility = if (s.isNullOrEmpty()) View.GONE else View.VISIBLE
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

        // Compact BLE connection status pill right inside the top bar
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

        // Gear icon button (all settings live cleanly inside)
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

        // Auto-Update Banner (floating neatly below search bar only when active)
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

        // Floating Search Results Dropdown Card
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

        // LAYER 3: Floating E-Ink LiveView PiP Card (top-left below search bar, tap to expand, 2-finger pinch to zoom radius!)
        einkPipCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = pillDrawable("#FAFFFFFF", "#DADCE0", 14)
            elevation = dp(8).toFloat()
            setPadding(dp(6), dp(6), dp(6), dp(5))
            layoutParams = FrameLayout.LayoutParams(dp(178), FrameLayout.LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP or Gravity.START
                setMargins(dp(12), dp(74), 0, 0)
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
                dp(82)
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
            text = " 2 ngón"
            textSize = 9.5f
            setTextColor(Color.parseColor("#5F6368"))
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
                Toast.makeText(this@MainActivity, svc.getFastRefreshModeLabel(), Toast.LENGTH_SHORT).show()
            }
        }
        pipFooter.addView(tvPipRadius)
        pipFooter.addView(tvPinchHint)
        pipFooter.addView(tvPipMode)
        einkPipCard.addView(pipFooter)

        // Attach 2-finger pinch-to-zoom (minimap radius 100m..1000m) + single-tap expand/collapse on E-Ink LiveView!
        val scaleDetector = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
                val cur = NavigationForegroundService.instance?.getSettings()?.minimapRadiusMeters ?: 260
                pinchRadiusFloat = cur.toFloat()
                lastAppliedPinchRadius = cur
                return true
            }

            override fun onScale(detector: ScaleGestureDetector): Boolean {
                val sf = detector.scaleFactor
                if (sf > 0.5f && sf < 2.0f) {
                    // Pinch out (sf > 1) => zoom in => smaller radius; pinch in (sf < 1) => zoom out => larger radius
                    pinchRadiusFloat = (pinchRadiusFloat / sf).coerceIn(100f, 5000f)
                    val step = if (pinchRadiusFloat < 1000f) 10f else 50f
                    val snapped = ((pinchRadiusFloat / step).roundToInt() * step.toInt()).coerceIn(100, 5000)
                    if (snapped != lastAppliedPinchRadius) {
                        lastAppliedPinchRadius = snapped
                        val label = formatRadius(snapped)
                        tvPipRadius.text = label
                        tvSettingsRadiusVal?.text = label
                        sbSettingsRadius?.progress = ((snapped - 100) / 50).coerceIn(0, 98)
                        NavigationForegroundService.instance?.setMinimapRadiusMeters(snapped, pushToTag = false)
                    }
                }
                return true
            }

            override fun onScaleEnd(detector: ScaleGestureDetector) {
                val finalRadius = lastAppliedPinchRadius.coerceIn(100, 5000)
                NavigationForegroundService.instance?.setMinimapRadiusMeters(finalRadius, pushToTag = true)
            }
        })

        val tapDetector = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                toggleEinkPipSize()
                return true
            }
        })

        bezel.setOnTouchListener { v, event ->
            if (event.pointerCount >= 2 || scaleDetector.isInProgress) {
                v.parent?.requestDisallowInterceptTouchEvent(true)
            }
            scaleDetector.onTouchEvent(event)
            if (!scaleDetector.isInProgress) {
                tapDetector.onTouchEvent(event)
            }
            true
        }

        root.addView(einkPipCard)
        // Add topOverlayContainer AFTER einkPipCard so search results dropdown floats cleanly above PiP!
        root.addView(topOverlayContainer)

        // LAYER 4: Sleek Material 3 Google Maps Bottom Sheet
        bottomSheetCard = LinearLayout(this).apply {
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
            setPadding(dp(16), dp(8), dp(16), dp(14))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.BOTTOM
            }
        }

        // Drag handle pill
        val handle = View(this).apply {
            background = pillDrawable("#DADCE0", "#DADCE0", 4)
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(4)).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                bottomMargin = dp(8)
            }
        }
        bottomSheetCard.addView(handle)

        tvNavStatus = TextView(this).apply {
            text = "Sẵn sàng dẫn đường"
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            maxLines = 1
        }
        bottomSheetCard.addView(tvNavStatus)

        tvTransferInfo = TextView(this).apply {
            text = "Chạm bản đồ hoặc tìm địa điểm để bắt đầu"
            textSize = 12f
            setTextColor(Color.parseColor("#5F6368"))
            maxLines = 2
            setPadding(0, dp(2), 0, dp(10))
        }
        bottomSheetCard.addView(tvTransferInfo)

        // Action pills row (Bắt đầu | Chạy thử | Gửi thẻ | Huỷ)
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
                q.length >= 2 -> performSearch(autoStartIfSingle = true)
                st.activeRoute != null && !st.isNavigating -> {
                    val last = st.activeRoute.polyline.lastOrNull()
                    if (last != null) {
                        startNavToPlace(PlaceResult(st.activeRoute.destinationName, "", last.lat, last.lng))
                    }
                }
                else -> {
                    etSearch.requestFocus()
                    Toast.makeText(this, "Nhập điểm đến hoặc chạm trực tiếp lên bản đồ", Toast.LENGTH_SHORT).show()
                }
            }
        }
        btnMockNav = makeActionPill("Chạy thử", "#E8F0FE", "#1967D2", weight = 1f) {
            hideSearchResults()
            hideKeyboard()
            if (NavigationForegroundService.state.value.activeRoute == null) {
                Toast.makeText(this, "Đang chạy tuyến mẫu Hoàn Kiếm", Toast.LENGTH_SHORT).show()
            }
            NavigationForegroundService.instance?.startMockNavigation()
        }
        btnSendTag = makeActionPill("Gửi thẻ", "#F1F3F4", "#1F1F1F", weight = 0.9f) {
            NavigationForegroundService.instance?.sendTestFrameNow()
            Toast.makeText(this, "Đã gửi khung hình lên thẻ E-Ink", Toast.LENGTH_SHORT).show()
        }
        btnCancelNav = makeActionPill("✕ Huỷ", "#FCE8E6", "#C5221F", weight = 0.85f) {
            etSearch.setText("")
            hideSearchResults()
            NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
        }.apply { visibility = View.GONE }

        actionRow.addView(btnPrimaryStart)
        actionRow.addView(btnMockNav)
        actionRow.addView(btnSendTag)
        actionRow.addView(btnCancelNav)
        bottomSheetCard.addView(actionRow)

        // Collapsible Mock Speed slider (auto-shown only when running Mock GPS)
        mockSpeedBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(0, dp(8), 0, 0)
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
        bottomSheetCard.addView(mockSpeedBox)

        root.addView(bottomSheetCard)

        // Sync safe insets with Android 15 edge-to-edge system bars
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            topBarInsetPx = bars.top
            navBarInsetPx = bars.bottom

            topOverlayContainer.setPadding(dp(12), bars.top + dp(10), dp(12), 0)
            (einkPipCard.layoutParams as FrameLayout.LayoutParams).topMargin = bars.top + dp(72)
            einkPipCard.requestLayout()

            bottomSheetCard.setPadding(dp(16), dp(8), dp(16), bars.bottom + dp(14))
            updatePhoneMapSafeInsets()
            insets
        }

        bottomSheetCard.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            updatePhoneMapSafeInsets()
        }

        setContentView(root)
    }

    private fun updatePhoneMapSafeInsets() {
        val topSafe = topBarInsetPx + dp(72)
        val sheetH = if (bottomSheetCard.height > 0) bottomSheetCard.height else (navBarInsetPx + dp(156))
        phoneMapView.setSafeInsets(topSafe, sheetH + dp(10))
    }

    private fun toggleEinkPipSize() {
        pipExpanded = !pipExpanded
        val lp = einkPipCard.layoutParams as FrameLayout.LayoutParams
        lp.width = if (pipExpanded) dp(292) else dp(178)
        einkPipCard.layoutParams = lp
        val imgLp = previewImage.layoutParams as FrameLayout.LayoutParams
        imgLp.height = if (pipExpanded) dp(142) else dp(82)
        previewImage.layoutParams = imgLp
    }

    private fun openSettingsDialog() {
        val svc = NavigationForegroundService.instance
        val cfg = svc?.getSettings() ?: io.github.trisanghy.einknav.model.AppSettings()

        val dialog = Dialog(this, android.R.style.Theme_Material_Light_NoActionBar)
        settingsDialog = dialog

        val outer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#F1F3F4"))
        }

        // Top AppBar inside Settings
        val appBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.WHITE)
            elevation = dp(3).toFloat()
            setPadding(dp(12), topBarInsetPx + dp(12), dp(16), dp(12))
        }
        val btnBack = TextView(this).apply {
            text = "←"
            textSize = 22f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            setPadding(dp(6), dp(4), dp(14), dp(4))
            setOnClickListener { dialog.dismiss() }
        }
        val tvTitle = TextView(this).apply {
            text = "Cài đặt"
            textSize = 19f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val tvVer = TextView(this).apply {
            text = "v${BuildConfig.VERSION_NAME}"
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1A73E8"))
            background = pillDrawable("#E8F0FE", "#D2E3FC", 12)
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

        // CARD 1: BLE Tag Connection & Hardware Tools
        val bleCard = makeSettingsCard("Thẻ E-Ink (NRF_EPD)")
        val bleState = NavigationForegroundService.state.value.ble
        tvSettingsBleStatus = TextView(this).apply {
            text = if (bleState.isConnected) "✓ Đã nối: ${bleState.connectedName} (MTU ${bleState.mtu})" else "Chưa kết nối thẻ BLE"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(if (bleState.isConnected) Color.parseColor("#137333") else Color.parseColor("#5F6368"))
        }
        bleCard.addView(tvSettingsBleStatus)

        val bleRow1 = makeButtonRow()
        bleRow1.addView(makeSettingsButton("Quét thẻ", primary = true) { openBlePickerDialog() })
        bleRow1.addView(makeSettingsButton("Gửi test") {
            NavigationForegroundService.instance?.sendTestFrameNow()
        })
        bleRow1.addView(makeSettingsButton("Về Đồng hồ") {
            NavigationForegroundService.instance?.returnTagToClock()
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

        // CARD 2: 6 E-Ink Refresh Modes (Interactive Filter Chips)
        val modeCard = makeSettingsCard("Chế độ làm mới E-Ink")
        modeCard.addView(TextView(this).apply {
            text = "Các mức dưới 5s không chớp đảo màu; từ 5s trở lên tự khử bóng mờ nhẹ."
            textSize = 12f
            setTextColor(Color.parseColor("#5F6368"))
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
                tv.setTextColor(if (active) Color.WHITE else Color.parseColor("#3C4043"))
                tv.background = pillDrawable(
                    if (active) "#1A73E8" else "#F1F3F4",
                    if (active) "#1A73E8" else "#DADCE0",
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

        // CARD 3: Minimap Radius (100m-1000m) + Timing & Display Settings
        val mapCard = makeSettingsCard("Bản đồ mini & Hiển thị thẻ")

        val radiusHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        radiusHeader.addView(TextView(this).apply {
            text = "Bán kính bản đồ mini"
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        })
        val tvRadVal = TextView(this).apply {
            text = formatRadius(cfg.minimapRadiusMeters)
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1A73E8"))
        }
        tvSettingsRadiusVal = tvRadVal
        radiusHeader.addView(tvRadVal)
        mapCard.addView(radiusHeader)

        mapCard.addView(TextView(this).apply {
            text = "100m (gần, rõ hẻm) — 5km (toàn vùng). Có thể chụm/phóng 2 ngón trực tiếp trên khung E-Ink."
            textSize = 11.5f
            setTextColor(Color.parseColor("#5F6368"))
            setPadding(0, dp(2), 0, dp(4))
        })

        val sbRad = SeekBar(this).apply {
            max = 98 // 100m .. 5000m (5km) step 50m
            progress = ((cfg.minimapRadiusMeters - 100) / 50).coerceIn(0, 98)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, fromUser: Boolean) {
                    val m = (100 + p * 50).coerceIn(100, 5000)
                    val label = formatRadius(m)
                    tvRadVal.text = label
                    tvPipRadius.text = label
                    pinchRadiusFloat = m.toFloat()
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
            setTextColor(Color.parseColor("#1F1F1F"))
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
            setTextColor(Color.parseColor("#5F6368"))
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
            setTextColor(Color.parseColor("#1F1F1F"))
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
            Toast.makeText(this, "Đã gửi giao diện rẽ mẫu lên thẻ", Toast.LENGTH_SHORT).show()
        })
        gmapsCard.addView(gmapsRow)
        col.addView(gmapsCard)

        // CARD 5: Auto-Update, Battery & Advanced Proxy
        val sysCard = makeSettingsCard("Cập nhật & Hệ thống")
        val swAutoUpd = Switch(this).apply {
            text = "Cập nhật tự động (tự nghe bản mới & tải ngay)"
            textSize = 13.5f
            setTextColor(Color.parseColor("#1F1F1F"))
            isChecked = SelfUpdater.isAutoUpdateEnabled(this@MainActivity)
            setOnCheckedChangeListener { _, checked ->
                SelfUpdater.setAutoUpdateEnabled(this@MainActivity, checked)
                syncAutoUpdateListener()
                Toast.makeText(
                    this@MainActivity,
                    if (checked) "Đã bật tự động cập nhật" else "Đã tắt tự động cập nhật",
                    Toast.LENGTH_SHORT
                ).show()
            }
        }
        sysCard.addView(swAutoUpd)

        tvSettingsAutoUpdateHint = TextView(this).apply {
            textSize = 12f
            setTextColor(Color.parseColor("#5F6368"))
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
            setText(cfg.proxyBaseUrl)
            setTextColor(Color.parseColor("#1F1F1F"))
            isSingleLine = true
            textSize = 13f
        }
        val etToken = EditText(this).apply {
            setText(cfg.appToken)
            setTextColor(Color.parseColor("#1F1F1F"))
            isSingleLine = true
            textSize = 13f
        }
        advBox.addView(makeLabel("URL Proxy (tùy chọn):"))
        advBox.addView(etProxy)
        advBox.addView(makeLabel("X-App-Token (tùy chọn):"))
        advBox.addView(etToken)
        advBox.addView(TextView(this).apply {
            text = "Để trống URL Proxy = dùng Photon + OSRM 100% miễn phí (không giới hạn số người dùng). Dùng Proxy riêng = dùng Google Places/Routes API (10.000 lượt/tháng miễn phí)."
            textSize = 11.5f
            setTextColor(Color.parseColor("#5F6368"))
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
                Toast.makeText(this, "Đã lưu cấu hình Proxy", Toast.LENGTH_SHORT).show()
            }
        })
        advBtnRow.addView(makeSettingsButton("Dùng 100% Free") {
            etProxy.setText("")
            etToken.setText("")
            NavigationForegroundService.instance?.let { s ->
                s.updateSettings(s.getSettings().copy(proxyBaseUrl = "", appToken = ""))
            }
            Toast.makeText(this, "Đã chuyển sang chế độ 100% miễn phí (Photon + OSRM)", Toast.LENGTH_SHORT).show()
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
            setTextColor(Color.parseColor("#5F6368"))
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
        tv.setTextColor(if (granted) Color.parseColor("#137333") else Color.parseColor("#B06000"))
    }

    private fun observeServiceState() {
        lifecycleScope.launch {
            NavigationForegroundService.state.collect { st ->
                NavigationForegroundService.instance?.let { svc ->
                    tvPipMode.text = svc.getFastRefreshModeShortLabel()
                    val r = st.frameState.minimapRadiusMeters
                    tvPipRadius.text = formatRadius(r)
                    btnSettingsSpeedTest?.text = if (svc.isSpeedTestRunning()) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
                }

                st.previewBitmap?.let { previewImage.setImageBitmap(it) }
                phoneMapView.updateState(st.isNavigating, st.activeRoute, st.frameState, st.gpsAccuracyMeters, st.hasGpsFix)

                val ble = st.ble
                if (ble.isConnected) {
                    tvBlePill.text = "● E-Ink"
                    tvBlePill.setTextColor(Color.parseColor("#137333"))
                    tvBlePill.background = pillDrawable("#E6F4EA", "#CEEAD6", 16)
                    tvSettingsBleStatus?.text = "✓ Đã nối: ${ble.connectedName} (MTU ${ble.mtu})"
                    tvSettingsBleStatus?.setTextColor(Color.parseColor("#137333"))
                } else {
                    tvBlePill.text = "E-Ink"
                    tvBlePill.setTextColor(Color.parseColor("#5F6368"))
                    tvBlePill.background = pillDrawable("#F1F3F4", "#DADCE0", 16)
                    tvSettingsBleStatus?.text = "Chưa kết nối thẻ BLE — bấm Quét thẻ"
                    tvSettingsBleStatus?.setTextColor(Color.parseColor("#5F6368"))
                }

                // Bottom sheet status & route details
                if (st.isNavigating) {
                    val dist = GeoMath.formatDistanceCompact(st.frameState.distanceToTurnMeters)
                    val street = if (st.frameState.streetName.isNotBlank()) " · ${st.frameState.streetName}" else ""
                    tvNavStatus.text = "$dist · ${st.frameState.shortLabel}$street"
                    val rem = GeoMath.formatDistanceCompact(st.frameState.remainingTotalMeters)
                    tvTransferInfo.text = "Còn $rem · ${ble.lastTransferInfo} · ${st.lastRefreshReason}"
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

    private fun openBlePickerDialog() {
        val svc = NavigationForegroundService.instance ?: return
        svc.startBleScan()

        val listView = ListView(this)
        val adapter = ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, mutableListOf("Đang quét thẻ NRF_EPD..."))
        listView.adapter = adapter

        val dialog = AlertDialog.Builder(this)
            .setTitle("Chọn thẻ E-Ink (NRF_EPD)")
            .setView(listView)
            .setNegativeButton("Đóng", null)
            .create()

        var currentList = emptyList<io.github.trisanghy.einknav.epd.ScannedEpdDevice>()
        val job = lifecycleScope.launch {
            NavigationForegroundService.state.collect { st ->
                currentList = st.ble.devices
                adapter.clear()
                if (currentList.isEmpty()) {
                    adapter.add(if (st.ble.isScanning) "Đang quét Bluetooth..." else "Không thấy thẻ nào gần đây")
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

    private fun performSearch(autoStartIfSingle: Boolean) {
        val q = etSearch.text.toString().trim()
        if (q.length < 2) {
            Toast.makeText(this, "Nhập ít nhất 2 ký tự để tìm", Toast.LENGTH_SHORT).show()
            return
        }
        hideKeyboard()
        val svc = NavigationForegroundService.instance ?: return
        resultsCard.visibility = View.VISIBLE
        resultsContainer.removeAllViews()
        resultsContainer.addView(makeLabel("Đang tìm \"$q\"..."))

        lifecycleScope.launch {
            val res = svc.searchPlaces(q)
            resultsContainer.removeAllViews()
            res.onSuccess { places ->
                if (places.isEmpty()) {
                    resultsContainer.addView(makeLabel("Không tìm thấy địa điểm. Thử ghi rõ tên huyện/tỉnh hoặc dán link Google Maps."))
                } else {
                    if (autoStartIfSingle && places.size == 1) {
                        hideSearchResults()
                        svc.startRealNavigation(places[0]) { msg ->
                            runOnUiThread { Toast.makeText(this@MainActivity, msg, Toast.LENGTH_LONG).show() }
                        }
                    } else {
                        places.take(6).forEach { place -> addPlaceRow(place) }
                    }
                }
            }.onFailure { err ->
                resultsContainer.addView(makeLabel("Lỗi mạng tìm kiếm: ${err.message}"))
            }
        }
    }

    private fun addPlaceRow(place: PlaceResult) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = pillDrawable("#F8F9FA", "#E8EAED", 12)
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
            setTextColor(Color.parseColor("#1F1F1F"))
        })
        if (place.address.isNotBlank()) {
            row.addView(TextView(this).apply {
                text = place.address
                textSize = 12f
                setTextColor(Color.parseColor("#5F6368"))
                setPadding(0, dp(2), 0, 0)
            })
        }
        resultsContainer.addView(row)
    }

    private fun startNavToPlace(place: PlaceResult) {
        hideSearchResults()
        hideKeyboard()
        Toast.makeText(this, "Đang tính đường tới ${place.name}...", Toast.LENGTH_SHORT).show()
        NavigationForegroundService.instance?.startRealNavigation(place) { msg ->
            runOnUiThread { Toast.makeText(this, msg, Toast.LENGTH_LONG).show() }
        }
    }

    private fun hideSearchResults() {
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
            Toast.makeText(this, "App đã được miễn tối ưu pin nền!", Toast.LENGTH_SHORT).show()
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

    private fun makeSettingsCard(title: String): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = pillDrawable("#FFFFFF", "#E0E3E7", 18)
        setPadding(dp(14), dp(14), dp(14), dp(14))
        val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        lp.topMargin = dp(12)
        layoutParams = lp
        addView(TextView(this@MainActivity).apply {
            text = title
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#1F1F1F"))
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
        setTextColor(if (primary) Color.WHITE else Color.parseColor("#1F1F1F"))
        background = pillDrawable(if (primary) "#1A73E8" else "#F1F3F4", if (primary) "#1A73E8" else "#DADCE0", 12)
        setPadding(dp(8), dp(6), dp(8), dp(6))
        val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        lp.marginEnd = dp(6)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makeLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        textSize = 12.5f
        setTextColor(Color.parseColor("#3C4043"))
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
                Toast.makeText(this, "Đã copy lệnh cài Proxy vào clipboard!", Toast.LENGTH_SHORT).show()
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
