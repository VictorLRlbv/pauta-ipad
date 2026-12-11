import SwiftUI
import UIKit

/// O Qt (dentro do motor) só pode ser ligado depois que o iPadOS terminou de abrir o app.
final class PautaAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MuseScoreRenderCoreBridge.initializeRenderRuntimeIfNeeded()
        return true
    }

    /// Para o teste automático: trava a orientação pedida em `-orientation`.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        switch LaunchArgs.value("-orientation") {
        case "landscape": return .landscape
        case "portrait": return .portrait
        default: return .all
        }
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
                if let o = LaunchArgs.value("-orientation") {
                    // A cena precisa estar ativa; tenta algumas vezes.
                    for _ in 0..<4 {
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        requestOrientation(o)
                    }
                }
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
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let wantLandscape = o != "portrait"
        if scene.interfaceOrientation.isLandscape == wantLandscape { return }
        let mask: UIInterfaceOrientationMask = wantLandscape ? .landscapeRight : .portrait
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            print("ORIENTACAO erro: \(error.localizedDescription)")
        }
    }
}

/// Para as capturas do teste: imita o app ocupando só parte da tela (Split View).
struct SimulatedSplit<Content: View>: View {
    var fraction: Double?
    @ViewBuilder var content: () -> Content

    private var wantsLandscape: Bool { LaunchArgs.value("-orientation") == "landscape" }

    var body: some View {
        if fraction != nil || wantsLandscape {
            GeometryReader { geo in
                // Se o simulador não girar, imita a tela deitada (reduzida para caber) para a captura.
                let emulate = wantsLandscape && geo.size.width < geo.size.height
                let screen = emulate ? CGSize(width: geo.size.height, height: geo.size.width) : geo.size
                let scale = emulate ? geo.size.width / geo.size.height : 1
                HStack(spacing: 0) {
                    if let fraction {
                        content().frame(width: (screen.width * fraction).rounded())
                        Rectangle().fill(Color.black).frame(width: 6)
                        Color.gray.opacity(0.35)
                    } else {
                        content()
                    }
                }
                .frame(width: screen.width, height: screen.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
        } else {
            content()
        }
    }
}
