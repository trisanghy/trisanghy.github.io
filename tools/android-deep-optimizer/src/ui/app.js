/* Android Deep Optimizer — Frontend Controller */
const state = {
  devices: [],
  serial: "",
  deviceInfo: null,
  packages: [],
  vancedApps: [],
  round2Candidates: [],
  pendingUpdate: null,
  expandedBackupFolders: {},
};

const $ = (id) => document.getElementById(id);

function api() {
  return window.pywebview && window.pywebview.api ? window.pywebview.api : null;
}

function setProgress(show, pct = 0, text = "") {
  const wrap = $("progressWrap");
  if (!show) {
    wrap.classList.add("hidden");
    return;
  }
  wrap.classList.remove("hidden");
  $("progressFill").style.width = `${pct}%`;
  $("progressPct").textContent = `${pct}%`;
  $("progressText").textContent = text;
}

function renderLogs(logs) {
  const body = $("logBody");
  body.innerHTML = logs
    .map((l) => `<div class="log-line ${l.level || "info"}">${escapeHtml(l.message)}</div>`)
    .join("");
  body.scrollTop = body.scrollHeight;
}

function escapeHtml(s) {
  return String(s || "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;");
}

async function pollStatus() {
  const a = api();
  if (!a) return;
  try {
    const st = await a.get_status();
    $("appVersion").textContent = `v${st.version}`;
    $("adbStatus").textContent = st.adb_path ? `ADB: Sẵn sàng` : "ADB: Chưa cài";
    renderLogs(st.logs || []);
    if (st.progress && st.progress.busy) {
      setProgress(true, st.progress.percent, st.progress.message);
    }
  } catch (_) {
    // ignore transient poll errors
  }
}

async function refreshDevices() {
  const a = api();
  if (!a) return;
  const res = await a.list_devices();
  state.devices = res.devices || [];
  const sel = $("deviceSelect");
  const prev = state.serial;
  sel.innerHTML = "";
  if (!state.devices.length) {
    sel.innerHTML = `<option value="">Chưa phát hiện thiết bị USB...</option>`;
    $("connDot").classList.remove("online");
    state.serial = "";
    return;
  }
  for (const d of state.devices) {
    const opt = document.createElement("option");
    opt.value = d.serial;
    opt.textContent = `${d.model} (${d.serial}) — ${d.state}`;
    sel.appendChild(opt);
  }
  state.serial = state.devices.some((d) => d.serial === prev) ? prev : state.devices[0].serial;
  sel.value = state.serial;
  $("connDot").classList.add("online");
  await loadDeviceInfo(state.serial);
}

async function loadDeviceInfo(serial) {
  const a = api();
  if (!a || !serial) return;
  const info = await a.inspect_device(serial);
  state.deviceInfo = info;
  $("devSkinBadge").textContent = info.skin || "Android";
  $("specModel").textContent = `${info.manufacturer} ${info.model}`;
  $("specAndroid").textContent = `Android ${info.android_version} (${info.skin})`;
  $("specSoc").textContent = `${info.soc} / ${info.cpu_abi}`;
  $("specRam").textContent = `${info.ram_avail_gb} / ${info.ram_total_gb} GB`;
  $("specSwap").textContent = `${info.swap_used_gb} / ${info.swap_total_gb} GB (RAM Plus: ${info.ram_plus_setting})`;
  $("specStorage").textContent = `${info.storage_free_gb} / ${info.storage_total_gb} GB`;
  $("specBatHz").textContent = `${info.battery_level}% / ${info.current_hz}Hz (max ${info.max_hz}Hz)`;
  $("specFontDns").textContent = `x${info.font_scale} / ${info.private_dns_specifier || info.private_dns_mode}`;

  if (info.senior_mode_suggested && !$("optSenior").checked) {
    $("seniorBanner").classList.remove("hidden");
    $("seniorReason").textContent = `Phát hiện cỡ chữ x${info.font_scale}${info.easy_mode_on ? " + Chế độ Đơn giản" : ""}.`;
  } else {
    $("seniorBanner").classList.add("hidden");
  }
}

function renderBeforeAfter(result) {
  const card = $("beforeAfterCard");
  const diff = (result && result.diff) || result || {};
  const debloat = (result && result.debloat) || {};
  const isDry = !!(result && result.dry_run);
  const removed = debloat.removed || [];
  const restricted = debloat.restricted || [];
  const skipped = debloat.skipped_protected || [];
  const failed = debloat.failed || [];

  card.classList.remove("hidden");
  const badge = $("diffSummaryBadge");
  if (isDry) {
    badge.className = "badge badge-warn";
    badge.textContent = `DRY-RUN • Sẽ gỡ ${diff.removed_count || 0} • Khóa ${diff.restricted_count || 0}`;
  } else {
    badge.className = "badge badge-ok";
    badge.textContent = `Đã gỡ ${diff.removed_count || 0} • Khóa ${diff.restricted_count || 0}${failed.length ? ` • Lỗi ${failed.length}` : ""}`;
  }

  const cards = [
    { label: "RAM trống", val: `${diff.ram_avail_before_gb} → ${diff.ram_avail_after_gb} GB` },
    { label: "Swap / RAM Plus", val: `${diff.swap_before_gb} → ${diff.swap_after_gb} GB` },
    { label: "Giải phóng lưu trữ", val: `${diff.storage_freed_gb >= 0 ? "+" : ""}${diff.storage_freed_gb} GB` },
    { label: "Private DNS", val: diff.private_dns_after || "AdGuard" },
    { label: "Biên dịch speed-profile", val: `${diff.compiled_count} app` },
  ];
  $("diffKpiGrid").innerHTML = cards
    .map((c) => `<div class="kpi-card"><span>${c.label}</span><strong>${escapeHtml(c.val)}</strong></div>`)
    .join("");

  const metaEl = $("diffMetaLine");
  if (metaEl) {
    if (isDry) {
      metaEl.classList.remove("hidden");
      metaEl.textContent = "Đang ở chế độ Mô phỏng Dry-Run: chưa có gói nào bị gỡ thật khỏi điện thoại. Bỏ tích ô \"Mô phỏng Dry-Run\" ở góc trên phải để chạy thật.";
    } else if (result && result.backup_id) {
      metaEl.classList.remove("hidden");
      metaEl.textContent = `Đã lưu bản sao lưu khôi phục: ${result.backup_id}`;
    } else {
      metaEl.classList.add("hidden");
      metaEl.textContent = "";
    }
  }

  const wrap = $("diffDetailsWrap");
  if (wrap) {
    const sections = [];
    if (removed.length) {
      sections.push(`
        <div class="diff-section ok">
          <div class="diff-section-title">${isDry ? "Sẽ gỡ" : "Đã gỡ"} (${removed.length} gói)</div>
          <div class="diff-pkg-list">${removed.map((p) => `<span class="diff-pkg-chip">${escapeHtml(p)}</span>`).join("")}</div>
        </div>`);
    }
    if (restricted.length) {
      sections.push(`
        <div class="diff-section warn">
          <div class="diff-section-title">${isDry ? "Sẽ khóa nền" : "Đã khóa nền (ROM khóa chữ ký)"} (${restricted.length} gói)</div>
          <div class="diff-pkg-list">${restricted.map((p) => `<span class="diff-pkg-chip">${escapeHtml(p)}</span>`).join("")}</div>
        </div>`);
    }
    if (skipped.length) {
      sections.push(`
        <div class="diff-section">
          <div class="diff-section-title">Bỏ qua an toàn — lõi hệ thống / app người dùng (${skipped.length} gói)</div>
          <div class="diff-pkg-list">${skipped.map((p) => `<span class="diff-pkg-chip">${escapeHtml(p)}</span>`).join("")}</div>
        </div>`);
    }
    if (failed.length) {
      sections.push(`
        <div class="diff-section err">
          <div class="diff-section-title">Không gỡ/khóa được (${failed.length} gói)</div>
          <ul class="diff-fail-list">${failed.map((f) => `<li><code>${escapeHtml(f.package || f)}</code><span class="muted">${escapeHtml(f.error || "")}</span></li>`).join("")}</ul>
        </div>`);
    }
    if (!sections.length) {
      sections.push(`<div class="diff-section"><div class="muted">Không có gói mục tiêu nào cần gỡ hoặc khóa thêm — máy đang rất sạch.</div></div>`);
    }
    wrap.innerHTML = sections.join("");
  }
  card.scrollIntoView({ behavior: "smooth", block: "nearest" });
}

function renderPackagesTable() {
  const q = $("pkgSearch").value.trim().toLowerCase();
  const tier = $("pkgTierFilter").value;
  const rows = state.packages.filter((p) => {
    if (tier !== "all" && p.tier !== tier) return false;
    if (q && !p.package.toLowerCase().includes(q) && !p.label.toLowerCase().includes(q)) return false;
    return true;
  });
  const tb = $("pkgTableBody");
  if (!rows.length) {
    tb.innerHTML = `<tr><td colspan="3" class="muted">Không có gói phù hợp.</td></tr>`;
    return;
  }
  tb.innerHTML = rows
    .slice(0, 250)
    .map((p) => {
      const cls = p.tier === "safe" ? "badge-ok" : p.tier === "protected" ? "badge-danger" : "badge-warn";
      return `<tr><td><code>${escapeHtml(p.package)}</code></td><td><span class="badge ${cls}">${escapeHtml(p.label)}</span></td><td>${escapeHtml(p.category)}</td></tr>`;
    })
    .join("");
}

function renderVancedCards() {
  const grid = $("vancedGrid");
  if (!state.vancedApps.length) {
    grid.innerHTML = `<div class="muted">Bấm "Kiểm tra bản mới từ vanced.to" để tải danh sách.</div>`;
    return;
  }
  grid.innerHTML = state.vancedApps
    .map((app) => {
      const cacheBadge = app.cached
        ? `<span class="badge badge-ok">Cache sẵn (${escapeHtml(app.cached_version || app.version)})</span>`
        : `<span class="badge">Bản ${escapeHtml(app.version)} (${escapeHtml(app.abi)})</span>`;
      return `
        <div class="vanced-card">
          <div class="vanced-top">
            <label><input type="checkbox" class="vanced-chk" value="${app.id}" ${app.selected ? "checked" : ""}/> ${escapeHtml(app.name)}</label>
            ${cacheBadge}
          </div>
          <div class="muted">${escapeHtml(app.description)}</div>
        </div>`;
    })
    .join("");
}

function setBackupStatus(text, kind = "muted") {
  const el = $("backupStatusText");
  if (!el) return;
  el.className = `uad-status-bar ${kind}`;
  el.textContent = text;
}

async function loadBackups() {
  const a = api();
  if (!a) return;
  const res = await a.list_backups();
  const groups = res.groups || [];
  const box = $("backupList");
  if (!groups.length) {
    box.innerHTML = `<div class="muted">Chưa có bản sao lưu nào.</div>`;
    setBackupStatus("Hiện chưa có thư mục sao lưu nào.", "muted");
    return;
  }
  const totalBackups = groups.reduce((acc, g) => acc + (g.count || 0), 0);
  setBackupStatus(`Đang có ${groups.length} thư mục thiết bị (${totalBackups} bản sao lưu). Tự giữ tối đa 20 bản mới nhất/máy.`, "muted");

  groups.forEach((g, idx) => {
    if (state.expandedBackupFolders[g.device_key] === undefined) {
      state.expandedBackupFolders[g.device_key] = idx === 0 || g.serial === state.serial;
    }
  });

  box.innerHTML = groups
    .map((g) => {
      const isOpen = !!state.expandedBackupFolders[g.device_key];
      const rows = (g.backups || [])
        .map(
          (b) => `
          <div class="backup-item">
            <div>
              <strong>${escapeHtml(b.created_at)}</strong>
              <div class="muted">${(b.packages || []).length} gói đã sao lưu</div>
            </div>
            <div class="backup-actions">
              <button class="btn-accent btn-xs" data-action="restore" data-id="${escapeHtml(b.id)}">Khôi phục</button>
              <button class="btn-danger-ghost btn-xs" data-action="delete-backup" data-id="${escapeHtml(b.id)}">Xóa</button>
            </div>
          </div>`
        )
        .join("");

      return `
        <div class="backup-folder ${isOpen ? "" : "collapsed"}" data-folder="${escapeHtml(g.device_key)}">
          <div class="backup-folder-header" data-action="toggle-folder" data-key="${escapeHtml(g.device_key)}">
            <div class="backup-folder-title">
              <span class="backup-folder-chevron">${isOpen ? "▼" : "▶"}</span>
              <div>
                <strong>${escapeHtml(g.model)} (${escapeHtml(g.serial)})</strong>
                <div class="muted">${g.count} bản sao lưu • Mới nhất: ${escapeHtml(g.latest_at || "—")}</div>
              </div>
            </div>
            <div class="backup-actions">
              <button class="btn-danger-ghost btn-xs" data-action="delete-folder" data-key="${escapeHtml(g.device_key)}" data-label="${escapeHtml(g.model)} (${escapeHtml(g.serial)})">Xóa thư mục máy</button>
            </div>
          </div>
          <div class="backup-folder-body">${rows}</div>
        </div>`;
    })
    .join("");
}

window.restoreBackupNow = async function (backupId) {
  const a = api();
  if (!a || !state.serial) {
    setBackupStatus("Hãy cắm thiết bị USB trước khi khôi phục.", "err");
    return;
  }
  setProgress(true, 40, "Đang khôi phục các gói đã sao lưu...");
  setBackupStatus("Đang khôi phục các gói từ bản sao lưu...", "muted");
  const res = await a.restore_backup(state.serial, backupId);
  if (res && res.ok) {
    setBackupStatus(`Đã khôi phục ${res.restored_count || 0} gói (lỗi ${res.failed_count || 0}).`, "ok");
    setProgress(true, 100, `Đã khôi phục ${res.restored_count || 0} gói.`);
  } else {
    setBackupStatus(`Lỗi khôi phục: ${(res && res.error) || "không rõ"}.`, "err");
    setProgress(true, 100, "Khôi phục thất bại.");
  }
  setTimeout(() => setProgress(false), 2500);
};


async function checkForAppUpdate(silent = false) {
  const a = api();
  if (!a || !a.check_update) return;
  if (!silent) $("updateStatus").textContent = "Đang quét GitHub Releases...";
  const res = await a.check_update();
  if (res && res.has_update) {
    state.pendingUpdate = res;
    $("updateStatus").textContent = `Có bản mới v${res.latest_version}!`;
    $("updateBannerTitle").textContent = `Có bản mới v${res.latest_version} (${res.asset_name})`;
    $("updateBannerMeta").textContent = `Dung lượng ${res.size_mb} MB — Bấm để tự tải, cài đè và khởi động lại.`;
    $("updateBanner").classList.remove("hidden");
  } else if (res && res.ok) {
    state.pendingUpdate = null;
    $("updateBanner").classList.add("hidden");
    $("updateStatus").textContent = `Đã mới nhất (v${res.current_version})`;
  } else if (!silent) {
    $("updateStatus").textContent = "Không kết nối được máy chủ cập nhật.";
  }
}

function bindEvents() {
  document.querySelectorAll(".nav-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll(".nav-btn").forEach((b) => b.classList.remove("active"));
      document.querySelectorAll(".tab-panel").forEach((p) => p.classList.remove("active"));
      btn.classList.add("active");
      $(`tab-${btn.dataset.tab}`).classList.add("active");
      if (btn.dataset.tab === "backup") loadBackups();
      if (btn.dataset.tab === "vanced" && !state.vancedApps.length) $("btnCheckVanced").click();
    });
  });

  $("logToggle").addEventListener("click", () => {
    const d = $("logDrawer");
    d.classList.toggle("open");
    $("logChevron").textContent = d.classList.contains("open") ? "▼" : "▲";
  });

  $("btnClearLog").addEventListener("click", async (e) => {
    e.stopPropagation();
    const a = api();
    if (a) await a.clear_logs();
    $("logBody").innerHTML = "";
  });

  $("btnEnsureAdb").addEventListener("click", async () => {
    const a = api();
    if (!a) return;
    setProgress(true, 30, "Đang kiểm tra / tải Google Platform-Tools (ADB)...");
    const res = await a.ensure_adb();
    setProgress(true, 100, res.ok ? "ADB đã sẵn sàng." : `Lỗi: ${res.error}`);
    setTimeout(() => setProgress(false), 2200);
    await refreshDevices();
  });

  $("btnRefreshDevices").addEventListener("click", refreshDevices);
  $("deviceSelect").addEventListener("change", (e) => {
    state.serial = e.target.value;
    loadDeviceInfo(state.serial);
  });

  $("btnAcceptSenior").addEventListener("click", () => {
    $("optSenior").checked = true;
    $("seniorBanner").classList.add("hidden");
  });

  $("btnTestAlarm").addEventListener("click", async () => {
    const a = api();
    if (a) await a.test_alarm();
  });

  $("btnDeepOptimize").addEventListener("click", async () => {
    const a = api();
    if (!a || !state.serial) return;
    const opts = {
      dry_run: $("chkDryRun").checked,
      senior_mode: $("optSenior").checked,
      remove_oem_bloat: $("optOem").checked,
      remove_google_bloat: $("optGoogle").checked,
      remove_games: $("optGames").checked,
      remove_browsers: $("optBrowsers").checked,
      remove_sim_apps: $("optSim").checked,
      enable_adblock: $("optAdblock").checked,
      enable_smoothness: $("optSmooth").checked,
      compile_apps: $("optCompile").checked,
      auto_reboot: $("optReboot").checked,
      play_alarm: $("optAlarm").checked,
    };
    $("btnDeepOptimize").disabled = true;
    setProgress(true, 5, "Đang khởi chạy Tối ưu sâu...");
    try {
      const res = await a.run_deep_optimize(state.serial, opts);
      if (res && res.diff) renderBeforeAfter(res);
      await loadDeviceInfo(state.serial);
    } finally {
      $("btnDeepOptimize").disabled = false;
      setTimeout(() => setProgress(false), 2500);
    }
  });

  $("btnSyncUad").addEventListener("click", async () => {
    const a = api();
    if (!a) return;
    const btn = $("btnSyncUad");
    const statusEl = $("uadStatusText");
    btn.disabled = true;
    btn.textContent = "Đang đồng bộ...";
    if (statusEl) {
      statusEl.className = "uad-status-bar muted";
      statusEl.textContent = "Đang tải cơ sở dữ liệu UAD-NG từ GitHub...";
    }
    setProgress(true, 35, "Đang đồng bộ UAD-NG online...");
    try {
      const res = await a.sync_uad(true);
      if (res && res.ok) {
        const countStr = Number(res.count || 0).toLocaleString("vi-VN");
        const srcLabel = res.source === "online" ? "trực tuyến" : "bộ nhớ đệm";
        if (statusEl) {
          statusEl.className = "uad-status-bar ok";
          statusEl.textContent = `Đã đồng bộ thành công ${countStr} gói từ UAD-NG (${srcLabel}).`;
        }
        setProgress(true, 100, `Đã đồng bộ ${countStr} gói UAD-NG.`);
        if (state.serial) {
          const scanRes = await a.scan_packages(state.serial);
          state.packages = scanRes.packages || [];
          renderPackagesTable();
        }
      } else {
        const errMsg = (res && res.error) ? res.error : "Không thể kết nối GitHub";
        if (statusEl) {
          statusEl.className = "uad-status-bar err";
          statusEl.textContent = `Đồng bộ UAD-NG thất bại: ${errMsg}`;
        }
        setProgress(true, 100, "Không tải được UAD-NG online.");
      }
    } catch (err) {
      if (statusEl) {
        statusEl.className = "uad-status-bar err";
        statusEl.textContent = `Lỗi đồng bộ UAD-NG: ${err && err.message ? err.message : err}`;
      }
    } finally {
      btn.disabled = false;
      btn.textContent = "Đồng bộ UAD-NG online";
      setTimeout(() => setProgress(false), 2200);
    }
  });

  $("btnScanPackages").addEventListener("click", async () => {
    const a = api();
    const btn = $("btnScanPackages");
    if (!a || !state.serial) return;
    btn.disabled = true;
    btn.textContent = "Đang quét...";
    setProgress(true, 30, "Đang quét & phân loại gói...");
    try {
      const res = await a.scan_packages(state.serial);
      state.packages = res.packages || [];
      renderPackagesTable();
    } finally {
      btn.disabled = false;
      btn.textContent = "Quét gói trên máy";
      setTimeout(() => setProgress(false), 1200);
    }
  });

  $("pkgSearch").addEventListener("input", renderPackagesTable);
  $("pkgTierFilter").addEventListener("change", renderPackagesTable);

  $("btnCheckVanced").addEventListener("click", async () => {
    const a = api();
    if (!a) return;
    const abi = (state.deviceInfo && state.deviceInfo.cpu_abi) || "arm64-v8a";
    const ver = (state.deviceInfo && state.deviceInfo.android_version) || "";
    setProgress(true, 30, `Đang quét vanced.to cho ${abi}...`);
    const res = await a.fetch_vanced(abi, ver);
    state.vancedApps = res.apps || [];
    renderVancedCards();
    setProgress(false);
  });

  $("btnInstallVanced").addEventListener("click", async () => {
    const a = api();
    if (!a || !state.serial) return;
    const abi = (state.deviceInfo && state.deviceInfo.cpu_abi) || "arm64-v8a";
    const selected = Array.from(document.querySelectorAll(".vanced-chk:checked")).map((c) => c.value);
    if (!selected.length) return;
    setProgress(true, 20, "Đang tải & cài đặt YouTube không quảng cáo...");
    await a.install_vanced(state.serial, selected, abi, false);
    setProgress(true, 100, "Hoàn tất cài đặt.");
    setTimeout(() => setProgress(false), 2200);
  });

  $("btnScanProc").addEventListener("click", async () => {
    const a = api();
    const btn = $("btnScanProc");
    const statusEl = $("procStatusText");
    if (!a) return;
    if (!state.serial) {
      if (statusEl) {
        statusEl.className = "uad-status-bar err";
        statusEl.textContent = "Chưa kết nối thiết bị USB. Hãy cắm điện thoại và bật Gỡ lỗi USB.";
      }
      return;
    }
    btn.disabled = true;
    btn.textContent = "Đang quét...";
    if (statusEl) {
      statusEl.className = "uad-status-bar muted";
      statusEl.textContent = "Đang đo Top RAM, dịch vụ nền và gói dư thừa lượt 2...";
    }
    setProgress(true, 15, "Đang quét tiến trình & dịch vụ...");
    try {
      const res = await a.scan_processes(state.serial);
      const topRam = res.top_ram || [];
      const services = res.services || [];
      state.round2Candidates = res.round2_candidates || [];
      $("topRamList").innerHTML = topRam
        .map((r) => `<li><span>${escapeHtml(r.process)}</span><strong>${r.ram_mb} MB</strong></li>`)
        .join("") || `<li class="muted">Không có dữ liệu.</li>`;
      $("round2List").innerHTML = state.round2Candidates
        .map((p) => `<li><code>${escapeHtml(p)}</code></li>`)
        .join("") || `<li class="muted">Không có gói dư thừa lượt 2.</li>`;
      $("bgSvcList").innerHTML = services
        .map((s) => `<li><code>${escapeHtml(s)}</code></li>`)
        .join("") || `<li class="muted">Không có dịch vụ nổi bật.</li>`;
      if (statusEl) {
        statusEl.className = "uad-status-bar ok";
        statusEl.textContent = `Hoàn tất: ${topRam.length} tiến trình RAM, ${services.length} dịch vụ nền, ${state.round2Candidates.length} gói dư thừa lượt 2.`;
      }
      setProgress(true, 100, "Đã quét xong tiến trình & dịch vụ.");
    } catch (err) {
      if (statusEl) {
        statusEl.className = "uad-status-bar err";
        statusEl.textContent = `Lỗi quét tiến trình: ${err && err.message ? err.message : err}`;
      }
      setProgress(true, 100, "Lỗi khi quét tiến trình.");
    } finally {
      btn.disabled = false;
      btn.textContent = "Quét tiến trình & dịch vụ";
      setTimeout(() => setProgress(false), 2000);
    }
  });

  $("btnCleanRound2").addEventListener("click", async () => {
    const a = api();
    const btn = $("btnCleanRound2");
    const statusEl = $("procStatusText");
    if (!a) return;
    if (!state.serial) {
      if (statusEl) {
        statusEl.className = "uad-status-bar err";
        statusEl.textContent = "Chưa kết nối thiết bị USB.";
      }
      return;
    }
    btn.disabled = true;
    btn.textContent = "Đang dọn...";
    if (statusEl) {
      statusEl.className = "uad-status-bar muted";
      statusEl.textContent = "Đang sao lưu & dọn gói dư thừa lượt 2...";
    }
    setProgress(true, 35, "Đang quét & dọn lượt 2...");
    try {
      const res = await a.clean_round2(state.serial, state.round2Candidates);
      const removedCnt = res && res.removed ? res.removed.length : 0;
      const lockedCnt = res && res.restricted ? res.restricted.length : 0;
      if (statusEl) {
        statusEl.className = "uad-status-bar ok";
        statusEl.textContent = `Đã dọn lượt 2: gỡ ${removedCnt} gói, khóa nền ${lockedCnt} gói.`;
      }
      setProgress(true, 100, "Đã dọn lượt 2 hoàn tất.");
      if (res && (removedCnt > 0 || lockedCnt > 0)) {
        $("btnScanProc").click();
      }
    } catch (err) {
      if (statusEl) {
        statusEl.className = "uad-status-bar err";
        statusEl.textContent = `Lỗi dọn lượt 2: ${err && err.message ? err.message : err}`;
      }
    } finally {
      btn.disabled = false;
      btn.textContent = "Quét & dọn lượt 2";
      setTimeout(() => setProgress(false), 2000);
    }
  });

  $("btnReloadBackups").addEventListener("click", loadBackups);

  $("btnClearAllBackups").addEventListener("click", async () => {
    const a = api();
    if (!a) return;
    if (!confirm("Xóa toàn bộ thư mục và tất cả bản sao lưu của mọi thiết bị?")) return;
    const res = await a.clear_all_backups();
    if (res && res.ok) {
      state.expandedBackupFolders = {};
      await loadBackups();
      setBackupStatus(`Đã xóa toàn bộ ${res.deleted_count || 0} bản sao lưu.`, "ok");
    } else {
      setBackupStatus("Không thể xóa toàn bộ bản sao lưu.", "err");
    }
  });

  $("backupList").addEventListener("click", async (e) => {
    const btn = e.target.closest("[data-action]");
    if (!btn) return;
    const action = btn.dataset.action;
    const a = api();
    if (action === "toggle-folder") {
      const key = btn.dataset.key;
      state.expandedBackupFolders[key] = !state.expandedBackupFolders[key];
      const folderEl = btn.closest(".backup-folder");
      if (folderEl) {
        folderEl.classList.toggle("collapsed", !state.expandedBackupFolders[key]);
        const chev = folderEl.querySelector(".backup-folder-chevron");
        if (chev) chev.textContent = state.expandedBackupFolders[key] ? "▼" : "▶";
      }
      return;
    }
    e.stopPropagation();
    if (action === "restore") {
      await window.restoreBackupNow(btn.dataset.id);
    } else if (action === "delete-backup") {
      if (!a) return;
      if (!confirm("Xóa bản sao lưu này?")) return;
      const res = await a.delete_backup(btn.dataset.id);
      if (res && res.ok) {
        await loadBackups();
        setBackupStatus("Đã xóa 1 bản sao lưu.", "ok");
      } else {
        setBackupStatus((res && res.error) || "Không thể xóa bản sao lưu.", "err");
      }
    } else if (action === "delete-folder") {
      if (!a) return;
      const label = btn.dataset.label || btn.dataset.key;
      if (!confirm(`Xóa toàn bộ thư mục sao lưu của ${label}?`)) return;
      const res = await a.delete_device_backups(btn.dataset.key);
      if (res && res.ok) {
        delete state.expandedBackupFolders[btn.dataset.key];
        await loadBackups();
        setBackupStatus(`Đã xóa thư mục ${label} (${res.deleted_count || 0} bản).`, "ok");
      } else {
        setBackupStatus((res && res.error) || "Không thể xóa thư mục thiết bị.", "err");
      }
    }
  });

  $("chkAutoUpdate").addEventListener("change", async (e) => {
    const a = api();
    if (a && a.set_auto_update) await a.set_auto_update(e.target.checked);
  });

  $("btnCheckUpdate").addEventListener("click", () => checkForAppUpdate(false));

  $("btnInstallUpdate").addEventListener("click", async () => {
    const a = api();
    if (!a || !state.pendingUpdate) return;
    $("btnInstallUpdate").disabled = true;
    setProgress(true, 35, `Đang tải & cài đặt v${state.pendingUpdate.latest_version}...`);
    try {
      await a.install_update(state.pendingUpdate.download_url, state.pendingUpdate.asset_name);
    } finally {
      $("btnInstallUpdate").disabled = false;
    }
  });
}

let _appInitialized = false;
async function initApp() {
  if (_appInitialized) return;
  _appInitialized = true;
  bindEvents();
  await pollStatus();
  const a = api();
  if (a && a.get_uad_status) {
    try {
      const uad = await a.get_uad_status();
      const statusEl = $("uadStatusText");
      if (statusEl && uad && uad.synced && uad.count > 0) {
        statusEl.className = "uad-status-bar ok";
        statusEl.textContent = `Đã có sẵn ${Number(uad.count).toLocaleString("vi-VN")} gói UAD-NG trong bộ nhớ đệm. Bấm "Đồng bộ UAD-NG online" để làm mới.`;
      }
    } catch (_) {}
  }
  if (a && a.get_settings) {
    const cfg = await a.get_settings();
    const autoOn = cfg.auto_check_updates !== false;
    $("chkAutoUpdate").checked = autoOn;
    if (autoOn) checkForAppUpdate(true);
  }
  await refreshDevices();
  setInterval(pollStatus, 1800);
  setInterval(refreshDevices, 5000);
}

if (window.pywebview && window.pywebview.api) {
  initApp();
} else {
  window.addEventListener("pywebviewready", initApp);
}
