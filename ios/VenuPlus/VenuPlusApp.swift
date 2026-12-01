import SwiftUI

@main
struct VenuPlusApp: App {
    @StateObject private var store: Store
    @StateObject private var bridge: GarminBridge

    init() {
        let store = Store()
        _store = StateObject(wrappedValue: store)
        _bridge = StateObject(wrappedValue: GarminBridge(store: store))
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                HealthView().tabItem { Label("Health", systemImage: "heart") }
                WorkoutsView().tabItem { Label("Workouts", systemImage: "figure.run") }
                ActionsView().tabItem { Label("Actions", systemImage: "bolt") }
                SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .environmentObject(store)
            .environmentObject(bridge)
            .onOpenURL { bridge.handle(url: $0) }
        }
    }
}
