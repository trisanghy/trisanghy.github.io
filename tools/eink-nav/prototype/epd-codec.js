/**
 * EPD-nRF5 BLE Protocol Codec & Web Bluetooth Transport
 * Compatible with tsl0922/EPD-nRF5 & ptrinh/nRF5-ePaper (NRF_EPD_xxxx)
 * Supports BW (1bpp), BWR (2-plane), BWRY (2bpp), and Spectra 6 E6 (4bpp).
 */

export const EPD_UUIDS = {
  SERVICE: '62750001-d828-918d-fb46-b6c11c675aec',
  CHAR: '62750002-d828-918d-fb46-b6c11c675aec',
  APP_VER: '62750003-d828-918d-fb46-b6c11c675aec',
};

export const EpdCmd = {
  SET_PINS: 0x00,
  INIT: 0x01,
  CLEAR: 0x02,
  SEND_CMD: 0x03,
  SEND_DATA: 0x04,
  REFRESH: 0x05,
  SLEEP: 0x06,
  SET_TIME: 0x20,
  SET_WEEK_START: 0x21,
  WRITE_IMG: 0x30,
  SET_CONFIG: 0x90,
  SYS_RESET: 0x91,
  SYS_SLEEP: 0x92,
  CFG_ERASE: 0x99,
};

export const EPD_PALETTES = {
  bw: [
    { name: 'black', r: 0, g: 0, b: 0, value: 0 },
    { name: 'white', r: 255, g: 255, b: 255, value: 1 },
  ],
  bwr: [
    { name: 'black', r: 0, g: 0, b: 0, value: 0 },
    { name: 'white', r: 255, g: 255, b: 255, value: 1 },
    { name: 'red', r: 214, g: 24, b: 24, value: 2 },
  ],
  bwry: [
    { name: 'black', r: 0, g: 0, b: 0, value: 0x00 },
    { name: 'white', r: 255, g: 255, b: 255, value: 0x01 },
    { name: 'yellow', r: 242, g: 204, b: 15, value: 0x02 },
    { name: 'red', r: 214, g: 24, b: 24, value: 0x03 },
  ],
  e6: [
    { name: 'black', r: 0, g: 0, b: 0, value: 0x00 },
    { name: 'white', r: 255, g: 255, b: 255, value: 0x01 },
    { name: 'yellow', r: 242, g: 204, b: 15, value: 0x02 },
    { name: 'red', r: 214, g: 24, b: 24, value: 0x03 },
    { name: 'blue', r: 28, g: 92, b: 214, value: 0x05 },
    { name: 'green', r: 34, g: 158, b: 56, value: 0x06 },
  ],
};

export function findNearestPaletteColor(r, g, b, colorMode) {
  const palette = EPD_PALETTES[colorMode] || EPD_PALETTES.bw;
  let best = palette[0];
  let bestDist = Infinity;
  for (let i = 0; i < palette.length; i++) {
    const p = palette[i];
    const dr = r - p.r;
    const dg = g - p.g;
    const db = b - p.b;
    // Weighted Euclidean distance emphasizing red/green human sensitivity
    const d = dr * dr * 0.3 + dg * dg * 0.59 + db * db * 0.11;
    if (d < bestDist) {
      bestDist = d;
      best = p;
    }
  }
  return best;
}

/**
 * Snap every pixel in an RGBA buffer to exact E-Ink palette colors (crisp HUD output).
 */
export function quantizeRgbaInPlace(rgba, colorMode) {
  for (let i = 0; i < rgba.length; i += 4) {
    const c = findNearestPaletteColor(rgba[i], rgba[i + 1], rgba[i + 2], colorMode);
    rgba[i] = c.r;
    rgba[i + 1] = c.g;
    rgba[i + 2] = c.b;
    rgba[i + 3] = 255;
  }
  return rgba;
}

/**
 * Rotate RGBA pixel buffer clockwise by 0, 90, 180, or 270 degrees.
 */
export function rotateRgba(rgba, width, height, rotationDeg = 0) {
  const rot = ((rotationDeg % 360) + 360) % 360;
  if (rot === 0) {
    return { data: new Uint8ClampedArray(rgba), width, height };
  }
  const outW = rot === 90 || rot === 270 ? height : width;
  const outH = rot === 90 || rot === 270 ? width : height;
  const out = new Uint8ClampedArray(outW * outH * 4);

  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      let nx, ny;
      if (rot === 90) {
        nx = height - 1 - y;
        ny = x;
      } else if (rot === 180) {
        nx = width - 1 - x;
        ny = height - 1 - y;
      } else {
        // 270 deg CW
        nx = y;
        ny = width - 1 - x;
      }
      const srcIdx = (y * width + x) * 4;
      const dstIdx = (ny * outW + nx) * 4;
      out[dstIdx] = rgba[srcIdx];
      out[dstIdx + 1] = rgba[srcIdx + 1];
      out[dstIdx + 2] = rgba[srcIdx + 2];
      out[dstIdx + 3] = rgba[srcIdx + 3];
    }
  }
  return { data: out, width: outW, height: outH };
}

/**
 * Pack RGBA buffer into EPD-nRF5 byte planes.
 * Returns { bw: Uint8Array, color: Uint8Array | null, width, height }
 */
export function packImageForEpd(rgba, width, height, colorMode = 'bw', rotationDeg = 0) {
  const rotated = rotateRgba(rgba, width, height, rotationDeg);
  const w = rotated.width;
  const h = rotated.height;
  const data = rotated.data;

  if (colorMode === 'bw') {
    const byteWidth = Math.ceil(w / 8);
    const bw = new Uint8Array(byteWidth * h);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const idx = (y * w + x) * 4;
        const lum = 0.299 * data[idx] + 0.587 * data[idx + 1] + 0.114 * data[idx + 2];
        if (lum >= 140) {
          bw[y * byteWidth + (x >> 3)] |= 1 << (7 - (x & 7));
        }
      }
    }
    return { bw, color: null, width: w, height: h };
  }

  if (colorMode === 'bwr') {
    const byteWidth = Math.ceil(w / 8);
    const bw = new Uint8Array(byteWidth * h);
    const red = new Uint8Array(byteWidth * h);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const idx = (y * w + x) * 4;
        const c = findNearestPaletteColor(data[idx], data[idx + 1], data[idx + 2], 'bwr');
        const byteIdx = y * byteWidth + (x >> 3);
        const mask = 1 << (7 - (x & 7));
        if (c.name === 'red') {
          // Pure red: keep BW plane white (1) to avoid dark halo, red plane active-low (0)
          bw[byteIdx] |= mask;
        } else if (c.name === 'white') {
          bw[byteIdx] |= mask;
          red[byteIdx] |= mask;
        } else {
          // Black: bw=0, red=1 (not red)
          red[byteIdx] |= mask;
        }
      }
    }
    return { bw, color: red, width: w, height: h };
  }

  if (colorMode === 'bwry') {
    const out = new Uint8Array(Math.ceil((w * h) / 4));
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const idx = (y * w + x) * 4;
        const c = findNearestPaletteColor(data[idx], data[idx + 1], data[idx + 2], 'bwry');
        const pixelPos = y * w + x;
        const byteIdx = pixelPos >> 2;
        const shift = 6 - ((pixelPos & 3) * 2);
        out[byteIdx] |= (c.value & 0x03) << shift;
      }
    }
    return { bw: out, color: null, width: w, height: h };
  }

  if (colorMode === 'e6') {
    const out = new Uint8Array(Math.ceil((w * h) / 2));
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const idx = (y * w + x) * 4;
        const c = findNearestPaletteColor(data[idx], data[idx + 1], data[idx + 2], 'e6');
        const pixelPos = y * w + x;
        const byteIdx = pixelPos >> 1;
        if ((pixelPos & 1) === 0) {
          out[byteIdx] |= (c.value & 0x0f) << 4;
        } else {
          out[byteIdx] |= c.value & 0x0f;
        }
      }
    }
    return { bw: out, color: null, width: w, height: h };
  }

  throw new Error(`Unsupported colorMode: ${colorMode}`);
}

/**
 * EPD-nRF5 v1.6 RLE encoder (byte-compatible with tsl0922/EPD-nRF5).
 */
export function rleCompress(data, maxLiteralSize = 128) {
  const input = data instanceof Uint8Array ? data : new Uint8Array(data);
  const result = [];
  let i = 0;

  while (i < input.length) {
    let runLen = 1;
    while (i + runLen < input.length && runLen < 130 && input[i + runLen] === input[i]) {
      runLen++;
    }

    if (runLen >= 3) {
      result.push(0x80 | (runLen - 3));
      result.push(input[i]);
      i += runLen;
    } else {
      const literalStart = i;
      let literalLen = 0;
      while (i < input.length && literalLen < maxLiteralSize) {
        if (i + 2 < input.length && input[i] === input[i + 1] && input[i] === input[i + 2]) {
          break;
        }
        literalLen++;
        i++;
      }
      result.push(literalLen - 1);
      for (let j = literalStart; j < literalStart + literalLen; j++) {
        result.push(input[j]);
      }
    }
  }

  return new Uint8Array(result);
}

/**
 * Reference RLE decoder matching EPD-nRF5 firmware (used for round-trip verification).
 */
export function rleDecompress(encoded) {
  const src = encoded instanceof Uint8Array ? encoded : new Uint8Array(encoded);
  const out = [];
  let i = 0;
  while (i < src.length) {
    const ctrl = src[i++];
    if (ctrl & 0x80) {
      const count = (ctrl & 0x7f) + 3;
      const val = src[i++];
      for (let k = 0; k < count; k++) out.push(val);
    } else {
      const count = ctrl + 1;
      for (let k = 0; k < count; k++) out.push(src[i++]);
    }
  }
  return new Uint8Array(out);
}

/**
 * Split RLE stream at code boundaries so every BLE chunk is self-contained.
 */
export function rleCompressMTU(data, maxChunkSize) {
  const maxLit = Math.min(Math.max(maxChunkSize - 1, 1), 128);
  const compressed = rleCompress(data, maxLit);
  const chunks = [];
  let i = 0;
  let start = 0;

  while (i < compressed.length) {
    const control = compressed[i];
    const codeLen = (control & 0x80) ? 2 : (control + 2);
    if (i - start + codeLen > maxChunkSize && i > start) {
      chunks.push(compressed.slice(start, i));
      start = i;
    }
    i += codeLen;
  }

  if (i > start) {
    chunks.push(compressed.slice(start, i));
  }
  return chunks;
}

/**
 * Build BLE GATT WRITE_IMG packets + transfer telemetry.
 */
export function buildWriteImagePackets(planeData, { step = 'bw', mtu = 244, rleSupport = true } = {}) {
  const maxChunkSize = Math.max(mtu - 2, 18);
  const rleChunks = rleSupport ? rleCompressMTU(planeData, maxChunkSize) : null;
  const rleTotalBytes = rleChunks ? rleChunks.reduce((sum, c) => sum + c.length, 0) : Infinity;
  const useRle = rleSupport && rleTotalBytes < planeData.length;

  const chunks = useRle ? rleChunks : [];
  if (!useRle) {
    for (let off = 0; off < planeData.length; off += maxChunkSize) {
      chunks.push(planeData.slice(off, off + maxChunkSize));
    }
  }

  const packets = chunks.map((chunk, i) => {
    const flags = rleSupport
      ? (step === 'bw' ? 0x00 : 0x01) | (i === 0 ? 0x02 : 0x00) | (useRle ? 0x04 : 0x00)
      : (step === 'bw' ? 0x0f : 0x00) | (i === 0 ? 0x00 : 0xf0);
    const pkt = new Uint8Array(2 + chunk.length);
    pkt[0] = EpdCmd.WRITE_IMG;
    pkt[1] = flags;
    pkt.set(chunk, 2);
    return pkt;
  });

  const wireBytes = packets.reduce((sum, p) => sum + p.length, 0);
  // Practical nRF52 BLE 5.0 throughput ~15-25ms per connection interval for interleaved writes
  const estBleTimeMs = Math.round(45 + packets.length * 16);

  return {
    packets,
    rawBytes: planeData.length,
    wireBytes,
    usedRle: useRle,
    compressionRatio: planeData.length > 0 ? 1 - wireBytes / planeData.length : 0,
    packetCount: packets.length,
    estBleTimeMs,
  };
}

/**
 * Web Bluetooth client for NRF_EPD_xxxx tags (Chrome Android/Desktop & Bluefy iOS).
 */
export class EpdBleClient {
  constructor(onLog = () => {}) {
    this.device = null;
    this.server = null;
    this.char = null;
    this.mtu = 20;
    this.rleSupport = false;
    this.appVersion = null;
    this.onLog = onLog;
    this.onDisconnect = null;
  }

  get connected() {
    return Boolean(this.device && this.device.gatt && this.device.gatt.connected && this.char);
  }

  async connect() {
    if (!navigator.bluetooth) {
      throw new Error('Trình duyệt không hỗ trợ Web Bluetooth (dùng Chrome/Edge hoặc Bluefy trên iOS).');
    }
    this.device = await navigator.bluetooth.requestDevice({
      filters: [{ namePrefix: 'NRF_EPD' }, { services: [EPD_UUIDS.SERVICE] }],
      optionalServices: [EPD_UUIDS.SERVICE],
    });
    this.device.addEventListener('gattserverdisconnected', () => {
      this.char = null;
      this.onLog('Đã ngắt kết nối BLE khỏi thẻ.');
      if (this.onDisconnect) this.onDisconnect();
    });

    this.server = await this.device.gatt.connect();
    const service = await this.server.getPrimaryService(EPD_UUIDS.SERVICE);
    this.char = await service.getCharacteristic(EPD_UUIDS.CHAR);

    try {
      const verChar = await service.getCharacteristic(EPD_UUIDS.APP_VER);
      const val = await verChar.readValue();
      this.appVersion = val.getUint8(0);
    } catch {
      this.appVersion = null;
    }

    await this.char.startNotifications();
    this.char.addEventListener('characteristicvaluechanged', (ev) => {
      const text = new TextDecoder().decode(ev.target.value);
      this.onLog(`⇐ ${text}`);
      const mtuMatch = text.match(/mtu=(\d+)/);
      if (mtuMatch) this.mtu = parseInt(mtuMatch[1], 10);
      if (text.includes('rle=1')) this.rleSupport = true;
    });

    await this.writeCommand(EpdCmd.INIT, [], true);
    await new Promise((r) => setTimeout(r, 250));
    this.onLog(`Kết nối ${this.device.name} (MTU=${this.mtu}, RLE=${this.rleSupport ? 'v1.6' : 'off'})`);
    return { name: this.device.name, mtu: this.mtu, rleSupport: this.rleSupport, appVersion: this.appVersion };
  }

  disconnect() {
    if (this.device && this.device.gatt.connected) {
      this.device.gatt.disconnect();
    }
  }

  async writeRaw(bytes, withResponse = true) {
    if (!this.connected) throw new Error('Chưa kết nối thẻ E-Ink.');
    const payload = bytes instanceof Uint8Array ? bytes : Uint8Array.from(bytes);
    if (withResponse || !this.char.writeValueWithoutResponse) {
      await this.char.writeValueWithResponse(payload);
    } else {
      await this.char.writeValueWithoutResponse(payload);
    }
  }

  async writeCommand(cmd, data = [], withResponse = true) {
    const out = new Uint8Array(1 + data.length);
    out[0] = cmd;
    out.set(data, 1);
    await this.writeRaw(out, withResponse);
  }

  async sendPackedFrame(packed, { partialMode2 = false, interleaved = 6 } = {}) {
    const t0 = performance.now();
    await this.writeCommand(EpdCmd.INIT, [], true);

    const bwBatch = buildWriteImagePackets(packed.bw, {
      step: 'bw',
      mtu: this.mtu,
      rleSupport: this.rleSupport,
    });
    await this._sendBatch(bwBatch.packets, interleaved);

    let colorBatch = null;
    if (packed.color && !partialMode2) {
      colorBatch = buildWriteImagePackets(packed.color, {
        step: 'red',
        mtu: this.mtu,
        rleSupport: this.rleSupport,
      });
      await this._sendBatch(colorBatch.packets, interleaved);
    }

    if (partialMode2) {
      // Experimental SSD16xx Display Mode 2 fast partial refresh via raw SPI commands
      await this.writeCommand(EpdCmd.SEND_CMD, [0x3c], true);
      await this.writeCommand(EpdCmd.SEND_DATA, [0x80], true);
      await this.writeCommand(EpdCmd.SEND_CMD, [0x21], true);
      await this.writeCommand(EpdCmd.SEND_DATA, [0x00, 0x00], true);
      await this.writeCommand(EpdCmd.SEND_CMD, [0x22], true);
      await this.writeCommand(EpdCmd.SEND_DATA, [0xff], true);
      await this.writeCommand(EpdCmd.SEND_CMD, [0x20], true);
    } else {
      await this.writeCommand(EpdCmd.REFRESH, [], true);
    }

    const elapsedMs = Math.round(performance.now() - t0);
    const totalWire = bwBatch.wireBytes + (colorBatch ? colorBatch.wireBytes : 0);
    this.onLog(`Đã gửi ${totalWire}B (${partialMode2 ? 'Partial Mode 2' : 'Full Refresh'}) trong ${elapsedMs}ms`);
    return { elapsedMs, totalWire, bwBatch, colorBatch };
  }

  async syncClockMode(mode = 2) {
    const ts = Math.floor(Date.now() / 1000);
    const tz = -(new Date().getTimezoneOffset() / 60);
    await this.writeCommand(
      EpdCmd.SET_TIME,
      [(ts >>> 24) & 0xff, (ts >>> 16) & 0xff, (ts >>> 8) & 0xff, ts & 0xff, tz & 0xff, mode],
      true
    );
    this.onLog(`Đã chuyển thẻ về chế độ ${mode === 2 ? 'Đồng hồ' : mode === 1 ? 'Lịch' : 'Ảnh'}.`);
  }

  async _sendBatch(packets, interleaved) {
    let noReply = interleaved;
    for (let i = 0; i < packets.length; i++) {
      const isLast = i === packets.length - 1;
      const withResp = isLast || noReply <= 0;
      await this.writeRaw(packets[i], withResp);
      noReply = withResp ? interleaved : noReply - 1;
    }
  }
}
