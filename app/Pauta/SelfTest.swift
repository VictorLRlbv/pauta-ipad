import Foundation

/// Teste automático da etapa 1, rodado no simulador da nuvem com o argumento `-selftest`.
/// Abre o exemplo, edita, desfaz/refaz, salva, reabre e gera o áudio. Grava o resultado em
/// Documents/selftest.json para o workflow conferir.
enum SelfTest {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("-selftest") }
    static var openSampleRequested: Bool { ProcessInfo.processInfo.arguments.contains("-openSample") }

    struct Step: Codable { let name: String; let ok: Bool; let detail: String }

    @MainActor
    static func run(store: ScoreStore) async {
        var steps: [Step] = []
        func record(_ name: String, _ ok: Bool, _ detail: String = "") {
            steps.append(Step(name: name, ok: ok, detail: detail))
            print("SELFTEST \(ok ? "OK  " : "FAIL") \(name) \(detail)")
        }
        let engine = EngineSession()
        let docs = ScoreStore.documentsURL
        do {
            guard let sample = Bundle.main.url(forResource: "Exemplo", withExtension: "mscz") else {
                record("exemplo no app", false); return finish(steps)
            }
            let work = docs.appendingPathComponent("selftest-in.mscz")
            try? FileManager.default.removeItem(at: work)
            try FileManager.default.copyItem(at: sample, to: work)

            let t0 = Date()
            let pageCount = try await engine.open(url: work)
            record("abrir", pageCount > 0, "\(pageCount) páginas em \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")

            let t1 = Date()
            let pages = try await engine.renderPages(dpi: ScoreStore.renderDPI)
            record("desenhar", !pages.isEmpty, "\(pages.count) páginas em \(String(format: "%.1f", Date().timeIntervalSince(t1)))s")

            let selected = try await engine.edit { s in try s.selectAll() }
            record("selecionar tudo", selected?.selection != nil)
            let edited = try await engine.edit { s in try s.moveSelectedPitchUp() }
            record("editar (subir altura)", edited?.canUndo == true)
            let undone = try await engine.edit { s in try s.undoEdit() }
            record("desfazer", undone?.canRedo == true)
            let redone = try await engine.edit { s in try s.redoEdit() }
            record("refazer", redone?.canUndo == true)

            let out = docs.appendingPathComponent("selftest-out.mscz")
            try? FileManager.default.removeItem(at: out)
            try await engine.save(to: out)
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
            record("salvar", size > 0, "\(size) bytes")

            let reopened = EngineSession()
            let reCount = try await reopened.open(url: out)
            record("reabrir o salvo", reCount > 0, "\(reCount) páginas")

            if let sf = Bundle.main.path(forResource: "SoundFont", ofType: "sf2") {
                let t2 = Date()
                if let audio = try await engine.mixedAudio(soundFont: sf) {
                    let samples = audio.interleavedFloat32Samples
                    var peak: Float = 0
                    samples.withUnsafeBytes { raw in
                        for v in raw.bindMemory(to: Float.self) { peak = max(peak, abs(v)) }
                    }
                    record("gerar som", audio.durationSeconds > 0 && peak > 0.001,
                           String(format: "%.1fs de áudio, pico %.3f, em %.1fs", audio.durationSeconds, peak, Date().timeIntervalSince(t2)))
                } else {
                    record("gerar som", false, "sem áudio")
                }
            } else {
                record("gerar som", false, "banco de sons ausente")
            }
        } catch {
            record("erro", false, error.localizedDescription)
        }
        finish(steps)
        store.openSample()
    }

    private static func finish(_ steps: [Step]) {
        let url = ScoreStore.documentsURL.appendingPathComponent("selftest.json")
        if let data = try? JSONEncoder().encode(steps) { try? data.write(to: url) }
        print("SELFTEST DONE")
    }
}
