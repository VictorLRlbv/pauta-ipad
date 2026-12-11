import SwiftUI

/// Como a tela se organiza conforme o espaço (paisagem, retrato, Split View, Stage Manager).
struct LayoutMetrics {
    var size: CGSize

    enum Width { case regular, medium, compact }
    var width: Width {
        if size.width >= 820 { return .regular }
        if size.width >= 560 { return .medium }
        return .compact
    }
    /// Barra lateral em pé à esquerda só quando sobra largura e altura para ela sem encostar em nada.
    var sideBarVertical: Bool { width == .regular && size.height >= 560 }
    var sideBarWidth: CGFloat { sideBarVertical ? 76 : 0 }
    var topBarHeight: CGFloat { 56 }
    var paletteHeight: CGFloat { 52 }

    func pranchetaHeight(fraction: Double, open: Bool) -> CGFloat {
        open ? (size.height * CGFloat(fraction)).rounded() : 0
    }
}

struct ToolButton: View {
    var systemImage: String
    var label: String
    var active: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 48, height: 48)
                .background(active ? Color.accentColor.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Caneta, borracha, seleção, dedo e prancheta.
struct ToolSet: View {
    @ObservedObject var store: ScoreStore
    var vertical: Bool

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(Tool.allCases) { t in
                ToolButton(systemImage: t.icon, label: t.label, active: store.tool == t) { store.tool = t }
            }
            if vertical { Divider().frame(width: 36) } else { Divider().frame(height: 28) }
            ToolButton(systemImage: store.fingerDraws ? "hand.point.up.left.fill" : "hand.raised.slash",
                       label: store.fingerDraws ? "Dedo escreve (ligado)" : "Dedo só navega",
                       active: store.fingerDraws) { store.fingerDraws.toggle() }
                .accessibilityIdentifier("fingerToggle")
            ToolButton(systemImage: "rectangle.bottomhalf.inset.filled", label: "Prancheta",
                       active: store.pranchetaOpen) { withAnimation(.snappy) { store.pranchetaOpen.toggle() } }
                .accessibilityIdentifier("pranchetaToggle")
        }
    }
}

struct SideBar: View {
    @ObservedObject var store: ScoreStore
    var body: some View {
        ToolSet(store: store, vertical: true)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

/// Barra de cima, flutuante. No estreito, junta as ferramentas e esconde o título.
struct TopBar: View {
    @ObservedObject var store: ScoreStore
    var layout: LayoutMetrics
    @Binding var importing: Bool
    @Binding var showTraining: Bool
    @State private var exportURL: URL?
    @State private var showExport = false

    var body: some View {
        HStack(spacing: 4) {
            fileMenu
            if layout.width == .regular {
                Text(store.title + (store.isDirty ? " •" : ""))
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("title")
            }
            if !layout.sideBarVertical {
                if layout.width == .compact {
                    toolMenu
                } else {
                    ToolSet(store: store, vertical: false)
                }
            }
            Spacer(minLength: 0)
            if store.busy { ProgressView().frame(width: 32) }
            barButton("arrow.uturn.backward", "Desfazer", enabled: store.canUndo) { store.undo() }
                .accessibilityIdentifier("undo")
            barButton("arrow.uturn.forward", "Refazer", enabled: store.canRedo) { store.redo() }
            barButton(store.isPlaying ? "stop.fill" : "play.fill", store.isPlaying ? "Parar" : "Tocar", enabled: !store.pages.isEmpty) {
                store.togglePlayback()
            }
            .accessibilityIdentifier("play")
            if layout.width != .compact {
                Button { store.convertNow() } label: {
                    Label("Converter agora", systemImage: "wand.and.stars")
                        .labelStyle(layout.width == .regular ? AnyLabelStyle(TitleAndIconLabelStyle()) : AnyLabelStyle(IconOnlyLabelStyle()))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Converter agora")
            } else {
                barButton("wand.and.stars", "Converter agora", enabled: true) { store.convertNow() }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: layout.topBarHeight)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .sheet(isPresented: $showExport) {
            if let exportURL { ShareSheet(items: [exportURL]) }
        }
    }

    private func barButton(_ icon: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private var fileMenu: some View {
        Menu {
            Button { importing = true } label: { Label("Abrir…", systemImage: "folder") }
            Button { store.openSample() } label: { Label("Abrir o exemplo", systemImage: "doc.richtext") }
            Button { store.save() } label: { Label("Salvar", systemImage: "square.and.arrow.down") }
                .disabled(store.pages.isEmpty)
            Menu {
                Button("Partitura MuseScore (.mscz)") { export("mscz") }
                Button("PDF") { export("pdf") }
                Button("MusicXML") { export("musicxml") }
            } label: { Label("Exportar", systemImage: "square.and.arrow.up") }
                .disabled(store.pages.isEmpty)
            Divider()
            Button { showTraining = true } label: { Label("Treinar com minha letra", systemImage: "graduationcap") }
            Toggle(isOn: $store.fingerDraws) { Label("Dedo escreve", systemImage: "hand.point.up.left") }
        } label: {
            Image(systemName: "line.3.horizontal").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Arquivo")
        .accessibilityIdentifier("fileMenu")
    }

    private var toolMenu: some View {
        Menu {
            Picker("Ferramenta", selection: $store.tool) {
                ForEach(Tool.allCases) { t in Label(t.label, systemImage: t.icon).tag(t) }
            }
            Toggle(isOn: $store.fingerDraws) { Label("Dedo escreve", systemImage: "hand.point.up.left") }
            Toggle(isOn: $store.pranchetaOpen) { Label("Prancheta", systemImage: "rectangle.bottomhalf.inset.filled") }
        } label: {
            Image(systemName: store.tool.icon).font(.title3).frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityLabel("Ferramentas: \(store.tool.label)")
    }

    private func export(_ kind: String) {
        Task {
            if let url = await store.exportFile(kind: kind) {
                exportURL = url
                showExport = true
            }
        }
    }
}

struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Cartão de aviso (durações que não fecham).
struct WarningCard: View {
    @ObservedObject var store: ScoreStore
    var warning: DurationWarning

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("O compasso não fecha", systemImage: "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(.orange)
            Text(warning.message).font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Corrigir") { store.resolveWarning(convertAnyway: false) }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                if warning.canConvertAnyway {
                    Button("Converter assim") { store.resolveWarning(convertAnyway: true) }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 8)
        .accessibilityIdentifier("durationWarning")
    }
}

/// Cartão de alternativas ao tocar numa nota reconhecida.
struct AlternativesCard: View {
    @ObservedObject var store: ScoreStore
    var context: AlternativesContext

    var body: some View {
        let event = context.record.events[context.eventIndex].event
        VStack(alignment: .leading, spacing: 10) {
            Text("Entendi: \(event.label). Era outra coisa?").font(.headline)
            HStack(spacing: 8) {
                ForEach(event.alternatives) { alt in
                    Button(alt.label) { store.chooseAlternative(alt) }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                }
                Button("Está certo") { store.alternatives = nil }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 8)
    }
}
