package io.github.trisanghy.einknav.ui

import android.Manifest
import android.annotation.SuppressLint
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import io.github.trisanghy.einknav.BuildConfig
import io.github.trisanghy.einknav.model.PlaceResult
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

class MainActivity : AppCompatActivity() {

    private lateinit var previewImage: ImageView
    private lateinit var phoneMapView: PhoneMapView
    private lateinit var tvUpdateBanner: TextView
    private lateinit var btnUpdateAction: Button
    private lateinit var updateCard: LinearLayout
    private lateinit var swAutoUpdate: Switch
    private lateinit var tvAutoUpdateHint: TextView
    private lateinit var tvBleStatus: TextView
    private lateinit var tvTransferInfo: TextView
    private lateinit var tvNavStatus: TextView
    private lateinit var tvGmapsNotifStatus: TextView
    private lateinit var swGmapsBridge: Switch
    private lateinit var etSearch: EditText
    private lateinit var resultsContainer: LinearLayout
    private lateinit var advancedContainer: LinearLayout
    private lateinit var etProxyUrl: EditText
    private lateinit var etAppToken: EditText
    private lateinit var swFastPartial: Switch
    private lateinit var tvPartialInterval: TextView
    private lateinit var sbPartialInterval: android.widget.SeekBar
    private lateinit var spFullEveryN: Spinner
    private val fullRefreshOptions = listOf(0, 5, 6, 7, 8, 10, 15, 20, 30, 50, 75, 100)
    private lateinit var spRotation: Spinner
    private lateinit var spTravelMode: Spinner
    private lateinit var btnSpeedTest: Button
    private lateinit var btnMode: Button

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
        // If user just granted "Install unknown apps", immediately launch downloaded APK!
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
        super.onDestroy()
    }

    private fun syncAutoUpdateListener() {
        autoUpdateJob?.cancel()
        val enabled = SelfUpdater.isAutoUpdateEnabled(this)
        updateAutoUpdateHintText(enabled)
        if (!enabled) return

        autoUpdateJob = lifecycleScope.launch {
            delay(1000) // Start checking within ~1s of launch/toggle so updates land within 10s
            while (isActive && SelfUpdater.isAutoUpdateEnabled(this@MainActivity)) {
                triggerAutoUpdateCheck(silentIfUpToDate = true, forceFresh = false)
                delay(8_000L) // Safe 8s polling using GitHub If-None-Match ETag (304 = 0 rate-limit cost)
            }
        }
    }

    private fun updateAutoUpdateHintText(enabled: Boolean) {
        if (!::tvAutoUpdateHint.isInitialized) return
        tvAutoUpdateHint.text = if (enabled) {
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
                    tvAutoUpdateHint.text = progress.message
                }
            }
            is UpdateProgress.UpToDate -> {
                if (!silentIfUpToDate) {
                    updateCard.visibility = View.VISIBLE
                    tvUpdateBanner.text = "✓ Đang dùng bản mới nhất (v${progress.currentVersion})"
                    btnUpdateAction.visibility = View.GONE
                    tvAutoUpdateHint.text = "✓ Đang dùng bản mới nhất (v${progress.currentVersion})"
                } else {
                    updateCard.visibility = View.GONE
                    updateAutoUpdateHintText(SelfUpdater.isAutoUpdateEnabled(this))
                }
            }
            is UpdateProgress.Downloading -> {
                updateCard.visibility = View.VISIBLE
                val msg = "⬇ Đang tự tải bản mới v${progress.version}... ${progress.percent}%"
                tvUpdateBanner.text = msg
                tvAutoUpdateHint.text = msg
                btnUpdateAction.visibility = View.GONE
            }
            is UpdateProgress.ReadyToInstall -> {
                updateCard.visibility = View.VISIBLE
                val msg = "✓ Đã tải xong v${progress.version} — Đang mở trình cài đặt..."
                tvUpdateBanner.text = msg
                tvAutoUpdateHint.text = msg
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
                val msg = "✓ Đã tải xong v${progress.version}! Bật quyền cài đặt 1 lần để tự cập nhật:"
                tvUpdateBanner.text = msg
                tvAutoUpdateHint.text = msg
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
                    tvAutoUpdateHint.text = "⚠ ${progress.message}"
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
            syncSettingsToUi()
            refreshGmapsPermissionBadge()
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

    private fun buildUi() {
        val root = ScrollView(this).apply {
            setBackgroundColor(Color.parseColor("#F3F4F6"))
            clipToPadding = false
        }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(14), dp(14), dp(28))
        }
        root.addView(col)

        // Android 15 edge-to-edge safe insets so nothing overlaps status bar or navigation bar
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }

        // Top App Title + Version
        col.addView(TextView(this).apply {
            text = "E-Ink Nav v${BuildConfig.VERSION_NAME} · 250×128"
            textSize = 19f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
        })
        col.addView(TextView(this).apply {
            text = "Cài là dùng ngay — Tự cập nhật bản mới trong 10s"
            textSize = 12f
            setTextColor(Color.parseColor("#4B5563"))
            setPadding(0, dp(2), 0, dp(4))
        })

        // 0. Live Auto-Update Banner Card (shown automatically when a newer Release is found!)
        updateCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBox("#ECFDF5", "#10B981", 10)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            visibility = View.GONE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(8)
            layoutParams = lp
        }
        tvUpdateBanner = TextView(this).apply {
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#065F46"))
        }
        btnUpdateAction = Button(this).apply {
            isAllCaps = false
            textSize = 12.5f
            setTextColor(Color.WHITE)
            background = roundedBox("#059669", "#059669", 8)
            visibility = View.GONE
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(6)
            layoutParams = lp
        }
        updateCard.addView(tvUpdateBanner)
        updateCard.addView(btnUpdateAction)
        col.addView(updateCard)

        // 1. Live 250x128 1-bit Preview Card
        val previewCard = makeCard("Màn hình thẻ E-Ink (Xem trước 250×128)")
        val bezel = FrameLayout(this).apply {
            background = roundedBox("#E5E7EB", "#D1D5DB", 10)
            setPadding(dp(10), dp(10), dp(10), dp(10))
        }
        previewImage = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.WHITE)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                dp(160)
            )
        }
        bezel.addView(previewImage)
        previewCard.addView(bezel)

        tvNavStatus = TextView(this).apply {
            text = "Sẵn sàng"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
            setPadding(0, dp(8), 0, 0)
        }
        previewCard.addView(tvNavStatus)

        tvTransferInfo = TextView(this).apply {
            text = "Chưa gửi khung hình"
            textSize = 11.5f
            setTextColor(Color.parseColor("#4B5563"))
            setPadding(0, dp(2), 0, 0)
        }
        previewCard.addView(tvTransferInfo)
        col.addView(previewCard)

        // 2. BLE Tag Card
        val bleCard = makeCard("1. Kết nối thẻ E-Ink (NRF_EPD)")
        tvBleStatus = TextView(this).apply {
            text = "Chưa kết nối thẻ BLE"
            textSize = 13f
            setTextColor(Color.parseColor("#111827"))
        }
        bleCard.addView(tvBleStatus)

        val bleBtnRow = makeButtonRow()
        bleBtnRow.addView(makeButton("Quét thẻ", primary = true) { openBlePickerDialog() })
        bleBtnRow.addView(makeButton("Gửi test") {
            NavigationForegroundService.instance?.sendTestFrameNow()
        })
        bleBtnRow.addView(makeButton("Về Đồng hồ") {
            NavigationForegroundService.instance?.returnTagToClock()
        })
        bleCard.addView(bleBtnRow)
        val testSpeedRow = makeButtonRow()
        btnSpeedTest = makeButton("▶ Test chạy số 00-100m") {
            val running = NavigationForegroundService.instance?.toggleMeterSpeedTest() == true
            btnSpeedTest.text = if (running) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
        }
        testSpeedRow.addView(btnSpeedTest)
        btnMode = makeButton(NavigationForegroundService.instance?.getFastRefreshModeLabel() ?: "Chế độ: Cục bộ 0.35s") {
            btnMode.text = NavigationForegroundService.instance?.cycleFastRefreshMode() ?: "Chế độ: Cục bộ 0.35s"
        }
        testSpeedRow.addView(btnMode)
      bleCard.addView(testSpeedRow)
        col.addView(bleCard)

        // 3. Mode A: Official Google Maps Notification Bridge (Turn-only HUD!)
        val gmapsCard = makeCard("2. Chế độ Google Maps gốc (Khuyên dùng · 0đ)")
        gmapsCard.addView(TextView(this).apply {
            text = "Mở app Google Maps bình thường và bấm Bắt đầu — thẻ E-Ink sẽ tự hiện mũi tên rẽ, số mét, tên đường và giờ đến (không hiện bản đồ)."
            textSize = 12f
            setTextColor(Color.parseColor("#4B5563"))
        })

        tvGmapsNotifStatus = TextView(this).apply {
            text = "Quyền đọc thông báo: Đang kiểm tra..."
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(0, dp(6), 0, dp(4))
        }
        gmapsCard.addView(tvGmapsNotifStatus)

        swGmapsBridge = Switch(this).apply {
            text = "Tự động đẩy chỉ dẫn từ thông báo Google Maps"
            setTextColor(Color.parseColor("#111827"))
            isChecked = true
            setOnCheckedChangeListener { _, checked ->
                NavigationForegroundService.instance?.setGmapsBridgeEnabled(checked)
            }
        }
        gmapsCard.addView(swGmapsBridge)

        val gmapsRow = makeButtonRow()
        gmapsRow.addView(makeButton("Bật quyền đọc thông báo", primary = true) {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        })
        gmapsRow.addView(makeButton("Test giao diện rẽ") {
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
        })
        gmapsCard.addView(gmapsRow)
        col.addView(gmapsCard)

        // 4. Mode B: Full Interactive Phone Map + Turn-by-Turn Navigation
        val navCard = makeCard("3. Bản đồ dẫn đường & Tìm địa điểm")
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
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(380))
            lp.bottomMargin = dp(8)
            layoutParams = lp
        }
        navCard.addView(phoneMapView)

        etSearch = EditText(this).apply {
            hint = "Nhập tên nơi đến (vd: THPT Tiên Lữ, Hồ Gươm) hoặc dán link Google Maps..."
            setTextColor(Color.parseColor("#111827"))
            setHintTextColor(Color.parseColor("#6B7280"))
            background = roundedBox("#F9FAFB", "#D1D5DB", 8)
            setPadding(dp(10), dp(10), dp(10), dp(10))
            isSingleLine = true
            textSize = 14f
        }
        navCard.addView(etSearch)

        val searchRow = makeButtonRow()
        searchRow.addView(makeButton("Tìm đường", primary = true) { performSearch(autoStartIfSingle = false) })
        searchRow.addView(makeButton("▶ Chạy thử") {
            saveSettingsFromUi()
            if (NavigationForegroundService.state.value.activeRoute == null) {
                Toast.makeText(this, "Chưa có tuyến — đang chạy tuyến mẫu", Toast.LENGTH_SHORT).show()
            }
            NavigationForegroundService.instance?.startMockNavigation()
        })
        searchRow.addView(makeButton("✕ Huỷ") {
            etSearch.setText("")
            resultsContainer.removeAllViews()
            NavigationForegroundService.instance?.stopNavigation(keepRoute = false)
        })
        navCard.addView(searchRow)
        val tvMockSpeed = makeLabel("Tốc độ chạy thử: 40 km/h")
        val sbMockSpeed = android.widget.SeekBar(this).apply { max = 19; progress = 3; setOnSeekBarChangeListener(object : android.widget.SeekBar.OnSeekBarChangeListener { override fun onProgressChanged(s: android.widget.SeekBar?, p: Int, fromUser: Boolean) { val kmh = (p + 1) * 10; tvMockSpeed.text = "Tốc độ chạy thử: $kmh km/h"; NavigationForegroundService.instance?.setMockSpeedKmh(kmh) }; override fun onStartTrackingTouch(s: android.widget.SeekBar?) {}; override fun onStopTrackingTouch(s: android.widget.SeekBar?) {} }) }
        navCard.addView(tvMockSpeed)
        navCard.addView(sbMockSpeed)

        resultsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(6), 0, 0)
        }
        navCard.addView(resultsContainer)
        col.addView(navCard)

        // 5. Simple Everyday Settings + Collapsible Advanced
        val cfgCard = makeCard("Cài đặt nhanh")

        swFastPartial = Switch(this).apply {
            text = "Làm mới nhanh không chớp (Fast Partial)"
            setTextColor(Color.parseColor("#111827"))
            isChecked = true
            setPadding(0, dp(4), 0, dp(6))
            setOnCheckedChangeListener { _, _ -> saveSettingsFromUi() }
        }
        cfgCard.addView(swFastPartial)
        tvPartialInterval = makeLabel("Nhịp cập nhật nhanh: 2.0 giây")
        sbPartialInterval = android.widget.SeekBar(this).apply {
            max = 19
            progress = 3
            setOnSeekBarChangeListener(object : android.widget.SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: android.widget.SeekBar?, p: Int, fromUser: Boolean) {
                    val ms = (p + 1) * 500L
                    tvPartialInterval.text = "Nhịp cập nhật nhanh: ${String.format("%.1f", ms / 1000.0)} giây"
                    if (fromUser) NavigationForegroundService.instance?.setPartialIntervalMs(ms)
                }
                override fun onStartTrackingTouch(s: android.widget.SeekBar?) {}
                override fun onStopTrackingTouch(s: android.widget.SeekBar?) {}
            })
        }
        cfgCard.addView(tvPartialInterval)
        cfgCard.addView(sbPartialInterval)

        cfgCard.addView(makeLabel("Hướng xoay màn hình thẻ 2.13\":"))
        spRotation = Spinner(this).apply {
            adapter = ArrayAdapter(
                this@MainActivity,
                android.R.layout.simple_spinner_dropdown_item,
                listOf("270° (Đúng chiều chuẩn thẻ)", "90° (Đảo ngược 180°)", "0°", "180°")
            )
        }
        cfgCard.addView(spRotation)

        cfgCard.addView(makeLabel("Khử bóng mờ (Full Refresh) sau mỗi:"))
        spFullEveryN = Spinner(this).apply {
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
            setSelection(2)
        }
        cfgCard.addView(spFullEveryN)

        cfgCard.addView(makeLabel("Phương tiện:"))
        spTravelMode = Spinner(this).apply {
            adapter = ArrayAdapter(
                this@MainActivity,
                android.R.layout.simple_spinner_dropdown_item,
                listOf("Xe máy", "Ô tô")
            )
        }
        cfgCard.addView(spTravelMode)

        val quickBtnRow = makeButtonRow()
        quickBtnRow.addView(makeButton("Lưu & Áp dụng", primary = true) {
            saveSettingsFromUi()
            NavigationForegroundService.instance?.sendTestFrameNow()
            Toast.makeText(this, "Đã lưu & gửi lại khung hình", Toast.LENGTH_SHORT).show()
        })
        quickBtnRow.addView(makeButton("Tắt tối ưu pin") { requestBatteryExemption() })
        cfgCard.addView(quickBtnRow)

        // 5. Dedicated App Update Card (Auto-Update Switch + Manual Scan Button directly underneath)
        val appUpdateCard = makeCard("5. Cập nhật ứng dụng (v${BuildConfig.VERSION_NAME})")
        swAutoUpdate = Switch(this).apply {
            text = "Cập nhật tự động (tự nghe bản mới & tải ngay)"
            textSize = 13.5f
            setTextColor(Color.parseColor("#111827"))
            isChecked = SelfUpdater.isAutoUpdateEnabled(this@MainActivity)
            setPadding(0, dp(4), 0, dp(4))
            setOnCheckedChangeListener { _, checked ->
                SelfUpdater.setAutoUpdateEnabled(this@MainActivity, checked)
                syncAutoUpdateListener()
                Toast.makeText(
                    this@MainActivity,
                    if (checked) "Đã bật tự nghe & tự tải bản mới" else "Đã tắt cập nhật tự động",
                    Toast.LENGTH_SHORT
                ).show()
            }
        }
        appUpdateCard.addView(swAutoUpdate)

        tvAutoUpdateHint = TextView(this).apply {
            textSize = 12f
            setTextColor(Color.parseColor("#4B5563"))
            setPadding(0, dp(2), 0, dp(8))
        }
        updateAutoUpdateHintText(SelfUpdater.isAutoUpdateEnabled(this))
        appUpdateCard.addView(tvAutoUpdateHint)

        val btnManualScan = Button(this).apply {
            text = "Quét bản mới thủ công"
            isAllCaps = false
            textSize = 13.5f
            setTextColor(Color.WHITE)
            background = roundedBox("#111827", "#111827", 8)
            setPadding(dp(14), dp(10), dp(14), dp(10))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
            setOnClickListener {
                triggerAutoUpdateCheck(silentIfUpToDate = false, forceFresh = true)
            }
        }
        appUpdateCard.addView(btnManualScan)

        // Collapsible Advanced Proxy section (hidden by default for everyday users!)
        val btnToggleAdv = Button(this).apply {
            text = "▸ Cài đặt nâng cao (Tùy chọn Google Proxy riêng)"
            isAllCaps = false
            textSize = 12f
            setTextColor(Color.parseColor("#4B5563"))
            setBackgroundColor(Color.TRANSPARENT)
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
        }
        cfgCard.addView(btnToggleAdv)

        advancedContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(0, dp(4), 0, 0)
        }
        advancedContainer.addView(makeLabel("Để trống = dùng tìm kiếm & định tuyến miễn phí có sẵn."))
        advancedContainer.addView(makeLabel("URL Cloudflare Worker Proxy (tùy chọn):"))
        etProxyUrl = EditText(this).apply {
            hint = "https://eink-nav-proxy.xxx.workers.dev"
            setTextColor(Color.parseColor("#111827"))
            setHintTextColor(Color.parseColor("#6B5560"))
            isSingleLine = true
            textSize = 13f
        }
        advancedContainer.addView(etProxyUrl)

        advancedContainer.addView(makeLabel("X-App-Token (tùy chọn):"))
        etAppToken = EditText(this).apply {
            setTextColor(Color.parseColor("#111827"))
            setHintTextColor(Color.parseColor("#6B7280"))
            isSingleLine = true
            textSize = 13f
        }
        advancedContainer.addView(etAppToken)
        advancedContainer.addView(makeFullWidthButton("Xin quyền GPS nền (Always)", primary = false) { requestBackgroundLocation() })
        cfgCard.addView(advancedContainer)

        btnToggleAdv.setOnClickListener {
            val open = advancedContainer.visibility == View.GONE
            advancedContainer.visibility = if (open) View.VISIBLE else View.GONE
            btnToggleAdv.text = if (open) "▾ Ẩn cài đặt nâng cao" else "▸ Cài đặt nâng cao (Tùy chọn Google Proxy riêng)"
        }

        col.addView(cfgCard)
        col.addView(appUpdateCard)
        setContentView(root)
    }

    private fun refreshGmapsPermissionBadge() {
        val granted = GoogleMapsNotificationListener.isEnabled(this)
        tvGmapsNotifStatus.text = if (granted) {
            "✓ Đã bật quyền đọc thông báo Google Maps — sẵn sàng chạy!"
        } else {
            "⚠ Chưa bật quyền đọc thông báo (bấm nút bên dưới để bật)"
        }
        tvGmapsNotifStatus.setTextColor(
            if (granted) Color.parseColor("#15803D") else Color.parseColor("#B45309")
        )
    }

    private fun observeServiceState() {
        lifecycleScope.launch {
            NavigationForegroundService.state.collect { st ->
                NavigationForegroundService.instance?.let { svc ->
                    if (::btnSpeedTest.isInitialized) {
                        btnSpeedTest.text = if (svc.isSpeedTestRunning()) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
                    }
                    if (::btnMode.isInitialized) {
                        btnMode.text = svc.getFastRefreshModeLabel()
                    }
                }
                st.previewBitmap?.let { previewImage.setImageBitmap(it) }
                phoneMapView.updateState(st.isNavigating, st.activeRoute, st.frameState, st.gpsAccuracyMeters, st.hasGpsFix)
                val ble = st.ble
                tvBleStatus.text = if (ble.isConnected) {
                    "✓ Đã nối: ${ble.connectedName} (MTU ${ble.mtu})"
                } else {
                    "Chưa kết nối thẻ BLE — bấm Quét thẻ"
                }
                tvBleStatus.setTextColor(
                    if (ble.isConnected) Color.parseColor("#15803D") else Color.parseColor("#374151")
                )
                tvTransferInfo.text = "${ble.lastTransferInfo} · ${st.lastRefreshReason}"
                tvNavStatus.text = st.statusMessage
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
                NavigationForegroundService.instance?.let { svc ->
                    if (::btnSpeedTest.isInitialized) {
                        btnSpeedTest.text = if (svc.isSpeedTestRunning()) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
                    }
                    if (::btnMode.isInitialized) {
                        btnMode.text = svc.getFastRefreshModeLabel()
                    }
                }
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
        saveSettingsFromUi()
        val svc = NavigationForegroundService.instance ?: return
        resultsContainer.removeAllViews()
        resultsContainer.addView(makeLabel("Đang tìm \"$q\"..."))

        lifecycleScope.launch {
            val res = svc.searchPlaces(q)
            resultsContainer.removeAllViews()
            res.onSuccess { places ->
                if (places.isEmpty()) {
                    resultsContainer.addView(makeLabel("Không tìm thấy địa điểm. Thử ghi rõ tên huyện/tỉnh hoặc dán link Chia sẻ từ Google Maps."))
                } else {
                    if (autoStartIfSingle && places.size == 1) {
                        svc.startRealNavigation(places[0]) { msg ->
                            runOnUiThread { Toast.makeText(this@MainActivity, msg, Toast.LENGTH_LONG).show() }
                        }
                    }
                    resultsContainer.addView(makeFullWidthButton("✕ Huỷ tìm kiếm", primary = false) { etSearch.setText(""); resultsContainer.removeAllViews() })
                    places.forEach { place -> addPlaceRow(place) }
                }
            }.onFailure { err ->
                resultsContainer.addView(makeLabel("Không thể kết nối mạng tìm kiếm: ${err.message}"))
            }
        }
    }

    private fun addPlaceRow(place: PlaceResult) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBox("#F9FAFB", "#D1D5DB", 10)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            isClickable = true
            isFocusable = true
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
            lp.topMargin = dp(8)
            layoutParams = lp
            setOnClickListener { startNavToPlace(place) }
        }
        row.addView(TextView(this).apply {
            text = "${place.name} →"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
        })
        if (place.address.isNotBlank()) {
            row.addView(TextView(this).apply {
                text = place.address
                textSize = 12f
                setTextColor(Color.parseColor("#4B5563"))
                setPadding(0, dp(2), 0, dp(6))
            })
        }
        resultsContainer.addView(row)
    }

    private fun startNavToPlace(place: PlaceResult) {
        saveSettingsFromUi()
        resultsContainer.removeAllViews()
        Toast.makeText(this, "Đang tính đường tới ${place.name}...", Toast.LENGTH_SHORT).show()
        NavigationForegroundService.instance?.startRealNavigation(place) { msg ->
            runOnUiThread { Toast.makeText(this, msg, Toast.LENGTH_LONG).show() }
        }
    }

    private fun syncSettingsToUi() {
        val svc = NavigationForegroundService.instance ?: return
        val cfg = svc.getSettings()
        etProxyUrl.setText(cfg.proxyBaseUrl)
        etAppToken.setText(cfg.appToken)
        swFastPartial.isChecked = cfg.fastPartialRefresh
        swGmapsBridge.isChecked = NavigationForegroundService.state.value.gmapsBridgeEnabled
        spFullEveryN.setSelection(fullRefreshOptions.indexOf(cfg.fullRefreshEveryN).let { if (it >= 0) it else 2 })
        spRotation.setSelection(when (cfg.rotationDeg) { 270 -> 0; 90 -> 1; 0 -> 2; 180 -> 3; else -> 0 })
        spTravelMode.setSelection(if (cfg.travelMode == "DRIVE") 1 else 0)
        sbPartialInterval.progress = ((cfg.partialIntervalMs / 500L) - 1L).toInt().coerceIn(0, 19)
        tvPartialInterval.text = "Nhịp cập nhật nhanh: ${String.format("%.1f", cfg.partialIntervalMs / 1000.0)} giây"
        btnMode.text = svc.getFastRefreshModeLabel()
        btnSpeedTest.text = if (svc.isSpeedTestRunning()) "⏹ Dừng test 00-100m" else "▶ Test chạy số 00-100m"
    }

    private fun saveSettingsFromUi() {
        val svc = NavigationForegroundService.instance ?: return
        val fullN = fullRefreshOptions.getOrElse(spFullEveryN.selectedItemPosition) { 6 }
        val rot = when (spRotation.selectedItemPosition) { 0 -> 270; 1 -> 90; 2 -> 0; 3 -> 180; else -> 270 }
        val mode = if (spTravelMode.selectedItemPosition == 1) "DRIVE" else "TWO_WHEELER"
        svc.updateSettings(
            svc.getSettings().copy(
                proxyBaseUrl = etProxyUrl.text.toString().trim(),
                appToken = etAppToken.text.toString().trim(),
                fastPartialRefresh = swFastPartial.isChecked,
                fullRefreshEveryN = fullN,
                rotationDeg = rot,
                travelMode = mode,
                partialIntervalMs = (sbPartialInterval.progress + 1) * 500L
            )
        )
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

    private fun roundedBox(fillHex: String, strokeHex: String, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            setColor(Color.parseColor(fillHex))
            setStroke(dp(1), Color.parseColor(strokeHex))
            cornerRadius = dp(radiusDp).toFloat()
        }
    }

    private fun makeCard(title: String): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBox("#FFFFFF", "#E5E7EB", 12)
            setPadding(dp(12), dp(12), dp(12), dp(12))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(10)
            layoutParams = lp
            addView(TextView(this@MainActivity).apply {
                text = title
                textSize = 14.5f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#111827"))
                setPadding(0, 0, 0, dp(6))
            })
        }
    }

    private fun makeButtonRow(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        lp.topMargin = dp(8)
        layoutParams = lp
    }

    private fun makeButton(text: String, primary: Boolean = false, onClick: () -> Unit): Button = Button(this).apply {
        this.text = text
        isAllCaps = false
        textSize = 12.5f
        setTextColor(if (primary) Color.WHITE else Color.parseColor("#111827"))
        background = roundedBox(if (primary) "#111827" else "#E5E7EB", if (primary) "#111827" else "#D1D5DB", 8)
        setPadding(dp(8), dp(6), dp(8), dp(6))
        val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        lp.marginEnd = dp(6)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makeFullWidthButton(text: String, primary: Boolean = false, onClick: () -> Unit): Button = Button(this).apply {
        this.text = text
        isAllCaps = false
        textSize = 13f
        setTextColor(if (primary) Color.WHITE else Color.parseColor("#111827"))
        background = roundedBox(if (primary) "#1A73E8" else "#E5E7EB", if (primary) "#1A73E8" else "#D1D5DB", 8)
        setPadding(dp(12), dp(8), dp(12), dp(8))
        val lp = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        )
        lp.topMargin = dp(4)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makeLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        textSize = 12f
        setTextColor(Color.parseColor("#374151"))
        setPadding(0, dp(6), 0, dp(2))
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
