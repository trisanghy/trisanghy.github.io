import SwiftUI
import WebKit

struct PhoneNavMapView: UIViewRepresentable {
    let isNavigating: Bool
    let route: NavRoute?
    let frame: NavFrameState
    let isDark: Bool
    let mapLyrs: String
    let pinMode: Bool
    let zoomTrigger: Int
    let zoomDelta: Int
    let recenterTrigger: Int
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
            pinMode: pinMode,
            zoomTrigger: zoomTrigger,
            zoomDelta: zoomDelta,
            recenterTrigger: recenterTrigger,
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
        private var lastPinMode: Bool? = nil
        private var lastZoomTrig = 0
        private var lastRecenterTrig = 0
        private var lastFitTrig = 0

        init(onPickPin: @escaping (Double, Double) -> Void, onPinCenterMoved: @escaping (Double, Double) -> Void, onSelectAltRoute: @escaping (Int) -> Void) {
            self.onPickPin = onPickPin
            self.onPinCenterMoved = onPinCenterMoved
            self.onSelectAltRoute = onSelectAltRoute
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            mapReady = true
            if let d = lastDark {
                webView.evaluateJavaScript("window.setDarkMode && window.setDarkMode(\(d));")
            }
            if let l = lastMapLyrs {
                webView.evaluateJavaScript("window.setMapLayer && window.setMapLayer('\(l)');")
            }
            if let p = lastPinMode {
                webView.evaluateJavaScript("window.setPinMode && window.setPinMode(\(p));")
            }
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
            pinMode: Bool,
            zoomTrigger: Int,
            zoomDelta: Int,
            recenterTrigger: Int,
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
                    let altsJson = "[\(altItems.joined(separator: ","))]"
                    wv.evaluateJavaScript("window.setRoute && window.setRoute([\(coords)], \(altsJson));")
                } else {
                    wv.evaluateJavaScript("window.setRoute && window.setRoute([], []);")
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
      <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
      <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
      <style>
        html, body, #map { margin:0; padding:0; width:100%; height:100%; background:#f1f3f4; }
        body.dark, body.dark #map { background:#181a1f; }
        body.dark.road-layer .leaflet-tile-pane { filter: invert(0.92) hue-rotate(180deg) saturate(0.28) brightness(0.86) contrast(1.06); }
        body.dark.road-layer.traffic-on .leaflet-tile-pane { filter: invert(0.92) hue-rotate(180deg) saturate(0.72) brightness(0.90) contrast(1.08); }
        body.dark.terrain-layer .leaflet-tile-pane { filter: brightness(0.72) contrast(1.08) saturate(0.75); }
        .leaflet-control-attribution { display:none !important; }
        .veh-wrap { width:34px; height:34px; display:flex; align-items:center; justify-content:center; }
        .veh-arrow { width:28px; height:28px; transition:transform 0.25s linear; filter:drop-shadow(0 2px 4px rgba(0,0,0,0.35)); }
        .alt-badge { background:rgba(255,255,255,0.96); color:#3C4043; border:1px solid #DADCE0; border-radius:12px; padding:2px 8px; font-size:11px; font-weight:700; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.22); cursor:pointer; }
        body.dark .alt-badge { background:rgba(31,34,39,0.95); color:#E8EAED; border-color:#454B54; }
      </style>
    </head>
    <body><div id="map"></div>
    <script>
      const map = L.map('map', { zoomControl:false, attributionControl:false }).setView([21.0285, 105.8542], 15);
      let tileLayer = null, currentLyrs = 'm', currentDark = false, altPolylines = [];
      function isTrafficOn() {
        return (currentLyrs || '').split(',').indexOf('traffic') >= 0;
      }
      function applyRouteTrafficStyle() {
        const t = isTrafficOn();
        if (routeOut && routeLine) {
          routeOut.setStyle(t
            ? { color:'#1A73E8', weight:10, opacity:0.90 }
            : { color:'#174EA6', weight:9, opacity:0.85 });
          routeLine.setStyle(t
            ? { color:'#4285F4', weight:5, opacity:0.22 }
            : { color:'#4285F4', weight:5.5, opacity:1 });
        }
        altPolylines.forEach(pair => {
          pair.out.setStyle(t
            ? { color:'#5F6368', weight:8, opacity:0.60 }
            : { color:'#5F6368', weight:7, opacity:0.45 });
          pair.inn.setStyle(t
            ? { color:'#9AA0A6', weight:4, opacity:0.16 }
            : { color:'#9AA0A6', weight:4.5, opacity:0.80 });
        });
      }
      function applyTiles() {
        if (tileLayer) map.removeLayer(tileLayer);
        const isRoad = currentLyrs.startsWith('m');
        const isTerrain = currentLyrs.startsWith('p');
        document.body.classList.toggle('road-layer', isRoad && currentDark);
        document.body.classList.toggle('terrain-layer', isTerrain && currentDark);
        document.body.classList.toggle('traffic-on', isTrafficOn());
        tileLayer = L.tileLayer('https://' + 'mt{s}.google.com/vt?lyrs=' + currentLyrs + '&hl=vi&x={x}&y={y}&z={z}', { maxZoom:20, subdomains:['0','1','2','3'] }).addTo(map);
        applyRouteTrafficStyle();
      }
      window.setMapLayer = function(lyrs) {
        currentLyrs = lyrs || 'm';
        applyTiles();
      };
      window.setDarkMode = function(d) {
        currentDark = !!d;
        document.body.classList.toggle('dark', currentDark);
        applyTiles();
      };
      applyTiles();

      let follow = true, pinMode = false, lastPos = [21.0285, 105.8542], routeOut = null, routeLine = null, altLayers = [], destPin = null;
      const vehIcon = L.divIcon({ className:'veh-wrap', html:'<svg class="veh-arrow" viewBox="0 0 36 36"><circle cx="18" cy="18" r="14" fill="#fff" stroke="#1A73E8" stroke-width="2.5"/><path d="M18 6 L25 25 L18 20.5 L11 25 Z" fill="#1A73E8"/></svg>', iconSize:[34,34], iconAnchor:[17,17] });
      const vehMarker = L.marker(lastPos, { icon:vehIcon, zIndexOffset:900 }).addTo(map);

      function notifyCenter() {
        const c = map.getCenter();
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'center', lat:c.lat, lng:c.lng });
      }
      map.on('dragstart', () => { follow = false; });
      map.on('move', notifyCenter);
      map.on('moveend', notifyCenter);
      map.on('contextmenu', (e) => {
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'pick', lat:e.latlng.lat, lng:e.latlng.lng });
      });

      window.setPinMode = function(enabled) {
        pinMode = !!enabled;
        if (pinMode) {
          follow = false;
          notifyCenter();
        }
      };
      window.recenterVehicle = function() { follow = true; map.setView(lastPos, Math.max(map.getZoom(), 16)); };
      window.fitRoute = function() { if (routeLine) { follow = false; map.fitBounds(routeLine.getBounds().pad(0.18)); } };
      window.setRoute = function(coords, alts) {
        if (routeOut) { map.removeLayer(routeOut); routeOut = null; }
        if (routeLine) { map.removeLayer(routeLine); routeLine = null; }
        if (destPin) { map.removeLayer(destPin); destPin = null; }
        altLayers.forEach(l => map.removeLayer(l));
        altLayers = [];
        altPolylines = [];
        if (!coords || coords.length < 2) return;
        const groups = [];
        if (Array.isArray(alts)) {
          alts.forEach((alt) => {
            if (!alt || !alt.pts || alt.pts.length < 2) return;
            const altOut = L.polyline(alt.pts, { color:'#5F6368', weight:7, opacity:0.45 }).addTo(map);
            const altIn = L.polyline(alt.pts, { color:'#9AA0A6', weight:4.5, opacity:0.8 }).addTo(map);
            altPolylines.push({ out: altOut, inn: altIn });
            const pick = () => window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'selectAlt', index:alt.index });
            altOut.on('click', pick);
            altIn.on('click', pick);
            const mid = alt.pts[Math.floor(alt.pts.length / 2)];
            const badge = L.marker(mid, {
              icon: L.divIcon({ className:'', html:'<div class="alt-badge">' + (alt.label || '') + '</div>', iconAnchor:[28,12] })
            }).addTo(map);
            badge.on('click', pick);
            altLayers.push(altOut, altIn, badge);
            groups.push(altIn);
          });
        }
        routeOut = L.polyline(coords, { color:'#174EA6', weight:9, opacity:0.85 }).addTo(map);
        routeLine = L.polyline(coords, { color:'#4285F4', weight:5.5, opacity:1 }).addTo(map);
        applyRouteTrafficStyle();
        groups.push(routeLine);
        destPin = L.circleMarker(coords[coords.length - 1], { radius:7, color:'#fff', weight:2.5, fillColor:'#EA4335', fillOpacity:1 }).addTo(map);
        follow = false;
        map.fitBounds(L.featureGroup(groups).getBounds().pad(0.18));
      };
      window.updateVehicle = function(lat, lng, bearing, isNav) {
        lastPos = [lat, lng];
        vehMarker.setLatLng(lastPos);
        const el = vehMarker.getElement()?.querySelector('.veh-arrow');
        if (el) el.style.transform = 'rotate(' + (bearing || 0) + 'deg)';
        if (follow && !pinMode) map.setView(lastPos, isNav ? Math.max(map.getZoom(), 17) : map.getZoom(), { animate:true });
      };
    </script></body></html>
    """
}
