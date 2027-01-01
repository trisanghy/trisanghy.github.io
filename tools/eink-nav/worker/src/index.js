/**
 * E-Ink Google Maps Navigator — Cloudflare Worker Proxy
 * Holds a single Google Maps API Key safely on the edge, enforces X-App-Token
 * and hard per-IP daily rate limits, and normalizes Places + Routes API responses.
 */

const MEMORY_LIMITER = new Map();

const MANEUVER_LABELS_VI = {
  DEPART: 'Xuất phát',
  STRAIGHT: 'Đi thẳng',
  TURN_RIGHT: 'Rẽ phải',
  TURN_LEFT: 'Rẽ trái',
  TURN_SLIGHT_RIGHT: 'Chếch phải',
  TURN_SLIGHT_LEFT: 'Chếch trái',
  TURN_SHARP_RIGHT: 'Rẽ gấp phải',
  TURN_SHARP_LEFT: 'Rẽ gấp trái',
  UTURN_LEFT: 'Quay đầu trái',
  UTURN_RIGHT: 'Quay đầu phải',
  ROUNDABOUT_LEFT: 'Vòng xuyến',
  ROUNDABOUT_RIGHT: 'Vòng xuyến',
  RAMP_LEFT: 'Lên nhánh trái',
  RAMP_RIGHT: 'Lên nhánh phải',
  FORK_LEFT: 'Nhánh trái',
  FORK_RIGHT: 'Nhánh phải',
  MERGE: 'Nhập làn',
  NAME_CHANGE: 'Đi thẳng',
  ARRIVE: 'Đến đích',
};

function corsHeaders(env) {
  return {
    'Access-Control-Allow-Origin': env.ALLOWED_ORIGINS || '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, X-App-Token',
  };
}

function jsonResponse(data, status = 200, env = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...corsHeaders(env),
    },
  });
}

function todayKey() {
  return new Date().toISOString().slice(0, 10);
}

/**
 * Hard daily per-IP rate limit (uses KV if bound, falls back to per-isolate memory).
 */
export async function checkRateLimit(env, ip, bucket, limit) {
  const key = `rl:${todayKey()}:${bucket}:${ip}`;
  if (env.RATE_LIMIT_KV) {
    const current = parseInt((await env.RATE_LIMIT_KV.get(key)) || '0', 10);
    if (current >= limit) {
      return { allowed: false, remaining: 0, limit };
    }
    await env.RATE_LIMIT_KV.put(key, String(current + 1), { expirationTtl: 86400 });
    return { allowed: true, remaining: limit - current - 1, limit };
  }

  // Fallback in-memory counter per edge isolate
  const entry = MEMORY_LIMITER.get(key) || 0;
  if (entry >= limit) {
    return { allowed: false, remaining: 0, limit };
  }
  MEMORY_LIMITER.set(key, entry + 1);
  if (MEMORY_LIMITER.size > 5000) {
    // Prune stale days to avoid unbounded memory growth
    const prefix = `rl:${todayKey()}:`;
    for (const k of MEMORY_LIMITER.keys()) {
      if (!k.startsWith(prefix)) MEMORY_LIMITER.delete(k);
    }
  }
  return { allowed: true, remaining: limit - entry - 1, limit };
}

export function extractShortLabelVi(maneuver, instruction = '') {
  const upper = (maneuver || 'STRAIGHT').toUpperCase();
  if (upper.startsWith('ROUNDABOUT')) {
    const match = instruction.match(/lối ra thứ\s*(\d+)|exit\s*(\d+)/i);
    if (match) {
      const n = match[1] || match[2];
      return `Vòng xuyến ${n}`;
    }
    return 'Vòng xuyến';
  }
  return MANEUVER_LABELS_VI[upper] || 'Đi thẳng';
}

export function extractStreetNameVi(instruction = '') {
  if (!instruction) return '';
  const cleaned = instruction.replace(/\s+/g, ' ').trim();
  const patterns = [
    /(?:vào|theo|trên|qua|tới)\s+([^.,(\n]+)/i,
    /(?:onto|toward|on)\s+([^.,(\n]+)/i,
  ];
  for (const re of patterns) {
    const m = cleaned.match(re);
    if (m && m[1]) {
      return m[1].trim();
    }
  }
  return cleaned.length > 28 ? `${cleaned.slice(0, 27)}…` : cleaned;
}

export function parseDurationSeconds(durationStr) {
  if (!durationStr) return 0;
  const m = String(durationStr).match(/^(\d+(?:\.\d+)?)s$/);
  return m ? Math.round(parseFloat(m[1])) : 0;
}

export function normalizeRouteResponse(googleJson, requestedMode = 'TWO_WHEELER') {
  const route = googleJson?.routes?.[0];
  if (!route) {
    throw new Error('Không tìm thấy tuyến đường phù hợp.');
  }
  const leg = route.legs?.[0] || {};
  const rawSteps = Array.isArray(leg.steps) ? leg.steps : [];

  const steps = rawSteps.map((s, idx) => {
    const nav = s.navigationInstruction || {};
    const maneuver = nav.maneuver || (idx === 0 ? 'DEPART' : 'STRAIGHT');
    const instruction = nav.instructions || extractShortLabelVi(maneuver);
    return {
      index: idx,
      maneuver,
      instruction,
      shortLabel: extractShortLabelVi(maneuver, instruction),
      streetName: extractStreetNameVi(instruction),
      distanceMeters: s.distanceMeters || 0,
      startLat: s.startLocation?.latLng?.latitude ?? 0,
      startLng: s.startLocation?.latLng?.longitude ?? 0,
      endLat: s.endLocation?.latLng?.latitude ?? 0,
      endLng: s.endLocation?.latLng?.longitude ?? 0,
      encodedPolyline: s.polyline?.encodedPolyline || '',
    };
  });

  // Ensure terminal ARRIVE step for crisp HUD finish state
  if (steps.length > 0 && steps[steps.length - 1].maneuver !== 'ARRIVE') {
    const last = steps[steps.length - 1];
    steps.push({
      index: steps.length,
      maneuver: 'ARRIVE',
      instruction: 'Đã đến điểm đích',
      shortLabel: 'Đến đích',
      streetName: last.streetName || 'Điểm đến',
      distanceMeters: 0,
      startLat: last.endLat,
      startLng: last.endLng,
      endLat: last.endLat,
      endLng: last.endLng,
      encodedPolyline: '',
    });
  }

  const alternatives = (googleJson?.routes || []).slice(1, 3).map((alt) => {
    const altLeg = alt.legs?.[0] || {};
    return {
      distanceMeters: alt.distanceMeters || altLeg.distanceMeters || 0,
      durationSeconds: parseDurationSeconds(alt.duration || altLeg.duration),
      encodedPolyline: alt.polyline?.encodedPolyline || '',
      travelMode: requestedMode,
      steps: [],
    };
  });

  return {
    distanceMeters: route.distanceMeters || leg.distanceMeters || 0,
    durationSeconds: parseDurationSeconds(route.duration || leg.duration),
    encodedPolyline: route.polyline?.encodedPolyline || '',
    travelMode: requestedMode,
    steps,
    alternatives,
  };
}

function parseDirectCoords(q) {
  const m = q.match(/(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{1,3}\.\d{3,})/);
  if (!m) return null;
  const lat = parseFloat(m[1]);
  const lng = parseFloat(m[2]);
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return { lat, lng };
}

async function handleSearch(url, env, fetchImpl) {
  const q = (url.searchParams.get('q') || '').trim();
  if (q.length < 2) {
    return jsonResponse({ error: 'Từ khóa tìm kiếm tối thiểu 2 ký tự.' }, 400, env);
  }

  // Direct coordinate input support (e.g. "21.0285, 105.8542")
  const coords = parseDirectCoords(q);
  if (coords) {
    return jsonResponse(
      {
        results: [
          {
            name: `Tọa độ ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}`,
            address: 'Vị trí tọa độ trực tiếp',
            lat: coords.lat,
            lng: coords.lng,
            placeId: `coords:${coords.lat},${coords.lng}`,
          },
        ],
      },
      200,
      env
    );
  }

  const lat = parseFloat(url.searchParams.get('lat') || '');
  const lng = parseFloat(url.searchParams.get('lng') || '');

  const body = {
    textQuery: q,
    languageCode: 'vi',
    regionCode: 'VN',
    maxResultCount: 6,
  };

  if (Number.isFinite(lat) && Number.isFinite(lng)) {
    body.locationBias = {
      circle: {
        center: { latitude: lat, longitude: lng },
        radius: 25000.0,
      },
    };
  }

  const resp = await fetchImpl('https://places.googleapis.com/v1/places:searchText', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': env.GOOGLE_MAPS_API_KEY,
      'X-Goog-FieldMask': 'places.id,places.displayName,places.formattedAddress,places.location',
    },
    body: JSON.stringify(body),
  });

  if (!resp.ok) {
    const errText = await resp.text();
    return jsonResponse(
      { error: 'Google Places API trả về lỗi.', status: resp.status, detail: errText.slice(0, 300) },
      502,
      env
    );
  }

  const data = await resp.json();
  const results = (data.places || [])
    .filter((p) => p.location)
    .map((p) => ({
      name: p.displayName?.text || p.formattedAddress || 'Địa điểm',
      address: p.formattedAddress || '',
      lat: p.location.latitude,
      lng: p.location.longitude,
      placeId: p.id || '',
    }));

  return jsonResponse({ results }, 200, env);
}

async function handleRoute(request, env, fetchImpl) {
  let payload;
  try {
    payload = await request.json();
  } catch {
    return jsonResponse({ error: 'JSON body không hợp lệ.' }, 400, env);
  }

  const o = payload?.origin;
  const d = payload?.destination;
  if (!o || !d || !Number.isFinite(o.lat) || !Number.isFinite(o.lng) || !Number.isFinite(d.lat) || !Number.isFinite(d.lng)) {
    return jsonResponse({ error: 'Thiếu tọa độ origin hoặc destination.' }, 400, env);
  }

  const requestedMode = payload.travelMode === 'DRIVE' ? 'DRIVE' : 'TWO_WHEELER';

  const requestRoute = async (travelMode) => {
    const body = {
      origin: { location: { latLng: { latitude: o.lat, longitude: o.lng } } },
      destination: { location: { latLng: { latitude: d.lat, longitude: d.lng } } },
      travelMode,
      ...(travelMode === 'TWO_WHEELER' ? { routeModifiers: { avoidHighways: true } } : {}),
      routingPreference: 'TRAFFIC_UNAWARE', // Keeps usage inside Essentials 10,000 free calls/month
      computeAlternativeRoutes: true,
      languageCode: 'vi',
      units: 'METRIC',
    };
    return fetchImpl('https://routes.googleapis.com/directions/v2:computeRoutes', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': env.GOOGLE_MAPS_API_KEY,
        'X-Goog-FieldMask': [
          'routes.duration',
          'routes.distanceMeters',
          'routes.polyline.encodedPolyline',
          'routes.legs.distanceMeters',
          'routes.legs.duration',
          'routes.legs.steps.distanceMeters',
          'routes.legs.steps.navigationInstruction',
          'routes.legs.steps.startLocation',
          'routes.legs.steps.endLocation',
          'routes.legs.steps.polyline.encodedPolyline',
        ].join(','),
      },
      body: JSON.stringify(body),
    });
  };

  let activeMode = requestedMode;
  let resp = await requestRoute(activeMode);

  // If TWO_WHEELER is unavailable in a region, transparently fall back to DRIVE
  if (!resp.ok && activeMode === 'TWO_WHEELER') {
    activeMode = 'DRIVE';
    resp = await requestRoute(activeMode);
  }

  if (!resp.ok) {
    const errText = await resp.text();
    return jsonResponse(
      { error: 'Google Routes API trả về lỗi.', status: resp.status, detail: errText.slice(0, 300) },
      502,
      env
    );
  }

  const googleJson = await resp.json();
  try {
    const normalized = normalizeRouteResponse(googleJson, activeMode);
    return jsonResponse(normalized, 200, env);
  } catch (err) {
    return jsonResponse({ error: err.message }, 404, env);
  }
}

export function createHandler(fetchImpl = fetch) {
  return {
    async fetch(request, env) {
      if (request.method === 'OPTIONS') {
        return new Response(null, { status: 204, headers: corsHeaders(env) });
      }

      const url = new URL(request.url);
      if (url.pathname === '/health') {
        return jsonResponse(
          {
            ok: true,
            service: 'eink-nav-proxy',
            hasApiKey: Boolean(env.GOOGLE_MAPS_API_KEY),
            hasTokenGuard: Boolean(env.APP_TOKEN),
          },
          200,
          env
        );
      }

      // Enforce X-App-Token when APP_TOKEN secret is configured
      if (env.APP_TOKEN) {
        const provided = request.headers.get('X-App-Token') || '';
        if (provided !== env.APP_TOKEN) {
          return jsonResponse({ error: 'Unauthorized: X-App-Token không hợp lệ.' }, 401, env);
        }
      }

      if (!env.GOOGLE_MAPS_API_KEY) {
        return jsonResponse(
          { error: 'Worker chưa cấu hình GOOGLE_MAPS_API_KEY (chạy wrangler secret put GOOGLE_MAPS_API_KEY).' },
          500,
          env
        );
      }

      const clientIp =
        request.headers.get('CF-Connecting-IP') ||
        request.headers.get('X-Forwarded-For')?.split(',')[0]?.trim() ||
        'unknown';

      if (request.method === 'GET' && url.pathname === '/search') {
        const limit = parseInt(env.DAILY_SEARCH_LIMIT || '60', 10);
        const rl = await checkRateLimit(env, clientIp, 'search', limit);
        if (!rl.allowed) {
          return jsonResponse({ error: 'Vượt giới hạn tìm kiếm trong ngày.' }, 429, env);
        }
        return handleSearch(url, env, fetchImpl);
      }

      if (request.method === 'POST' && url.pathname === '/route') {
        const limit = parseInt(env.DAILY_ROUTE_LIMIT || '30', 10);
        const rl = await checkRateLimit(env, clientIp, 'route', limit);
        if (!rl.allowed) {
          return jsonResponse({ error: 'Vượt giới hạn tính tuyến trong ngày.' }, 429, env);
        }
        return handleRoute(request, env, fetchImpl);
      }

      return jsonResponse({ error: 'Endpoint không tồn tại. Dùng GET /search hoặc POST /route.' }, 404, env);
    },
  };
}

export default createHandler();
