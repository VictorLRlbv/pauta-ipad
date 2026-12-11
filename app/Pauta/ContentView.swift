import SwiftUI

/// Tela provisória da etapa 1. O layout definitivo (papel primeiro, prancheta, paletas) é a etapa 2.
struct ContentView: View {
    @EnvironmentObject var store: ScoreStore
    @State private var importing = false
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ExpiryBanner()
                if store.pages.isEmpty {
                    emptyState
                } else {
                    scoreView
                    editBar
                }
            }
            .navigationTitle(store.title + (store.isDirty ? " •" : ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { topBar }
            .fileImporter(isPresented: $importing, allowedContentTypes: ScoreStore.scoreTypes) { result in
                if case .success(let url) = result { store.open(url: url) }
            }
            .overlay(alignment: .bottom) {
                if !store.status.isEmpty {
                    Text(store.status)
                        .font(.callout)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.bottom, 90)
                        .accessibilityIdentifier("status")
                }
            }
        }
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

    private var scoreView: some View {
        GeometryReader { geo in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(spacing: 24) {
                    ForEach(store.pages) { page in
                        let width = geo.size.width * 0.95 * zoom * pinch
                        let height = width * page.image.size.height / max(page.image.size.width, 1)
                        Image(uiImage: page.image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: width, height: height)
                            .background(Color.white)
                            .shadow(radius: 3)
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { pt in
                                store.tap(page: page.id, normalized: CGPoint(x: pt.x / width, y: pt.y / height))
                            }
                    }
                }
                .padding(.vertical, 24)
                .frame(minWidth: geo.size.width)
            }
            .background(Color(uiColor: .secondarySystemBackground))
            .gesture(MagnificationGesture()
                .updating($pinch) { value, state, _ in state = value }
                .onEnded { value in zoom = min(max(zoom * value, 0.5), 4) })
            .accessibilityIdentifier("score")
        }
    }

    private var editBar: some View {
        HStack(spacing: 6) {
            Toggle(isOn: Binding(get: { store.noteInput }, set: { _ in store.toggleNoteInput() })) {
                Label("Nota", systemImage: "music.note")
            }
            .toggleStyle(.button)
            .accessibilityIdentifier("noteInput")

            Divider().frame(height: 30)

            ForEach([(1, "Semibreve"), (2, "Mínima"), (4, "Semínima"), (8, "Colcheia"), (16, "Semicolcheia")], id: \.0) { code, name in
                Button { store.setDuration(code) } label: {
                    Text(durationGlyph(code)).font(.title3).frame(minWidth: 44, minHeight: 44)
                }
                .background(store.duration == code ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(name)
            }

            Divider().frame(height: 30)

            Button { store.pitchUp() } label: { Image(systemName: "arrow.up").frame(minWidth: 44, minHeight: 44) }
                .disabled(!store.hasSelection).accessibilityLabel("Subir nota")
            Button { store.pitchDown() } label: { Image(systemName: "arrow.down").frame(minWidth: 44, minHeight: 44) }
                .disabled(!store.hasSelection).accessibilityLabel("Descer nota")
            Button(role: .destructive) { store.deleteSelection() } label: { Image(systemName: "trash").frame(minWidth: 44, minHeight: 44) }
                .disabled(!store.hasSelection).accessibilityLabel("Apagar")
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private var topBar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button { importing = true } label: { Image(systemName: "folder") }.accessibilityLabel("Abrir")
            Button { store.save() } label: { Image(systemName: "square.and.arrow.down") }
                .disabled(store.pages.isEmpty).accessibilityLabel("Salvar")
                .accessibilityIdentifier("save")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if store.busy { ProgressView() }
            Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!store.canUndo).accessibilityLabel("Desfazer")
            Button { store.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!store.canRedo).accessibilityLabel("Refazer")
            Button { store.togglePlayback() } label: { Image(systemName: store.isPlaying ? "stop.fill" : "play.fill") }
                .disabled(store.pages.isEmpty).accessibilityLabel(store.isPlaying ? "Parar" : "Tocar")
                .accessibilityIdentifier("play")
        }
    }

    private func durationGlyph(_ code: Int) -> String {
        switch code {
        case 1: return "𝅝"
        case 2: return "𝅗𝅥"
        case 4: return "♩"
        case 8: return "♪"
        default: return "𝅘𝅥𝅯"
        }
    }
}
