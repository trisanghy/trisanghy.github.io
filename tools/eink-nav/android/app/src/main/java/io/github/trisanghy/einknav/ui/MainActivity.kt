package io.github.trisanghy.einknav.ui

import android.Manifest
import android.annotation.SuppressLint
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.Gravity
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import io.github.trisanghy.einknav.model.PlaceResult
import io.github.trisanghy.einknav.service.NavigationForegroundService
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : AppCompatActivity() {

    private lateinit var previewImage: ImageView
    private lateinit var tvBleStatus: TextView
    private lateinit var tvTransferInfo: TextView
    private lateinit var tvNavStatus: TextView
    private lateinit var etSearch: EditText
    private lateinit var resultsContainer: LinearLayout
    private lateinit var etProxyUrl: EditText
    private lateinit var etAppToken: EditText
    private lateinit var swFastPartial: Switch
    private lateinit var spFullEveryN: Spinner
    private lateinit var spRotation: Spinner
    private lateinit var spTravelMode: Spinner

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
    }

    private fun startAndBindService() {
        val intent = Intent(this, NavigationForegroundService::class.java)
        ContextCompat.startForegroundService(this, intent)
        lifecycleScope.launch {
            delay(250)
            syncSettingsToUi()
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
        val root = ScrollView(this).apply { setBackgroundColor(Color.parseColor("#F3F4F6")) }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(14), dp(14), dp(28))
        }
        root.addView(col)

        // Header
        col.addView(TextView(this).apply {
            text = "E-Ink Google Maps Nav (250×128 1-bit)"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
        })

        // 1. Live 250x128 1-bit Preview Card
        val previewCard = makeCard("Xem trước trực tiếp 250×128 (1-bit CPU)")
        val bezel = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#E5E7EB"))
            setPadding(dp(10), dp(10), dp(10), dp(10))
        }
        previewImage = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.WHITE)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                dp(165)
            )
        }
        bezel.addView(previewImage)
        previewCard.addView(bezel)

        tvTransferInfo = TextView(this).apply {
            text = "Chưa gửi khung hình"
            textSize = 12f
            setTextColor(Color.parseColor("#4B5563"))
            setPadding(0, dp(6), 0, 0)
        }
        previewCard.addView(tvTransferInfo)

        tvNavStatus = TextView(this).apply {
            text = "Trạng thái: Sẵn sàng"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
            setPadding(0, dp(4), 0, 0)
        }
        previewCard.addView(tvNavStatus)
        col.addView(previewCard)

        // 2. BLE Tag Card
        val bleCard = makeCard("Kết nối thẻ E-Ink (NRF_EPD)")
        tvBleStatus = TextView(this).apply {
            text = "Chưa kết nối thẻ BLE"
            textSize = 13f
            setTextColor(Color.parseColor("#374151"))
        }
        bleCard.addView(tvBleStatus)

        val bleBtnRow = makeButtonRow()
        bleBtnRow.addView(makeButton("Quét thẻ BLE") { openBlePickerDialog() })
        bleBtnRow.addView(makeButton("Gửi test 1 chạm") {
            NavigationForegroundService.instance?.sendTestFrameNow()
        })
        bleBtnRow.addView(makeButton("Về Đồng hồ") {
            NavigationForegroundService.instance?.returnTagToClock()
        })
        bleCard.addView(bleBtnRow)
        col.addView(bleCard)

        // 3. Navigation & Mock GPS Card
        val navCard = makeCard("Dẫn đường Google Maps & Giả lập tại bàn")
        etSearch = EditText(this).apply {
            hint = "Tìm điểm đến (vd: Hồ Gươm, AEON Long Biên)..."
            isSingleLine = true
        }
        navCard.addView(etSearch)

        val searchRow = makeButtonRow()
        searchRow.addView(makeButton("Tìm địa điểm") { performSearch() })
        searchRow.addView(makeButton("▶ Giả lập GPS tại bàn") {
            saveSettingsFromUi()
            NavigationForegroundService.instance?.startMockNavigation()
        })
        searchRow.addView(makeButton("■ Dừng") {
            NavigationForegroundService.instance?.stopNavigation()
        })
        navCard.addView(searchRow)

        resultsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(6), 0, 0)
        }
        navCard.addView(resultsContainer)
        col.addView(navCard)

        // 4. Quick Settings Card
        val cfgCard = makeCard("Cài đặt nhanh & Chạy nền tắt màn hình")

        cfgCard.addView(makeLabel("URL Cloudflare Worker Proxy:"))
        etProxyUrl = EditText(this).apply { isSingleLine = true; textSize = 13f }
        cfgCard.addView(etProxyUrl)

        cfgCard.addView(makeLabel("X-App-Token:"))
        etAppToken = EditText(this).apply { isSingleLine = true; textSize = 13f }
        cfgCard.addView(etAppToken)

        swFastPartial = Switch(this).apply {
            text = "Ưu tiên B&W Fast / Partial Refresh (tắt = Full Refresh)"
            isChecked = true
            setPadding(0, dp(6), 0, dp(6))
        }
        cfgCard.addView(swFastPartial)

        cfgCard.addView(makeLabel("Chu kỳ chèn Full Refresh khử bóng mờ:"))
        spFullEveryN = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, listOf("5 lần", "6 lần (mặc định)", "7 lần", "8 lần"))
            setSelection(1)
        }
        cfgCard.addView(spFullEveryN)

        cfgCard.addView(makeLabel("Góc xoay RAM màn 2.13\":"))
        spRotation = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, listOf("90° (mặc định ESL)", "270°", "0°", "180°"))
        }
        cfgCard.addView(spRotation)

        cfgCard.addView(makeLabel("Phương tiện Google Routes:"))
        spTravelMode = Spinner(this).apply {
            adapter = ArrayAdapter(this@MainActivity, android.R.layout.simple_spinner_dropdown_item, listOf("Xe máy (TWO_WHEELER)", "Ô tô (DRIVE)"))
        }
        cfgCard.addView(spTravelMode)

        val cfgBtnRow = makeButtonRow()
        cfgBtnRow.addView(makeButton("Lưu cài đặt") {
            saveSettingsFromUi()
            Toast.makeText(this, "Đã lưu cài đặt", Toast.LENGTH_SHORT).show()
        })
        cfgBtnRow.addView(makeButton("Tắt tối ưu pin nền") { requestBatteryExemption() })
        cfgBtnRow.addView(makeButton("Xin quyền vị trí nền") { requestBackgroundLocation() })
        cfgCard.addView(cfgBtnRow)
        col.addView(cfgCard)

        setContentView(root)
    }

    private fun observeServiceState() {
        lifecycleScope.launch {
            NavigationForegroundService.state.collect { st ->
                st.previewBitmap?.let { previewImage.setImageBitmap(it) }
                val ble = st.ble
                tvBleStatus.text = if (ble.isConnected) {
                    "Đã kết nối: ${ble.connectedName} (MTU ${ble.mtu}, RLE=${if (ble.rleSupport) "v1.6" else "raw"})"
                } else {
                    "Chưa kết nối thẻ BLE"
                }
                tvTransferInfo.text = "${ble.lastTransferInfo} · ${st.lastRefreshReason}"
                tvNavStatus.text = "${st.statusMessage} (${st.frameState.shortLabel} · ${st.frameState.distanceToTurnMeters}m)"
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

    private fun performSearch() {
        val q = etSearch.text.toString().trim()
        if (q.length < 2) {
            Toast.makeText(this, "Nhập ít nhất 2 ký tự để tìm", Toast.LENGTH_SHORT).show()
            return
        }
        saveSettingsFromUi()
        val svc = NavigationForegroundService.instance ?: return
        resultsContainer.removeAllViews()
        resultsContainer.addView(makeLabel("Đang tìm trên Google Maps Proxy..."))

        lifecycleScope.launch {
            val res = svc.searchPlaces(q)
            resultsContainer.removeAllViews()
            res.onSuccess { places ->
                if (places.isEmpty()) {
                    resultsContainer.addView(makeLabel("Không tìm thấy địa điểm phù hợp."))
                } else {
                    places.forEach { place -> addPlaceRow(place) }
                }
            }.onFailure { err ->
                resultsContainer.addView(makeLabel("Lỗi: ${err.message}"))
            }
        }
    }

    private fun addPlaceRow(place: PlaceResult) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#F9FAFB"))
            setPadding(dp(10), dp(8), dp(10), dp(8))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(6)
            layoutParams = lp
        }
        row.addView(TextView(this).apply {
            text = place.name
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#111827"))
        })
        if (place.address.isNotBlank()) {
            row.addView(TextView(this).apply {
                text = place.address
                textSize = 12f
                setTextColor(Color.parseColor("#6B7280"))
            })
        }
        row.addView(makeButton("Bắt đầu đi (GPS thật)") {
            saveSettingsFromUi()
            NavigationForegroundService.instance?.startRealNavigation(place) { msg ->
                runOnUiThread { Toast.makeText(this, msg, Toast.LENGTH_LONG).show() }
            }
        })
        resultsContainer.addView(row)
    }

    private fun syncSettingsToUi() {
        val cfg = NavigationForegroundService.instance?.getSettings() ?: return
        etProxyUrl.setText(cfg.proxyBaseUrl)
        etAppToken.setText(cfg.appToken)
        swFastPartial.isChecked = cfg.fastPartialRefresh
        spFullEveryN.setSelection((cfg.fullRefreshEveryN - 5).coerceIn(0, 3))
        spRotation.setSelection(when (cfg.rotationDeg) { 270 -> 1; 0 -> 2; 180 -> 3; else -> 0 })
        spTravelMode.setSelection(if (cfg.travelMode == "DRIVE") 1 else 0)
    }

    private fun saveSettingsFromUi() {
        val svc = NavigationForegroundService.instance ?: return
        val fullN = 5 + spFullEveryN.selectedItemPosition
        val rot = when (spRotation.selectedItemPosition) { 1 -> 270; 2 -> 0; 3 -> 180; else -> 90 }
        val mode = if (spTravelMode.selectedItemPosition == 1) "DRIVE" else "TWO_WHEELER"
        svc.updateSettings(
            svc.getSettings().copy(
                proxyBaseUrl = etProxyUrl.text.toString().trim(),
                appToken = etAppToken.text.toString().trim(),
                fastPartialRefresh = swFastPartial.isChecked,
                fullRefreshEveryN = fullN,
                rotationDeg = rot,
                travelMode = mode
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

    private fun makeCard(title: String): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
            setPadding(dp(12), dp(12), dp(12), dp(12))
            val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.topMargin = dp(12)
            layoutParams = lp
            addView(TextView(this@MainActivity).apply {
                text = title
                textSize = 14f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#111827"))
                setPadding(0, 0, 0, dp(8))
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

    private fun makeButton(text: String, onClick: () -> Unit): Button = Button(this).apply {
        this.text = text
        isAllCaps = false
        textSize = 12f
        val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        lp.marginEnd = dp(4)
        layoutParams = lp
        setOnClickListener { onClick() }
    }

    private fun makeLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        textSize = 12f
        setTextColor(Color.parseColor("#4B5563"))
        setPadding(0, dp(6), 0, dp(2))
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
