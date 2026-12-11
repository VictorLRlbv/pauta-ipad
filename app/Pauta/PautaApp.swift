import SwiftUI

@main
struct PautaApp: App {
    @StateObject private var store = ScoreStore()

    init() {
        MuseScoreRenderCoreBridge.initializeRenderRuntimeIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .task {
                    if SelfTest.requested {
                        await SelfTest.run(store: store)
                    } else if SelfTest.openSampleRequested {
                        store.openSample()
                    }
                }
        }
    }
}
