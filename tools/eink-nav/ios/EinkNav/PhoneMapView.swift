import SwiftUI
import WebKit

struct PhoneNavMapView: UIViewRepresentable {
    let isNavigating: Bool
    let route: NavRoute?
    let frame: NavFrameState
    let isDark: Bool
    let mapLyrs: String
    var mapEngine: String = "google"
    var showRoadSigns: Bool = true
    let pinMode: Bool
    let zoomTrigger: Int
    let zoomDelta: Int
    let recenterTrigger: Int
    var northUpTrigger: Int = 0
    let fitTrigger: Int
    var onPickPin: (Double, Double) -> Void
    var onPinCenterMoved: (Double, Double) -> Void
    var onSelectAltRoute: (Int) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPickPin: onPickPin, onPinCenterMoved: onPinCenterMoved, onSelectAltRoute: onSelectAltRoute)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(context.coordinator, name: "iosMap")
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.navigationDelegate = context.coordinator
        context.coordinator.webView = wv
        wv.loadHTMLString(Self.mapHtml, baseURL: URL(string: "https://unpkg.com"))
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        context.coordinator.onPickPin = onPickPin
        context.coordinator.onPinCenterMoved = onPinCenterMoved
        context.coordinator.onSelectAltRoute = onSelectAltRoute
        context.coordinator.pushState(
            isNavigating: isNavigating,
            route: route,
            frame: frame,
            isDark: isDark,
            mapLyrs: mapLyrs,
            mapEngine: mapEngine,
            showRoadSigns: showRoadSigns,
            pinMode: pinMode,
            zoomTrigger: zoomTrigger,
            zoomDelta: zoomDelta,
            recenterTrigger: recenterTrigger,
            northUpTrigger: northUpTrigger,
            fitTrigger: fitTrigger
        )
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var onPickPin: (Double, Double) -> Void
        var onPinCenterMoved: (Double, Double) -> Void
        var onSelectAltRoute: (Int) -> Void
        private var mapReady = false
        private var lastRouteKey = ""
        private var lastDark: Bool? = nil
        private var lastMapLyrs: String? = nil
        private var lastMapEngine: String? = nil
        private var lastShowRoadSigns: Bool? = nil
        private var lastPinMode: Bool? = nil
        private var lastZoomTrig = 0
        private var lastRecenterTrig = 0
        private var lastNorthUpTrig = 0
        private var lastFitTrig = 0

        init(onPickPin: @escaping (Double, Double) -> Void, onPinCenterMoved: @escaping (Double, Double) -> Void, onSelectAltRoute: @escaping (Int) -> Void) {
            self.onPickPin = onPickPin
            self.onPinCenterMoved = onPinCenterMoved
            self.onSelectAltRoute = onSelectAltRoute
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            mapReady = true
            let applyInitial = { [weak webView, weak self] in
                guard let wv = webView, let self = self else { return }
                if let d = self.lastDark {
                    wv.evaluateJavaScript("window.setDarkMode && window.setDarkMode(\(d));")
                }
                if let l = self.lastMapLyrs {
                    wv.evaluateJavaScript("window.setMapLayer && window.setMapLayer('\(l)');")
                }
                if let eng = self.lastMapEngine {
                    wv.evaluateJavaScript("window.setMapEngine && window.setMapEngine('\(eng)');")
                }
                if let sr = self.lastShowRoadSigns {
                    wv.evaluateJavaScript("window.setShowRoadSigns && window.setShowRoadSigns(\(sr));")
                }
                if let p = self.lastPinMode {
                    wv.evaluateJavaScript("window.setPinMode && window.setPinMode(\(p));")
                }
            }
            applyInitial()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: applyInitial)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }
            if type == "selectAlt", let idx = dict["index"] as? Int {
                DispatchQueue.main.async { self.onSelectAltRoute(idx) }
                return
            }
            guard let lat = dict["lat"] as? Double,
                  let lng = dict["lng"] as? Double else { return }
            DispatchQueue.main.async {
                if type == "pick" {
                    self.onPickPin(lat, lng)
                } else if type == "center" {
                    self.onPinCenterMoved(lat, lng)
                }
            }
        }

        func pushState(
            isNavigating: Bool,
            route: NavRoute?,
            frame: NavFrameState,
            isDark: Bool,
            mapLyrs: String,
            mapEngine: String,
            showRoadSigns: Bool,
            pinMode: Bool,
            zoomTrigger: Int,
            zoomDelta: Int,
            recenterTrigger: Int,
            northUpTrigger: Int,
            fitTrigger: Int
        ) {
            guard let wv = webView else { return }
            if lastDark != isDark {
                lastDark = isDark
                if mapReady { wv.evaluateJavaScript("window.setDarkMode && window.setDarkMode(\(isDark));") }
            }
            if lastMapLyrs != mapLyrs {
                lastMapLyrs = mapLyrs
                if mapReady { wv.evaluateJavaScript("window.setMapLayer && window.setMapLayer('\(mapLyrs)');") }
            }
            if lastMapEngine != mapEngine {
                lastMapEngine = mapEngine
                if mapReady { wv.evaluateJavaScript("window.setMapEngine && window.setMapEngine('\(mapEngine)');") }
            }
            if lastShowRoadSigns != showRoadSigns {
                lastShowRoadSigns = showRoadSigns
                if mapReady { wv.evaluateJavaScript("window.setShowRoadSigns && window.setShowRoadSigns(\(showRoadSigns));") }
            }
            if lastPinMode != pinMode {
                lastPinMode = pinMode
                if mapReady { wv.evaluateJavaScript("window.setPinMode && window.setPinMode(\(pinMode));") }
            }
            guard mapReady else { return }

            if zoomTrigger != lastZoomTrig {
                lastZoomTrig = zoomTrigger
                wv.evaluateJavaScript(zoomDelta > 0 ? "map.zoomIn();" : "map.zoomOut();")
            }
            if recenterTrigger != lastRecenterTrig {
                lastRecenterTrig = recenterTrigger
                wv.evaluateJavaScript("window.recenterVehicle && window.recenterVehicle();")
            }
            if northUpTrigger != lastNorthUpTrig {
                lastNorthUpTrig = northUpTrigger
                wv.evaluateJavaScript("window.locateNorthUp && window.locateNorthUp();")
            }
            if fitTrigger != lastFitTrig {
                lastFitTrig = fitTrigger
                wv.evaluateJavaScript("window.fitRoute && window.fitRoute();")
            }

            let rKey = route.map { "\($0.destinationName)|\($0.polyline.count)|\($0.distanceMeters)|\($0.alternatives.count)" } ?? ""
            if rKey != lastRouteKey {
                lastRouteKey = rKey
                if let r = route, !r.polyline.isEmpty {
                    let pts = decimate(r.polyline)
                    let coords = pts.map { "[\($0.lat),\($0.lng)]" }.joined(separator: ",")
                    let altItems: [String] = r.alternatives.enumerated().compactMap { (idx, alt) in
                        guard alt.polyline.count >= 2 else { return nil }
                        let aPts = decimate(alt.polyline)
                        let aCoords = aPts.map { "[\($0.lat),\($0.lng)]" }.joined(separator: ",")
                        let mins = max(1, (alt.durationSeconds + 30) / 60)
                        let lbl = mins >= 60 ? "\(mins / 60)g\(mins % 60)p" : "\(mins) phút"
                        return "{\"index\":\(idx),\"label\":\"\(lbl)\",\"pts\":[\(aCoords)]}"
                    }
                    let mainMins = max(1, (r.durationSeconds + 30) / 60)
                    let mainLbl = mainMins >= 60 ? "\(mainMins / 60)g\(mainMins % 60)p" : "\(mainMins) phút"
                    let altsJson = "[\(altItems.joined(separator: ","))]"
                    wv.evaluateJavaScript("window.setRoute && window.setRoute([\(coords)], \(altsJson), '\(mainLbl)');")
                } else {
                    wv.evaluateJavaScript("window.setRoute && window.setRoute([], [], '');")
                }
            }

            wv.evaluateJavaScript("window.updateVehicle && window.updateVehicle(\(frame.currentPos.lat),\(frame.currentPos.lng),\(frame.bearingDeg),\(isNavigating ? "true" : "false"));")
        }

        private func decimate(_ pts: [LatLng]) -> [LatLng] {
            if pts.count <= 4000 { return pts }
            var out = Array(pts.prefix(500))
            let tail = Array(pts.dropFirst(500))
            let step = max(1, tail.count / 3400)
            for i in stride(from: 0, to: tail.count, by: step) { out.append(tail[i]) }
            if let last = pts.last, out.last != last { out.append(last) }
            return out
        }
    }

    private static let mapHtml = """
    <!doctype html>
    <html><head>
      <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
      <link rel="stylesheet" href="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css" />
      <script src="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js"></script>
      <style>
        html, body { margin:0; padding:0; width:100%; height:100%; overflow:hidden; background:#f1f3f4; font-family:-apple-system,sans-serif; }
        body.dark { background:#181a1f; }
        #map { position:fixed; inset:0; width:100%; height:100%; }
        .maplibregl-ctrl-attrib, .maplibregl-ctrl-logo { display:none !important; }
        .maplibregl-popup-content { border-radius:16px !important; padding:12px 14px !important; box-shadow:0 8px 24px rgba(0,0,0,0.24) !important; border:1px solid rgba(0,0,0,0.08); }
        .maplibregl-popup-close-button { font-size:16px; color:#5F6368; width:24px; height:24px; line-height:22px; top:8px; right:8px; border-radius:50%; padding:0; }
        body.dark .maplibregl-popup-content { background:#1f2227 !important; color:#f1f3f4; border-color:rgba(255,255,255,0.12); box-shadow:0 8px 24px rgba(0,0,0,0.45) !important; }
        body.dark .maplibregl-popup-close-button { color:#bdc1c6; }
        .maplibregl-popup-tip { display:none !important; }
        body.dark .tap-coord { color:#bdc1c6; }
        .veh-wrap { width:34px; height:34px; display:flex; align-items:center; justify-content:center; pointer-events:none; }
        .veh-arrow { width:28px; height:28px; filter:drop-shadow(0 2px 4px rgba(0,0,0,0.35)); }
        .tap-btn { background:#1A73E8; color:#fff; border:none; border-radius:20px; padding:9px 14px; font-weight:600; font-size:13px; cursor:pointer; width:100%; margin-top:8px; box-shadow:0 2px 6px rgba(26,115,232,0.35); }
        .tap-coord { font-size:12px; color:#5F6368; margin-bottom:2px; padding-right:22px; line-height:1.35; }
        .alt-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:rgba(255,255,255,0.97); color:#1F1F1F; border:1.5px solid #9AA0A6; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.28); cursor:pointer; }
        body.dark .alt-badge { background:rgba(31,34,39,0.96); color:#F1F3F4; border-color:#5F6368; }
        .main-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:#1A73E8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.32); pointer-events:none; }
        .sign-spd { width:24px; height:24px; border-radius:50%; background:#FFFFFF; border:2.5px solid #D93025; color:#111111; font-size:10px; font-weight:800; display:flex; align-items:center; justify-content:center; box-shadow:0 2px 6px rgba(0,0,0,0.32); pointer-events:none; }
        .sign-cam { background:#D93025; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:8px; padding:2px 5px; font-size:9px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.35); pointer-events:none; }
        .sign-etc { background:#1A73E8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:5px; padding:1px 4px; font-size:9px; font-weight:800; letter-spacing:0.3px; box-shadow:0 2px 5px rgba(0,0,0,0.32); pointer-events:none; }
        .sign-fuel { background:#F59E0B; color:#111111; border:1.5px solid #FFFFFF; border-radius:6px; padding:1px 4px; font-size:9px; font-weight:800; box-shadow:0 2px 5px rgba(0,0,0,0.3); pointer-events:none; }
        .sign-kdc { background:#1D4ED8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:4px; padding:1px 4px; font-size:8px; font-weight:800; box-shadow:0 2px 5px rgba(0,0,0,0.3); pointer-events:none; }
      </style>
    </head>
    <body><div id="map"></div>
    <script>
      const STYLE_LIGHT = 'https://tiles.openfreemap.org/styles/liberty';
      const STYLE_DARK = 'https://tiles.openfreemap.org/styles/dark';
      let currentLyrs = 'm', currentDark = false, currentEngine = 'google';
      let lastBearing = 0, lastIsNav = false;
      let follow = true, rotateWithBearing = false, pinMode = false;
      let lastPos = [21.0285, 105.8542]; // [lat, lng]
      let droppedPin = null, activePopup = null, badgeMarkers = [], destMarker = null, pendingRoute = null, pendingFitAfterStyle = false, styleReady = false;

      if (typeof maplibregl.addProtocol === 'function') {
        try {
          maplibregl.addProtocol('gmapdark', async (params) => {
            const realUrl = params.url.replace('gmapdark://', 'https://');
            const resp = await fetch(realUrl);
            const blob = await resp.blob();
            const bmp = await createImageBitmap(blob);
            const cv = document.createElement('canvas');
            cv.width = bmp.width;
            cv.height = bmp.height;
            const ctx = cv.getContext('2d');
            ctx.drawImage(bmp, 0, 0);
            if (typeof bmp.close === 'function') bmp.close();
            try {
              const imgData = ctx.getImageData(0, 0, cv.width, cv.height);
              const d = imgData.data;
              for (let i = 0; i < d.length; i += 4) {
                const r = 255 - d[i], g = 255 - d[i + 1], b = 255 - d[i + 2];
                let nr = -0.574 * r + 1.430 * g + 0.144 * b;
                let ng =  0.426 * r + 0.430 * g + 0.144 * b;
                let nb =  0.426 * r + 1.430 * g - 0.856 * b;
                nr = (nr * 0.92 - 127.5) * 0.92 + 127.5;
                ng = (ng * 0.92 - 127.5) * 0.92 + 127.5;
                nb = (nb * 0.92 - 127.5) * 0.92 + 127.5;
                d[i] = nr < 0 ? 0 : (nr > 255 ? 255 : nr);
                d[i + 1] = ng < 0 ? 0 : (ng > 255 ? 255 : ng);
                d[i + 2] = nb < 0 ? 0 : (nb > 255 ? 255 : nb);
              }
              ctx.putImageData(imgData, 0, 0);
            } catch (_pixErr) {}
            const outBlob = await new Promise(res => cv.toBlob(res, 'image/png'));
            return { data: await outBlob.arrayBuffer() };
          });
        } catch (_e) {}
      }

      function makeGoogleStyle(lyrs, isDark) {
        const safeLyrs = encodeURIComponent(lyrs || 'm');
        const useDarkProto = isDark && String(lyrs || 'm').charAt(0) === 'm';
        const tileUrl = (useDarkProto ? 'gmapdark://' : 'https://') + 'mt1.google.com/vt/lyrs=' + safeLyrs + '&x={x}&y={y}&z={z}&hl=vi';
        return {
          version: 8,
          sources: {
            gmap: {
              type: 'raster',
              tiles: [tileUrl],
              tileSize: 256,
              maxzoom: 20
            }
          },
          layers: [{ id: 'gmap-layer', type: 'raster', source: 'gmap' }]
        };
      }

      function getTargetStyleSpec() {
        const lyrs = currentLyrs || 'm';
        if (currentEngine === 'vector' && lyrs === 'm') {
          return { key: 'vector:' + (currentDark ? 'dark' : 'light'), spec: currentDark ? STYLE_DARK : STYLE_LIGHT };
        }
        return { key: 'google:' + lyrs + ':' + (currentDark ? '1' : '0'), spec: makeGoogleStyle(lyrs, currentDark) };
      }

      const initStyle = getTargetStyleSpec();
      const map = new maplibregl.Map({
        container: 'map',
        style: initStyle.spec,
        center: [lastPos[1], lastPos[0]],
        zoom: 15,
        attributionControl: false
      });
      map._currentStyleKey = initStyle.key;

      const vehEl = document.createElement('div');
      vehEl.className = 'veh-wrap';
      vehEl.innerHTML = '<svg id="vehSvg" class="veh-arrow" viewBox="0 0 36 36"><circle cx="18" cy="18" r="14" fill="#fff" stroke="#1A73E8" stroke-width="2.5"/><path d="M18 6 L25 25 L18 20.5 L11 25 Z" fill="#1A73E8"/></svg>';
      const vehMarker = new maplibregl.Marker({ element: vehEl, anchor: 'center' })
        .setLngLat([lastPos[1], lastPos[0]])
        .addTo(map);

      function updateArrowRotation() {
        const el = document.getElementById('vehSvg');
        if (el) el.style.transform = 'rotate(' + (lastBearing - map.getBearing()).toFixed(1) + 'deg)';
      }
      map.on('rotate', updateArrowRotation);

      function ensureCustomLayers() {
        if (!map.getSource('alt-src')) {
          map.addSource('alt-src', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
          map.addLayer({ id:'alt-hit', type:'line', source:'alt-src', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#5F6368', 'line-width':34, 'line-opacity':0.01 } });
          map.addLayer({ id:'alt-out', type:'line', source:'alt-src', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#5F6368', 'line-width':7, 'line-opacity':0.45 } });
          map.addLayer({ id:'alt-in', type:'line', source:'alt-src', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#9AA0A6', 'line-width':4.5, 'line-opacity':0.85 } });
        }
        if (!map.getSource('route-src')) {
          map.addSource('route-src', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
          map.addLayer({ id:'route-out', type:'line', source:'route-src', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#174EA6', 'line-width':9, 'line-opacity':0.88 } });
          map.addLayer({ id:'route-in', type:'line', source:'route-src', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#4285F4', 'line-width':5.5, 'line-opacity':1 } });
        }
      }

      function clearBadges() { badgeMarkers.forEach(m => m.remove()); badgeMarkers = []; }
      function clearDroppedPin() {
        if (activePopup) { activePopup.remove(); activePopup = null; }
        if (droppedPin) { droppedPin.remove(); droppedPin = null; }
      }

      function getSafeFitPadding() {
        const h = (map.getContainer() && map.getContainer().clientHeight) || window.innerHeight || 720;
        const w = (map.getContainer() && map.getContainer().clientWidth) || window.innerWidth || 360;
        const top = Math.min(Math.max(150, Math.round(h * 0.20)), Math.round(h * 0.30));
        const bottom = Math.min(Math.max(220, Math.round(h * 0.30)), Math.round(h * 0.38));
        const left = Math.max(44, Math.round(w * 0.12));
        const right = Math.max(72, Math.round(w * 0.19));
        return { top, bottom, left, right };
      }

      function fitAllRouteBounds(routeObj) {
        const r = routeObj || pendingRoute;
        if (!r || !r.coords || r.coords.length < 2) return;
        follow = false;
        rotateWithBearing = false;
        if (typeof map.stop === 'function') map.stop();
        if (typeof map.resize === 'function') map.resize();
        const bounds = new maplibregl.LngLatBounds([r.coords[0][1], r.coords[0][0]], [r.coords[0][1], r.coords[0][0]]);
        r.coords.forEach(p => { if (p && p.length >= 2) bounds.extend([p[1], p[0]]); });
        if (Array.isArray(r.alts)) {
          r.alts.forEach(alt => {
            if (alt && Array.isArray(alt.pts)) {
              alt.pts.forEach(p => { if (p && p.length >= 2) bounds.extend([p[1], p[0]]); });
            }
          });
        }
        const pad = getSafeFitPadding();
        const cam = typeof map.cameraForBounds === 'function'
          ? map.cameraForBounds(bounds, { padding: pad, maxZoom: 16.5, bearing: 0 })
          : null;
        if (cam && cam.center) {
          const targetZoom = Math.min(16.5, Math.max(3, (cam.zoom || 15) - 0.35));
          map.jumpTo({ center: cam.center, zoom: targetZoom, bearing: 0, pitch: 0 });
        } else {
          map.fitBounds(bounds, { padding: pad, maxZoom: 16.5, bearing: 0, duration: 0, animate: false });
        }
        updateArrowRotation();
      }

      function drawPendingRoute(fit) {
        if (!styleReady || !pendingRoute) return;
        ensureCustomLayers();
        clearBadges();
        if (destMarker) { destMarker.remove(); destMarker = null; }
        const { coords, alts, mainLabel } = pendingRoute;
        if (!coords || coords.length < 2) {
          map.getSource('route-src').setData({ type:'FeatureCollection', features:[] });
          map.getSource('alt-src').setData({ type:'FeatureCollection', features:[] });
          return;
        }
        const mainCoords = coords.map(p => [p[1], p[0]]);
        const altFeatures = [];
        const bounds = new maplibregl.LngLatBounds(mainCoords[0], mainCoords[0]);
        mainCoords.forEach(c => bounds.extend(c));
        if (Array.isArray(alts)) {
          alts.forEach((alt, aIdx) => {
            if (!alt || !alt.pts || alt.pts.length < 2) return;
            const aCoords = alt.pts.map(p => [p[1], p[0]]);
            aCoords.forEach(c => bounds.extend(c));
            altFeatures.push({ type:'Feature', properties:{ index:alt.index }, geometry:{ type:'LineString', coordinates:aCoords } });
            const frac = Math.min(0.75, 0.35 + (aIdx % 3) * 0.18);
            const mid = aCoords[Math.floor(aCoords.length * frac)];
            const el = document.createElement('div');
            el.className = 'alt-badge';
            el.textContent = alt.label || '';
            el.onclick = (ev) => {
              if (ev && ev.stopPropagation) ev.stopPropagation();
              window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'selectAlt', index:alt.index });
            };
            badgeMarkers.push(new maplibregl.Marker({ element:el, anchor:'center' }).setLngLat(mid).addTo(map));
          });
        }
        map.getSource('alt-src').setData({ type:'FeatureCollection', features:altFeatures });
        map.getSource('route-src').setData({ type:'FeatureCollection', features:[{ type:'Feature', geometry:{ type:'LineString', coordinates:mainCoords } }] });
        if (mainLabel) {
          const mainMid = mainCoords[Math.floor(mainCoords.length * 0.55)];
          const el = document.createElement('div');
          el.className = 'main-badge';
          el.textContent = mainLabel;
          badgeMarkers.push(new maplibregl.Marker({ element:el, anchor:'center' }).setLngLat(mainMid).addTo(map));
        }
        const dEl = document.createElement('div');
        dEl.style.cssText = 'width:15px;height:15px;border-radius:50%;background:#EA4335;border:2.5px solid #fff;box-shadow:0 2px 5px rgba(0,0,0,0.35);';
        destMarker = new maplibregl.Marker({ element:dEl, anchor:'center' }).setLngLat(mainCoords[mainCoords.length - 1]).addTo(map);
        if (fit) {
          fitAllRouteBounds(pendingRoute);
        }
      }

      function ensureStyleHydrated() {
        try {
          if (!map.getSource('route-src') || !map.getSource('alt-src')) {
            ensureCustomLayers();
          }
          styleReady = true;
          if (pendingRoute) {
            const shouldFit = pendingFitAfterStyle;
            pendingFitAfterStyle = false;
            drawPendingRoute(shouldFit);
          }
          updateArrowRotation();
        } catch (_e) {}
      }

      map.on('style.load', ensureStyleHydrated);
      map.on('styledata', () => {
        if (!map.getSource('route-src')) ensureStyleHydrated();
      });

      function applyBaseStyle() {
        const target = getTargetStyleSpec();
        if (map._currentStyleKey !== target.key) {
          styleReady = false;
          map._currentStyleKey = target.key;
          map.setStyle(target.spec, { diff: false });
          setTimeout(ensureStyleHydrated, 120);
          setTimeout(ensureStyleHydrated, 420);
        }
      }

      window.setMapLayer = function(lyrs) {
        currentLyrs = lyrs || 'm';
        applyBaseStyle();
      };
      window.setMapEngine = function(engine) {
        const next = engine === 'vector' ? 'vector' : 'google';
        currentEngine = next;
        if (next === 'vector') {
          currentLyrs = 'm';
        }
        applyBaseStyle();
      };
      window.setDarkMode = function(d) {
        currentDark = !!d;
        document.body.classList.toggle('dark', currentDark);
        applyBaseStyle();
      };

      let showRoadSigns = true;
      let signMarkers = [];
      let signMemCache = {};
      let signFetchTimer = null;
      let signLastCell = '';
      const SIGN_TTL_MS = 7 * 24 * 60 * 60 * 1000;
      const SIGN_CELL_DEG = 0.025;

      function clearSignMarkers() {
        for (let i = 0; i < signMarkers.length; i++) {
          try { signMarkers[i].remove(); } catch (_e) {}
        }
        signMarkers = [];
      }

      function renderSignsList(items) {
        clearSignMarkers();
        if (!showRoadSigns || map.getZoom() < 12.2 || !items || !items.length) return;
        const seenSpd = {};
        let count = 0;
        for (let i = 0; i < items.length && count < 70; i++) {
          const it = items[i];
          if (it.t === 'spd') {
            const rk = Math.round(it.la * 400) + '_' + Math.round(it.lo * 400);
            if (seenSpd[rk]) continue;
            seenSpd[rk] = true;
          }
          const el = document.createElement('div');
          if (it.t === 'cam') { el.className = 'sign-cam'; el.textContent = 'CAM'; }
          else if (it.t === 'etc') { el.className = 'sign-etc'; el.textContent = 'ETC'; }
          else if (it.t === 'fuel') { el.className = 'sign-fuel'; el.textContent = '⛽'; }
          else if (it.t === 'kdc') { el.className = 'sign-kdc'; el.textContent = it.v || 'KDC'; }
          else { el.className = 'sign-spd'; el.textContent = String(it.v); }
          signMarkers.push(new maplibregl.Marker({ element: el, anchor: 'center' }).setLngLat([it.lo, it.la]).addTo(map));
          count++;
        }
      }

      function parseOverpassSigns(elements) {
        const out = [];
        for (let i = 0; i < elements.length; i++) {
          const el = elements[i];
          const tags = el.tags || {};
          const la = el.lat != null ? el.lat : (el.center ? el.center.lat : null);
          const lo = el.lon != null ? el.lon : (el.center ? el.center.lon : null);
          if (la == null || lo == null) continue;
          if (tags.highway === 'speed_camera' || tags.enforcement) {
            out.push({ t: 'cam', la: la, lo: lo, v: '' });
          } else if (tags.barrier === 'toll_booth') {
            out.push({ t: 'etc', la: la, lo: lo, v: 'ETC' });
          } else if (tags.amenity === 'fuel') {
            out.push({ t: 'fuel', la: la, lo: lo, v: '' });
          } else if (tags.traffic_sign && /R\.?420|CITY_LIMIT/i.test(tags.traffic_sign)) {
            out.push({ t: 'kdc', la: la, lo: lo, v: /421/.test(tags.traffic_sign) ? 'H.KDC' : 'KDC' });
          } else if (tags.maxspeed) {
            const m = String(tags.maxspeed).match(/(\d{2,3})/);
            if (m) {
              const v = parseInt(m[1], 10);
              if (v >= 20 && v <= 120) out.push({ t: 'spd', la: la, lo: lo, v: v });
            }
          }
        }
        return out;
      }

      function fetchSignsForCell(lat, lng) {
        if (!showRoadSigns || map.getZoom() < 12.2) { clearSignMarkers(); return; }
        const clat = Math.floor(lat / SIGN_CELL_DEG);
        const clng = Math.floor(lng / SIGN_CELL_DEG);
        const key = clat + '_' + clng;
        if (signLastCell === key && signMarkers.length > 0) return;
        signLastCell = key;
        const now = Date.now();
        if (signMemCache[key] && (now - signMemCache[key].ts) < SIGN_TTL_MS) {
          renderSignsList(signMemCache[key].items);
          return;
        }
        try {
          const raw = localStorage.getItem('eink_signs_v1_' + key);
          if (raw) {
            const parsed = JSON.parse(raw);
            if (parsed && parsed.items && (now - parsed.ts) < SIGN_TTL_MS) {
              signMemCache[key] = parsed;
              renderSignsList(parsed.items);
              return;
            }
          }
        } catch (_e) {}
        const s = clat * SIGN_CELL_DEG - 0.006;
        const n = (clat + 1) * SIGN_CELL_DEG + 0.006;
        const w = clng * SIGN_CELL_DEG - 0.006;
        const e = (clng + 1) * SIGN_CELL_DEG + 0.006;
        const bbox = s.toFixed(5) + ',' + w.toFixed(5) + ',' + n.toFixed(5) + ',' + e.toFixed(5);
        const q = '[out:json][timeout:6];(node["highway"="speed_camera"](' + bbox + ');node["enforcement"~"^(maxspeed|traffic_signals|red_light)$"](' + bbox + ');node["barrier"="toll_booth"](' + bbox + ');node["amenity"="fuel"](' + bbox + ');node["traffic_sign"~"R\\\\.?42[01]|CITY_LIMIT"](' + bbox + ');way["highway"]["maxspeed"](' + bbox + '););out tags center 90;';
        const body = 'data=' + encodeURIComponent(q);
        const eps = [
          'https://overpass-api.de/api/interpreter',
          'https://overpass.kumi.systems/api/interpreter',
          'https://maps.mail.ru/osm/tools/overpass/api/interpreter'
        ];
        let settled = false;
        eps.forEach(function(ep) {
          fetch(ep, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: body })
            .then(function(r) { return r.ok ? r.json() : null; })
            .then(function(j) {
              if (settled || !j || !j.elements) return;
              settled = true;
              const items = parseOverpassSigns(j.elements);
              const rec = { ts: Date.now(), items: items };
              signMemCache[key] = rec;
              try { localStorage.setItem('eink_signs_v1_' + key, JSON.stringify(rec)); } catch (_e) {}
              if (signLastCell === key) renderSignsList(items);
            })
            .catch(function() {});
        });
      }

      function scheduleSignsRefresh() {
        if (signFetchTimer) clearTimeout(signFetchTimer);
        if (!showRoadSigns || map.getZoom() < 12.2) { clearSignMarkers(); return; }
        signFetchTimer = setTimeout(function() {
          const c = map.getCenter();
          fetchSignsForCell(c.lat, c.lng);
        }, 650);
      }

      window.setShowRoadSigns = function(enabled) {
        showRoadSigns = !!enabled;
        if (!showRoadSigns) {
          clearSignMarkers();
        } else {
          signLastCell = '';
          scheduleSignsRefresh();
        }
      };
      map.on('moveend', scheduleSignsRefresh);
      map.on('zoomend', scheduleSignsRefresh);

      function notifyCenter() {
        const c = map.getCenter();
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'center', lat:c.lat, lng:c.lng });
      }
      function openPinPopup(lng, lat) {
        if (activePopup) { activePopup.remove(); activePopup = null; }
        const html = '<div class="tap-coord">' + lat.toFixed(5) + ', ' + lng.toFixed(5) + ' (kéo ghim để chỉnh)</div>' +
          '<button class="tap-btn" onclick="window.pickPoint(' + lat + ',' + lng + ')">Dẫn đường tới điểm này</button>';
        activePopup = new maplibregl.Popup({ offset:28, closeOnClick:false }).setLngLat([lng, lat]).setHTML(html).addTo(map);
      }
      window.pickPoint = function(lat, lng) {
        clearDroppedPin();
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'pick', lat:lat, lng:lng });
      };
      map.on('dragstart', () => { follow = false; });
      map.on('move', notifyCenter);
      map.on('moveend', notifyCenter);
      map.on('click', (e) => {
        if (pinMode || lastIsNav) return;
        if (map.getLayer('alt-hit')) {
          const hits = map.queryRenderedFeatures([[e.point.x - 16, e.point.y - 16], [e.point.x + 16, e.point.y + 16]], { layers:['alt-hit'] });
          if (hits && hits.length > 0) {
            const idx = hits[0].properties ? hits[0].properties.index : null;
            if (idx !== null && idx !== undefined) {
              clearDroppedPin();
              window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'selectAlt', index:idx });
              return;
            }
          }
        }
        const lng = e.lngLat.lng, lat = e.lngLat.lat;
        clearDroppedPin();
        droppedPin = new maplibregl.Marker({ draggable:true, color:'#EA4335' }).setLngLat([lng, lat]).addTo(map);
        openPinPopup(lng, lat);
        droppedPin.on('dragend', () => {
          const p = droppedPin.getLngLat();
          openPinPopup(p.lng, p.lat);
        });
      });
      map.on('contextmenu', (e) => {
        if (pinMode || lastIsNav) return;
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'pick', lat:e.lngLat.lat, lng:e.lngLat.lng });
      });

      window.setPinMode = function(enabled) {
        pinMode = !!enabled;
        if (pinMode) {
          follow = false;
          rotateWithBearing = false;
          clearDroppedPin();
          notifyCenter();
        }
      };
      window.recenterVehicle = function() {
        follow = true;
        rotateWithBearing = true;
        map.easeTo({ center:[lastPos[1], lastPos[0]], zoom:Math.max(map.getZoom(), 17), bearing:(lastIsNav && !pinMode) ? lastBearing : 0, duration:350 });
        updateArrowRotation();
      };
      window.locateNorthUp = function() {
        follow = true;
        rotateWithBearing = false;
        map.easeTo({ center:[lastPos[1], lastPos[0]], zoom:Math.max(map.getZoom(), 17), bearing:0, duration:350 });
        updateArrowRotation();
      };
      window.fitRoute = function() {
        fitAllRouteBounds(pendingRoute);
      };
      window.setRoute = function(coords, alts, mainLabel) {
        clearDroppedPin();
        pendingRoute = { coords, alts, mainLabel };
        if (styleReady) {
          pendingFitAfterStyle = false;
          drawPendingRoute(true);
        } else {
          pendingFitAfterStyle = true;
        }
      };
      window.updateVehicle = function(lat, lng, bearing, isNav) {
        lastPos = [lat, lng];
        lastBearing = bearing || 0;
        lastIsNav = !!isNav;
        if (lastIsNav && droppedPin) clearDroppedPin();
        vehMarker.setLngLat([lng, lat]);
        if (follow && !pinMode) {
          map.easeTo({ center:[lng, lat], zoom:lastIsNav ? Math.max(map.getZoom(), 17) : map.getZoom(), bearing:(rotateWithBearing && lastIsNav) ? lastBearing : 0, duration:350 });
        }
        updateArrowRotation();
      };
    </script></body></html>
    """
}
