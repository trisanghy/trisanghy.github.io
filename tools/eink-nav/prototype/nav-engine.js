/**
 * E-Ink Google Maps Navigation Engine, Smart Refresh Throttle FSM,
 * Vietnamese Street Abbreviator, and Crisp Vector HUD Renderer.
 */

import { quantizeRgbaInPlace } from './epd-codec.js';

export const SCREEN_PROFILES = {
  '213': { id: '213', label: '2.13" ESL (250×128)', width: 250, height: 128, defaultRotation: 270 },
  '290': { id: '290', label: '2.9" ESL (296×128)', width: 296, height: 128, defaultRotation: 270 },
  '420': { id: '420', label: '4.2" E-Ink (400×300)', width: 400, height: 300, defaultRotation: 0 },
};

export const COLOR_MODES = {
  bw: {
    id: 'bw',
    label: 'Không màu (BW 1-bit)',
    fullRefreshMs: 1800,
    partialRefreshMs: 480,
    supportsPartial: true,
    strategy: 'FAST_PARTIAL',
  },
  bwr: {
    id: 'bwr',
    label: '3 màu (BWR Đen-Trắng-Đỏ)',
    fullRefreshMs: 14000,
    partialRefreshMs: 750,
    supportsPartial: true, // Hybrid SSD16xx Mode 2 BW partial
    strategy: 'HYBRID_COLOR',
  },
  bwry: {
    id: 'bwry',
    label: '4 màu (BWRY Đen-Trắng-Đỏ-Vàng)',
    fullRefreshMs: 18000,
    partialRefreshMs: null,
    supportsPartial: false,
    strategy: 'EVENT_PREDICTIVE',
  },
  e6: {
    id: 'e6',
    label: '6 màu (Spectra 6 E6)',
    fullRefreshMs: 24000,
    partialRefreshMs: null,
    supportsPartial: false,
    strategy: 'EVENT_PREDICTIVE',
  },
};

export const DEMO_ROUTE_VN = [
  {
    stepIndex: 0,
    maneuver: 'STRAIGHT',
    totalStepMeters: 620,
    street: 'Đường Đinh Tiên Hoàng',
    nextHint: 'Rẽ phải Tràng Tiền',
    traffic: 'light',
    polyline: [[0, 1], [0, 0.5], [0, 0], [0.45, 0]],
  },
  {
    stepIndex: 1,
    maneuver: 'TURN_RIGHT',
    totalStepMeters: 340,
    street: 'Phố Tràng Tiền',
    nextHint: 'Vòng xuyến Nhà Hát Lớn',
    traffic: 'medium',
    polyline: [[0, 1], [0, 0.4], [0.6, 0.4], [0.8, 0.1]],
  },
  {
    stepIndex: 2,
    maneuver: 'ROUNDABOUT',
    roundaboutExit: 2,
    totalStepMeters: 480,
    street: 'Vòng xoay Cách Mạng Tháng 8',
    nextHint: 'Rẽ trái Trần Quang Khải',
    traffic: 'heavy',
    polyline: [[0, 1], [0, 0.65], [0.22, 0.5], [0.22, 0.28], [0, 0.18], [-0.25, 0.18]],
  },
  {
    stepIndex: 3,
    maneuver: 'SHARP_LEFT',
    totalStepMeters: 260,
    street: 'Đường Trần Quang Khải',
    nextHint: 'Quay đầu tại cầu Chương Dương',
    traffic: 'heavy',
    polyline: [[0, 1], [0, 0.35], [-0.55, 0.72]],
  },
  {
    stepIndex: 4,
    maneuver: 'UTURN_LEFT',
    totalStepMeters: 210,
    street: 'Lối lên Cầu Chương Dương',
    nextHint: 'Đích đến bên phải',
    traffic: 'medium',
    polyline: [[0.2, 1], [0.2, 0.25], [-0.2, 0.25], [-0.2, 0.85]],
  },
  {
    stepIndex: 5,
    maneuver: 'ARRIVE',
    totalStepMeters: 80,
    street: 'Số 27 Cổ Linh · Long Biên',
    nextHint: 'Đích ở bên phải',
    traffic: 'light',
    polyline: [[0, 1], [0, 0.35], [0.2, 0.2]],
  },
];

export function abbreviateVietnameseStreet(name, maxChars = 22) {
  if (!name) return '';
  let out = name.trim();
  if (out.length <= maxChars) return out;
  const rules = [
    [/^Đường\s+/i, ''],
    [/^Phố\s+/i, ''],
    [/^Đại lộ\s+/i, 'ĐL '],
    [/^Quốc lộ\s+/i, 'QL '],
    [/^Tỉnh lộ\s+/i, 'TL '],
    [/^Vòng xoay\s+/i, 'VX '],
    [/^Ngã tư\s+/i, 'N4 '],
    [/^Lối lên\s+/i, 'Lên '],
    [/Cách Mạng Tháng 8/i, 'CMT8'],
    [/Nguyễn Thị Minh Khai/i, 'N.T. Minh Khai'],
  ];
  for (const [pattern, replacement] of rules) {
    if (out.length <= maxChars) break;
    out = out.replace(pattern, replacement);
  }
  if (out.length > maxChars) {
    return `${out.slice(0, maxChars - 1)}…`;
  }
  return out;
}

export function formatDistanceVi(meters) {
  if (meters <= 15) return 'NGAY';
  if (meters < 100) return `${Math.round(meters / 5) * 5} m`;
  if (meters < 1000) return `${Math.round(meters / 10) * 10} m`;
  return `${(Math.round(meters / 100) / 10).toFixed(1)} km`;
}

/**
 * Adaptive Smart Refresh Throttle FSM
 * Decides WHETHER and HOW (partial vs full) to refresh the e-ink tag.
 */
export class SmartRefreshScheduler {
  constructor(colorMode = 'bw', options = {}) {
    this.colorMode = colorMode;
    this.turboBwOnColor = Boolean(options.turboBwOnColor);
    this.partialCount = 0;
    this.maxPartialsBeforeClean = options.maxPartialsBeforeClean ?? 12;
    this.lastStepIndex = -1;
    this.lastBucket = null;
    this.lastRefreshTs = -Infinity;
    this.lastInvertState = false;
  }

  reset(colorMode = this.colorMode, options = {}) {
    this.colorMode = colorMode;
    if (options.turboBwOnColor !== undefined) {
      this.turboBwOnColor = Boolean(options.turboBwOnColor);
    }
    this.partialCount = 0;
    this.lastStepIndex = -1;
    this.lastBucket = null;
    this.lastRefreshTs = -Infinity;
    this.lastInvertState = false;
  }

  _distanceBucket(meters, strategy) {
    if (strategy === 'EVENT_PREDICTIVE') {
      if (meters > 500) return 'far';
      if (meters > 220) return 'approach';
      return 'locked';
    }
    if (meters > 500) return `far_${Math.floor(meters / 100)}`;
    if (meters > 150) return `mid_${Math.floor(meters / 50)}`;
    if (meters > 60) return `near_${Math.floor(meters / 20)}`;
    if (meters > 20) return `imm_${Math.floor(meters / 10)}`;
    return 'now';
  }

  /**
   * Evaluate whether a new NavState warrants an E-Ink update.
   * Returns { shouldRefresh, mode: 'full' | 'partial' | 'none', reason, renderAsBw }
   */
  evaluate(navState, nowMs) {
    const profile = COLOR_MODES[this.colorMode] || COLOR_MODES.bw;
    const effectiveStrategy =
      this.colorMode === 'bwr' && this.turboBwOnColor ? 'FAST_PARTIAL' : profile.strategy;

    const stepChanged = navState.stepIndex !== this.lastStepIndex;
    const isUrgent = navState.distanceMeters <= 40 || navState.offRoute;
    const bucket = this._distanceBucket(navState.distanceMeters, effectiveStrategy);
    const minCooldownMs =
      effectiveStrategy === 'EVENT_PREDICTIVE'
        ? profile.fullRefreshMs + 2000
        : effectiveStrategy === 'HYBRID_COLOR'
        ? 1400
        : 900;

    // 1. EVENT_PREDICTIVE (4-color BWRY & 6-color E6)
    if (effectiveStrategy === 'EVENT_PREDICTIVE') {
      if (stepChanged || navState.offRoute) {
        // Lock out mid-turn flashing unless it's a brand-new step or off-route alert
        return this._commit('full', stepChanged ? 'Đổi bước rẽ (Predictive Full Color)' : 'Cảnh báo lệch tuyến', false, navState, bucket, nowMs);
      }
      // Refresh lockout when < 180m so screen stays crystal clear right before turn
      if (navState.distanceMeters < 180) {
        return { shouldRefresh: false, mode: 'none', reason: 'Khóa refresh (<180m) tránh chớp màn hình màu', renderAsBw: false };
      }
      if (bucket !== this.lastBucket && nowMs - this.lastRefreshTs >= minCooldownMs) {
        return this._commit('full', 'Cập nhật mốc khoảng cách xa (Full Color)', false, navState, bucket, nowMs);
      }
      return { shouldRefresh: false, mode: 'none', reason: 'Giữ khung hình màu ổn định', renderAsBw: false };
    }

    // 2. HYBRID_COLOR (3-color BWR on SSD16xx)
    if (effectiveStrategy === 'HYBRID_COLOR') {
      const needsRedFull =
        stepChanged &&
        (navState.distanceMeters > 260 || navState.speedKmh < 5 || navState.maneuver === 'ARRIVE');
      if (navState.offRoute && nowMs - this.lastRefreshTs >= 5000) {
        return this._commit('full', 'Cảnh báo ĐỎ: Tìm lại đường', false, navState, bucket, nowMs);
      }
      if (needsRedFull) {
        return this._commit('full', 'Bước rẽ mới còn xa/đang dừng → Full 3 màu (Đỏ nổi bật)', false, navState, bucket, nowMs);
      }
      if ((stepChanged || bucket !== this.lastBucket) && nowMs - this.lastRefreshTs >= minCooldownMs) {
        if (this.partialCount >= this.maxPartialsBeforeClean && navState.distanceMeters > 250) {
          return this._commit('full', 'Khử bóng mờ định kỳ (Full Color)', false, navState, bucket, nowMs);
        }
        return this._commit('partial', 'Đang chạy xe → Partial BW nhanh (~0.75s, giữ màu đỏ)', true, navState, bucket, nowMs);
      }
      return { shouldRefresh: false, mode: 'none', reason: 'Chưa qua mốc khoảng cách kế tiếp', renderAsBw: true };
    }

    // 3. FAST_PARTIAL (BW 1-bit or BWR in Turbo BW Mode)
    const renderAsBw = this.colorMode === 'bw' || this.turboBwOnColor;
    if (this.lastStepIndex === -1) {
      return this._commit('full', 'Khởi tạo khung nền sạch (Full BW)', renderAsBw, navState, bucket, nowMs);
    }
    if (stepChanged) {
      return this._commit('full', 'Chuyển bước rẽ → Full BW xóa bóng mờ', renderAsBw, navState, bucket, nowMs);
    }
    if (isUrgent !== this.lastInvertState && nowMs - this.lastRefreshTs >= 600) {
      return this._commit('partial', 'Cảnh báo sắp rẽ (<40m) → Đảo màu tương phản', renderAsBw, navState, bucket, nowMs);
    }
    if (bucket !== this.lastBucket && nowMs - this.lastRefreshTs >= minCooldownMs) {
      if (this.partialCount >= this.maxPartialsBeforeClean) {
        return this._commit('full', 'Anti-ghosting sau 12 lần Partial', renderAsBw, navState, bucket, nowMs);
      }
      return this._commit('partial', 'Cập nhật nhanh Partial BW (~0.48s)', renderAsBw, navState, bucket, nowMs);
    }
    return { shouldRefresh: false, mode: 'none', reason: 'Tiết kiệm pin (chờ mốc tiếp theo)', renderAsBw };
  }

  _commit(mode, reason, renderAsBw, navState, bucket, nowMs) {
    this.lastStepIndex = navState.stepIndex;
    this.lastBucket = bucket;
    this.lastRefreshTs = nowMs;
    this.lastInvertState = navState.distanceMeters <= 40 || navState.offRoute;
    this.partialCount = mode === 'full' ? 0 : this.partialCount + 1;
    return { shouldRefresh: true, mode, reason, renderAsBw };
  }
}

/**
 * Resolve semantic HUD colors for the active E-Ink color mode.
 */
export function resolveSemanticTheme(colorMode, navState, { renderAsBw = false } = {}) {
  const effectiveMode = renderAsBw ? 'bw' : colorMode;
  const urgent = navState.distanceMeters <= 80 || navState.maneuver === 'UTURN_LEFT' || navState.maneuver === 'SHARP_LEFT';
  const invertBw = effectiveMode === 'bw' && (navState.distanceMeters <= 40 || navState.offRoute);

  if (effectiveMode === 'bw') {
    return {
      bg: invertBw ? '#000000' : '#FFFFFF',
      fg: invertBw ? '#FFFFFF' : '#000000',
      accent: invertBw ? '#FFFFFF' : '#000000',
      badgeBg: invertBw ? '#FFFFFF' : '#000000',
      badgeFg: invertBw ? '#000000' : '#FFFFFF',
      routeLine: invertBw ? '#FFFFFF' : '#000000',
      divider: invertBw ? '#FFFFFF' : '#000000',
    };
  }

  if (effectiveMode === 'bwr') {
    return {
      bg: '#FFFFFF',
      fg: '#000000',
      accent: urgent || navState.offRoute ? '#D61818' : '#000000',
      badgeBg: urgent || navState.traffic === 'heavy' || navState.offRoute ? '#D61818' : '#000000',
      badgeFg: '#FFFFFF',
      routeLine: '#D61818',
      divider: '#000000',
    };
  }

  if (effectiveMode === 'bwry') {
    const isWarn = navState.maneuver === 'ROUNDABOUT' || navState.traffic === 'medium' || (navState.distanceMeters > 80 && navState.distanceMeters <= 250);
    return {
      bg: '#FFFFFF',
      fg: '#000000',
      accent: navState.offRoute || urgent ? '#D61818' : isWarn ? '#F2CC0F' : '#000000',
      badgeBg: navState.offRoute || urgent ? '#D61818' : isWarn ? '#F2CC0F' : '#000000',
      badgeFg: isWarn && !urgent && !navState.offRoute ? '#000000' : '#FFFFFF',
      routeLine: '#D61818',
      divider: '#000000',
    };
  }

  // Spectra 6 (e6)
  return {
    bg: '#FFFFFF',
    fg: '#000000',
    accent: navState.offRoute || urgent
      ? '#D61818'
      : navState.maneuver === 'ARRIVE'
      ? '#229E38'
      : navState.maneuver === 'ROUNDABOUT'
      ? '#F2CC0F'
      : '#1C5CD6',
    badgeBg: navState.offRoute || navState.traffic === 'heavy'
      ? '#D61818'
      : navState.maneuver === 'ARRIVE'
      ? '#229E38'
      : navState.traffic === 'medium'
      ? '#F2CC0F'
      : '#1C5CD6',
    badgeFg: navState.traffic === 'medium' && !navState.offRoute ? '#000000' : '#FFFFFF',
    routeLine: '#1C5CD6',
    divider: '#000000',
  };
}

function drawManeuverArrow(ctx, cx, cy, size, maneuver, color, outlineColor, roundaboutExit = 2) {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = Math.max(7, Math.round(size * 0.14));
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';

  const r = size * 0.38;
  const drawHead = (x, y, angle) => {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(angle);
    const hl = size * 0.24;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(-hl, -hl * 0.72);
    ctx.lineTo(-hl, hl * 0.72);
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  };

  if (maneuver === 'STRAIGHT') {
    ctx.beginPath();
    ctx.moveTo(0, r);
    ctx.lineTo(0, -r * 0.75);
    ctx.stroke();
    drawHead(0, -r * 1.05, -Math.PI / 2);
  } else if (maneuver === 'TURN_RIGHT') {
    ctx.beginPath();
    ctx.moveTo(-r * 0.35, r);
    ctx.lineTo(-r * 0.35, -r * 0.15);
    ctx.quadraticCurveTo(-r * 0.35, -r * 0.55, r * 0.1, -r * 0.55);
    ctx.lineTo(r * 0.65, -r * 0.55);
    ctx.stroke();
    drawHead(r * 0.95, -r * 0.55, 0);
  } else if (maneuver === 'TURN_LEFT') {
    ctx.beginPath();
    ctx.moveTo(r * 0.35, r);
    ctx.lineTo(r * 0.35, -r * 0.15);
    ctx.quadraticCurveTo(r * 0.35, -r * 0.55, -r * 0.1, -r * 0.55);
    ctx.lineTo(-r * 0.65, -r * 0.55);
    ctx.stroke();
    drawHead(-r * 0.95, -r * 0.55, Math.PI);
  } else if (maneuver === 'SHARP_LEFT') {
    ctx.beginPath();
    ctx.moveTo(r * 0.45, r);
    ctx.lineTo(r * 0.45, -r * 0.55);
    ctx.lineTo(-r * 0.55, r * 0.25);
    ctx.stroke();
    drawHead(-r * 0.78, r * 0.44, (Math.PI * 3) / 4);
  } else if (maneuver === 'UTURN_LEFT') {
    ctx.beginPath();
    ctx.moveTo(r * 0.45, r);
    ctx.lineTo(r * 0.45, -r * 0.25);
    ctx.arc(0, -r * 0.25, r * 0.45, 0, Math.PI, true);
    ctx.lineTo(-r * 0.45, r * 0.45);
    ctx.stroke();
    drawHead(-r * 0.45, r * 0.78, Math.PI / 2);
  } else if (maneuver === 'ROUNDABOUT') {
    const cr = r * 0.56;
    ctx.beginPath();
    ctx.arc(0, -r * 0.05, cr, 0, Math.PI * 2);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(0, r);
    ctx.lineTo(0, cr - r * 0.05);
    ctx.stroke();
    // Exit arrow pointing top-left
    ctx.beginPath();
    ctx.moveTo(-cr * 0.7, -cr * 0.75);
    ctx.lineTo(-r * 0.82, -r * 0.88);
    ctx.stroke();
    drawHead(-r * 1.0, -r * 1.05, (-Math.PI * 3) / 4);
    // Exit number in center
    ctx.fillStyle = outlineColor;
    ctx.font = `bold ${Math.round(size * 0.28)}px monospace`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(String(roundaboutExit), 0, -r * 0.02);
  } else if (maneuver === 'ARRIVE') {
    // Bold destination pin + checkered flag base
    ctx.beginPath();
    ctx.arc(0, -r * 0.3, r * 0.52, Math.PI, 0, false);
    ctx.lineTo(0, r * 0.82);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = '#FFFFFF';
    ctx.beginPath();
    ctx.arc(0, -r * 0.3, r * 0.2, 0, Math.PI * 2);
    ctx.fill();
  }

  ctx.restore();
}

/**
 * Render Navigation Vector HUD to an HTML5 2D Canvas and quantize strictly to E-Ink palette.
 */
export function renderNavHudToCanvas(ctx, width, height, navState, options = {}) {
  const colorMode = options.colorMode || 'bw';
  const theme = resolveSemanticTheme(colorMode, navState, { renderAsBw: options.renderAsBw });

  // Clear background
  ctx.fillStyle = theme.bg;
  ctx.fillRect(0, 0, width, height);

  const isLarge = width >= 360 && height >= 240;

  if (!isLarge) {
    // Split 250x128 Layout matching target E-Ink UI:
    // Left (128x128): Heading-up vector map + thick 5px route + black vehicle triangle
    // Right (122x128): Top-right HH:MM + battery icon, large turn arrow, giant distance, short Vietnamese label
    const splitX = Math.round(width * 0.512); // 128 on 250px wide
    const rightCx = splitX + Math.round((width - splitX) / 2);

    // Left half: clipped heading-up vector map
    ctx.save();
    ctx.beginPath();
    ctx.rect(0, 0, splitX - 1, height);
    ctx.clip();

    // Thin 1px secondary street grid lines
    ctx.strokeStyle = theme.fg;
    ctx.lineWidth = 1;
    for (let gx = 16; gx < splitX; gx += 34) {
      ctx.beginPath();
      ctx.moveTo(gx, 0); ctx.lineTo(gx - 8, height);
      ctx.moveTo(gx + 8, 0); ctx.lineTo(gx, height);
      ctx.stroke();
    }
    for (let gy = 22; gy < height; gy += 36) {
      ctx.beginPath();
      ctx.moveTo(0, gy); ctx.lineTo(splitX, gy - 7);
      ctx.moveTo(0, gy + 8); ctx.lineTo(splitX, gy + 1);
      ctx.stroke();
    }

    // Thick primary route polyline (white casing + 5.5px bold route line)
    const pts = navState.polyline || [[0, 1], [0, 0.35], [0.55, 0.35]];
    const drawRoutePath = () => {
      ctx.beginPath();
      pts.forEach(([px, py], idx) => {
        const sx = splitX * 0.5 + px * (splitX * 0.44);
        const sy = 14 + py * (height - 20);
        if (idx === 0) ctx.moveTo(sx, sy);
        else ctx.lineTo(sx, sy);
      });
      ctx.stroke();
    };
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.strokeStyle = theme.bg;
    ctx.lineWidth = 9;
    drawRoutePath();
    ctx.strokeStyle = theme.routeLine;
    ctx.lineWidth = 5.5;
    drawRoutePath();

    // Vehicle heading triangle (bottom-center) with crisp halo
    const vx = Math.round(splitX * 0.5);
    const vy = height - 28;
    ctx.fillStyle = theme.bg;
    ctx.beginPath();
    ctx.moveTo(vx, vy - 13);
    ctx.lineTo(vx - 10, vy + 9);
    ctx.lineTo(vx, vy + 4);
    ctx.lineTo(vx + 10, vy + 9);
    ctx.closePath();
    ctx.fill();

    ctx.fillStyle = theme.fg;
    ctx.beginPath();
    ctx.moveTo(vx, vy - 10);
    ctx.lineTo(vx - 7.5, vy + 7);
    ctx.lineTo(vx, vy + 3);
    ctx.lineTo(vx + 7.5, vy + 7);
    ctx.closePath();
    ctx.fill();
    ctx.restore();

    // Vertical divider
    ctx.fillStyle = theme.divider;
    ctx.fillRect(splitX, 0, 2, height);

    // Top-right status bar: HH:MM + pixel battery icon
    ctx.fillStyle = theme.fg;
    ctx.font = 'bold 10px monospace';
    ctx.textAlign = 'right';
    ctx.textBaseline = 'top';
    ctx.fillText(navState.eta || '14:08', width - 22, 4);
    ctx.strokeStyle = theme.fg;
    ctx.lineWidth = 1.2;
    ctx.strokeRect(width - 19, 5, 13, 7);
    ctx.fillRect(width - 6, 7, 2, 3);
    ctx.fillRect(width - 17, 7, 9, 3);

    // Large crisp maneuver arrow
    const iconColor = theme.accent === '#F2CC0F' ? '#000000' : theme.accent;
    drawManeuverArrow(ctx, rightCx, 41, 48, navState.maneuver, iconColor, theme.fg, navState.roundaboutExit);

    // Giant bold distance ("150m")
    const distText = navState.offRoute ? 'LỆCH' : formatDistanceVi(navState.distanceMeters).replace(' ', '');
    ctx.fillStyle = theme.accent === '#F2CC0F' ? theme.fg : theme.accent;
    ctx.font = `900 ${distText.length >= 6 ? 22 : 26}px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'top';
    ctx.fillText(distText, rightCx, 71);

    // Short Vietnamese instruction label
    const shortMap = {
      STRAIGHT: 'Đi thẳng',
      TURN_RIGHT: 'Rẽ phải',
      TURN_LEFT: 'Rẽ trái',
      SHARP_LEFT: 'Rẽ gấp trái',
      UTURN_LEFT: 'Quay đầu',
      ROUNDABOUT: `Vòng xuyến ${navState.roundaboutExit || 2}`,
      ARRIVE: 'Đến đích',
    };
    const label = navState.offRoute ? 'Tìm lại đường' : (shortMap[navState.maneuver] || abbreviateVietnameseStreet(navState.street, 15));
    ctx.fillStyle = theme.fg;
    ctx.font = 'bold 13px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
    ctx.fillText(label, rightCx, 102, width - splitX - 8);
  } else {
    // Large 4.2" (400×300) Layout: Top Turn-by-Turn HUD + Bottom Mini-Polyline Radar
    const topH = 136;
    const leftW = 132;

    // Header banner strip
    ctx.fillStyle = theme.badgeBg;
    ctx.fillRect(0, 0, width, 28);
    ctx.fillStyle = theme.badgeFg;
    ctx.font = 'bold 14px monospace';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    const headerStatus = navState.offRoute
      ? '⚠ ĐANG TÌM LẠI ĐƯỜNG (GOOGLE ROUTES)'
      : `E-INK NAV · ETA ${navState.eta} · CÒN ${navState.remainingKm.toFixed(1)} km`;
    ctx.fillText(headerStatus, 10, 14);

    // Left top maneuver icon
    if (theme.accent === '#F2CC0F') {
      ctx.fillStyle = '#F2CC0F';
      ctx.fillRect(8, 34, leftW - 14, topH - 12);
    }
    drawManeuverArrow(
      ctx,
      Math.round(leftW / 2),
      34 + Math.round((topH - 12) / 2),
      104,
      navState.maneuver,
      theme.accent === '#F2CC0F' ? '#000000' : theme.accent,
      theme.fg,
      navState.roundaboutExit
    );

    // Right top distance & street
    ctx.fillStyle = theme.accent === '#F2CC0F' ? theme.fg : theme.accent;
    ctx.font = '900 46px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
    ctx.textBaseline = 'top';
    ctx.fillText(formatDistanceVi(navState.distanceMeters), leftW + 10, 38);

    ctx.fillStyle = theme.fg;
    ctx.font = 'bold 21px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
    ctx.fillText(abbreviateVietnameseStreet(navState.street, 24), leftW + 10, 96, width - leftW - 18);

    ctx.font = 'bold 14px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
    ctx.fillText(`Sau đó: ${navState.nextHint}`, leftW + 10, 128, width - leftW - 18);

    // Horizontal divider
    ctx.fillStyle = theme.divider;
    ctx.fillRect(8, topH + 22, width - 16, 2);

    // Bottom left: Mini-Polyline Vector Radar (Heading-Up)
    const mapX = 12;
    const mapY = topH + 30;
    const mapW = 196;
    const mapH = height - mapY - 12;
    ctx.strokeStyle = theme.divider;
    ctx.lineWidth = 2;
    ctx.strokeRect(mapX, mapY, mapW, mapH);

    const pts = navState.polyline || [[0, 1], [0, 0.3], [0.4, 0.3]];
    ctx.save();
    ctx.strokeStyle = theme.routeLine;
    ctx.lineWidth = 6;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    pts.forEach(([px, py], idx) => {
      const sx = mapX + mapW * 0.5 + px * (mapW * 0.38);
      const sy = mapY + 12 + py * (mapH - 24);
      if (idx === 0) ctx.moveTo(sx, sy);
      else ctx.lineTo(sx, sy);
    });
    ctx.stroke();

    // Vehicle heading triangle
    const vx = mapX + mapW * 0.5;
    const vy = mapY + mapH - 18;
    ctx.fillStyle = theme.fg;
    ctx.beginPath();
    ctx.moveTo(vx, vy - 11);
    ctx.lineTo(vx - 8, vy + 7);
    ctx.lineTo(vx + 8, vy + 7);
    ctx.closePath();
    ctx.fill();
    ctx.restore();

    // Bottom right: Telemetry card
    const infoX = mapX + mapW + 14;
    ctx.fillStyle = theme.fg;
    ctx.font = 'bold 14px monospace';
    ctx.fillText(`Tốc độ : ${navState.speedKmh} km/h`, infoX, mapY + 6);
    ctx.fillText(`Giao thông: ${navState.traffic === 'heavy' ? 'KẸT' : navState.traffic === 'medium' ? 'ĐÔNG' : 'THOÁNG'}`, infoX, mapY + 32);
    ctx.fillText(`Pin thẻ: ${navState.voltage}V · 24°C`, infoX, mapY + 58);
    ctx.fillText(`Chế độ : ${colorMode.toUpperCase()}`, infoX, mapY + 84);
  }

  // Strictly snap every rendered pixel to exact E-Ink hardware palette (no blurry AA!)
  const imgData = ctx.getImageData(0, 0, width, height);
  quantizeRgbaInPlace(imgData.data, options.renderAsBw ? 'bw' : colorMode);
  ctx.putImageData(imgData, 0, 0);
  return imgData;
}
