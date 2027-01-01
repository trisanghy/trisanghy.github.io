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
      const removedCnt = (res && res.removed ? res.removed.length : 0);
      const lockedCnt = (res && res.restricted ? res.restricted.length : 0);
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