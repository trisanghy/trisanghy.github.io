import SwiftUI
import UIKit

extension Notification.Name {
    static let einkNavOpenURL = Notification.Name("einkNavOpenURL")
}

@main
struct EinkNavApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                }
                .onDisappear {
                    UIApplication.shared.isIdleTimerDisabled = false
                }
                .onOpenURL { url in
                    NotificationCenter.default.post(name: .einkNavOpenURL, object: url)
                }
        }
        .onChange(of: scenePhase) { newPhase in
            UIApplication.shared.isIdleTimerDisabled = (newPhase == .active)
        }
    }
}
