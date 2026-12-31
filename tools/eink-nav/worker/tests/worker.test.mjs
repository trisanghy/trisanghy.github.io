import test from 'node:test';
import assert from 'node:assert/strict';
import { createHandler, extractShortLabelVi, normalizeRouteResponse } from '../src/index.js';

const mockGooglePlaces = {
  places: [
    {
      id: 'ChIJ123',
      displayName: { text: 'Hồ Hoàn Kiếm' },
      formattedAddress: 'Hàng Trống, Hoàn Kiếm, Hà Nội',
      location: { latitude: 21.0285, longitude: 105.8542 },
    },
  ],
};

const mockGoogleRoutes = {
  routes: [
    {
      distanceMeters: 1540,
      duration: '310s',
      polyline: { encodedPolyline: '_p~iF~ps|U_ulLnnqC' },
      legs: [
        {
          steps: [
            {
              distanceMeters: 420,
              navigationInstruction: {
                maneuver: 'TURN_RIGHT',
                instructions: 'Rẽ phải vào Phố Tràng Tiền',
              },
              startLocation: { latLng: { latitude: 21.0285, longitude: 105.8542 } },
              endLocation: { latLng: { latitude: 21.0249, longitude: 105.8569 } },
              polyline: { encodedPolyline: '_p~iF~ps|U' },
            },
          ],
        },
      ],
    },
  ],
};

test('Worker enforces X-App-Token and serves /search + /route', async () => {
  const fakeFetch = async (url) => {
    if (String(url).includes('places:searchText')) {
      return new Response(JSON.stringify(mockGooglePlaces), { status: 200 });
    }
    if (String(url).includes('computeRoutes')) {
      return new Response(JSON.stringify(mockGoogleRoutes), { status: 200 });
    }
    return new Response('not found', { status: 404 });
  };

  const handler = createHandler(fakeFetch);
  const env = {
    GOOGLE_MAPS_API_KEY: 'test-key',
    APP_TOKEN: 'secret-token',
    DAILY_SEARCH_LIMIT: '2',
    DAILY_ROUTE_LIMIT: '2',
  };

  // Missing token -> 401
  const unauth = await handler.fetch(new Request('https://proxy.test/search?q=Ho+Guom'), env);
  assert.equal(unauth.status, 401);

  // Valid search -> 200
  const searchResp = await handler.fetch(
    new Request('https://proxy.test/search?q=Ho+Guom&lat=21.0285&lng=105.8542', {
      headers: { 'X-App-Token': 'secret-token', 'CF-Connecting-IP': '1.2.3.4' },
    }),
    env
  );
  assert.equal(searchResp.status, 200);
  const searchJson = await searchResp.json();
  assert.equal(searchJson.results[0].name, 'Hồ Hoàn Kiếm');

  // Valid route -> 200 + terminal ARRIVE step appended
  const routeResp = await handler.fetch(
    new Request('https://proxy.test/route', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-App-Token': 'secret-token',
        'CF-Connecting-IP': '1.2.3.4',
      },
      body: JSON.stringify({
        origin: { lat: 21.0285, lng: 105.8542 },
        destination: { lat: 21.0249, lng: 105.8569 },
        travelMode: 'TWO_WHEELER',
      }),
    }),
    env
  );
  assert.equal(routeResp.status, 200);
  const routeJson = await routeResp.json();
  assert.equal(routeJson.distanceMeters, 1540);
  assert.equal(routeJson.steps.length, 2);
  assert.equal(routeJson.steps[0].shortLabel, 'Rẽ phải');
  assert.equal(routeJson.steps[0].streetName, 'Phố Tràng Tiền');
  assert.equal(routeJson.steps[1].maneuver, 'ARRIVE');

  // Rate limit enforcement (3rd search exceeds DAILY_SEARCH_LIMIT=2)
  await handler.fetch(
    new Request('https://proxy.test/search?q=Test2', {
      headers: { 'X-App-Token': 'secret-token', 'CF-Connecting-IP': '1.2.3.4' },
    }),
    env
  );
  const blocked = await handler.fetch(
    new Request('https://proxy.test/search?q=Test3', {
      headers: { 'X-App-Token': 'secret-token', 'CF-Connecting-IP': '1.2.3.4' },
    }),
    env
  );
  assert.equal(blocked.status, 429);
});

test('Vietnamese maneuver label extraction handles roundabouts', () => {
  assert.equal(extractShortLabelVi('ROUNDABOUT_RIGHT', 'Đi vào vòng xuyến theo lối ra thứ 2'), 'Vòng xuyến 2');
  assert.equal(extractShortLabelVi('TURN_LEFT', ''), 'Rẽ trái');
  const norm = normalizeRouteResponse(mockGoogleRoutes, 'TWO_WHEELER');
  assert.equal(norm.durationSeconds, 310);
});
