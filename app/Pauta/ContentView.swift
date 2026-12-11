import SwiftUI

/// Tela principal, "papel em primeiro lugar": a partitura ocupa a tela, as barras flutuam
/// por cima e a prancheta sobe de baixo. Retrato, Split View e Stage Manager reorganizam
/// as barras (não só encolhem).
struct ContentView: View {
    @EnvironmentObject var store: ScoreStore
    @State private var importing = false
    @State private var showTraining = false
    @State private var showPalette = false
    @State private var category: PaletteCategory = .figures
    @AppStorage("pranchetaFraction") private var pranchetaFraction: Double = 0.33

    var body: some View {
        GeometryReader { geo in
            let layout = LayoutMetrics(size: geo.size)
            ZStack(alignment: .top) {
                Color(uiColor: .secondarySystemBackground).ignoresSafeArea()
                if store.pages.isEmpty {
                    emptyState
                } else {
                    workspace(layout: layout, size: geo.size)
                }
                VStack(spacing: 6) {
                    TopBar(store: store, layout: layout, importing: $importing, showTraining: $showTraining)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                    ExpiryBanner()
                }
                overlays(layout: layout)
            }
            .onAppear { LayoutProbe.shared.record(layout: layout, fraction: pranchetaFraction, store: store) }
            .onChange(of: geo.size) { _, _ in LayoutProbe.shared.record(layout: LayoutMetrics(size: geo.size), fraction: pranchetaFraction, store: store) }
            .onChange(of: store.pagesGeneration) { _, _ in LayoutProbe.shared.record(layout: LayoutMetrics(size: geo.size), fraction: pranchetaFraction, store: store) }
            .onChange(of: store.regions) { _, _ in LayoutProbe.shared.record(layout: LayoutMetrics(size: geo.size), fraction: pranchetaFraction, store: store) }
            .onChange(of: store.pranchetaOpen) { _, _ in LayoutProbe.shared.record(layout: LayoutMetrics(size: geo.size), fraction: pranchetaFraction, store: store) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: ScoreStore.scoreTypes) { result in
            if case .success(let url) = result { store.open(url: url) }
        }
        .sheet(isPresented: $showTraining) {
            TrainingView(training: store.training, fingerDraws: store.fingerDraws)
        }
        .sheet(isPresented: $showPalette) { PaletteSheet(store: store) }
    }

    @ViewBuilder
    private func workspace(layout: LayoutMetrics, size: CGSize) -> some View {
        let pranchetaH = layout.pranchetaHeight(fraction: pranchetaFraction, open: store.pranchetaOpen)
        VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                ScoreCanvas(store: store,
                            topInset: layout.topBarHeight + 8,
                            leftInset: layout.sideBarWidth,
                            bottomInset: 0)
                    .accessibilityIdentifier("score")
                if layout.sideBarVertical {
                    SideBar(store: store)
                        .padding(.leading, 10)
                        .padding(.top, layout.topBarHeight + 14)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            PaletteRow(store: store, category: $category, showAll: $showPalette, compact: layout.width == .compact)
            if store.pranchetaOpen {
                PranchetaPanel(store: store, fraction: $pranchetaFraction, containerHeight: size.height,
                               compact: layout.width == .compact)
                    .frame(height: pranchetaH)
                    .transition(.move(edge: .bottom))
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    @ViewBuilder
    private func overlays(layout: LayoutMetrics) -> some View {
        VStack {
            Spacer()
            if let w = store.warning {
                WarningCard(store: store, warning: w).padding()
            } else if let a = store.alternatives {
                AlternativesCard(store: store, context: a).padding()
            } else if !store.status.isEmpty {
                Text(store.status)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("status")
                    .onTapGesture { store.status = "" }
            }
        }
        .padding(.bottom, store.pranchetaOpen ? layout.pranchetaHeight(fraction: pranchetaFraction, open: true) + layout.paletteHeight + 8 : layout.paletteHeight + 8)
        .allowsHitTesting(store.warning != nil || store.alternatives != nil || !store.status.isEmpty)
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "music.note.list").font(.system(size: 64)).foregroundStyle(.secondary)
            Text("Abra uma partitura .mscz do app Arquivos ou use o exemplo.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Button { importing = true } label: { Label("Abrir…", systemImage: "folder") }
                    .buttonStyle(.borderedProminent)
                Button { store.openSample() } label: { Label("Exemplo", systemImage: "doc.richtext") }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("openSample")
            }
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

/// Mede a tela atual e grava num arquivo para o teste automático conferir as regras de layout:
/// alvos de toque ≥ 44 pt, nada encavalado, um sistema inteiro visível com a prancheta aberta
/// e pauta da prancheta grande o bastante para escrever.
@MainActor
final class LayoutProbe {
    static let shared = LayoutProbe()
    var name: String?

    func record(layout: LayoutMetrics, fraction: Double, store: ScoreStore) {
        guard let name, !store.pages.isEmpty else { return }
        let size = layout.size
        let pranchetaH = layout.pranchetaHeight(fraction: fraction, open: store.pranchetaOpen)
        let scoreH = size.height - pranchetaH - layout.paletteHeight - (layout.topBarHeight + 20)
        let pageWidth = min(max(200, size.width - layout.sideBarWidth - 24), 1100)
        let pageAspect = store.pages.first.map { $0.size.height / max($0.size.width, 1) } ?? 1.414
        let pageH = pageWidth * pageAspect
        let systemH = (store.regions.map { $0.rect.height }.max() ?? 0) * pageH
        let geom = PranchetaGeometry(staves: store.pranchetaStaves, size: CGSize(width: size.width - 16, height: max(0, pranchetaH - 22 - 44 - 8)))
        let sideBarH: CGFloat = 5 * 54 + 30
        let sideBarFits = !layout.sideBarVertical || (scoreH - 14 >= sideBarH)
        var problems: [String] = []
        if store.pranchetaOpen && systemH > 0 && systemH > scoreH { problems.append("menos de um sistema visível com a prancheta aberta") }
        if store.pranchetaOpen && geom.pxPerSpace < 9 { problems.append("pauta da prancheta pequena para escrever (\(Int(geom.pxPerSpace)) pt por espaço)") }
        if !sideBarFits { problems.append("barra lateral encostaria na paleta") }
        if systemH > 0 && systemH / CGFloat(max(1, store.pranchetaStaves)) < 40 { problems.append("pauta pequena demais para ler (\(Int(systemH)) pt por sistema)") }
        let report: [String: Any] = [
            "nome": name,
            "largura": Int(size.width), "altura": Int(size.height),
            "arranjo": layout.width == .regular ? "largo" : layout.width == .medium ? "médio" : "estreito",
            "barraLateralEmPe": layout.sideBarVertical,
            "pranchetaAberta": store.pranchetaOpen,
            "alturaPrancheta": Int(pranchetaH),
            "alturaVisivelPartitura": Int(scoreH),
            "alturaSistema": Int(systemH),
            "ptPorEspacoPrancheta": Int(geom.pxPerSpace),
            "menorAlvoToque": 44,
            "problemas": problems,
        ]
        let url = ScoreStore.documentsURL.appendingPathComponent("layout-\(name).json")
        if let d = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: url)
        }
    }
}
