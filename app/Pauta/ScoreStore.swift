import SwiftUI
import UniformTypeIdentifiers

/// Estado da partitura aberta e as ações da interface (etapa 1: abrir, editar, tocar, salvar).
@MainActor
final class ScoreStore: ObservableObject {
    @Published var pages: [EngineSession.RenderedPage] = []
    @Published var title: String = "Pauta"
    @Published var status: String = ""
    @Published var busy = false
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var hasSelection = false
    @Published var noteInput = false
    @Published var duration = 4
    @Published var isPlaying = false
    @Published var isDirty = false

    let engine = EngineSession()
    private let player = AudioPlayer()
    private var documentURL: URL?
    private var accessing = false

    nonisolated static let renderDPI = 144

    init() {
        player.onFinish = { [weak self] in self?.isPlaying = false }
    }

    // MARK: Abrir

    func openSample() {
        guard let url = Bundle.main.url(forResource: "Exemplo", withExtension: "mscz") else {
            status = "Exemplo não encontrado no app."
            return
        }
        let dest = Self.documentsURL.appendingPathComponent("Exemplo.mscz")
        if !FileManager.default.fileExists(atPath: dest.path) {
            try? FileManager.default.copyItem(at: url, to: dest)
        }
        open(url: dest)
    }

    func open(url: URL) {
        stopPlayback()
        if accessing, let old = documentURL { old.stopAccessingSecurityScopedResource() }
        accessing = url.startAccessingSecurityScopedResource()
        documentURL = url
        title = url.deletingPathExtension().lastPathComponent
        Task { await run("Abrindo…") {
            _ = try await self.engine.open(url: url)
            try await self.reloadPages()
            self.isDirty = false
            self.status = ""
        } }
    }

    // MARK: Edição

    func tap(page: Int, normalized p: CGPoint) {
        let insert = noteInput
        let x = Double(p.x), y = Double(p.y)
        Task { await run(nil) {
            let state = try await self.engine.edit { s in
                if insert {
                    return try s.insertNote(pageIndex: page, normalizedX: x, normalizedY: y)
                } else {
                    return try s.selectElement(pageIndex: page, normalizedX: x, normalizedY: y, hitRadiusScale: 1.0)
                }
            }
            try await self.apply(state, changed: insert)
        } }
    }

    func toggleNoteInput() {
        let enable = !noteInput
        perform(changed: false) { s in try s.setNoteInputEnabled(enable) }
    }

    func setDuration(_ code: Int) {
        duration = code
        perform(changed: hasSelection && !noteInput) { s in try s.applyDuration(code: code) }
    }

    func pitchUp() { perform { s in try s.moveSelectedPitchUp() } }
    func pitchDown() { perform { s in try s.moveSelectedPitchDown() } }
    func deleteSelection() { perform { s in try s.deleteSelection() } }
    func undo() { perform { s in try s.undoEdit() } }
    func redo() { perform { s in try s.redoEdit() } }

    private func perform(changed: Bool = true, _ body: @escaping (MSRRenderSession) throws -> MSREditState?) {
        Task { await run(nil) {
            let state = try await self.engine.edit(body)
            try await self.apply(state, changed: changed)
        } }
    }

    private func apply(_ state: MSREditState?, changed: Bool) async throws {
        if let state {
            canUndo = state.canUndo
            canRedo = state.canRedo
            hasSelection = state.selection != nil
            noteInput = state.noteInputEnabled
            if state.durationCode > 0 { duration = state.durationCode }
        }
        if changed { isDirty = true }
        try await reloadPages()
    }

    private func reloadPages() async throws {
        pages = try await engine.renderPages(dpi: Self.renderDPI)
    }

    // MARK: Salvar

    func save() {
        guard let url = documentURL else { return }
        Task { await run("Salvando…") {
            try await self.engine.save(to: url)
            self.isDirty = false
            self.status = "Salvo."
        } }
    }

    // MARK: Tocar

    func togglePlayback() {
        if isPlaying { stopPlayback(); return }
        guard let sf = Bundle.main.path(forResource: "SoundFont", ofType: "sf2") else {
            status = "Banco de sons não encontrado no app."
            return
        }
        Task { await run("Preparando o som…") {
            guard let audio = try await self.engine.mixedAudio(soundFont: sf) else { return }
            try self.player.play(audio)
            self.isPlaying = true
            self.status = ""
        } }
    }

    func stopPlayback() {
        player.stop()
        isPlaying = false
    }

    // MARK: Utilidades

    private func run(_ message: String?, _ body: @escaping () async throws -> Void) async {
        if let message { status = message }
        busy = true
        defer { busy = false }
        do { try await body() } catch {
            status = "Erro: \(error.localizedDescription)"
        }
    }

    nonisolated static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static let scoreTypes: [UTType] = {
        var types: [UTType] = [.data]
        if let mscz = UTType(filenameExtension: "mscz") { types.insert(mscz, at: 0) }
        return types
    }()
}
