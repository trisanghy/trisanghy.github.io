import Foundation
#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.2, *)
struct EinkNavActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var maneuver: String
        var distanceText: String
        var shortLabel: String
        var streetName: String
        var remainingText: String
        var etaText: String
        var progress: Double
    }

    var destinationName: String
}

final class EinkNavLiveActivityManager {
    static let shared = EinkNavLiveActivityManager()
    private init() {}

    private var activeId: String?

    func startOrUpdate(
        destinationName: String,
        maneuver: String,
        distanceText: String,
        shortLabel: String,
        streetName: String,
        remainingText: String,
        etaText: String,
        progress: Double
    ) {
        guard #available(iOS 16.2, *) else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let state = EinkNavActivityAttributes.ContentState(
            maneuver: maneuver,
            distanceText: distanceText,
            shortLabel: shortLabel,
            streetName: streetName,
            remainingText: remainingText,
            etaText: etaText,
            progress: min(max(progress, 0.0), 1.0)
        )

        if let existing = Activity<EinkNavActivityAttributes>.activities.first {
            Task {
                await existing.update(ActivityContent(state: state, staleDate: nil))
            }
        } else {
            let attrs = EinkNavActivityAttributes(destinationName: destinationName)
            do {
                let act = try Activity<EinkNavActivityAttributes>.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: nil),
                    pushType: nil
                )
                activeId = act.id
            } catch {
                // Unsigned LiveContainer sideloads do not hold Apple Widget Extension entitlements; fail silently.
            }
        }
    }

    func end() {
        guard #available(iOS 16.2, *) else { return }
        for act in Activity<EinkNavActivityAttributes>.activities {
            Task {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
        activeId = nil
    }
}
#else
final class EinkNavLiveActivityManager {
    static let shared = EinkNavLiveActivityManager()
    private init() {}
    func startOrUpdate(destinationName: String, maneuver: String, distanceText: String, shortLabel: String, streetName: String, remainingText: String, etaText: String, progress: Double) {}
    func end() {}
}
#endif
