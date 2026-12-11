import Foundation
import CoreGraphics

/// Exemplos desenhados pelo usuário e resultados dos testes de acerto, guardados em
/// Documents/Treino (aparecem no app Arquivos e vão junto no backup do iPad).
final class TrainingStore: ObservableObject {
    static let shared = TrainingStore()

    struct Sample: Codable, Identifiable {
        var id = UUID()
        var symbol: SymbolClass
        var strokes: [[CGPoint]]
        var date = Date()
    }

    /// Uma tentativa do teste: o que foi pedido e o que o app entendeu.
    struct Trial: Codable, Identifiable {
        var id = UUID()
        var group: RecognitionGroup
        var prompt: String
        var recognized: String
        var correct: Bool
        var date = Date()
    }

    @Published private(set) var samples: [Sample] = []
    @Published private(set) var trials: [Trial] = []
    private(set) var recognizer = PDollar()

    private let folder: URL
    private var samplesURL: URL { folder.appendingPathComponent("exemplos.json") }
    private var trialsURL: URL { folder.appendingPathComponent("testes.json") }

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Treino", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        load()
        rebuild()
    }

    func count(of symbol: SymbolClass) -> Int { samples.filter { $0.symbol == symbol }.count }

    func add(symbol: SymbolClass, strokes: [[CGPoint]]) {
        guard !strokes.isEmpty else { return }
        samples.append(Sample(symbol: symbol, strokes: strokes))
        save(); rebuild()
    }

    func removeLast(of symbol: SymbolClass) {
        if let i = samples.lastIndex(where: { $0.symbol == symbol }) {
            samples.remove(at: i)
            save(); rebuild()
        }
    }

    func record(_ trial: Trial) {
        trials.append(trial)
        save()
    }

    func clearTrials() {
        trials.removeAll()
        save()
    }

    /// Acerto por grupo nos testes feitos pelo usuário: (acertos, tentativas).
    func trialAccuracy() -> [RecognitionGroup: (Int, Int)] {
        var out: [RecognitionGroup: (Int, Int)] = [:]
        for t in trials {
            let cur = out[t.group] ?? (0, 0)
            out[t.group] = (cur.0 + (t.correct ? 1 : 0), cur.1 + 1)
        }
        return out
    }

    /// Acerto "deixando um de fora" nos exemplos do usuário: cada exemplo é reconhecido usando
    /// só os outros exemplos e os modelos de fábrica. Mede o acerto na letra do usuário sem
    /// precisar desenhar de novo.
    func leaveOneOutAccuracy() -> [RecognitionGroup: (Int, Int)] {
        var out: [RecognitionGroup: (Int, Int)] = [:]
        for s in samples {
            var r = PDollar()
            for (c, strokes) in BuiltinTemplates.all() { r.add(name: c.rawValue, strokes: strokes) }
            for o in samples where o.id != s.id { r.add(name: o.symbol.rawValue, strokes: o.strokes) }
            let best = r.rank(strokes: s.strokes).first?.name
            let cur = out[s.symbol.group] ?? (0, 0)
            out[s.symbol.group] = (cur.0 + (best == s.symbol.rawValue ? 1 : 0), cur.1 + 1)
        }
        return out
    }

    // MARK: Interno

    private func rebuild() {
        var r = PDollar()
        for (c, strokes) in BuiltinTemplates.all() { r.add(name: c.rawValue, strokes: strokes) }
        for s in samples { r.add(name: s.symbol.rawValue, strokes: s.strokes) }
        recognizer = r
    }

    private func load() {
        if let d = try? Data(contentsOf: samplesURL), let v = try? JSONDecoder().decode([Sample].self, from: d) { samples = v }
        if let d = try? Data(contentsOf: trialsURL), let v = try? JSONDecoder().decode([Trial].self, from: d) { trials = v }
    }

    private func save() {
        let enc = JSONEncoder()
        if let d = try? enc.encode(samples) { try? d.write(to: samplesURL, options: .atomic) }
        if let d = try? enc.encode(trials) { try? d.write(to: trialsURL, options: .atomic) }
    }
}
