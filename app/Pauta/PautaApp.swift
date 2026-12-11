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

/// Argumentos usados pelo teste automático no simulador.
enum LaunchArgs {
    static func value(_ key: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static func has(_ key: String) -> Bool { ProcessInfo.processInfo.arguments.contains(key) }
}

@main
struct PautaApp: App {
    @UIApplicationDelegateAdaptor(PautaAppDelegate.self) private var appDelegate
    @StateObject private var store = ScoreStore()

    var body: some Scene {
        WindowGroup {
            SimulatedSplit(fraction: LaunchArgs.value("-split").flatMap { Double($0) }) {
                ContentView()
            }
            .environmentObject(store)
            .task {
                if let name = LaunchArgs.value("-layout") { LayoutProbe.shared.name = name }
                if let p = LaunchArgs.value("-prancheta") { store.pranchetaOpen = (p == "open") }
                if let o = LaunchArgs.value("-orientation") { requestOrientation(o) }
                if SelfTest.requested {
                    await SelfTest.run(store: store)
                } else if SelfTest.openSampleRequested {
                    store.openSample()
                }
            }
        }
    }

    @MainActor
    private func requestOrientation(_ o: String) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        let mask: UIInterfaceOrientationMask = o == "portrait" ? .portrait : .landscapeRight
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

/// Para as capturas do teste: imita o app ocupando só parte da tela (Split View).
struct SimulatedSplit<Content: View>: View {
    var fraction: Double?
    @ViewBuilder var content: () -> Content

    var body: some View {
        if let fraction {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    content().frame(width: (geo.size.width * fraction).rounded())
                    Rectangle().fill(Color.black).frame(width: 6)
                    Color.gray.opacity(0.35)
                }
            }
        } else {
            content()
        }
    }
}
