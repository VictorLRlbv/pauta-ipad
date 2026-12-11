import SwiftUI
import UIKit

/// O Qt (dentro do motor) só pode ser ligado depois que o iPadOS terminou de abrir o app.
final class PautaAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MuseScoreRenderCoreBridge.initializeRenderRuntimeIfNeeded()
        return true
    }
}

@main
struct PautaApp: App {
    @UIApplicationDelegateAdaptor(PautaAppDelegate.self) private var appDelegate
    @StateObject private var store = ScoreStore()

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
