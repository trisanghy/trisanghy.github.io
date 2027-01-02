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
      <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
      <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
      <style>
        html, body { margin:0; padding:0; width:100%; height:100%; overflow:hidden; background:#f1f3f4; }
        body.dark { background:#181a1f; }
        #map-wrap { position:fixed; inset:0; overflow:hidden; }
        #map { position:absolute; left:50%; top:50%; width:165vmax; height:165vmax; margin:0; padding:0; background:#f1f3f4; transform:translate(-50%,-50%) rotate(0deg); transform-origin:50% 50%; transition:transform 0.35s ease-out; }
        body.dark #map { background:#181a1f; }
        body.dark .leaflet-tile-pane { -webkit-filter: none !important; filter: none !important; }
        body.dark.road-layer .leaflet-tile-pane img.leaflet-tile,
        body.dark.terrain-layer .leaflet-tile-pane img.leaflet-tile { -webkit-filter: invert(0.92) hue-rotate(180deg) saturate(0.28) brightness(0.86) contrast(1.06) !important; filter: invert(0.92) hue-rotate(180deg) saturate(0.28) brightness(0.86) contrast(1.06) !important; }
        body.dark.road-layer.traffic-on .leaflet-tile-pane img.leaflet-tile,
        body.dark.terrain-layer.traffic-on .leaflet-tile-pane img.leaflet-tile { -webkit-filter: invert(0.92) hue-rotate(180deg) saturate(0.72) brightness(0.90) contrast(1.08) !important; filter: invert(0.92) hue-rotate(180deg) saturate(0.72) brightness(0.90) contrast(1.08) !important; }
        body.dark .leaflet-popup-content-wrapper, body.dark .leaflet-popup-tip { background:#1f2227; color:#f1f3f4; box-shadow:0 4px 14px rgba(0,0,0,0.45); }
        body.dark .tap-coord { color:#9aa0a6; }
        .leaflet-control-attribution { display:none !important; }
        .veh-wrap { width:34px; height:34px; display:flex; align-items:center; justify-content:center; }
        .veh-arrow { width:28px; height:28px; transition:transform 0.25s linear; filter:drop-shadow(0 2px 4px rgba(0,0,0,0.35)); }
        .tap-btn { background:#1A73E8; color:#fff; border:none; border-radius:18px; padding:7px 12px; font-weight:600; font-size:12px; cursor:pointer; width:100%; margin-top:6px; }
        .tap-coord { font-size:11px; color:#5F6368; margin-bottom:2px; }
        .alt-badge-wrap { background:transparent; border:none; }
        .alt-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:rgba(255,255,255,0.97); color:#1F1F1F; border:1.5px solid #9AA0A6; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.28); cursor:pointer; transform:translate(-50%,-50%); }
        body.dark .alt-badge { background:rgba(31,34,39,0.96); color:#F1F3F4; border-color:#5F6368; }
        .main-badge { display:inline-flex; align-items:center; justify-content:center; width:max-content; background:#1A73E8; color:#FFFFFF; border:1.5px solid #FFFFFF; border-radius:14px; padding:4px 10px; font-size:12px; font-weight:700; line-height:1.15; white-space:nowrap; box-shadow:0 2px 8px rgba(0,0,0,0.32); transform:translate(-50%,-50%); pointer-events:none; }
      </style>
    </head>
    <body><div id="map-wrap"><div id="map"></div></div>
    <script>
      const mapEl = document.getElementById('map');
      const map = L.map('map', { zoomControl:false, attributionControl:false }).setView([21.0285, 105.8542], 15);
      let tileLayer = null, currentLyrs = 'm', currentDark = false, routeOut = null, routeLine = null, altPolylines = [];
      let mapRotDeg = 0, lastBearing = 0, lastIsNav = false;
      function shortestAngle(fromDeg, toDeg) {
        let d = ((toDeg - fromDeg + 540) % 360) - 180;
        return fromDeg + d;
      }
      function setMapRotation(deg) {
        mapRotDeg = shortestAngle(mapRotDeg, deg);
        mapEl.style.transform = 'translate(-50%,-50%) rotate(' + mapRotDeg.toFixed(1) + 'deg)';
      }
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
      function currentDarkFilter() {
        if (!currentDark) return 'none';
        const isRoad = !currentLyrs || currentLyrs.startsWith('m');
        const isTerrain = currentLyrs && currentLyrs.startsWith('p');
        if (isRoad || isTerrain) {
          return isTrafficOn()
            ? 'invert(0.92) hue-rotate(180deg) saturate(0.72) brightness(0.90) contrast(1.08)'
            : 'invert(0.92) hue-rotate(180deg) saturate(0.28) brightness(0.86) contrast(1.06)';
        }
        return 'none';
      }
      function applyTileFilterInline() {
        const f = currentDarkFilter();
        const pane = document.querySelector('.leaflet-tile-pane');
        if (pane) {
          pane.style.webkitFilter = 'none';
          pane.style.filter = 'none';
        }
        document.querySelectorAll('.leaflet-tile-pane img').forEach(img => {
          img.style.webkitFilter = f;
          img.style.filter = f;
        });
      }
      function applyTiles() {
        if (tileLayer) map.removeLayer(tileLayer);
        const isRoad = !currentLyrs || currentLyrs.startsWith('m');
        const isTerrain = currentLyrs && currentLyrs.startsWith('p');
        const tOn = isTrafficOn();
        document.body.classList.toggle('road-layer', isRoad && currentDark);
        document.body.classList.toggle('terrain-layer', isTerrain && currentDark);
        document.body.classList.toggle('traffic-on', tOn);
        tileLayer = L.tileLayer('https://' + 'mt{s}.google.com/vt?lyrs=' + (currentLyrs || 'm') + '&hl=vi&x={x}&y={y}&z={z}', { maxZoom:20, subdomains:['0','1','2','3'] }).addTo(map);
        tileLayer.on('tileload', function(e) {
          const f = currentDarkFilter();
          if (e && e.tile) {
            e.tile.style.webkitFilter = f;
            e.tile.style.filter = f;
          }
        });
        tileLayer.on('load', applyTileFilterInline);
        applyTileFilterInline();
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
        applyTileFilterInline();
      };
      applyTiles();

      let follow = true, rotateWithBearing = false, pinMode = false, lastPos = [21.0285, 105.8542], altLayers = [], destPin = null, droppedPin = null;
      const vehIcon = L.divIcon({ className:'veh-wrap', html:'<svg class="veh-arrow" viewBox="0 0 36 36"><circle cx="18" cy="18" r="14" fill="#fff" stroke="#1A73E8" stroke-width="2.5"/><path d="M18 6 L25 25 L18 20.5 L11 25 Z" fill="#1A73E8"/></svg>', iconSize:[34,34], iconAnchor:[17,17] });
      const vehMarker = L.marker(lastPos, { icon:vehIcon, zIndexOffset:900 }).addTo(map);

      function notifyCenter() {
        const c = map.getCenter();
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'center', lat:c.lat, lng:c.lng });
      }
      function openPinPopup(marker, lat, lng) {
        const html = '<div class="tap-coord">' + lat.toFixed(5) + ', ' + lng.toFixed(5) + ' (kéo ghim để chỉnh)</div>' +
          '<button class="tap-btn" onclick="window.pickPoint(' + lat + ',' + lng + ')">Dẫn đường tới điểm này</button>';
        marker.bindPopup(html).openPopup();
      }
      window.pickPoint = function(lat, lng) {
        map.closePopup();
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'pick', lat:lat, lng:lng });
      };
      map.on('dragstart', () => {
        follow = false;
        setMapRotation(0);
        const el = vehMarker.getElement()?.querySelector('.veh-arrow');
        if (el) el.style.transform = 'rotate(' + lastBearing + 'deg)';
      });
      map.on('move', notifyCenter);
      map.on('moveend', notifyCenter);
      map.on('click', (e) => {
        if (pinMode || lastIsNav) return;
        const lat = e.latlng.lat, lng = e.latlng.lng;
        if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
        droppedPin = L.marker([lat, lng], { draggable: true }).addTo(map);
        openPinPopup(droppedPin, lat, lng);
        droppedPin.on('dragend', (ev) => {
          const p = ev.target.getLatLng();
          openPinPopup(droppedPin, p.lat, p.lng);
        });
      });
      map.on('contextmenu', (e) => {
        if (pinMode || lastIsNav) return;
        window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'pick', lat:e.latlng.lat, lng:e.latlng.lng });
      });

      window.setPinMode = function(enabled) {
        pinMode = !!enabled;
        if (pinMode) {
          follow = false;
          map.closePopup();
          if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
          notifyCenter();
        }
      };
      window.recenterVehicle = function() {
        follow = true;
        rotateWithBearing = true;
        if (lastIsNav && !pinMode) {
          setMapRotation(-lastBearing);
        }
        const el = vehMarker.getElement()?.querySelector('.veh-arrow');
        if (el) el.style.transform = 'rotate(' + lastBearing.toFixed(1) + 'deg)';
        map.setView(lastPos, Math.max(map.getZoom(), 17));
      };
      window.locateNorthUp = function() {
        follow = true;
        rotateWithBearing = false;
        setMapRotation(0);
        const el = vehMarker.getElement()?.querySelector('.veh-arrow');
        if (el) el.style.transform = 'rotate(' + lastBearing.toFixed(1) + 'deg)';
        map.setView(lastPos, Math.max(map.getZoom(), 17));
      };
      window.fitRoute = function() {
        if (routeLine) {
          follow = false;
          rotateWithBearing = false;
          setMapRotation(0);
          map.invalidateSize({ animate: false });
          map.fitBounds(routeLine.getBounds(), {
            paddingTopLeft: [36, 140],
            paddingBottomRight: [56, 180],
            animate: false
          });
        }
      };
      window.setRoute = function(coords, alts, mainLabel) {
        if (routeOut) { map.removeLayer(routeOut); routeOut = null; }
        if (routeLine) { map.removeLayer(routeLine); routeLine = null; }
        if (destPin) { map.removeLayer(destPin); destPin = null; }
        if (droppedPin) { map.removeLayer(droppedPin); droppedPin = null; }
        altLayers.forEach(l => map.removeLayer(l));
        altLayers = [];
        altPolylines = [];
        if (!coords || coords.length < 2) return;
        const groups = [];
        if (Array.isArray(alts)) {
          alts.forEach((alt, aIdx) => {
            if (!alt || !alt.pts || alt.pts.length < 2) return;
            const altOut = L.polyline(alt.pts, { color:'#5F6368', weight:7, opacity:0.48, interactive:false }).addTo(map);
            const altIn = L.polyline(alt.pts, { color:'#9AA0A6', weight:4.5, opacity:0.85, interactive:false }).addTo(map);
            const altHit = L.polyline(alt.pts, { color:'#000', weight:30, opacity:0.001, interactive:true }).addTo(map);
            altPolylines.push({ out: altOut, inn: altIn });
            const pick = () => window.webkit?.messageHandlers?.iosMap?.postMessage({ type:'selectAlt', index:alt.index });
            altHit.on('click', pick);
            const frac = Math.min(0.75, 0.35 + (aIdx % 3) * 0.18);
            const mid = alt.pts[Math.floor(alt.pts.length * frac)];
            const badge = L.marker(mid, {
              zIndexOffset: 650,
              icon: L.divIcon({ className:'alt-badge-wrap', html:'<div class="alt-badge">' + (alt.label || '') + '</div>', iconSize:null, iconAnchor:[0,0] })
            }).addTo(map);
            badge.on('click', pick);
            altLayers.push(altOut, altIn, altHit, badge);
            groups.push(altIn);
          });
        }
        routeOut = L.polyline(coords, { color:'#174EA6', weight:9, opacity:0.85 }).addTo(map);
        routeLine = L.polyline(coords, { color:'#4285F4', weight:5.5, opacity:1 }).addTo(map);
        applyRouteTrafficStyle();
        if (mainLabel) {
          const mainMid = coords[Math.floor(coords.length * 0.55)];
          const mainBadge = L.marker(mainMid, {
            interactive: false,
            zIndexOffset: 700,
            icon: L.divIcon({ className:'alt-badge-wrap', html:'<div class="main-badge">' + mainLabel + '</div>', iconSize:null, iconAnchor:[0,0] })
          }).addTo(map);
          altLayers.push(mainBadge);
        }
        groups.push(routeLine);
        destPin = L.circleMarker(coords[coords.length - 1], { radius:7, color:'#fff', weight:2.5, fillColor:'#EA4335', fillOpacity:1 }).addTo(map);
        follow = false;
        map.fitBounds(L.featureGroup(groups).getBounds().pad(0.18));
      };
      window.updateVehicle = function(lat, lng, bearing, isNav) {
        lastPos = [lat, lng];
        lastBearing = bearing || 0;
        lastIsNav = !!isNav;
        if (lastIsNav && droppedPin) {
          map.closePopup();
          map.removeLayer(droppedPin);
          droppedPin = null;
        }
        vehMarker.setLatLng(lastPos);
        const el = vehMarker.getElement()?.querySelector('.veh-arrow');
        if (follow && rotateWithBearing && lastIsNav && !pinMode) {
          setMapRotation(-lastBearing);
        } else {
          setMapRotation(0);
        }
        if (el) el.style.transform = 'rotate(' + lastBearing.toFixed(1) + 'deg)';
        if (follow && !pinMode) map.setView(lastPos, lastIsNav ? Math.max(map.getZoom(), 17) : map.getZoom(), { animate:true });
      };
    </script></body></html>
    """
}
