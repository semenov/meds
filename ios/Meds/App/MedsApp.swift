import SwiftUI

@main
struct MedsApp: App {
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .defaultAppStorage(Store.uiTest ? UserDefaults(suiteName: "meds-uitest")! : .standard)
                .onChange(of: phase, initial: true) { _, p in
                    if p == .active { Task { await store.sync() } }
                }
        }
    }
}
