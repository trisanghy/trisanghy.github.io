import SwiftUI
import MapKit

/// Interactive Google-Maps-style navigation map for the iOS phone screen (screen ON).
/// Works on iOS 16+ via MKMapView; E-Ink 250x128 rendering remains 100% pure CPU (CGContext).
struct PhoneNavMapView: View {
    let isNavigating: Bool
    let route: NavRoute?
    let frame: NavFrameState

    @State private var followTrigger = 0

    var body: some View {
        ZStack {
            PhoneMKMapRepresentable(
                route: route,
                vehiclePos: frame.currentPos,
                followTrigger: followTrigger
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if isNavigating {
                VStack {
                    HStack(spacing: 8) {
                        Text("\(arrowSymbol(frame.maneuver)) \(GeoMath.formatDistanceCompact(frame.distanceToTurnMeters))")
                            .font(.headline.bold())
                            .foregroundStyle(.white)
                        Text(frame.streetName.isEmpty ? frame.shortLabel : "\(frame.shortLabel) · \(frame.streetName)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(2)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.06, green: 0.33, blue: 0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(8)
                    Spacer()
                }
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        followTrigger += 1
                    } label: {
                        Text("◎ Theo xe")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    .padding(8)
                }
            }
        }
        .frame(height: 270)
    }

    private func arrowSymbol(_ maneuver: String) -> String {
        switch maneuver.uppercased() {
        case "TURN_LEFT", "TURN_SHARP_LEFT": return "↰"
        case "TURN_RIGHT", "TURN_SHARP_RIGHT": return "↱"
        case "TURN_SLIGHT_LEFT", "FORK_LEFT", "RAMP_LEFT": return "↖"
        case "TURN_SLIGHT_RIGHT", "FORK_RIGHT", "RAMP_RIGHT": return "↗"
        case "UTURN_LEFT", "UTURN_RIGHT": return "↶"
        case "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT": return "⟳"
        case "ARRIVE": return "⚑"
        default: return "↑"
        }
    }
}

private struct PhoneMKMapRepresentable: UIViewRepresentable {
    let route: NavRoute?
    let vehiclePos: LatLng
    let followTrigger: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = true
        let initial = CLLocationCoordinate2D(latitude: vehiclePos.lat, longitude: vehiclePos.lng)
        map.setRegion(MKCoordinateRegion(center: initial, latitudinalMeters: 900, longitudinalMeters: 900), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coord = context.coordinator
        let vehCoord = CLLocationCoordinate2D(latitude: vehiclePos.lat, longitude: vehiclePos.lng)

        // Update vehicle marker
        if let vAnn = coord.vehicleAnnotation {
            vAnn.coordinate = vehCoord
        } else {
            let vAnn = MKPointAnnotation()
            vAnn.title = "Xe của bạn"
            vAnn.coordinate = vehCoord
            coord.vehicleAnnotation = vAnn
            map.addAnnotation(vAnn)
        }

        // Update route polyline + destination pin when route changes
        let routeKey = route.map { "\($0.destinationName)|\($0.distanceMeters)|\($0.polyline.count)" } ?? ""
        if routeKey != coord.lastRouteKey {
            coord.lastRouteKey = routeKey
            map.removeOverlays(map.overlays)
            if let oldDest = coord.destAnnotation {
                map.removeAnnotation(oldDest)
                coord.destAnnotation = nil
            }
            if let route, route.polyline.count >= 2 {
                let coords = route.polyline.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                let poly = MKPolyline(coordinates: coords, count: coords.count)
                map.addOverlay(poly)

                if let end = coords.last {
                    let dest = MKPointAnnotation()
                    dest.title = route.destinationName
                    dest.coordinate = end
                    coord.destAnnotation = dest
                    map.addAnnotation(dest)
                }
                map.setVisibleMapRect(poly.boundingMapRect, edgePadding: UIEdgeInsets(top: 56, left: 28, bottom: 36, right: 28), animated: true)
                coord.followVehicle = false
            }
        }

        if followTrigger != coord.lastFollowTrigger {
            coord.lastFollowTrigger = followTrigger
            coord.followVehicle = true
            map.setRegion(MKCoordinateRegion(center: vehCoord, latitudinalMeters: 500, longitudinalMeters: 500), animated: true)
        } else if coord.followVehicle {
            map.setCenter(vehCoord, animated: true)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var lastRouteKey = ""
        var lastFollowTrigger = 0
        var followVehicle = true
        var vehicleAnnotation: MKPointAnnotation?
        var destAnnotation: MKPointAnnotation?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: poly)
                r.strokeColor = UIColor(red: 0.10, green: 0.45, blue: 0.91, alpha: 0.95)
                r.lineWidth = 6
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            if let gestures = mapView.subviews.first?.gestureRecognizers,
               gestures.contains(where: { $0.state == .began || $0.state == .ended }) {
                followVehicle = false
            }
        }
    }
}
