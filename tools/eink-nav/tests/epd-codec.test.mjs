import test from 'node:test';
import assert from 'node:assert/strict';

import {
  EpdCmd,
  packImageForEpd,
  rleCompress,
  rleDecompress,
  rleCompressMTU,
  buildWriteImagePackets,
} from '../prototype/epd-codec.js';

import {
  SmartRefreshScheduler,
  abbreviateVietnameseStreet,
  formatDistanceVi,
} from '../prototype/nav-engine.js';

function makeRgba(width, height, pixelFn) {
  const buf = new Uint8ClampedArray(width * height * 4);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const [r, g, b] = pixelFn(x, y);
      const i = (y * width + x) * 4;
      buf[i] = r;
      buf[i + 1] = g;
      buf[i + 2] = b;
      buf[i + 3] = 255;
    }
  }
  return buf;
}

test('RLE v1.6 round-trip compression matches EPD-nRF5 decoder', () => {
  const raw = new Uint8Array(4000);
  raw.fill(0xff);
  // Insert mixed literal and repeated patterns like a HUD frame
  for (let i = 100; i < 160; i++) raw[i] = i & 0xff;
  for (let i = 500; i < 900; i++) raw[i] = 0x00;
  for (let i = 1200; i < 1205; i++) raw[i] = 0xaa;

  const compressed = rleCompress(raw);
  assert.ok(compressed.length < raw.length * 0.2, `Expected strong compression, got ${compressed.length}/${raw.length}`);
  const restored = rleDecompress(compressed);
  assert.deepEqual(restored, raw);
});

test('RLE MTU chunking keeps every chunk self-contained and <= maxChunkSize', () => {
  const raw = new Uint8Array(4000);
  for (let i = 0; i < raw.length; i++) {
    raw[i] = i % 37 < 25 ? 0xff : (i * 13) & 0xff;
  }
  const mtu = 244;
  const maxChunk = mtu - 2;
  const chunks = rleCompressMTU(raw, maxChunk);

  const rebuiltParts = [];
  for (const ch of chunks) {
    assert.ok(ch.length <= maxChunk, `Chunk length ${ch.length} exceeded ${maxChunk}`);
    rebuiltParts.push(rleDecompress(ch));
  }
  const totalLen = rebuiltParts.reduce((s, p) => s + p.length, 0);
  const rebuilt = new Uint8Array(totalLen);
  let off = 0;
  for (const p of rebuiltParts) {
    rebuilt.set(p, off);
    off += p.length;
  }
  assert.deepEqual(rebuilt, raw);
});

test('packImageForEpd rotates 250x128 landscape to 128x250 portrait RAM cleanly', () => {
  const rgba = makeRgba(250, 128, (x, y) => (x < 80 ? [0, 0, 0] : [255, 255, 255]));
  const packed = packImageForEpd(rgba, 250, 128, 'bw', 90);
  assert.equal(packed.width, 128);
  assert.equal(packed.height, 250);
  assert.equal(packed.bw.length, (128 / 8) * 250); // 4000 bytes exact
  assert.equal(packed.color, null);
});

test('packImageForEpd packs BWR, BWRY, and E6 pixel formats accurately', () => {
  // 8x1 row with Black, White, Red, Yellow, Blue, Green, White, Black
  const colors = [
    [0, 0, 0],
    [255, 255, 255],
    [214, 24, 24],
    [242, 204, 15],
    [28, 92, 214],
    [34, 158, 56],
    [255, 255, 255],
    [0, 0, 0],
  ];
  const rgba = makeRgba(8, 1, (x) => colors[x]);

  // BWR: pixel 0 black (bw=0, red=1), pixel 1 white (bw=1, red=1), pixel 2 red (bw=1, red=0)
  const bwr = packImageForEpd(rgba, 8, 1, 'bwr', 0);
  assert.equal(bwr.bw.length, 1);
  assert.equal(bwr.color.length, 1);
  assert.equal((bwr.bw[0] >> 7) & 1, 0); // Black
  assert.equal((bwr.bw[0] >> 6) & 1, 1); // White
  assert.equal((bwr.bw[0] >> 5) & 1, 1); // Red -> BW plane kept white to avoid dark halo
  assert.equal((bwr.color[0] >> 5) & 1, 0); // Red active-low

  // BWRY: 4 pixels/byte -> 2 bytes for 8x1; first 4 pixels = Black(0), White(1), Red(3), Yellow(2)
  const bwry = packImageForEpd(rgba, 8, 1, 'bwry', 0);
  assert.equal(bwry.bw.length, 2);
  assert.equal(bwry.bw[0], (0 << 6) | (1 << 4) | (3 << 2) | 2);

  // E6: 2 pixels/byte -> 4 bytes for 8x1; pixels 4 & 5 = Blue(5), Green(6)
  const e6 = packImageForEpd(rgba, 8, 1, 'e6', 0);
  assert.equal(e6.bw.length, 4);
  assert.equal(e6.bw[2], (0x05 << 4) | 0x06);
});

test('buildWriteImagePackets sets EPD-nRF5 flags & respects MTU', () => {
  const plane = new Uint8Array(4000).fill(0xff);
  const batch = buildWriteImagePackets(plane, { step: 'bw', mtu: 244, rleSupport: true });
  assert.equal(batch.usedRle, true);
  assert.ok(batch.packetCount >= 1);
  assert.equal(batch.packets[0][0], EpdCmd.WRITE_IMG);
  // First packet: bw(0x00) | begin(0x02) | rle(0x04) = 0x06
  assert.equal(batch.packets[0][1], 0x06);
  for (const pkt of batch.packets) {
    assert.ok(pkt.length <= 244, `Packet ${pkt.length} exceeded MTU 244`);
  }
});

test('SmartRefreshScheduler applies FAST_PARTIAL, HYBRID_COLOR, and EVENT_PREDICTIVE lockout', () => {
  // 1. BW FAST_PARTIAL
  const bwSched = new SmartRefreshScheduler('bw');
  const d1 = bwSched.evaluate({ stepIndex: 0, distanceMeters: 300, speedKmh: 36, maneuver: 'TURN_RIGHT', offRoute: false }, 1000);
  assert.equal(d1.shouldRefresh, true);
  assert.equal(d1.mode, 'full'); // initial frame

  const d2 = bwSched.evaluate({ stepIndex: 0, distanceMeters: 200, speedKmh: 36, maneuver: 'TURN_RIGHT', offRoute: false }, 3000);
  assert.equal(d2.shouldRefresh, true);
  assert.equal(d2.mode, 'partial');

  // 2. BWR HYBRID_COLOR
  const bwrSched = new SmartRefreshScheduler('bwr');
  const r1 = bwrSched.evaluate({ stepIndex: 1, distanceMeters: 400, speedKmh: 30, maneuver: 'TURN_RIGHT', offRoute: false }, 1000);
  assert.equal(r1.mode, 'full'); // step change far away -> full color
  assert.equal(r1.renderAsBw, false);

  const r2 = bwrSched.evaluate({ stepIndex: 1, distanceMeters: 180, speedKmh: 30, maneuver: 'TURN_RIGHT', offRoute: false }, 4000);
  assert.equal(r2.mode, 'partial'); // moving countdown -> fast BW partial
  assert.equal(r2.renderAsBw, true);

  // 3. BWRY EVENT_PREDICTIVE lockout < 180m
  const bwrySched = new SmartRefreshScheduler('bwry');
  const y1 = bwrySched.evaluate({ stepIndex: 2, distanceMeters: 450, speedKmh: 30, maneuver: 'ROUNDABOUT', offRoute: false }, 1000);
  assert.equal(y1.mode, 'full');

  const y2 = bwrySched.evaluate({ stepIndex: 2, distanceMeters: 120, speedKmh: 30, maneuver: 'ROUNDABOUT', offRoute: false }, 25000);
  assert.equal(y2.shouldRefresh, false); // locked out mid-approach so it never flashes at the turn!
});

test('Vietnamese street abbreviator and distance formatter', () => {
  assert.equal(abbreviateVietnameseStreet('Đường Nguyễn Thị Minh Khai', 17), 'N.T. Minh Khai');
  assert.equal(abbreviateVietnameseStreet('Đại lộ Thăng Long', 15), 'ĐL Thăng Long');
  assert.equal(formatDistanceVi(12), 'NGAY');
  assert.equal(formatDistanceVi(147), '150 m');
  assert.equal(formatDistanceVi(1450), '1.5 km');
});
