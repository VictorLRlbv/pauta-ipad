import Foundation
import UIKit

/// Teste automático, rodado no simulador da nuvem com o argumento `-selftest`.
/// 1. Motor: abrir, desenhar, editar, desfazer/refazer, salvar, reabrir, gerar som.
/// 2. Reconhecimento: escrita sintética (gerada por código) passando pelo reconhecedor.
/// 3. Conversão: tinta sintética na partitura e na prancheta virando notas no MuseScore,
///    aviso de compasso que não fecha e "desfazer" devolvendo a tinta.
/// Grava Documents/selftest.json. A escrita sintética só prova que o caminho funciona;
/// o acerto na letra de verdade é medido no iPad, na tela de treino.
enum SelfTest {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("-selftest") }
    static var openSampleRequested: Bool { ProcessInfo.processInfo.arguments.contains("-openSample") }

    struct Step: Codable { let group: String; let name: String; let ok: Bool; let detail: String }

    @MainActor
    static func run(store: ScoreStore) async {
        var steps: [Step] = []
        func record(_ group: String, _ name: String, _ ok: Bool, _ detail: String = "") {
            steps.append(Step(group: group, name: name, ok: ok, detail: detail))
            print("SELFTEST \(ok ? "OK  " : "FAIL") [\(group)] \(name) \(detail)")
        }
        let docs = ScoreStore.documentsURL
        guard let sample = Bundle.main.url(forResource: "Exemplo", withExtension: "mscz") else {
            record("motor", "exemplo no app", false)
            finish(steps); return
        }

        // 1. Motor
        let engine = EngineSession()
        do {
            let work = docs.appendingPathComponent("selftest-in.mscz")
            try? FileManager.default.removeItem(at: work)
            try FileManager.default.copyItem(at: sample, to: work)

            let t0 = Date()
            let pageCount = try await engine.open(url: work)
            record("motor", "abrir", pageCount > 0, "\(pageCount) páginas em \(secs(t0))")

            let t1 = Date()
            let pages = try await engine.renderPages(dpi: ScoreStore.renderDPI)
            let vector = pages.filter { $0.pdf != nil }.count
            record("motor", "desenhar", !pages.isEmpty, "\(pages.count) páginas (\(vector) em vetor) em \(secs(t1))")

            let regions = await engine.measureRegions()
            record("motor", "achar os compassos", !regions.isEmpty, "\(regions.count) compassos")

            let selected = try await engine.edit { s in try s.selectAll() }
            record("motor", "selecionar tudo", selected?.selection != nil)
            let edited = try await engine.edit { s in try s.moveSelectedPitchUp() }
            record("motor", "editar (subir altura)", edited?.canUndo == true)
            let undone = try await engine.edit { s in try s.undoEdit() }
            record("motor", "desfazer", undone?.canRedo == true)
            let redone = try await engine.edit { s in try s.redoEdit() }
            record("motor", "refazer", redone?.canUndo == true)

            let out = docs.appendingPathComponent("selftest-out.mscz")
            try? FileManager.default.removeItem(at: out)
            try await engine.save(to: out)
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
            record("motor", "salvar", size > 0, "\(size) bytes")

            let reopened = EngineSession()
            let reCount = try await reopened.open(url: out)
            record("motor", "reabrir o salvo", reCount > 0, "\(reCount) páginas")

            if let sf = Bundle.main.path(forResource: "SoundFont", ofType: "sf2") {
                let t2 = Date()
                if let audio = try await engine.mixedAudio(soundFont: sf) {
                    var peak: Float = 0
                    audio.interleavedFloat32Samples.withUnsafeBytes { raw in
                        for v in raw.bindMemory(to: Float.self) { peak = max(peak, abs(v)) }
                    }
                    record("motor", "gerar som", audio.durationSeconds > 0 && peak > 0.001,
                           String(format: "%.1fs de áudio, pico %.3f", audio.durationSeconds, Double(peak)) + ", em " + secs(t2))
                } else {
                    record("motor", "gerar som", false, "sem áudio")
                }
            } else {
                record("motor", "gerar som", false, "banco de sons ausente")
            }
        } catch {
            record("motor", "erro", false, error.localizedDescription)
        }

        // 2. Reconhecimento com escrita sintética
        let parser = NotationParser(recognizer: store.training.recognizer)
        for c in Synthetic.cases() {
            let r = parser.parse(strokes: c.strokes, staff: StaffFrame(topLines: [4]))
            record("reconhecimento", c.name, c.check(r), describe(r))
        }
        let t3 = Date()
        let parsedBig = parser.parse(strokes: Synthetic.bigMeasure(), staff: StaffFrame(topLines: [4]))
        record("reconhecimento", "velocidade (16 notas)", parsedBig.events.count == 16, "\(parsedBig.events.count) eventos em \(secs(t3))")

        // 3. Conversão de verdade no MuseScore
        let work2 = docs.appendingPathComponent("selftest-conv.mscz")
        try? FileManager.default.removeItem(at: work2)
        try? FileManager.default.copyItem(at: sample, to: work2)
        await store.openNow(url: work2)
        if store.regions.count >= 4 {
            let m = store.regions[1]
            let info = await store.engine.measureInfo(page: m.page, measure: m.rect, y: m.rect.minY + store.spaceNorm.height * 2)
            let q = info?.quarters ?? 3
            // 4/4, 3/4… = semínimas; 6/8, 9/8… = semínimas pontuadas.
            let dotted = abs(q - q.rounded()) > 0.01
            let beats = dotted ? Int((q / 1.5).rounded()) : Int(q.rounded())
            record("conversão", "ler fórmula de compasso", info != nil, info.map { "\($0.numerator)/\($0.denominator), armadura \($0.key)" } ?? "")
            store.warning = nil

            // Tantas notas quanto o compasso pede, escritas na pauta de cima.
            let strokes = Synthetic.quartersOnPage(measure: m.rect, count: beats, space: store.spaceNorm, dotted: dotted)
            for s in strokes { store.addStroke(s, page: m.page) }
            let before = store.conversions.count
            await store.convertScoreMeasure(m, force: true)
            let report = store.lastReport
            let converted = store.conversions.count == before + 1
            record("conversão", "caneta na partitura vira notas", converted && (report?.problems.isEmpty ?? false),
                   "inseridos \(report?.inserted ?? 0); \(report?.problems.joined(separator: " ") ?? store.status)")
            let inkLeft = (store.pageInk[m.page] ?? []).count
            record("conversão", "tinta convertida some da tela", inkLeft == 0, "\(inkLeft) traços restantes")

            // Desfazer devolve a tinta.
            if let rec = store.conversions.last {
                await store.undoConversion(rec)
                let back = (store.pageInk[m.page] ?? []).count
                record("conversão", "desfazer volta a tinta original", back == strokes.count, "\(back) de \(strokes.count) traços")
                store.clearInk(surface: .page(m.page))
            }

            // Compasso que não fecha: avisa e não converte.
            let m2 = store.regions[2]
            let short = Synthetic.quartersOnPage(measure: m2.rect, count: max(1, beats - 1), space: store.spaceNorm, dotted: dotted)
            for s in short { store.addStroke(s, page: m2.page) }
            let before2 = store.conversions.count
            await store.convertScoreMeasure(m2, force: true)
            let warned = store.warning != nil && store.conversions.count == before2
            record("conversão", "durações que não fecham geram aviso", warned, store.warning?.message ?? store.status)
            store.resolveWarning(convertAnyway: false)
            store.clearInk(surface: .page(m2.page))

            // Prancheta: semínimas na pauta grande, convertidas no compasso escolhido.
            let m3 = store.regions[3]
            store.currentMeasure = m3
            store.targetY = m3.rect.minY + store.spaceNorm.height * 2
            let pStrokes = Synthetic.quartersOnPrancheta(count: beats, dotted: dotted)
            for s in pStrokes { store.addPranchetaStroke(s, measureWidth: 40) }
            let before3 = store.conversions.count
            await store.convertPrancheta(force: true)
            let ok3 = store.conversions.count == before3 + 1 && (store.lastReport?.problems.isEmpty ?? false)
            record("conversão", "prancheta vira notas", ok3, store.lastReport?.problems.joined(separator: " ") ?? store.status)

            // Salvar com as notas novas e reabrir.
            let out2 = docs.appendingPathComponent("selftest-conv-out.mscz")
            try? FileManager.default.removeItem(at: out2)
            do {
                try await store.engine.save(to: out2)
                let check = EngineSession()
                let n = try await check.open(url: out2)
                record("conversão", "salvar e reabrir depois de converter", n > 0)
            } catch {
                record("conversão", "salvar e reabrir depois de converter", false, error.localizedDescription)
            }
            // Deixa tinta na tela para a captura mostrar os dois estados.
            let demo = Synthetic.quartersOnPage(measure: store.regions[min(5, store.regions.count - 1)].rect, count: 2, space: store.spaceNorm)
            for s in demo { store.addStroke(s, page: store.regions[min(5, store.regions.count - 1)].page) }
        } else {
            record("conversão", "compassos no exemplo", false, "\(store.regions.count) compassos")
        }
        finish(steps)
    }

    private static func secs(_ t: Date) -> String { String(format: "%.1fs", Date().timeIntervalSince(t)) }

    private static func finish(_ steps: [Step]) {
        let url = ScoreStore.documentsURL.appendingPathComponent("selftest.json")
        if let data = try? JSONEncoder().encode(steps) { try? data.write(to: url) }
        print("SELFTEST DONE")
    }
}

/// Escrita sintética para o teste (em espaços de pauta; pauta com a linha de cima em y = 4).
enum Synthetic {
    struct Case { var name: String; var strokes: [InkStroke]; var check: (ParseResult) -> Bool }

    private static var clock: TimeInterval = 1000

    static func stroke(_ pts: [CGPoint]) -> InkStroke {
        var out: [InkPoint] = []
        for p in pts {
            clock += 0.012
            out.append(InkPoint(x: p.x, y: p.y, t: clock, force: 0.5))
        }
        clock += 0.25
        return InkStroke(points: out)
    }

    static func line(_ a: CGPoint, _ b: CGPoint, n: Int = 12) -> InkStroke {
        stroke((0...n).map { i in let t = CGFloat(i) / CGFloat(n); return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) })
    }

    /// Cabeça cheia desenhada como rabisco.
    static func filledHead(_ c: CGPoint) -> InkStroke {
        var pts: [CGPoint] = []
        for i in 0...7 {
            let y = c.y - 0.38 + CGFloat(i) * 0.11
            let half = 0.6 * sqrt(max(0, 1 - pow((y - c.y) / 0.45, 2)))
            pts.append(CGPoint(x: c.x - half, y: y))
            pts.append(CGPoint(x: c.x + half, y: y + 0.05))
        }
        return stroke(pts)
    }

    static func openHead(_ c: CGPoint) -> InkStroke {
        stroke(BuiltinTemplates.ellipse(cx: c.x, cy: c.y, rx: 0.62, ry: 0.42, n: 20) + [CGPoint(x: c.x + 0.6, y: c.y - 0.12)])
    }

    static func stemUp(_ c: CGPoint, length: CGFloat = 3.3) -> InkStroke { line(CGPoint(x: c.x + 0.6, y: c.y), CGPoint(x: c.x + 0.6, y: c.y - length)) }

    static func flag(_ c: CGPoint, length: CGFloat = 3.3, offset: CGFloat = 0) -> InkStroke {
        let top = CGPoint(x: c.x + 0.6, y: c.y - length + offset)
        return stroke([top, CGPoint(x: top.x + 0.5, y: top.y + 0.6), CGPoint(x: top.x + 0.9, y: top.y + 1.3), CGPoint(x: top.x + 0.6, y: top.y + 2.0)])
    }

    static func dot(_ p: CGPoint) -> InkStroke {
        stroke([p, CGPoint(x: p.x + 0.08, y: p.y + 0.05), CGPoint(x: p.x + 0.12, y: p.y)])
    }

    static func template(_ c: SymbolClass, at origin: CGPoint, width: CGFloat, height: CGFloat) -> [InkStroke] {
        guard let t = BuiltinTemplates.all().first(where: { $0.0 == c }) else { return [] }
        return t.1.map { s in stroke(s.map { CGPoint(x: origin.x + $0.x * width, y: origin.y + $0.y * height) }) }
    }

    static func cases() -> [Case] {
        let mid: CGFloat = 6 // linha do meio
        var list: [Case] = []
        let c0 = CGPoint(x: 6, y: mid)
        list.append(Case(name: "semínima", strokes: [filledHead(c0), stemUp(c0)]) { r in
            r.events.count == 1 && r.events[0].durationCode == 4 && r.events[0].dots == 0 })
        list.append(Case(name: "mínima", strokes: [openHead(c0), stemUp(c0)]) { r in
            r.events.count == 1 && r.events[0].durationCode == 2 })
        list.append(Case(name: "semibreve", strokes: [openHead(c0)]) { r in
            r.events.count == 1 && r.events[0].durationCode == 1 })
        list.append(Case(name: "colcheia com bandeirinha", strokes: [filledHead(c0), stemUp(c0), flag(c0)]) { r in
            r.events.count == 1 && r.events[0].durationCode == 8 })
        list.append(Case(name: "semicolcheia", strokes: [filledHead(c0), stemUp(c0), flag(c0), flag(c0, offset: 0.9)]) { r in
            r.events.count == 1 && r.events[0].durationCode == 16 })
        var beamed: [InkStroke] = []
        for i in 0..<4 {
            let c = CGPoint(x: 4 + CGFloat(i) * 2.4, y: mid - CGFloat(i % 2) * 0.5)
            beamed += [filledHead(c), stemUp(c, length: 3.3 - CGFloat(i % 2) * 0.5)]
        }
        beamed.append(line(CGPoint(x: 4.6, y: mid - 3.3), CGPoint(x: 4.6 + 3 * 2.4, y: mid - 3.3)))
        list.append(Case(name: "quatro colcheias com barra", strokes: beamed) { r in
            r.events.count == 4 && r.events.allSatisfy { $0.durationCode == 8 } })
        list.append(Case(name: "mínima pontuada", strokes: [openHead(c0), stemUp(c0), dot(CGPoint(x: c0.x + 1.1, y: mid - 0.3))]) { r in
            r.events.count == 1 && r.events[0].durationCode == 2 && r.events[0].dots == 1 })
        list.append(Case(name: "acorde de três notas", strokes: [filledHead(c0), filledHead(CGPoint(x: c0.x, y: mid - 1)),
                                                                 filledHead(CGPoint(x: c0.x, y: mid - 2)), stemUp(c0, length: 5.3)]) { r in
            r.events.count == 1 && r.events[0].heads.count == 3 })
        // Acidentes com a proporção dos modelos (escala igual na largura e na altura).
        let sharp = template(.sharp, at: CGPoint(x: c0.x - 0.6 - 0.4 - 0.9 * 2.8, y: mid - 1.4), width: 2.8, height: 2.8)
        list.append(Case(name: "semínima com sustenido", strokes: sharp + [filledHead(c0), stemUp(c0)]) { r in
            r.events.count == 1 && r.events[0].heads.first?.accidental == .sharp })
        let flat = template(.flat, at: CGPoint(x: c0.x - 0.6 - 0.4 - 0.72 * 2.4, y: mid - 1.9), width: 2.4, height: 2.4)
        list.append(Case(name: "semínima com bemol", strokes: flat + [filledHead(c0), stemUp(c0)]) { r in
            r.events.count == 1 && r.events[0].heads.first?.accidental == .flat })
        list.append(Case(name: "pausa de semínima", strokes: template(.rest4, at: CGPoint(x: 6, y: 4.5), width: 1.2, height: 3)) { r in
            r.events.count == 1 && r.events[0].isRest && r.events[0].durationCode == 4 })
        let a = CGPoint(x: 4, y: mid), b = CGPoint(x: 8, y: mid)
        var tie = [filledHead(a), stemUp(a), filledHead(b), stemUp(b)]
        tie.append(stroke((0...14).map { i in
            let t = CGFloat(i) / 14
            return CGPoint(x: a.x + 0.4 + (b.x - a.x - 0.8) * t, y: mid + 0.8 + 0.6 * sin(.pi * t))
        }))
        list.append(Case(name: "ligadura de valor", strokes: tie) { r in r.events.count == 2 && r.events[0].tieToNext })
        list.append(Case(name: "staccato", strokes: [filledHead(c0), stemUp(c0), dot(CGPoint(x: c0.x, y: mid + 1.3))]) { r in
            r.events.count == 1 && r.events[0].articulations.contains("staccato") })
        let mf = template(.dynM, at: CGPoint(x: 5, y: 10.5), width: 1.4, height: 1.2)
            + template(.dynF, at: CGPoint(x: 6.6, y: 10.0), width: 1.0, height: 1.8)
        list.append(Case(name: "dinâmica mf", strokes: [filledHead(c0), stemUp(c0)] + mf) { r in
            r.events.count == 1 && r.events[0].dynamic == "mf" })
        let accent = template(.accent, at: CGPoint(x: c0.x - 0.5, y: mid + 1.2), width: 1.0, height: 0.8)
        list.append(Case(name: "acento", strokes: [filledHead(c0), stemUp(c0)] + accent) { r in
            r.events.count == 1 && r.events[0].articulations.contains("accent") })
        return list
    }

    static func bigMeasure() -> [InkStroke] {
        var out: [InkStroke] = []
        for i in 0..<16 {
            let c = CGPoint(x: 3 + CGFloat(i) * 2.2, y: 6 - CGFloat(i % 4) * 0.5)
            out += [filledHead(c), stemUp(c)]
        }
        return out
    }

    /// Semínimas na pauta de cima de um compasso da partitura (coordenadas da página).
    /// Semínimas (ou semínimas pontuadas) na pauta de cima de um compasso da partitura (coordenadas da página).
    static func quartersOnPage(measure: CGRect, count: Int, space: CGSize, dotted: Bool = false) -> [InkStroke] {
        var out: [InkStroke] = []
        let toPage: (CGPoint) -> CGPoint = { CGPoint(x: $0.x * space.width, y: $0.y * space.height) }
        for i in 0..<count {
            let cx = measure.minX + measure.width * (0.22 + 0.68 * CGFloat(i) / CGFloat(max(count, 1)))
            let c = CGPoint(x: cx / space.width, y: (measure.minY / space.height) + 2)
            out.append(filledHead(c).mapped(toPage))
            out.append(stemUp(c).mapped(toPage))
            if dotted { out.append(dot(CGPoint(x: c.x + 1.0, y: c.y - 0.5)).mapped(toPage)) }
        }
        return out
    }

    static func quartersOnPrancheta(count: Int, dotted: Bool = false) -> [InkStroke] {
        var out: [InkStroke] = []
        for i in 0..<count {
            let c = CGPoint(x: 6 + CGFloat(i) * 5, y: 6 - CGFloat(i) * 0.5)
            out += [filledHead(c), stemUp(c)]
            if dotted { out.append(dot(CGPoint(x: c.x + 1.0, y: c.y - 0.5))) }
        }
        return out
    }
}
