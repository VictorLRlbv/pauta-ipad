import SwiftUI
import UniformTypeIdentifiers

enum Tool: String, CaseIterable, Identifiable {
    case pen, eraser, select
    var id: String { rawValue }
    var label: String { self == .pen ? "Caneta" : self == .eraser ? "Borracha" : "Seleção" }
    var icon: String { self == .pen ? "pencil.tip" : self == .eraser ? "eraser" : "lasso" }
}

enum Clef { case treble, bass }

/// Aviso quando as durações escritas não fecham com a fórmula de compasso.
struct DurationWarning: Identifiable {
    let id = UUID()
    var message: String
    var canConvertAnyway: Bool
    var surface: InkSurface
}

/// Uma conversão feita: guarda a tinta original para o "desfazer" voltar exatamente a ela.
struct ConversionRecord: Identifiable {
    let id = UUID()
    var surface: InkSurface
    var strokes: [InkStroke]
    var snapshot: URL
    var page: Int
    /// Centro (normalizado na página) de cada evento convertido, com alternativas.
    var events: [(point: CGPoint, event: ParsedEvent)]
    /// Área da tinta original de cada evento (para o toque com a caneta achar o evento).
    var eventAreas: [CGRect]
}

enum HistoryItem {
    case ink(InkSurface, UUID)
    case engine
    case conversion(ConversionRecord)
}

struct AlternativesContext: Identifiable {
    let id = UUID()
    var record: ConversionRecord
    var eventIndex: Int
}

/// Estado da partitura aberta e as ações da interface.
@MainActor
final class ScoreStore: ObservableObject {
    @Published var pages: [EngineSession.RenderedPage] = []
    @Published var regions: [EngineSession.MeasureRegion] = []
    @Published var title: String = "Pauta"
    @Published var status: String = ""
    @Published var busy = false
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var hasSelection = false
    @Published var selectionRects: [(page: Int, rect: CGRect)] = []
    @Published var noteInput = false
    @Published var duration = 4
    @Published var isPlaying = false
    @Published var isDirty = false

    @Published var tool: Tool = .pen
    @Published var fingerDraws: Bool = UserDefaults.standard.bool(forKey: "fingerDraws") {
        didSet { UserDefaults.standard.set(fingerDraws, forKey: "fingerDraws") }
    }
    @Published var pranchetaOpen: Bool = (UserDefaults.standard.object(forKey: "pranchetaOpen") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(pranchetaOpen, forKey: "pranchetaOpen") }
    }

    /// Tinta na partitura, por página (coordenadas 0…1 da página).
    @Published var pageInk: [Int: [InkStroke]] = [:]
    /// Tinta na prancheta (em espaços de pauta).
    @Published var pranchetaInk: [InkStroke] = []
    @Published var pendingMeasure: EngineSession.MeasureRegion?
    @Published var currentMeasure: EngineSession.MeasureRegion?
    @Published var targetY: CGFloat?
    @Published var warning: DurationWarning?
    @Published var alternatives: AlternativesContext?
    @Published var pranchetaStaves = 1
    @Published var pranchetaClefs: [Clef] = [.treble]
    @Published var partName = ""
    @Published var keySignature = 0

    let engine = EngineSession()
    let training = TrainingStore.shared
    private let player = AudioPlayer()
    private(set) var documentURL: URL?
    private var accessing = false
    private var history: [HistoryItem] = []
    private var redoStack: [HistoryItem] = []
    private(set) var conversions: [ConversionRecord] = []
    /// Tamanho de um espaço de pauta, em unidades normalizadas da página (x e y).
    private(set) var spaceNorm = CGSize(width: 1.75 / 210, height: 1.75 / 297)

    nonisolated static let renderDPI = 144

    init() {
        player.onFinish = { [weak self] in self?.isPlaying = false }
    }

    var parser: NotationParser { NotationParser(recognizer: training.recognizer) }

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
        Task { await openNow(url: url) }
    }

    func openNow(url: URL) async {
        await run("Abrindo…") {
            _ = try await self.engine.open(url: url)
            self.history.removeAll(); self.redoStack.removeAll(); self.conversions.removeAll()
            self.pageInk = [:]; self.pranchetaInk = []; self.pendingMeasure = nil
            try await self.reloadPages()
            await self.readScoreSetup()
            self.currentMeasure = self.regions.first
            self.isDirty = false
            self.canUndo = false; self.canRedo = false
            self.status = ""
        }
    }

    private func readScoreSetup() async {
        if let st = try? await engine.edit({ s in try s.currentEditState() }),
           st.pageWidthMillimeters > 0, st.pageHeightMillimeters > 0 {
            let staff = st.staffSizeMillimeters > 0 ? st.staffSizeMillimeters : 7
            let space = staff > 4 ? staff / 4 : staff
            spaceNorm = CGSize(width: space / st.pageWidthMillimeters, height: space / st.pageHeightMillimeters)
        }
        // Instrumento: piano, órgão e harpa usam duas pautas na prancheta.
        let names = await engine.partNames()
        partName = names.first ?? ""
        let first = partName.lowercased()
        let grand = ["piano", "órgão", "orgao", "organ", "harp", "harpa", "teclado", "keyboard", "cravo", "harpsichord", "celesta", "marimba"]
        let bassy = ["bass", "baixo", "cello", "violoncelo", "fagote", "bassoon", "trombone", "tuba", "contrabaixo"]
        if grand.contains(where: { first.contains($0) }) {
            pranchetaStaves = 2; pranchetaClefs = [.treble, .bass]
        } else if bassy.contains(where: { first.contains($0) }) {
            pranchetaStaves = 1; pranchetaClefs = [.bass]
        } else {
            pranchetaStaves = 1; pranchetaClefs = [.treble]
        }
    }

    // MARK: Página e compassos

    func region(at point: CGPoint, page: Int) -> EngineSession.MeasureRegion? {
        if let r = regions.first(where: { $0.page == page && $0.rect.insetBy(dx: -0.004, dy: -0.004).contains(point) }) { return r }
        return regions.filter { $0.page == page && point.x >= $0.rect.minX && point.x <= $0.rect.maxX }
            .min { abs($0.rect.midY - point.y) < abs($1.rect.midY - point.y) }
    }

    func nextRegion(after r: EngineSession.MeasureRegion) -> EngineSession.MeasureRegion? {
        regions.first { $0.index == r.index + 1 }
    }

    func previousRegion(before r: EngineSession.MeasureRegion) -> EngineSession.MeasureRegion? {
        regions.first { $0.index == r.index - 1 }
    }

    // MARK: Toques e seleção

    func tap(page: Int, normalized p: CGPoint) {
        if let r = region(at: p, page: page) { currentMeasure = r; targetY = p.y }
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
            if insert { self.history.append(.engine); self.redoStack.removeAll() }
            try await self.apply(state, changed: insert, render: insert)
        } }
    }

    func selectRange(page: Int, from a: CGPoint, to b: CGPoint) {
        Task { await run(nil) {
            let state = try await self.engine.edit { s in
                try s.selectMeasureRange(pageIndex: page, startNormalizedX: Double(a.x), startNormalizedY: Double(a.y),
                                         endNormalizedX: Double(b.x), endNormalizedY: Double(b.y))
            }
            try await self.apply(state, changed: false, render: false)
        } }
    }

    func clearSelection() {
        perform(changed: false, record: false, render: false) { s in try s.clearSelection() }
    }

    func toggleNoteInput() {
        let enable = !noteInput
        perform(changed: false, record: false, render: false) { s in try s.setNoteInputEnabled(enable) }
    }

    func setDuration(_ code: Int) {
        duration = code
        let changes = hasSelection && !noteInput
        perform(changed: changes, record: changes) { s in try s.applyDuration(code: code) }
    }

    func pitchUp() { perform { s in try s.moveSelectedPitchUp() } }
    func pitchDown() { perform { s in try s.moveSelectedPitchDown() } }
    func deleteSelection() { perform { s in try s.deleteSelection() } }
    func toggleDot() { perform { s in try s.toggleDot() } }
    func toggleRest() { perform { s in try s.toggleRest() } }
    func toggleTie() { perform { s in try s.toggleTie() } }
    func addTuplet() { perform { s in try s.addTuplet(3) } }
    func accidental(_ kind: Int) { perform { s in try s.changeSelectedAccidental(kind) } }
    func expression(_ kind: String) { perform { s in try s.addExpression(kind) } }
    func addMeasures(_ n: Int) { perform { s in try s.addMeasures(n) } }

    private func perform(changed: Bool = true, record: Bool = true, render: Bool = true,
                         _ body: @escaping (MSRRenderSession) throws -> MSREditState?) {
        Task { await run(nil) {
            let state = try await self.engine.edit(body)
            if record { self.history.append(.engine); self.redoStack.removeAll() }
            try await self.apply(state, changed: changed, render: render)
        } }
    }

    private func apply(_ state: MSREditState?, changed: Bool, render: Bool = true) async throws {
        if let state {
            canUndo = state.canUndo || !history.isEmpty
            canRedo = state.canRedo || !redoStack.isEmpty
            hasSelection = state.selection != nil
            noteInput = state.noteInputEnabled
            if state.durationCode > 0 { duration = state.durationCode }
            if let sel = state.selection {
                var rects: [(page: Int, rect: CGRect)] = sel.highlightRects.map { r in
                    (page: sel.pageIndex, rect: CGRect(x: r.normalizedX, y: r.normalizedY, width: r.normalizedWidth, height: r.normalizedHeight))
                }
                if rects.isEmpty, sel.normalizedWidth > 0 {
                    rects = [(page: sel.pageIndex, rect: CGRect(x: sel.normalizedX, y: sel.normalizedY, width: sel.normalizedWidth, height: sel.normalizedHeight))]
                }
                let others = sel.otherPageHighlightRects
                let otherPages = sel.otherPageHighlightPageIndexes
                for i in 0..<min(others.count, otherPages.count) {
                    let r = others[i]
                    rects.append((page: otherPages[i].intValue,
                                  rect: CGRect(x: r.normalizedX, y: r.normalizedY, width: r.normalizedWidth, height: r.normalizedHeight)))
                }
                selectionRects = rects
                keySignature = sel.currentKey
            } else {
                selectionRects = []
            }
        } else {
            canUndo = !history.isEmpty
        }
        if changed { isDirty = true }
        if render { try await reloadPages() }
    }

    /// Muda a cada novo desenho das páginas (a tela só redesenha a partitura quando muda).
    @Published private(set) var pagesGeneration = 0

    func reloadPages() async throws {
        pages = try await engine.renderPages(dpi: Self.renderDPI)
        pagesGeneration += 1
        regions = await engine.measureRegions()
        if let c = currentMeasure { currentMeasure = regions.first { $0.index == c.index } ?? regions.first }
    }

    // MARK: Tinta

    func strokes(on surface: InkSurface) -> [InkStroke] {
        switch surface {
        case .page(let p): return pageInk[p] ?? []
        case .prancheta: return pranchetaInk
        }
    }

    private func setStrokes(_ strokes: [InkStroke], on surface: InkSurface) {
        switch surface {
        case .page(let p): pageInk[p] = strokes
        case .prancheta: pranchetaInk = strokes
        }
    }

    /// Recebe um traço terminado na partitura (coordenadas da página, 0…1).
    func addStroke(_ stroke: InkStroke, page: Int) {
        let bounds = stroke.bounds
        let space = toSpace(stroke)
        let size = space.bounds

        // Toque curto com a caneta: sobre uma nota convertida mostra alternativas; senão seleciona.
        // Perto de tinta ainda não convertida, um toque é um ponto (de aumento ou staccato).
        if size.width < 0.4 && size.height < 0.4 && stroke.endTime - stroke.startTime < 0.35 {
            if showAlternatives(at: bounds.center, page: page) { return }
            let reach = CGSize(width: spaceNorm.width * 3, height: spaceNorm.height * 3)
            let nearInk = (pageInk[page] ?? []).contains {
                $0.bounds.insetBy(dx: -reach.width, dy: -reach.height).contains(bounds.center)
            }
            if !nearInk {
                tap(page: page, normalized: bounds.center)
                return
            }
        }
        // Rabisco sobre algo: apaga. Círculo grande: seleciona.
        if Gestures.isScribble(space) {
            if eraseInk(touching: bounds, surface: .page(page)) { return }
            eraseScore(at: bounds, page: page)
            return
        }
        if Gestures.isLasso(space) {
            selectRange(page: page, from: CGPoint(x: bounds.minX, y: bounds.minY), to: CGPoint(x: bounds.maxX, y: bounds.maxY))
            return
        }

        // Saiu do compasso: converte o que estava sendo escrito antes.
        let r = region(at: bounds.center, page: page)
        if let pending = pendingMeasure, let r, r.index != pending.index {
            Task { await self.convertScoreMeasure(pending) }
        }
        if let r { pendingMeasure = r; currentMeasure = r }
        var list = pageInk[page] ?? []
        list.append(stroke)
        pageInk[page] = list
        history.append(.ink(.page(page), stroke.id)); redoStack.removeAll()
        canUndo = true
    }

    /// Recebe um traço terminado na prancheta (em espaços de pauta).
    func addPranchetaStroke(_ stroke: InkStroke, measureWidth: CGFloat) {
        let b = stroke.bounds
        if Gestures.isScribble(stroke) {
            if eraseInk(touching: b, surface: .prancheta) { return }
        }
        // Começou na área do próximo compasso: converte este e avança.
        if b.minX > measureWidth - 0.2, !pranchetaInk.isEmpty {
            Task {
                await self.convertPrancheta()
                if self.pranchetaInk.allSatisfy({ $0.held }), let c = self.currentMeasure, let n = self.nextRegion(after: c) {
                    self.currentMeasure = n
                }
                let moved = stroke.mapped { CGPoint(x: $0.x - measureWidth + 2.5, y: $0.y) }
                self.pranchetaInk.append(moved)
                self.history.append(.ink(.prancheta, moved.id))
                self.canUndo = true
            }
            return
        }
        pranchetaInk.append(stroke)
        history.append(.ink(.prancheta, stroke.id)); redoStack.removeAll()
        canUndo = true
    }

    /// Borracha: apaga a tinta que encostar; se o gesto inteiro não pegou tinta,
    /// apaga o símbolo da partitura onde ele terminou.
    @discardableResult
    func erase(touching rect: CGRect, surface: InkSurface, finished: Bool, erasedAlready: Bool) -> Bool {
        if eraseInk(touching: rect, surface: surface) { return true }
        if finished, !erasedAlready, case .page(let p) = surface {
            eraseScore(at: rect, page: p)
            return true
        }
        return false
    }

    @discardableResult
    private func eraseInk(touching rect: CGRect, surface: InkSurface) -> Bool {
        let pad: CGFloat
        if case .page = surface { pad = 0.004 } else { pad = 0.2 }
        let area = rect.insetBy(dx: -pad, dy: -pad)
        let before = strokes(on: surface)
        let after = before.filter { s in !s.points.contains { area.contains($0.cg) } }
        guard after.count != before.count else { return false }
        setStrokes(after, on: surface)
        return true
    }

    private func eraseScore(at rect: CGRect, page: Int) {
        let c = rect.center
        Task { await run(nil) {
            let state = try await self.engine.edit { s -> MSREditState? in
                let sel = try s.selectElement(pageIndex: page, normalizedX: Double(c.x), normalizedY: Double(c.y), hitRadiusScale: 1.5)
                guard sel.selection != nil else { return sel }
                return try s.deleteSelection()
            }
            self.history.append(.engine); self.redoStack.removeAll()
            try await self.apply(state, changed: true)
        } }
    }

    func clearInk(surface: InkSurface) { setStrokes([], on: surface) }

    // MARK: Conversão

    /// "Converter agora": converte o que houver na prancheta e na partitura.
    func convertNow() {
        Task {
            if !pranchetaInk.isEmpty { await convertPrancheta(force: true) }
            var measures: [EngineSession.MeasureRegion] = []
            for (page, list) in pageInk {
                for s in list {
                    if let r = region(at: s.bounds.center, page: page), !measures.contains(r) { measures.append(r) }
                }
            }
            for r in measures.sorted(by: { $0.index > $1.index }) { await convertScoreMeasure(r, force: true) }
        }
    }

    private func toSpace(_ s: InkStroke) -> InkStroke {
        let w = spaceNorm.width, h = spaceNorm.height
        return s.mapped { CGPoint(x: $0.x / w, y: $0.y / h) }
    }

    private func fromSpace(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * spaceNorm.width, y: p.y * spaceNorm.height)
    }

    private func fromSpace(_ r: CGRect) -> CGRect {
        let a = fromSpace(CGPoint(x: r.minX, y: r.minY)), b = fromSpace(CGPoint(x: r.maxX, y: r.maxY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    func convertScoreMeasure(_ measure: EngineSession.MeasureRegion, force: Bool = false, ignoreDurations: Bool = false) async {
        let page = measure.page
        let all = pageInk[page] ?? []
        let mine = all.filter { s in
            let c = s.bounds.center
            return c.x >= measure.rect.minX - 0.01 && c.x <= measure.rect.maxX + 0.01
                && c.y >= measure.rect.minY - 0.12 && c.y <= measure.rect.maxY + 0.12
                && (force || !s.held)
        }
        if pendingMeasure?.index == measure.index { pendingMeasure = nil }
        guard !mine.isEmpty else { return }
        let result = parser.parse(strokes: mine.map { toSpace($0) })

        guard !result.events.isEmpty else {
            markUncertain(Set(mine.map(\.id)), surface: .page(page))
            status = "Não reconheci a escrita deste compasso. Ficou destacada para você conferir."
            return
        }
        let firstY = result.events.first?.heads.first.map { fromSpace($0.center).y } ?? measure.rect.midY
        guard let info = await engine.measureInfo(page: page, measure: measure.rect, y: firstY) else {
            status = "Não consegui ler o compasso."
            return
        }
        keySignature = info.key
        if !ignoreDurations, let w = durationProblem(result, info: info, surface: .page(page)) {
            markUncertain(Set(mine.map(\.id)), surface: .page(page))
            warning = w
            return
        }
        // Alturas: o próprio MuseScore diz que nota fica em cada posição (clave e armadura).
        var points: [CGPoint] = []
        for e in result.events where !e.isRest { for h in e.heads { points.append(fromSpace(h.center)) } }
        let pitches = await engine.probePitches(page: page, measure: measure.rect, points: points)
        if pitches.contains(where: { $0 == nil }) {
            markUncertain(Set(mine.map(\.id)), surface: .page(page))
            status = "Não consegui ler a altura de alguma nota. A escrita ficou destacada."
            return
        }
        var k = 0
        var events: [EngineSession.EngineEvent] = []
        for e in result.events {
            var ps: [Int] = []
            if !e.isRest {
                for _ in e.heads { ps.append(pitches[k] ?? 60); k += 1 }
            }
            events.append(EngineSession.EngineEvent(isRest: e.isRest, durationCode: e.durationCode, dots: e.dots,
                                                    pitches: ps, accidentals: e.heads.map(\.accidental),
                                                    tupletGroup: e.tupletGroup, tieToNext: e.tieToNext,
                                                    articulations: e.articulations, dynamic: e.dynamic))
        }
        let points2 = result.events.map { e in e.heads.first.map { fromSpace($0.center) } ?? fromSpace(e.rect.center) }
        let areas = result.events.map { fromSpace($0.rect) }
        await commit(events: events, result: result, strokes: mine, surface: .page(page), page: page,
                     measure: measure.rect, y: firstY, eventPoints: points2, eventAreas: areas)
    }

    func convertPrancheta(force: Bool = false, ignoreDurations: Bool = false) async {
        guard let measure = currentMeasure ?? regions.first else {
            status = "Abra uma partitura para converter."; return
        }
        let mine = pranchetaInk.filter { force || !$0.held }
        guard !mine.isEmpty else { return }
        let frame = pranchetaFrame
        let result = parser.parse(strokes: mine, staff: frame)
        guard !result.events.isEmpty else {
            markUncertain(Set(mine.map(\.id)), surface: .prancheta)
            status = "Não reconheci a escrita na prancheta. Ficou destacada para você conferir."
            return
        }
        let topY = targetY.map { min(max($0, measure.rect.minY), measure.rect.maxY) } ?? (measure.rect.minY + measure.rect.height * 0.12)
        guard let info = await engine.measureInfo(page: measure.page, measure: measure.rect, y: topY) else {
            status = "Não consegui ler o compasso."; return
        }
        keySignature = info.key
        let staffCount = max(1, pranchetaStaves)
        // Separa por pauta (piano: mão direita e esquerda).
        var parts: [ParseResult] = []
        for staffIndex in 0..<staffCount {
            var part = result
            part.events = result.events.filter { e in
                let y = e.heads.first?.center.y ?? e.rect.midY
                return frame.staffIndex(for: y) == staffIndex
            }
            let ids = Set(part.events.map(\.id))
            var indexOf: [UUID: Int] = [:]
            for (i, e) in part.events.enumerated() { indexOf[e.id] = i }
            var spans: [ParsedSpan] = []
            for s in result.spans where s.from < result.events.count && s.to < result.events.count {
                let fromID = result.events[s.from].id, toID = result.events[s.to].id
                if ids.contains(fromID), ids.contains(toID), let a = indexOf[fromID], let b = indexOf[toID] {
                    var c = s; c.from = a; c.to = b; spans.append(c)
                }
            }
            part.spans = spans
            if !ignoreDurations, !part.events.isEmpty, let w = durationProblem(part, info: info, surface: .prancheta) {
                markUncertain(Set(mine.map(\.id)), surface: .prancheta)
                warning = w
                return
            }
            parts.append(part)
        }
        for (staffIndex, part) in parts.enumerated() where !part.events.isEmpty {
            let clef = staffIndex < pranchetaClefs.count ? pranchetaClefs[staffIndex] : .treble
            let top = frame.topLines[min(staffIndex, frame.topLines.count - 1)]
            let events = part.events.map { e in
                EngineSession.EngineEvent(isRest: e.isRest, durationCode: e.durationCode, dots: e.dots,
                                          pitches: e.isRest ? [] : e.heads.map { Self.midi(forY: $0.center.y, top: top, clef: clef, key: info.key) },
                                          accidentals: e.heads.map(\.accidental),
                                          tupletGroup: e.tupletGroup, tieToNext: e.tieToNext,
                                          articulations: e.articulations, dynamic: e.dynamic)
            }
            let y: CGFloat = staffIndex == 0 ? topY : min(measure.rect.maxY - measure.rect.height * 0.08, topY + measure.rect.height * 0.6)
            let isLast = staffIndex == parts.count - 1
            let used = part.events.reduce(into: Set<UUID>()) { $0.formUnion($1.strokeIDs) }
            let strokesForStaff = isLast ? mine : mine.filter { used.contains($0.id) }
            await commit(events: events, result: part, strokes: strokesForStaff,
                         surface: .prancheta, page: measure.page, measure: measure.rect, y: y,
                         eventPoints: part.events.map { _ in CGPoint(x: measure.rect.midX, y: y) },
                         eventAreas: part.events.map { $0.rect })
        }
    }

    /// Geometria da pauta desenhada na prancheta (em espaços).
    var pranchetaFrame: StaffFrame {
        StaffFrame(topLines: (0..<max(1, pranchetaStaves)).map { CGFloat(4 + $0 * 10) })
    }

    /// Altura MIDI da posição na pauta da prancheta, já com a armadura.
    nonisolated static func midi(forY y: CGFloat, top: CGFloat, clef: Clef, key: Int) -> Int {
        let halfSteps = Int(((y - top) * 2).rounded())
        let topStep = clef == .treble ? 5 * 7 + 3 : 3 * 7 + 5   // Fá5 ou Lá3
        let step = topStep - halfSteps
        let octave = Int(floor(Double(step) / 7.0))
        let letter = ((step % 7) + 7) % 7
        let natural = [0, 2, 4, 5, 7, 9, 11][letter]
        var midi = 12 * (octave + 1) + natural
        let sharps = [3, 0, 4, 1, 5, 2, 6], flats = [6, 2, 5, 1, 4, 0, 3]
        if key > 0, sharps.prefix(min(key, 7)).contains(letter) { midi += 1 }
        if key < 0, flats.prefix(min(-key, 7)).contains(letter) { midi -= 1 }
        return midi
    }

    private func durationProblem(_ result: ParseResult, info: EngineSession.MeasureInfo, surface: InkSurface) -> DurationWarning? {
        let total = result.totalQuarters
        let capacity = info.quarters
        guard abs(total - capacity) > 0.01 else { return nil }
        func fmt(_ q: Double) -> String {
            if q == q.rounded() { return "\(Int(q))" }
            return String(format: "%.2f", q).replacingOccurrences(of: ".", with: ",")
        }
        if total < capacity {
            return DurationWarning(message: "As figuras somam \(fmt(total)) tempo(s) de semínima e o compasso \(info.numerator)/\(info.denominator) tem \(fmt(capacity)). Se converter assim, o resto do compasso fica com pausas.",
                                   canConvertAnyway: true, surface: surface)
        }
        return DurationWarning(message: "As figuras somam \(fmt(total)) tempo(s) de semínima, mais que os \(fmt(capacity)) do compasso \(info.numerator)/\(info.denominator). A escrita ficou destacada para você corrigir; nenhuma nota foi apagada nem inventada.",
                               canConvertAnyway: false, surface: surface)
    }

    func resolveWarning(convertAnyway: Bool) {
        guard let w = warning else { return }
        warning = nil
        guard convertAnyway else { status = "A escrita ficou destacada para você corrigir."; return }
        Task {
            switch w.surface {
            case .prancheta: await convertPrancheta(force: true, ignoreDurations: true)
            case .page(let p):
                if let s = pageInk[p]?.first, let r = region(at: s.bounds.center, page: p) {
                    await convertScoreMeasure(r, force: true, ignoreDurations: true)
                }
            }
        }
    }

    private func markUncertain(_ ids: Set<UUID>, surface: InkSurface) {
        var list = strokes(on: surface)
        for i in list.indices where ids.contains(list[i].id) { list[i].flagged = true; list[i].held = true }
        setStrokes(list, on: surface)
    }

    private func commit(events: [EngineSession.EngineEvent], result: ParseResult, strokes: [InkStroke], surface: InkSurface,
                        page: Int, measure: CGRect, y: CGFloat, eventPoints: [CGPoint], eventAreas: [CGRect]) async {
        busy = true
        defer { busy = false }
        let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent("antes-\(UUID().uuidString).mscz")
        do { try await engine.save(to: snapshot) } catch {
            status = "Não consegui guardar o estado antes de converter: \(error.localizedDescription)"
            return
        }
        let report = await engine.apply(events: events, spans: result.spans, page: page, measure: measure, y: y,
                                        preferFlats: keySignature < 0)
        var consumed = Set<UUID>()
        for e in result.events { consumed.formUnion(e.strokeIDs) }
        for s in result.spans { consumed.formUnion(s.strokeIDs) }
        consumed.formUnion(result.ignored)
        let originalIDs = Set(strokes.map(\.id))
        var list = self.strokes(on: surface)
        let original = list.filter { originalIDs.contains($0.id) }
        list.removeAll { consumed.contains($0.id) }
        for i in list.indices where result.uncertain.contains(list[i].id) { list[i].flagged = true; list[i].held = true }
        setStrokes(list, on: surface)

        var pairs: [(point: CGPoint, event: ParsedEvent)] = []
        for (i, e) in result.events.enumerated() where i < eventPoints.count { pairs.append((point: eventPoints[i], event: e)) }
        let record = ConversionRecord(surface: surface, strokes: original, snapshot: snapshot, page: page,
                                      events: pairs, eventAreas: eventAreas)
        conversions.append(record)
        history.append(.conversion(record)); redoStack.removeAll()
        isDirty = true
        if !report.problems.isEmpty {
            status = "Convertido com avisos: " + report.problems.joined(separator: " ")
        } else {
            let n = result.events.count
            status = n == 1 ? "1 símbolo convertido." : "\(n) símbolos convertidos."
            if !result.uncertain.isEmpty { status += " Parte da escrita ficou destacada para conferir." }
        }
        lastReport = report
        try? await apply(report.state, changed: true)
    }

    /// Último resultado de conversão (usado pelo autoteste).
    private(set) var lastReport: EngineSession.ApplyReport?

    // MARK: Alternativas

    private func showAlternatives(at p: CGPoint, page: Int) -> Bool {
        for record in conversions.reversed() where record.page == page {
            guard case .page = record.surface else { continue }
            for (i, area) in record.eventAreas.enumerated() where area.insetBy(dx: -0.006, dy: -0.006).contains(p) {
                alternatives = AlternativesContext(record: record, eventIndex: i)
                return true
            }
        }
        return false
    }

    func chooseAlternative(_ alt: EventAlternative) {
        guard let ctx = alternatives, ctx.eventIndex < ctx.record.events.count else { return }
        alternatives = nil
        let point = ctx.record.events[ctx.eventIndex].point
        Task { await run(nil) {
            let state = await self.engine.changeDuration(page: ctx.record.page, at: point, code: alt.durationCode, dots: alt.dots)
            self.history.append(.engine); self.redoStack.removeAll()
            try await self.apply(state, changed: true)
        } }
    }

    // MARK: Desfazer / refazer

    func undo() {
        guard let item = history.popLast() else {
            perform(record: false) { s in try s.undoEdit() }
            return
        }
        switch item {
        case .ink(let surface, let id):
            let had = strokes(on: surface).contains { $0.id == id }
            setStrokes(strokes(on: surface).filter { $0.id != id }, on: surface)
            if had { redoStack.append(item) }
            canUndo = !history.isEmpty
            canRedo = !redoStack.isEmpty
        case .engine:
            redoStack.append(item)
            perform(record: false) { s in try s.undoEdit() }
        case .conversion(let record):
            Task { await undoConversion(record) }
        }
    }

    /// Volta a partitura ao estado de antes da conversão e devolve a tinta original.
    func undoConversion(_ record: ConversionRecord) async {
        await run("Desfazendo a conversão…") {
            _ = try await self.engine.open(url: record.snapshot)
            var list = self.strokes(on: record.surface)
            let ids = Set(record.strokes.map(\.id))
            list.removeAll { ids.contains($0.id) }
            list.append(contentsOf: record.strokes.map { s -> InkStroke in var c = s; c.held = true; c.flagged = false; return c })
            self.setStrokes(list, on: record.surface)
            self.conversions.removeAll { $0.id == record.id }
            // O histórico do motor recomeça a partir do estado salvo.
            self.history.removeAll { item in if case .engine = item { return true } else { return false } }
            self.isDirty = true
            try await self.reloadPages()
            self.canUndo = !self.history.isEmpty
            self.canRedo = false
            self.status = "Conversão desfeita: a tinta voltou."
        }
    }

    func redo() {
        guard let item = redoStack.popLast() else {
            perform(record: false) { s in try s.redoEdit() }
            return
        }
        switch item {
        case .engine:
            history.append(item)
            perform(record: false) { s in try s.redoEdit() }
        default:
            canRedo = !redoStack.isEmpty
        }
    }

    // MARK: Salvar e exportar

    func save() {
        guard let url = documentURL else { return }
        Task { await run("Salvando…") {
            try await self.engine.save(to: url)
            self.isDirty = false
            self.status = "Salvo."
        } }
    }

    func exportFile(kind: String) async -> URL? {
        let base = title.isEmpty ? "Partitura" : title
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(base).\(kind)")
        do {
            try? FileManager.default.removeItem(at: url)
            switch kind {
            case "mscz":
                try await engine.save(to: url)
            case "pdf":
                _ = try await engine.edit { s -> MSREditState? in
                    let data = try s.pdfData(); try data.write(to: url); return nil
                }
            case "musicxml":
                _ = try await engine.edit { s -> MSREditState? in
                    let data = try s.musicXMLData(); try data.write(to: url); return nil
                }
            default: return nil
            }
            return url
        } catch {
            status = "Não consegui exportar: \(error.localizedDescription)"
            return nil
        }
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

    func run(_ message: String?, _ body: @escaping () async throws -> Void) async {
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

    nonisolated static let scoreTypes: [UTType] = {
        var types: [UTType] = [.data]
        if let mscz = UTType(filenameExtension: "mscz") { types.insert(mscz, at: 0) }
        return types
    }()
}

/// Gestos da caneta: rabiscar para apagar, circular para selecionar (medidas em espaços de pauta).
enum Gestures {
    /// Rabisco: vai e volta muitas vezes, comprido para o tamanho, maior que uma cabeça de nota.
    static func isScribble(_ s: InkStroke) -> Bool {
        let p = NotationParser.Piece(strokeID: s.id, points: s.points.map(\.cg), times: s.points.map(\.t))
        let size = max(p.rect.width, p.rect.height)
        return size > 2.6 && p.reversalsX >= 4 && p.density > 3.0
    }

    /// Laço: traço fechado e grande (envolve vários símbolos).
    static func isLasso(_ s: InkStroke) -> Bool {
        let p = NotationParser.Piece(strokeID: s.id, points: s.points.map(\.cg), times: s.points.map(\.t))
        return p.closed && p.rect.width > 4.5 && p.rect.height > 3.5 && p.reversalsX <= 3 && p.density < 3.0
    }
}
