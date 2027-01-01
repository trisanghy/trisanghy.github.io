import http from 'node:http';

const PORT = Number(process.env.PORT || 8080);
const APP_TOKEN = (process.env.APP_TOKEN || '').trim();
const GOOGLE_MAPS_API_KEY = (process.env.GOOGLE_MAPS_API_KEY || '').trim();
const MAX_DAILY_SEARCH = Number(process.env.MAX_DAILY_SEARCH_PER_IP || 120);
const MAX_DAILY_ROUTE = Number(process.env.MAX_DAILY_ROUTE_PER_IP || 60);

const rateMap = new Map();

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, X-App-Token',
    'Content-Type': 'application/json; charset=utf-8',
  };
}

function sendJson(res, status, data) {
  res.writeHead(status, corsHeaders());
  res.end(JSON.stringify(data));
}

function checkRateLimit(ip, kind, limit) {
  const day = new Date().toISOString().slice(0, 10);
  const key = `${day}:${kind}:${ip}`;
  const count = (rateMap.get(key) || 0) + 1;
  rateMap.set(key, count);
  if (rateMap.size > 5000) rateMap.clear();
  return { allowed: count <= limit, count, limit };
}

function getClientIp(req) {
  const fwd = req.headers['x-forwarded-for'];
  if (typeof fwd === 'string' && fwd.length > 0) return fwd.split(',')[0].trim();
  return req.socket?.remoteAddress || 'unknown';
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > 256 * 1024) {
        reject(new Error('Body too large'));
        req.destroy();
      }
    });
    req.on('end', () => {
      try {
        resolve(raw ? JSON.parse(raw) : {});
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

function normalizeVietnameseManeuver(maneuver, instruction) {
  const m = String(maneuver || 'STRAIGHT').toUpperCase();
  const map = {
    DEPART: 'Đi thẳng',
    STRAIGHT: 'Đi thẳng',
    TURN_LEFT: 'Rẽ trái',
    TURN_RIGHT: 'Rẽ phải',
    TURN_SLIGHT_LEFT: 'Chếch trái',
    TURN_SLIGHT_RIGHT: 'Chếch phải',
    TURN_SHARP_LEFT: 'Rẽ gắt trái',
    TURN_SHARP_RIGHT: 'Rẽ gắt phải',
    UTURN_LEFT: 'Quay đầu',
    UTURN_RIGHT: 'Quay đầu',
    ROUNDABOUT_LEFT: 'Vào vòng xuyến',
    ROUNDABOUT_RIGHT: 'Vào vòng xuyến',
    MERGE: 'Nhập làn',
    FORK_LEFT: 'Nhánh trái',
    FORK_RIGHT: 'Nhánh phải',
    RAMP_LEFT: 'Lối ra trái',
    RAMP_RIGHT: 'Lối ra phải',
    ARRIVE: 'Đến nơi',
  };
  if (map[m]) return map[m];
  const lower = String(instruction || '').toLowerCase();
  if (lower.includes('vòng xuyến')) return 'Vào vòng xuyến';
  if (lower.includes('quay đầu')) return 'Quay đầu';
  if (lower.includes('rẽ trái')) return 'Rẽ trái';
  if (lower.includes('rẽ phải')) return 'Rẽ phải';
  return 'Đi thẳng';
}

function osrmToManeuver(type, modifier) {
  const t = String(type || '').toLowerCase();
  const mod = String(modifier || '').toLowerCase();
  if (t === 'arrive') return 'ARRIVE';
  if (t === 'depart') return 'DEPART';
  if (t === 'roundabout' || t === 'rotary' || t === 'exit roundabout') {
    return mod.includes('left') ? 'ROUNDABOUT_LEFT' : 'ROUNDABOUT_RIGHT';
  }
  if (mod.includes('uturn')) return 'UTURN_LEFT';
  if (mod === 'sharp left') return 'TURN_SHARP_LEFT';
  if (mod === 'sharp right') return 'TURN_SHARP_RIGHT';
  if (mod === 'slight left') return 'TURN_SLIGHT_LEFT';
  if (mod === 'slight right') return 'TURN_SLIGHT_RIGHT';
  if (mod === 'left') return 'TURN_LEFT';
  if (mod === 'right') return 'TURN_RIGHT';
  if (t === 'fork') return mod.includes('left') ? 'FORK_LEFT' : 'FORK_RIGHT';
  if (t === 'merge') return 'MERGE';
  return 'STRAIGHT';
}

function expandVietnameseQuery(q) {
  return q
    .replace(/\bthpt\b/gi, 'Trường THPT')
    .replace(/\bthcs\b/gi, 'Trường THCS')
    .replace(/\bbv\b/gi, 'Bệnh viện')
    .replace(/\bubnd\b/gi, 'Ủy ban nhân dân')
    .replace(/\bđh\b/gi, 'Đại học')
    .trim();
}

function extractCoordsFromText(text) {
  const m1 = /@(-?\d+\.\d+),(-?\d+\.\d+)/.exec(text);
  if (m1) return { lat: Number(m1[1]), lng: Number(m1[2]) };
  const m2 = /[?&](?:q|ll|destination)=(-?\d+\.\d+),(-?\d+\.\d+)/.exec(text);
  if (m2) return { lat: Number(m2[1]), lng: Number(m2[2]) };
  const m3 = /!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)/.exec(text);
  if (m3) return { lat: Number(m3[1]), lng: Number(m3[2]) };
  const m4 = /^\s*(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)\s*$/.exec(text);
  if (m4) return { lat: Number(m4[1]), lng: Number(m4[2]) };
  return null;
}

async function resolveGoogleMapsLink(text) {
  const direct = extractCoordsFromText(text);
  if (direct) return direct;
  const urlMatch = /(https?:\/\/(?:maps\.app\.goo\.gl|goo\.gl\/maps|www\.google\.com\/maps|maps\.google\.com)\S+)/i.exec(text);
  if (!urlMatch) return null;
  try {
    const resp = await fetch(urlMatch[1], {
      method: 'GET',
      redirect: 'follow',
      headers: { 'User-Agent': 'EinkNavProxy/1.0' },
      signal: AbortSignal.timeout(6000),
    });
    const fromUrl = extractCoordsFromText(resp.url || '');
    if (fromUrl) return fromUrl;
    const html = await resp.text();
    return extractCoordsFromText(html);
  } catch {
    return null;
  }
}

async function searchGooglePlaces(query, lat, lng) {
  const body = {
    textQuery: query,
    languageCode: 'vi',
    regionCode: 'VN',
    maxResultCount: 6,
  };
  if (Number.isFinite(lat) && Number.isFinite(lng)) {
    body.locationBias = {
      circle: { center: { latitude: lat, longitude: lng }, radius: 30000.0 },
    };
  }
  const resp = await fetch('https://places.googleapis.com/v1/places:searchText', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': GOOGLE_MAPS_API_KEY,
      'X-Goog-FieldMask': 'places.id,places.displayName,places.formattedAddress,places.location',
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(7000),
  });
  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(`Google Places HTTP ${resp.status}: ${errText.slice(0, 180)}`);
  }
  const data = await resp.json();
  return (data.places || [])
    .filter((p) => p.location)
    .map((p) => ({
      id: p.id || `${p.location.latitude},${p.location.longitude}`,
      name: p.displayName?.text || query,
      address: p.formattedAddress || '',
      lat: p.location.latitude,
      lng: p.location.longitude,
    }));
}

async function searchOpenSourceVn(query, lat, lng) {
  const expanded = expandVietnameseQuery(query);
  const results = [];
  const seen = new Set();

  const pushUnique = (item) => {
    const key = `${item.lat.toFixed(4)},${item.lng.toFixed(4)}`;
    if (seen.has(key)) return;
    seen.add(key);
    results.push(item);
  };

  // 1. Nominatim VN (best for Vietnamese schools, wards, roads)
  try {
    const nomUrl = `https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&countrycodes=vn&limit=6&accept-language=vi&q=${encodeURIComponent(expanded)}`;
    const r = await fetch(nomUrl, {
      headers: { 'User-Agent': 'EinkNavCloudProxy/1.0 (https://trisanghy.github.io)' },
      signal: AbortSignal.timeout(5500),
    });
    if (r.ok) {
      const arr = await r.json();
      for (const it of arr) {
        const plat = Number(it.lat);
        const plng = Number(it.lon);
        if (!Number.isFinite(plat) || !Number.isFinite(plng)) continue;
        const display = String(it.display_name || '');
        const parts = display.split(',').map((s) => s.trim()).filter(Boolean);
        pushUnique({
          id: String(it.place_id || `${plat},${plng}`),
          name: it.name || parts[0] || query,
          address: parts.slice(1, 5).join(', '),
          lat: plat,
          lng: plng,
        });
      }
    }
  } catch {
    // fall through to Photon
  }

  // 2. Photon fallback/supplement with location bias
  if (results.length < 4) {
    try {
      const bias = Number.isFinite(lat) && Number.isFinite(lng) ? `&lat=${lat}&lon=${lng}` : '';
      const phUrl = `https://photon.komoot.io/api/?q=${encodeURIComponent(expanded)}&limit=6${bias}`;
      const r = await fetch(phUrl, {
        headers: { 'User-Agent': 'EinkNavCloudProxy/1.0' },
        signal: AbortSignal.timeout(5000),
      });
      if (r.ok) {
        const json = await r.json();
        for (const f of json.features || []) {
          const coords = f.geometry?.coordinates;
          if (!Array.isArray(coords) || coords.length < 2) continue;
          const props = f.properties || {};
          const addr = [props.street, props.district, props.city, props.state, props.country]
            .filter(Boolean)
            .join(', ');
          pushUnique({
            id: String(props.osm_id || `${coords[1]},${coords[0]}`),
            name: props.name || props.street || query,
            address: addr,
            lat: Number(coords[1]),
            lng: Number(coords[0]),
          });
        }
      }
    } catch {
      // ignore
    }
  }

  return results.slice(0, 6);
}

async function computeGoogleRoute(origin, destination, travelMode) {
  const mode = travelMode === 'DRIVE' ? 'DRIVE' : 'TWO_WHEELER';
  const body = {
    origin: { location: { latLng: { latitude: origin.lat, longitude: origin.lng } } },
    destination: { location: { latLng: { latitude: destination.lat, longitude: destination.lng } } },
    travelMode: mode,
    ...(mode === 'TWO_WHEELER' ? { routeModifiers: { avoidHighways: true } } : {}),
    routingPreference: 'TRAFFIC_UNAWARE',
    languageCode: 'vi',
    units: 'METRIC',
  };
  const resp = await fetch('https://routes.googleapis.com/directions/v2:computeRoutes', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': GOOGLE_MAPS_API_KEY,
      'X-Goog-FieldMask': [
        'routes.distanceMeters',
        'routes.duration',
        'routes.polyline.encodedPolyline',
        'routes.legs.steps.distanceMeters',
        'routes.legs.steps.staticDuration',
        'routes.legs.steps.polyline.encodedPolyline',
        'routes.legs.steps.startLocation',
        'routes.legs.steps.endLocation',
        'routes.legs.steps.navigationInstruction',
      ].join(','),
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(8000),
  });
  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(`Google Routes HTTP ${resp.status}: ${errText.slice(0, 180)}`);
  }
  const data = await resp.json();
  const route = data.routes?.[0];
  if (!route) throw new Error('Không tìm thấy tuyến đường Google Maps');
  const leg = route.legs?.[0] || {};
  const steps = (leg.steps || []).map((s, idx) => {
    const nav = s.navigationInstruction || {};
    const maneuver = nav.maneuver || 'STRAIGHT';
    const instruction = nav.instructions || '';
    return {
      index: idx,
      maneuver,
      shortLabel: normalizeVietnameseManeuver(maneuver, instruction),
      instruction,
      distanceMeters: s.distanceMeters || 0,
      durationSeconds: parseInt(String(s.staticDuration || '0').replace('s', ''), 10) || 0,
      startLocation: {
        lat: s.startLocation?.latLng?.latitude ?? origin.lat,
        lng: s.startLocation?.latLng?.longitude ?? origin.lng,
      },
      endLocation: {
        lat: s.endLocation?.latLng?.latitude ?? destination.lat,
        lng: s.endLocation?.latLng?.longitude ?? destination.lng,
      },
      encodedPolyline: s.polyline?.encodedPolyline || '',
    };
  });
  return {
    provider: 'google-routes',
    travelMode: mode,
    distanceMeters: route.distanceMeters || 0,
    durationSeconds: parseInt(String(route.duration || '0').replace('s', ''), 10) || 0,
    encodedPolyline: route.polyline?.encodedPolyline || '',
    steps,
  };
}

function decodePolyline6(encoded) {
  const pts = [];
  let idx = 0, lat = 0, lng = 0;
  while (idx < encoded.length) {
    let b, shift = 0, result = 0;
    do { b = encoded.charCodeAt(idx++) - 63; result |= (b & 0x1f) << shift; shift += 5; } while (b >= 0x20);
    lat += (result & 1) ? ~(result >> 1) : (result >> 1);
    shift = 0; result = 0;
    do { b = encoded.charCodeAt(idx++) - 63; result |= (b & 0x1f) << shift; shift += 5; } while (b >= 0x20);
    lng += (result & 1) ? ~(result >> 1) : (result >> 1);
    pts.push({ lat: lat / 1e6, lng: lng / 1e6 });
  }
  return pts;
}

function encodePolyline5(pts) {
  let out = '', prevLat = 0, prevLng = 0;
  const encVal = (v) => {
    let n = v < 0 ? ~(v << 1) : (v << 1);
    let s = '';
    while (n >= 0x20) { s += String.fromCharCode((0x20 | (n & 0x1f)) + 63); n >>= 5; }
    s += String.fromCharCode(n + 63);
    return s;
  };
  for (const p of pts) {
    const la = Math.round(p.lat * 1e5), ln = Math.round(p.lng * 1e5);
    out += encVal(la - prevLat) + encVal(ln - prevLng);
    prevLat = la; prevLng = ln;
  }
  return out;
}

function valhallaToManeuver(type) {
  switch (type) {
    case 4: case 5: case 6: return 'ARRIVE';
    case 9: return 'TURN_SLIGHT_RIGHT';
    case 10: return 'TURN_RIGHT';
    case 11: return 'TURN_SHARP_RIGHT';
    case 12: return 'UTURN_RIGHT';
    case 13: return 'UTURN_LEFT';
    case 14: return 'TURN_SHARP_LEFT';
    case 15: return 'TURN_LEFT';
    case 16: return 'TURN_SLIGHT_LEFT';
    case 18: case 20: case 23: return 'RAMP_RIGHT';
    case 19: case 21: case 24: return 'RAMP_LEFT';
    case 25: return 'MERGE';
    case 26: case 27: return 'ROUNDABOUT_RIGHT';
    default: return 'STRAIGHT';
  }
}

async function computeValhallaRoute(origin, destination, travelMode) {
  const mode = travelMode === 'DRIVE' ? 'DRIVE' : 'TWO_WHEELER';
  const costing = mode === 'DRIVE' ? 'auto' : 'motorcycle';
  const reqBody = {
    locations: [
      { lat: origin.lat, lon: origin.lng },
      { lat: destination.lat, lon: destination.lng },
    ],
    costing,
    ...(costing === 'motorcycle' ? { costing_options: { motorcycle: { use_highways: 0.0, use_tolls: 0.0 } } } : {}),
    directions_options: { units: 'kilometers', language: 'vi-VN' },
  };
  const resp = await fetch('https://valhalla1.openstreetmap.de/route', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'User-Agent': 'EinkNavCloudProxy/1.0' },
    body: JSON.stringify(reqBody),
    signal: AbortSignal.timeout(9000),
  });
  if (!resp.ok) throw new Error(`Valhalla HTTP ${resp.status}`);
  const data = await resp.json();
  const leg = data?.trip?.legs?.[0];
  if (!leg || !leg.shape) throw new Error('Valhalla không trả về tuyến đường');
  const fullPts = decodePolyline6(leg.shape);
  const maneuvers = leg.maneuvers || [];
  const steps = maneuvers.map((m, idx) => {
    const maneuver = valhallaToManeuver(m.type);
    const road = Array.isArray(m.street_names) ? m.street_names.join(' / ').trim() : '';
    const shortLabel = normalizeVietnameseManeuver(maneuver, '');
    const bIdx = Math.max(0, Math.min(fullPts.length - 1, m.begin_shape_index || 0));
    const eIdx = Math.max(bIdx, Math.min(fullPts.length - 1, m.end_shape_index || bIdx));
    const startPt = fullPts[bIdx] || origin;
    const endPt = fullPts[eIdx] || destination;
    return {
      index: idx,
      maneuver,
      shortLabel,
      instruction: m.instruction || (road ? `${shortLabel} vào ${road}` : shortLabel),
      distanceMeters: Math.round((m.length || 0) * 1000),
      durationSeconds: Math.round(m.time || 0),
      startLocation: startPt,
      endLocation: endPt,
      encodedPolyline: encodePolyline5(fullPts.slice(bIdx, eIdx + 1)),
    };
  });
  return {
    provider: 'valhalla-cloud-proxy',
    travelMode: mode,
    distanceMeters: Math.round((data.trip.summary?.length || 0) * 1000),
    durationSeconds: Math.round(data.trip.summary?.time || 0),
    encodedPolyline: encodePolyline5(fullPts),
    steps,
  };
}

async function computeOsrmRoute(origin, destination, travelMode) {
  const url = `https://router.project-osrm.org/route/v1/driving/${origin.lng},${origin.lat};${destination.lng},${destination.lat}?overview=full&geometries=polyline&steps=true`;
  const resp = await fetch(url, {
    headers: { 'User-Agent': 'EinkNavCloudProxy/1.0' },
    signal: AbortSignal.timeout(8000),
  });
  if (!resp.ok) throw new Error(`OSRM HTTP ${resp.status}`);
  const data = await resp.json();
  const route = data.routes?.[0];
  if (!route) throw new Error('Không tìm thấy tuyến đường phù hợp');

  const rawSteps = route.legs?.[0]?.steps || [];
  const steps = rawSteps.map((s, idx) => {
    const m = s.maneuver || {};
    const maneuver = osrmToManeuver(m.type, m.modifier);
    const road = (s.name || '').trim();
    const shortLabel = normalizeVietnameseManeuver(maneuver, '');
    const loc = m.location || [origin.lng, origin.lat];
    const nextLoc = rawSteps[idx + 1]?.maneuver?.location || [destination.lng, destination.lat];
    return {
      index: idx,
      maneuver,
      shortLabel,
      instruction: road ? `${shortLabel} vào ${road}` : shortLabel,
      distanceMeters: Math.round(s.distance || 0),
      durationSeconds: Math.round(s.duration || 0),
      startLocation: { lat: Number(loc[1]), lng: Number(loc[0]) },
      endLocation: { lat: Number(nextLoc[1]), lng: Number(nextLoc[0]) },
      encodedPolyline: s.geometry || '',
    };
  });

  return {
    provider: 'osrm-cloud-proxy',
    travelMode: travelMode || 'TWO_WHEELER',
    distanceMeters: Math.round(route.distance || 0),
    durationSeconds: Math.round(route.duration || 0),
    encodedPolyline: route.geometry || '',
    steps,
  };
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, corsHeaders());
      res.end();
      return;
    }

    const url = new URL(req.url || '/', `http://localhost:${PORT}`);

    if (url.pathname === '/health' || url.pathname === '/') {
      sendJson(res, 200, {
        ok: true,
        service: 'eink-nav-cloud-run-proxy',
        engine: GOOGLE_MAPS_API_KEY ? 'google-maps-platform' : 'vietnam-osm-osrm',
        hasGoogleKey: Boolean(GOOGLE_MAPS_API_KEY),
      });
      return;
    }

    if (APP_TOKEN) {
      const provided = String(req.headers['x-app-token'] || '').trim();
      if (provided !== APP_TOKEN) {
        sendJson(res, 401, { error: 'Unauthorized: X-App-Token không hợp lệ' });
        return;
      }
    }

    const ip = getClientIp(req);

    if (url.pathname === '/search' && req.method === 'GET') {
      const rl = checkRateLimit(ip, 'search', MAX_DAILY_SEARCH);
      if (!rl.allowed) {
        sendJson(res, 429, { error: 'Vượt quá giới hạn tìm kiếm trong ngày' });
        return;
      }
      const q = (url.searchParams.get('q') || '').trim();
      if (q.length < 2) {
        sendJson(res, 400, { error: 'Thiếu từ khóa tìm kiếm (q)' });
        return;
      }
      const lat = url.searchParams.has('lat') ? Number(url.searchParams.get('lat')) : NaN;
      const lng = url.searchParams.has('lng') ? Number(url.searchParams.get('lng')) : NaN;

      const resolvedLink = await resolveGoogleMapsLink(q);
      if (resolvedLink) {
        sendJson(res, 200, {
          results: [
            {
              id: `${resolvedLink.lat},${resolvedLink.lng}`,
              name: 'Điểm từ Google Maps',
              address: `${resolvedLink.lat.toFixed(5)}, ${resolvedLink.lng.toFixed(5)}`,
              lat: resolvedLink.lat,
              lng: resolvedLink.lng,
            },
          ],
        });
        return;
      }

      let results = [];
      if (GOOGLE_MAPS_API_KEY) {
        try {
          results = await searchGooglePlaces(q, lat, lng);
        } catch {
          results = await searchOpenSourceVn(q, lat, lng);
        }
      } else {
        results = await searchOpenSourceVn(q, lat, lng);
      }

      sendJson(res, 200, { results });
      return;
    }

    if (url.pathname === '/route' && req.method === 'POST') {
      const rl = checkRateLimit(ip, 'route', MAX_DAILY_ROUTE);
      if (!rl.allowed) {
        sendJson(res, 429, { error: 'Vượt quá giới hạn tính tuyến trong ngày' });
        return;
      }
      const body = await readJsonBody(req);
      const origin = body.origin;
      const destination = body.destination;
      if (!origin || !destination || !Number.isFinite(origin.lat) || !Number.isFinite(destination.lat)) {
        sendJson(res, 400, { error: 'Thiếu tọa độ origin / destination hợp lệ' });
        return;
      }

      let routeData;
      if (GOOGLE_MAPS_API_KEY) {
        try {
          routeData = await computeGoogleRoute(origin, destination, body.travelMode);
        } catch {
          try {
            routeData = await computeValhallaRoute(origin, destination, body.travelMode);
          } catch {
            routeData = await computeOsrmRoute(origin, destination, body.travelMode);
          }
        }
      } else {
        try {
          routeData = await computeValhallaRoute(origin, destination, body.travelMode);
        } catch {
          routeData = await computeOsrmRoute(origin, destination, body.travelMode);
        }
      }

      sendJson(res, 200, routeData);
      return;
    }

    sendJson(res, 404, { error: 'Endpoint không tồn tại' });
  } catch (err) {
    sendJson(res, 500, { error: err?.message || 'Internal Server Error' });
  }
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`eink-nav-proxy listening on port ${PORT}`);
});
