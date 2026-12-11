import Foundation
import UIKit

/// Acesso serializado ao motor do MuseScore. Todas as chamadas ao motor passam por aqui,
/// uma de cada vez, fora da thread principal (o motor leva o trabalho do Qt para a thread certa).
actor EngineSession {
    private let bridge = MuseScoreRenderCoreBridge()
    private var session: MSRRenderSession?

    struct RenderedPage: Identifiable {
        let id: Int
        /// Tamanho da página em pontos (1/72 pol.).
        let size: CGSize
        /// Página vetorial (nítida em qualquer zoom). Se faltar, usa a imagem.
        let pdf: Data?
        let image: UIImage?
    }

    struct MeasureRegion: Identifiable, Equatable {
        var id: Int { index }
        let index: Int
        let page: Int
        /// Retângulo do compasso na página (0…1), altura do sistema inteiro.
        let rect: CGRect
    }

    struct MeasureInfo {
        var numerator: Int
        var denominator: Int
        var key: Int
        var measureIndex: Int
        var quarters: Double { Double(numerator) * 4.0 / Double(max(denominator, 1)) }
    }

    /// Uma nota/acorde/pausa pronta para entrar na partitura.
    struct EngineEvent {
        var isRest: Bool
        var durationCode: Int
        var dots: Int
        /// Alturas MIDI já com a armadura; o acidente escrito é aplicado depois, como no MuseScore.
        var pitches: [Int]
        var accidentals: [AccidentalMark?]
        var tupletGroup: Int?
        var tieToNext: Bool
        var articulations: [String]
        var dynamic: String?
    }

    struct ApplyReport {
        var inserted = 0
        var problems: [String] = []
        var state: MSREditState?
    }

    var pageCount: Int { session?.totalPageCount ?? 0 }
    var isOpen: Bool { session != nil }
    var rawSession: MSRRenderSession? { session }

    func open(url: URL) throws -> Int {
        let s = try bridge.openSession(at: url)
        session = s
        return s.totalPageCount
    }

    func close() { session = nil }

    func partNames() -> [String] { session?.scoreParts.map { $0.name } ?? [] }

    func renderPages(dpi: Int) throws -> [RenderedPage] {
        guard let s = session else { return [] }
        var count: Int = s.totalPageCount
        _ = try? s.refreshTotalPageCount(&count)
        var result: [RenderedPage] = []
        for i in 0..<count {
            let page = try s.renderPage(index: i, dpi: dpi)
            let size = CGSize(width: CGFloat(page.pixelWidth) * 72 / CGFloat(dpi),
                              height: CGFloat(page.pixelHeight) * 72 / CGFloat(dpi))
            let pdf = page.pdfData.isEmpty ? nil : page.pdfData
            let image = page.imageData.isEmpty ? nil : UIImage(data: page.imageData)
            if pdf != nil || image != nil {
                result.append(RenderedPage(id: i, size: size, pdf: pdf, image: image))
            }
        }
        return result
    }

    func measureRegions() -> [MeasureRegion] {
        guard let s = session, let regions = try? s.playbackMeasureRegions() else { return [] }
        var seen = Set<Int>()
        var out: [MeasureRegion] = []
        for r in regions where !seen.contains(r.measureIndex) {
            seen.insert(r.measureIndex)
            out.append(MeasureRegion(index: r.measureIndex, page: r.pageIndex,
                                     rect: CGRect(x: r.normalizedX, y: r.normalizedY, width: r.normalizedWidth, height: r.normalizedHeight)))
        }
        return out
    }

    /// Executa uma edição e devolve o novo estado (seleção, desfazer/refazer, modo nota).
    func edit(_ body: (MSRRenderSession) throws -> MSREditState?) throws -> MSREditState? {
        guard let s = session else { return nil }
        return try body(s)
    }

    func save(to url: URL) throws {
        guard let s = session else { return }
        try s.save(to: url)
    }

    /// Duração total da música em segundos (pelo fim da última nota).
    func playbackLength() -> Double {
        guard let s = session else { return 0 }
        var end = 0.0
        if let notes = try? s.playbackNotes() { for n in notes { end = max(end, n.endTimeSeconds) } }
        if let regions = try? s.playbackMeasureRegions() {
            for r in regions { end = max(end, r.endTimeSeconds, r.startTimeSeconds) }
        }
        return end
    }

    func mixedAudio(soundFont: String, from start: Double = 0) throws -> MSRPlaybackAudioData? {
        guard let s = session else { return nil }
        let length = playbackLength()
        let duration = max(1.0, length - start + 1.5)
        return try s.playbackMixedAudioData(soundFontPath: soundFont,
                                            startTimeSeconds: start,
                                            durationSeconds: duration,
                                            metronomeEnabled: false,
                                            partMixSettings: [:])
    }

    func noteCount() -> Int {
        guard let s = session, let notes = try? s.playbackNotes() else { return 0 }
        return notes.count
    }

    // MARK: Conversão de tinta em notas

    /// Seleciona o compasso na pauta que passa pela altura `y` e lê fórmula de compasso e armadura.
    func measureInfo(page: Int, measure: CGRect, y: CGFloat) -> MeasureInfo? {
        guard let s = session else { return nil }
        guard let st = try? selectMeasure(s, page: page, measure: measure, y: y), let sel = st.selection else { return nil }
        let info = MeasureInfo(numerator: max(1, sel.currentTimeSignatureNumerator),
                               denominator: max(1, sel.currentTimeSignatureDenominator),
                               key: sel.currentKey, measureIndex: sel.measureIndex)
        _ = try? s.clearSelection()
        return info
    }

    private func selectMeasure(_ s: MSRRenderSession, page: Int, measure: CGRect, y: CGFloat) throws -> MSREditState? {
        _ = try? s.setNoteInputEnabled(false)
        _ = try? s.clearSelection()
        let y0 = min(max(y, measure.minY), measure.maxY)
        return try s.selectMeasureRange(pageIndex: page,
                                        startNormalizedX: Double(measure.minX + measure.width * 0.05),
                                        startNormalizedY: Double(y0),
                                        endNormalizedX: Double(measure.maxX - measure.width * 0.05),
                                        endNormalizedY: Double(y0))
    }

    /// Descobre a altura (MIDI) que cada posição escrita tem na pauta, com armadura e clave,
    /// inserindo uma nota de teste e desfazendo em seguida.
    func probePitches(page: Int, measure: CGRect, points: [CGPoint]) -> [Int?] {
        guard let s = session, let first = points.first else { return points.map { _ in nil } }
        var out: [Int?] = []
        guard (try? selectMeasure(s, page: page, measure: measure, y: first.y)) != nil else { return points.map { _ in nil } }
        _ = try? s.setNoteInputEnabled(true)
        for p in points {
            var pitch: Int?
            if let st = try? s.insertNote(pageIndex: page, normalizedX: Double(p.x), normalizedY: Double(p.y)),
               let sel = st.selection, sel.isNote {
                pitch = sel.midiPitch
                _ = try? s.undoEdit()
            }
            out.append(pitch)
        }
        _ = try? s.setNoteInputEnabled(false)
        _ = try? s.clearSelection()
        return out
    }

    /// Escreve os eventos no compasso, do começo, pelos comandos normais de edição do MuseScore
    /// (então salvar, exportar, tocar e desfazer funcionam como sempre).
    func apply(events: [EngineEvent], spans: [ParsedSpan], page: Int, measure: CGRect, y: CGFloat, preferFlats: Bool) -> ApplyReport {
        var report = ApplyReport()
        guard let s = session else { report.problems.append("Nenhuma partitura aberta."); return report }
        do {
            guard let st = try selectMeasure(s, page: page, measure: measure, y: y), let sel = st.selection else {
                report.problems.append("Não consegui selecionar o compasso."); return report
            }
            let measureIndex = sel.measureIndex
            _ = try s.setNoteInputEnabled(true)
            var i = 0
            var openTuplet: Int?
            while i < events.count {
                let e = events[i]
                if let g = e.tupletGroup, g != openTuplet {
                    openTuplet = g
                    _ = try s.applyDuration(code: max(1, e.durationCode / 2))
                    _ = try? s.addTuplet(3)
                }
                _ = try s.applyDuration(code: e.durationCode)
                var dotted = false
                if e.dots > 0 {
                    let ds: MSREditState = try s.toggleDot()
                    dotted = ds.noteInputIsDotted
                }
                var last: MSREditState?
                if e.isRest {
                    last = try s.enterRestAtCursor()
                } else {
                    for (k, p) in e.pitches.enumerated() {
                        last = try s.insertMIDIPitchAtCursor(p, preferFlats: preferFlats, addToCurrentChord: k > 0)
                        if k < e.accidentals.count, let acc = e.accidentals[k] {
                            last = (try? s.changeSelectedAccidental(acc.rawValue)) ?? last
                        }
                    }
                }
                report.inserted += 1
                for a in e.articulations { if let st = try? s.addExpression(a) { last = st } }
                if let d = e.dynamic { if let st = try? s.addExpression(d) { last = st } }
                if dotted { _ = try? s.toggleDot() }
                // Ligadura de valor: o MuseScore cria a nota seguinte já ligada.
                if e.tieToNext, i + 1 < events.count, !e.isRest, events[i + 1].pitches == e.pitches {
                    let n = events[i + 1]
                    _ = try s.applyDuration(code: n.durationCode)
                    if n.dots > 0 { _ = try? s.toggleDot() }
                    if let st = try? s.toggleTie() { last = st; report.inserted += 1 }
                    for a in n.articulations { _ = try? s.addExpression(a) }
                    if let d = n.dynamic { _ = try? s.addExpression(d) }
                    if n.dots > 0 { _ = try? s.toggleDot() }
                    i += 1
                }
                report.state = last
                i += 1
            }
            let afterInput: MSREditState = try s.setNoteInputEnabled(false)
            report.state = afterInput

            // Ligaduras de expressão e hairpins: selecionam do primeiro ao último evento.
            if !spans.isEmpty {
                let positions = chordRestPositions(s, measureIndex: measureIndex)
                for span in spans {
                    guard span.from < positions.count, span.to < positions.count else {
                        report.problems.append("Não achei as notas da ligadura."); continue
                    }
                    let a = positions[span.from], b = positions[span.to]
                    _ = try? s.clearSelection()
                    _ = try? s.selectElement(pageIndex: a.page, normalizedX: Double(a.point.x), normalizedY: Double(a.point.y), hitRadiusScale: 1.0)
                    if span.to != span.from {
                        _ = try? s.extendSelection(pageIndex: b.page, normalizedX: Double(b.point.x), normalizedY: Double(b.point.y))
                    }
                    let kind = span.kind == .slur ? "slur" : span.kind.rawValue
                    if let st = try? s.addExpression(kind) { report.state = st } else {
                        report.problems.append("Não consegui pôr a \(span.kind == .slur ? "ligadura" : "dinâmica").")
                    }
                }
                _ = try? s.clearSelection()
            }
            if let st = try? s.currentEditState() { report.state = st }
        } catch {
            _ = try? s.setNoteInputEnabled(false)
            report.problems.append(error.localizedDescription)
            report.state = try? s.currentEditState()
        }
        return report
    }

    /// Posições das notas/pausas do compasso, na ordem, andando para trás a partir da última inserida.
    private func chordRestPositions(_ s: MSRRenderSession, measureIndex: Int) -> [(page: Int, point: CGPoint)] {
        var out: [(Int, CGPoint, Int64)] = []
        var state = try? s.currentEditState()
        var guardCount = 0
        while let sel = state?.selection, sel.measureIndex == measureIndex, guardCount < 200 {
            if sel.isNote || sel.isRest {
                if !out.contains(where: { $0.2 == sel.tick }) {
                    out.append((sel.pageIndex, CGPoint(x: sel.normalizedX + sel.normalizedWidth / 2,
                                                      y: sel.normalizedY + sel.normalizedHeight / 2), sel.tick))
                }
            }
            state = try? s.selectPreviousElement()
            guardCount += 1
        }
        return out.sorted { $0.2 < $1.2 }.map { (page: $0.0, point: $0.1) }
    }

    /// Muda a duração do evento tocado (alternativas): seleciona e aplica.
    func changeDuration(page: Int, at point: CGPoint, code: Int, dots: Int) -> MSREditState? {
        guard let s = session else { return nil }
        _ = try? s.setNoteInputEnabled(false)
        guard let st = try? s.selectElement(pageIndex: page, normalizedX: Double(point.x), normalizedY: Double(point.y), hitRadiusScale: 1.5),
              st.selection != nil else { return nil }
        var last = try? s.applyDuration(code: code)
        let isDotted = last?.selection?.isDotted ?? false
        if (dots > 0) != isDotted { last = (try? s.toggleDot()) ?? last }
        return last
    }
}
