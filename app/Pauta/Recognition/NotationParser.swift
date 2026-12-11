import Foundation
import CoreGraphics

// Reconhecimento da escrita musical a partir dos traços.
// Unidade de medida: 1 = um espaço de pauta (distância entre duas linhas). x para a direita, y para baixo.
// Partes geométricas (cabeças, hastes, colchetes, barras, pontos, ligaduras, linhas) são
// reconhecidas por regras; símbolos compactos (acidentes, pausas, letras de dinâmica,
// acento, fermata, "3") pelo $P, que aprende com a letra do usuário.

enum AccidentalMark: Int, Codable {
    case natural = 0, sharp = 1, flat = 2
    var label: String { ["♮", "♯", "♭"][rawValue] }
}

struct ParsedHead: Codable {
    var center: CGPoint
    var rect: CGRect
    var filled: Bool
    var accidental: AccidentalMark?
}

struct EventAlternative: Codable, Hashable, Identifiable {
    var id: String { label }
    var label: String
    var durationCode: Int
    var dots: Int
    var isRest: Bool
}

struct ParsedEvent: Codable, Identifiable {
    var id = UUID()
    var isRest: Bool
    var heads: [ParsedHead]
    var durationCode: Int
    var dots: Int
    var rect: CGRect
    var confidence: CGFloat
    var alternatives: [EventAlternative] = []
    var articulations: [String] = []
    var dynamic: String?
    var strokeIDs: Set<UUID> = []
    var tupletGroup: Int?
    var tieToNext = false

    var x: CGFloat { heads.map(\.center.x).min() ?? rect.midX }
    /// Duração em semínimas (quiálteras já descontadas).
    var quarters: Double {
        var q = 4.0 / Double(durationCode)
        if dots == 1 { q *= 1.5 } else if dots >= 2 { q *= 1.75 }
        if tupletGroup != nil { q *= 2.0 / 3.0 }
        return q
    }

    var label: String { Self.label(code: durationCode, dots: dots, rest: isRest) }

    static func label(code: Int, dots: Int, rest: Bool) -> String {
        let base: String
        switch code {
        case 1: base = rest ? "Pausa de semibreve" : "Semibreve"
        case 2: base = rest ? "Pausa de mínima" : "Mínima"
        case 4: base = rest ? "Pausa de semínima" : "Semínima"
        case 8: base = rest ? "Pausa de colcheia" : "Colcheia"
        case 16: base = rest ? "Pausa de semicolcheia" : "Semicolcheia"
        default: base = rest ? "Pausa de fusa" : "Fusa"
        }
        return base + (dots == 1 ? " pontuada" : dots >= 2 ? " com dois pontos" : "")
    }
}

struct ParsedSpan: Codable {
    enum Kind: String, Codable { case slur, crescendo, decrescendo }
    var kind: Kind
    var from: Int
    var to: Int
    var strokeIDs: Set<UUID>
}

struct ParseResult {
    var events: [ParsedEvent] = []
    var spans: [ParsedSpan] = []
    /// Traços que o reconhecimento não entendeu com segurança: ficam como tinta destacada.
    var uncertain: Set<UUID> = []
    /// Barras de compasso e afins: entendidos, mas não viram nada.
    var ignored: Set<UUID> = []

    var totalQuarters: Double { events.reduce(0) { $0 + $1.quarters } }
    var isEmpty: Bool { events.isEmpty && spans.isEmpty }
}

/// Posição da pauta na superfície (usada na prancheta para pausas e alturas).
struct StaffFrame {
    /// y da linha de cima de cada pauta (pianos têm duas).
    var topLines: [CGFloat]
    func staffIndex(for y: CGFloat) -> Int {
        var best = 0, bestD = CGFloat.greatestFiniteMagnitude
        for (i, t) in topLines.enumerated() {
            let d = abs(y - (t + 2))
            if d < bestD { bestD = d; best = i }
        }
        return best
    }
}

struct NotationParser {
    var recognizer: PDollar
    var minimumConfidence: CGFloat = 0.5
    var templateThreshold: CGFloat = 0.42

    // MARK: Peças de traço

    struct Piece {
        var strokeID: UUID
        var points: [CGPoint]
        var times: [TimeInterval]
        var rect: CGRect
        var length: CGFloat
        var straightness: CGFloat
        var closed: Bool
        var density: CGFloat
        var reversalsX: Int
        var sagitta: CGFloat
        var start: CGPoint { points.first ?? .zero }
        var end: CGPoint { points.last ?? .zero }
        var startTime: TimeInterval { times.first ?? 0 }

        init(strokeID: UUID, points: [CGPoint], times: [TimeInterval]) {
            self.strokeID = strokeID
            self.points = points
            self.times = times
            var minX = CGFloat.greatestFiniteMagnitude, minY = CGFloat.greatestFiniteMagnitude
            var maxX = -CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
            var len: CGFloat = 0
            var rev = 0
            var lastDX: CGFloat = 0
            for (i, p) in points.enumerated() {
                minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y)
                if i > 0 {
                    len += p.distance(to: points[i - 1])
                    let dx = p.x - points[i - 1].x
                    if abs(dx) > 0.08 {
                        if lastDX != 0, (dx > 0) != (lastDX > 0) { rev += 1 }
                        lastDX = dx
                    }
                }
            }
            if points.isEmpty { minX = 0; minY = 0; maxX = 0; maxY = 0 }
            rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            length = len
            let chord = (points.first ?? .zero).distance(to: points.last ?? .zero)
            straightness = len > 0.0001 ? chord / len : 1
            let size = max(rect.width, rect.height)
            closed = points.count > 4 && chord < max(0.45, size * 0.33) && len > size * 2.2
            density = len / max(rect.width + rect.height, 0.1)
            reversalsX = rev
            // Maior distância de um ponto até a reta que liga o começo ao fim (curvatura).
            var sag: CGFloat = 0
            if let a = points.first, let b = points.last, chord > 0.0001 {
                for p in points {
                    let d = abs((b.y - a.y) * p.x - (b.x - a.x) * p.y + b.x * a.y - b.y * a.x) / chord
                    sag = max(sag, d)
                }
            }
            sagitta = sag
        }

        var isVerticalLine: Bool { straightness > 0.86 && rect.height > 1.6 && rect.width < max(0.55, rect.height * 0.3) }
        var isHorizontalLine: Bool {
            straightness > 0.86 && rect.width > 0.6 && rect.height < max(0.6, rect.width * 0.5)
                && sagitta < max(0.22, rect.width * 0.07)
        }
        var isDot: Bool { max(rect.width, rect.height) < 0.5 && length < 1.6 }
    }

    enum Kind { case head, block, stem, line, dot, arc, flagLike, other }

    struct Classified {
        var piece: Piece
        var kind: Kind
        var filled = false
        var used = false
    }

    // MARK: Entrada

    func parse(strokes: [InkStroke], staff: StaffFrame? = nil) -> ParseResult {
        var pieces: [Piece] = []
        for s in strokes where s.points.count > 0 {
            pieces.append(contentsOf: split(stroke: s))
        }
        return parse(pieces: pieces, staff: staff)
    }

    /// Separa um traço que junta cabeça e haste (ou haste e colchete) num gesto só.
    func split(stroke: InkStroke) -> [Piece] {
        let pts = stroke.points.map(\.cg)
        let ts = stroke.points.map(\.t)
        guard pts.count >= 6 else { return [Piece(strokeID: stroke.id, points: pts, times: ts)] }
        // Procura a maior sequência quase vertical.
        var bestStart = -1, bestEnd = -1, bestLen: CGFloat = 0
        var i = 0
        while i < pts.count - 1 {
            var j = i
            let x0 = pts[i].x
            while j + 1 < pts.count, abs(pts[j + 1].x - x0) < 0.32 { j += 1 }
            let vlen = abs(pts[j].y - pts[i].y)
            if vlen > bestLen { bestLen = vlen; bestStart = i; bestEnd = j }
            i = max(j, i + 1)
        }
        let whole = Piece(strokeID: stroke.id, points: pts, times: ts)
        guard bestLen > 1.8, bestStart >= 0 else { return [whole] }
        // Já é só uma reta: não divide.
        if bestStart <= 1 && bestEnd >= pts.count - 2 { return [whole] }
        var out: [Piece] = []
        let before = Array(pts[0...bestStart]), beforeT = Array(ts[0...bestStart])
        let run = Array(pts[bestStart...bestEnd]), runT = Array(ts[bestStart...bestEnd])
        let after = Array(pts[bestEnd...]), afterT = Array(ts[bestEnd...])
        let minPart: CGFloat = 0.35
        let pb = Piece(strokeID: stroke.id, points: before, times: beforeT)
        let pa = Piece(strokeID: stroke.id, points: after, times: afterT)
        if before.count >= 3, max(pb.rect.width, pb.rect.height) >= minPart { out.append(pb) }
        out.append(Piece(strokeID: stroke.id, points: run, times: runT))
        if after.count >= 3, max(pa.rect.width, pa.rect.height) >= minPart { out.append(pa) }
        return out
    }

    func classify(_ p: Piece) -> Kind {
        let w = p.rect.width, h = p.rect.height
        if p.isDot { return .dot }
        if p.isVerticalLine { return .stem }
        if p.isHorizontalLine && w > 0.6 { return .line }
        // Bloco cheio largo e baixo: pausa de semibreve/mínima.
        if p.density > 2.4 && w >= 0.7 && w <= 2.4 && h >= 0.2 && h <= 0.95 && w > h * 1.7 { return .block }
        // Cabeça cheia (rabisco denso) ou vazada (laço fechado).
        // Cabeça cheia vai e volta na horizontal; letras como "m" e "z" avançam sempre para o mesmo lado.
        if p.density > 2.4 && max(w, h) <= 2.4 && min(w, h) >= 0.3 && (p.reversalsX >= 2 || p.closed) { return .head }
        if p.closed && w >= 0.45 && w <= 2.8 && h >= 0.35 && h <= 2.3 { return .head }
        if w > 1.2 && h < w * 0.65 && p.reversalsX == 0 && p.sagitta > 0.18 && p.straightness > 0.55 { return .arc }
        if !p.closed && h >= 0.6 && h <= 3.6 && w >= 0.2 && w <= 2.3 { return .flagLike }
        return .other
    }

    // MARK: Análise

    func parse(pieces: [Piece], staff: StaffFrame?) -> ParseResult {
        var result = ParseResult()
        var items = pieces.map { Classified(piece: $0, kind: classify($0)) }
        items.sort { $0.piece.startTime < $1.piece.startTime }

        // 1. Cabeças: um laço com rabisco dentro vira cabeça cheia.
        var heads: [Int] = []
        for i in items.indices where items[i].kind == .head {
            items[i].filled = items[i].piece.density > 2.4
            heads.append(i)
        }
        for i in items.indices where !items[i].used && (items[i].kind == .other || items[i].kind == .head || items[i].kind == .dot || items[i].kind == .flagLike) {
            for h in heads where h != i && !items[h].used {
                let hr = items[h].piece.rect.inflated(0.25)
                let r = items[i].piece.rect
                if hr.contains(r.center) && max(r.width, r.height) <= max(hr.width, hr.height) * 1.25
                    && items[h].piece.rect.width >= r.width * 0.6 {
                    items[i].used = true
                    items[h].filled = true
                    break
                }
            }
        }
        heads = heads.filter { !items[$0].used }

        // 2. Hastes ligadas a cabeças.
        struct Stem { var item: Int; var heads: [Int]; var farEnd: CGPoint; var up: Bool; var flags = 0; var beams = 0 }
        var stems: [Stem] = []
        var headStem: [Int: Int] = [:]
        for s in items.indices where items[s].kind == .stem && !items[s].used {
            let sp = items[s].piece
            let sx = sp.rect.midX
            var attached: [Int] = []
            var anchored = false
            for h in heads where headStem[h] == nil {
                let hr = items[h].piece.rect
                let nearX = abs(sx - hr.maxX) < 0.75 || abs(sx - hr.minX) < 0.75 || (sx > hr.minX && sx < hr.maxX)
                let within = hr.midY > sp.rect.minY - 1.0 && hr.midY < sp.rect.maxY + 1.0
                guard nearX && within else { continue }
                attached.append(h)
                // A haste começa numa cabeça e se afasta dela (o traço vertical de um sustenido, não).
                let toTop = abs(hr.midY - sp.rect.minY), toBottom = abs(hr.midY - sp.rect.maxY)
                if min(toTop, toBottom) < 1.0 && max(toTop, toBottom) >= 2.0 { anchored = true }
            }
            guard !attached.isEmpty, anchored else { continue }
            let headsY = attached.map { items[$0].piece.rect.midY }
            let meanY = headsY.reduce(0, +) / CGFloat(headsY.count)
            let up = abs(meanY - sp.rect.maxY) < abs(meanY - sp.rect.minY)
            let far = up ? CGPoint(x: sx, y: sp.rect.minY) : CGPoint(x: sx, y: sp.rect.maxY)
            items[s].used = true
            for h in attached { headStem[h] = stems.count; items[h].used = true }
            stems.append(Stem(item: s, heads: attached, farEnd: far, up: up))
        }

        // 3. Colchetes: perto da ponta livre da haste, para a direita.
        for si in stems.indices {
            let far = stems[si].farEnd
            for i in items.indices where !items[i].used && (items[i].kind == .flagLike || items[i].kind == .other || items[i].kind == .arc) {
                let r = items[i].piece.rect
                let startNear = items[i].piece.start.distance(to: far) < 1.1 || r.inflated(0.4).contains(far)
                let rightSide = r.minX > far.x - 0.45 && r.midX > far.x
                let alongStem = stems[si].up ? (r.minY < far.y + 2.2 && r.maxY > far.y - 0.6) : (r.maxY > far.y - 2.2 && r.minY < far.y + 0.6)
                if startNear && rightSide && alongStem && r.width < 2.4 {
                    items[i].used = true
                    stems[si].flags += 1
                }
            }
        }

        // 4. Barras de ligação: retas que tocam as pontas livres de duas ou mais hastes.
        for i in items.indices where !items[i].used && (items[i].kind == .line || items[i].kind == .block || (items[i].kind == .other && items[i].piece.rect.width > 1.2)) {
            let p = items[i].piece
            let a = p.points.min(by: { $0.x < $1.x }) ?? p.start
            let b = p.points.max(by: { $0.x < $1.x }) ?? p.end
            let slope = (b.y - a.y) / max(b.x - a.x, 0.01)
            if abs(slope) > 0.8 { continue }
            var touched: [Int] = []
            for si in stems.indices {
                let f = stems[si].farEnd
                guard f.x >= a.x - 0.7 && f.x <= b.x + 0.7 else { continue }
                let yAt = a.y + slope * (f.x - a.x)
                let tol: CGFloat = 1.0 + CGFloat(stems[si].beams) * 0.9
                if abs(yAt - f.y) < tol { touched.append(si) }
            }
            if touched.count >= 2 || (touched.count == 1 && p.rect.width < 1.6 && p.rect.width > 0.5) {
                items[i].used = true
                for si in touched { stems[si].beams += 1 }
            }
        }

        // 5. Eventos (notas e acordes).
        var events: [ParsedEvent] = []
        func headModel(_ h: Int) -> ParsedHead {
            let r = items[h].piece.rect
            return ParsedHead(center: r.center, rect: r, filled: items[h].filled, accidental: nil)
        }
        for st in stems {
            let hs = st.heads.map(headModel).sorted { $0.center.y > $1.center.y }
            let open = hs.contains { !$0.filled }
            var code: Int
            var conf: CGFloat = 0.9
            if open {
                code = 2
                if st.flags + st.beams > 0 { conf = 0.45 } // vazada com colchete: estranho
            } else {
                let n = min(st.flags + st.beams, 3)
                code = 4 << n
            }
            var rect = items[st.item].piece.rect
            var ids: Set<UUID> = [items[st.item].piece.strokeID]
            for h in st.heads { rect = rect.union(items[h].piece.rect); ids.insert(items[h].piece.strokeID) }
            events.append(ParsedEvent(isRest: false, heads: hs, durationCode: code, dots: 0, rect: rect,
                                      confidence: conf, strokeIDs: ids))
        }
        // Cabeças sem haste.
        for h in heads where headStem[h] == nil {
            let model = headModel(h)
            let code = model.filled ? 4 : 1
            let conf: CGFloat = model.filled ? 0.5 : 0.85
            events.append(ParsedEvent(isRest: false, heads: [model], durationCode: code, dots: 0,
                                      rect: model.rect, confidence: conf, strokeIDs: [items[h].piece.strokeID]))
            items[h].used = true
        }

        // Os traços que formaram colchetes/barras pertencem ao evento mais próximo (para destacar/apagar juntos).
        func nearestEvent(to p: CGPoint) -> Int? {
            var best: Int?, bestD = CGFloat.greatestFiniteMagnitude
            for (i, e) in events.enumerated() {
                let d = abs(e.rect.midX - p.x) + abs(e.rect.midY - p.y) * 0.3
                if d < bestD { bestD = d; best = i }
            }
            return best
        }

        // 6. Pausas de semibreve/mínima (blocos).
        for i in items.indices where !items[i].used && items[i].kind == .block {
            let r = items[i].piece.rect
            var code = 2
            var conf: CGFloat = 0.7
            if let staff {
                let top = staff.topLines[staff.staffIndex(for: r.midY)]
                // Semibreve fica pendurada na 2ª linha (y≈top+1); mínima apoiada na 3ª (y≈top+2).
                code = r.midY < top + 1.5 ? 1 : 2
                conf = 0.85
            }
            items[i].used = true
            var e = ParsedEvent(isRest: true, heads: [], durationCode: code, dots: 0, rect: r, confidence: conf,
                                strokeIDs: [items[i].piece.strokeID])
            e.alternatives = [EventAlternative(label: ParsedEvent.label(code: code == 1 ? 2 : 1, dots: 0, rest: true),
                                               durationCode: code == 1 ? 2 : 1, dots: 0, isRest: true)]
            events.append(e)
        }

        // 7. Símbolos compactos pelo $P: agrupa traços próximos no espaço e no tempo.
        var clusters: [[Int]] = []
        for i in items.indices where !items[i].used && (items[i].kind == .other || items[i].kind == .flagLike || items[i].kind == .line || items[i].kind == .stem || items[i].kind == .arc) {
            // Arcos largos são ligaduras/hairpins: ficam fora dos grupos.
            if items[i].kind == .arc && items[i].piece.rect.width > 1.6 { continue }
            if items[i].kind == .line && items[i].piece.rect.width > 2.4 { continue }
            var placed = false
            for c in clusters.indices {
                let cr = clusters[c].map { items[$0].piece.rect }.reduce(CGRect.null) { $0.union($1) }
                let lastT = clusters[c].map { items[$0].piece.times.last ?? 0 }.max() ?? 0
                if cr.inflated(0.3).intersects(items[i].piece.rect) && items[i].piece.startTime - lastT < 2.5 {
                    clusters[c].append(i); placed = true; break
                }
            }
            if !placed { clusters.append([i]) }
        }
        struct Symbol { var cls: SymbolClass; var rect: CGRect; var ids: Set<UUID>; var score: CGFloat; var ranked: [SymbolClass] }
        var symbols: [Symbol] = []
        for whole in clusters {
            let c = Array(whole.prefix(12))
            // Uma reta solta curta perto de uma cabeça é tenuto; trata depois.
            if c.count == 1, items[c[0]].kind == .line || items[c[0]].kind == .stem { continue }
            // Melhor divisão do grupo em símbolos, na ordem em que foram escritos (até 4 traços cada):
            // "mf" escrito colado vira "m" + "f", e um sustenido (4 traços) fica inteiro.
            let n = c.count
            var bestScore = [CGFloat](repeating: -.greatestFiniteMagnitude, count: n + 1)
            var choice = [Int](repeating: 0, count: n + 1)
            var matches: [Int: [PDollar.Match]] = [:]
            bestScore[0] = 0
            for end in 1...n {
                for len in 1...min(4, end) {
                    let start = end - len
                    guard bestScore[start] > -.greatestFiniteMagnitude else { continue }
                    let strokes = c[start..<end].map { items[$0].piece.points }
                    let ranked = recognizer.rank(strokes: Array(strokes))
                    guard let top = ranked.first else { continue }
                    // Vale pela quantidade de traços bem explicados: um sustenido inteiro (4 traços, 0,9)
                    // ganha de quatro pedaços soltos mal reconhecidos.
                    let s = bestScore[start] + CGFloat(len) * (top.score - 0.55)
                    if s > bestScore[end] {
                        bestScore[end] = s
                        choice[end] = len
                        matches[start * 100 + len] = ranked
                    }
                }
            }
            var end = n
            while end > 0 {
                let len = choice[end]
                guard len > 0 else { break }
                let start = end - len
                end = start
                guard let ranked = matches[start * 100 + len], let top = ranked.first,
                      top.score >= templateThreshold, let cls = SymbolClass(rawValue: top.name) else { continue }
                let members = Array(c[start..<(start + len)])
                if members.count == 1, items[members[0]].kind == .line || items[members[0]].kind == .stem { continue }
                for i in members { items[i].used = true }
                let rect = members.map { items[$0].piece.rect }.reduce(CGRect.null) { $0.union($1) }
                symbols.append(Symbol(cls: cls, rect: rect, ids: Set(members.map { items[$0].piece.strokeID }),
                                      score: top.score, ranked: ranked.compactMap { SymbolClass(rawValue: $0.name) }))
            }
        }

        // 7a. Pausas por modelo.
        for s in symbols where s.cls.group == .rests {
            let code = s.cls == .rest4 ? 4 : s.cls == .rest8 ? 8 : 16
            var e = ParsedEvent(isRest: true, heads: [], durationCode: code, dots: 0, rect: s.rect,
                                confidence: min(0.95, 0.4 + s.score), strokeIDs: s.ids)
            e.alternatives = s.ranked.filter { $0.group == .rests && $0 != s.cls }.prefix(2).map { c in
                let k = c == .rest4 ? 4 : c == .rest8 ? 8 : 16
                return EventAlternative(label: ParsedEvent.label(code: k, dots: 0, rest: true), durationCode: k, dots: 0, isRest: true)
            }
            events.append(e)
        }

        events.sort { $0.x < $1.x }

        // 8. Pontos: de aumento (à direita) ou staccato (acima/abaixo).
        for i in items.indices where !items[i].used && items[i].kind == .dot {
            let d = items[i].piece.rect.center
            var done = false
            for e in events.indices {
                for h in events[e].heads {
                    let dx = d.x - h.rect.maxX, dy = abs(d.y - h.center.y)
                    if dx > -0.15 && dx < 1.7 && dy < 0.95 {
                        events[e].dots = min(events[e].dots + 1, 2)
                        events[e].strokeIDs.insert(items[i].piece.strokeID)
                        done = true; break
                    }
                }
                if done { break }
                if !events[e].isRest, let top = events[e].heads.map(\.rect.minY).min(), let bottom = events[e].heads.map(\.rect.maxY).max() {
                    let cx = events[e].heads.map(\.center.x).reduce(0, +) / CGFloat(events[e].heads.count)
                    let above = top - d.y, below = d.y - bottom
                    if abs(d.x - cx) < 1.1 && ((above > 0.2 && above < 2.6) || (below > 0.2 && below < 2.6)) {
                        events[e].articulations.append("staccato")
                        events[e].strokeIDs.insert(items[i].piece.strokeID)
                        done = true
                    }
                }
                if done { break }
            }
            // Ponto ao lado de uma pausa.
            if !done {
                for e in events.indices where events[e].isRest {
                    let r = events[e].rect
                    if d.x > r.maxX - 0.1 && d.x < r.maxX + 1.7 && d.y > r.minY - 0.8 && d.y < r.maxY + 0.8 {
                        events[e].dots = min(events[e].dots + 1, 2)
                        events[e].strokeIDs.insert(items[i].piece.strokeID)
                        done = true; break
                    }
                }
            }
            if done { items[i].used = true }
        }

        // 9. Acidentes à esquerda da cabeça.
        for s in symbols where s.cls.group == .accidentals {
            var best: (Int, Int)?
            var bestD = CGFloat.greatestFiniteMagnitude
            for e in events.indices where !events[e].isRest {
                for (hi, h) in events[e].heads.enumerated() {
                    let gap = h.rect.minX - s.rect.maxX
                    let dy = abs(s.rect.midY - h.center.y)
                    if gap > -0.5 && gap < 2.2 && dy < 1.6 {
                        let d = gap + dy
                        if d < bestD { bestD = d; best = (e, hi) }
                    }
                }
            }
            if let (e, hi) = best {
                events[e].heads[hi].accidental = s.cls == .sharp ? .sharp : s.cls == .flat ? .flat : .natural
                events[e].strokeIDs.formUnion(s.ids)
                events[e].confidence = min(events[e].confidence, 0.45 + s.score)
            } else {
                result.uncertain.formUnion(s.ids)
            }
        }

        // 10. Articulações por modelo (acento, marcato, fermata) acima/abaixo das notas.
        for s in symbols where s.cls.group == .articulations {
            var best: Int?
            var bestD = CGFloat.greatestFiniteMagnitude
            for e in events.indices {
                let r = events[e].rect
                let dx = abs(s.rect.midX - r.midX)
                let vertical = s.rect.maxY < r.minY + 0.6 || s.rect.minY > r.maxY - 0.6
                if dx < 1.8 && vertical {
                    let d = dx + min(abs(s.rect.maxY - r.minY), abs(s.rect.minY - r.maxY)) * 0.5
                    if d < bestD { bestD = d; best = e }
                }
            }
            if let e = best {
                let kind = s.cls == .accent ? "accent" : s.cls == .marcato ? "marcato" : "fermata"
                events[e].articulations.append(kind)
                events[e].strokeIDs.formUnion(s.ids)
            } else if s.cls == .accent && s.rect.width > 2.4 {
                // ">" grande é um diminuendo; tratado abaixo como hairpin.
                result.uncertain.formUnion(s.ids)
            } else {
                result.uncertain.formUnion(s.ids)
            }
        }

        // 11. Tenuto: reta curta logo acima/abaixo da cabeça.
        for i in items.indices where !items[i].used && items[i].kind == .line {
            let r = items[i].piece.rect
            guard r.width >= 0.5 && r.width <= 2.0 else { continue }
            for e in events.indices where !events[e].isRest {
                let er = events[e].heads.map(\.rect).reduce(CGRect.null) { $0.union($1) }
                let dx = abs(r.midX - er.midX)
                let above = er.minY - r.midY, below = r.midY - er.maxY
                if dx < 1.0 && ((above > 0.2 && above < 2.4) || (below > 0.2 && below < 2.4)) {
                    events[e].articulations.append("tenuto")
                    events[e].strokeIDs.insert(items[i].piece.strokeID)
                    items[i].used = true
                    break
                }
            }
        }

        // 12. Ligaduras (arcos largos) e hairpins (< e > grandes).
        for i in items.indices where !items[i].used && (items[i].kind == .arc || items[i].kind == .other || items[i].kind == .line) {
            let p = items[i].piece
            let r = p.rect
            guard r.width > 1.4 else { continue }
            let left = p.points.min(by: { $0.x < $1.x }) ?? p.start
            let right = p.points.max(by: { $0.x < $1.x }) ?? p.end
            if items[i].kind == .arc || (p.sagitta > 0.2 && r.height < r.width * 0.7) {
                guard let a = eventNear(left, events: events), let b = eventNear(right, events: events), a != b else {
                    result.uncertain.insert(p.strokeID); items[i].used = true; continue
                }
                let (from, to) = (min(a, b), max(a, b))
                let ea = events[from], eb = events[to]
                let samePitch = ea.heads.count == 1 && eb.heads.count == 1 && abs(ea.heads[0].center.y - eb.heads[0].center.y) < 0.3
                if samePitch && to == from + 1 && !ea.isRest && !eb.isRest {
                    events[from].tieToNext = true
                    events[from].strokeIDs.insert(p.strokeID)
                } else {
                    result.spans.append(ParsedSpan(kind: .slur, from: from, to: to, strokeIDs: [p.strokeID]))
                }
                items[i].used = true
            }
        }
        // Hairpins: dois traços retos que se encontram num vértice, ou um traço em "<"/">".
        let hairpinCandidates = items.indices.filter { !items[$0].used && (items[$0].kind == .line || items[$0].kind == .other || items[$0].kind == .flagLike) && items[$0].piece.rect.width > 1.8 }
        var usedHP = Set<Int>()
        for i in hairpinCandidates where !usedHP.contains(i) {
            var group = [i]
            for j in hairpinCandidates where j != i && !usedHP.contains(j) {
                let a = items[i].piece, b = items[j].piece
                let near = min(a.start.distance(to: b.start), a.end.distance(to: b.end), a.start.distance(to: b.end), a.end.distance(to: b.start)) < 0.8
                if near { group.append(j); break }
            }
            let pts = group.flatMap { items[$0].piece.points }
            let r = group.map { items[$0].piece.rect }.reduce(CGRect.null) { $0.union($1) }
            guard r.height > 0.3, r.height < r.width * 0.8 else { continue }
            // O vértice é o ponto mais próximo da linha do meio.
            let leftPts = pts.filter { $0.x < r.minX + r.width * 0.2 }
            let rightPts = pts.filter { $0.x > r.maxX - r.width * 0.2 }
            let spreadL = (leftPts.map(\.y).max() ?? 0) - (leftPts.map(\.y).min() ?? 0)
            let spreadR = (rightPts.map(\.y).max() ?? 0) - (rightPts.map(\.y).min() ?? 0)
            guard abs(spreadL - spreadR) > r.height * 0.35 else { continue }
            let kind: ParsedSpan.Kind = spreadL < spreadR ? .crescendo : .decrescendo
            let from = events.firstIndex { $0.rect.maxX >= r.minX - 0.8 } ?? 0
            let to = events.lastIndex { $0.rect.minX <= r.maxX + 0.8 } ?? max(events.count - 1, 0)
            guard !events.isEmpty, from <= to else { continue }
            for g in group { usedHP.insert(g); items[g].used = true }
            result.spans.append(ParsedSpan(kind: kind, from: from, to: to, strokeIDs: Set(group.map { items[$0].piece.strokeID })))
        }

        // 13. Quiálteras: "3" sobre um grupo.
        var tupletCounter = 0
        for s in symbols where s.cls == .tuplet3 {
            let order = Array(events.indices)
                .sorted { abs(events[$0].rect.midX - s.rect.midX) < abs(events[$1].rect.midX - s.rect.midX) }
            let chosen = Array(order.prefix(3)).sorted()
            guard chosen.count == 3, chosen[2] - chosen[0] == 2,
                  chosen.allSatisfy({ events[$0].tupletGroup == nil && events[$0].durationCode == events[chosen[0]].durationCode }) else {
                result.uncertain.formUnion(s.ids); continue
            }
            for e in chosen { events[e].tupletGroup = tupletCounter }
            events[chosen[0]].strokeIDs.formUnion(s.ids)
            tupletCounter += 1
        }

        // 14. Dinâmicas: letras vizinhas formam uma palavra (mf, pp, sfz…).
        let letters = symbols.filter { $0.cls.group == .dynamics }.sorted { $0.rect.minX < $1.rect.minX }
        var words: [(String, CGRect, Set<UUID>)] = []
        for l in letters {
            guard let ch = l.cls.dynamicLetter else { continue }
            if var last = words.last, l.rect.minX - last.1.maxX < 1.1, abs(l.rect.midY - last.1.midY) < 1.5 {
                last.0.append(ch); last.1 = last.1.union(l.rect); last.2.formUnion(l.ids)
                words[words.count - 1] = last
            } else {
                words.append((String(ch), l.rect, l.ids))
            }
        }
        let validDynamics: Set<String> = ["ppp", "pp", "p", "mp", "mf", "f", "ff", "fff", "fp", "sf", "sfz", "sff", "sffz", "sfp", "fz", "rf", "rfz"]
        for (word, rect, ids) in words {
            guard validDynamics.contains(word), !events.isEmpty else { result.uncertain.formUnion(ids); continue }
            var best = 0, bestD = CGFloat.greatestFiniteMagnitude
            for (i, e) in events.enumerated() {
                let d = abs(e.x - rect.minX)
                if d < bestD { bestD = d; best = i }
            }
            if events[best].dynamic == nil {
                events[best].dynamic = word
                events[best].strokeIDs.formUnion(ids)
            } else {
                result.uncertain.formUnion(ids)
            }
        }

        // 15. Sobras: barras de compasso são ignoradas; o resto fica como tinta destacada.
        for i in items.indices where !items[i].used {
            let p = items[i].piece
            if items[i].kind == .stem && p.rect.height > 3.0 {
                result.ignored.insert(p.strokeID)
            } else if let e = nearestEvent(to: p.rect.center), events[e].rect.inflated(1.2).intersects(p.rect), items[i].kind == .flagLike {
                // Colchete torto demais para ter certeza: baixa a confiança do evento.
                events[e].confidence = min(events[e].confidence, 0.45)
                events[e].strokeIDs.insert(p.strokeID)
            } else {
                result.uncertain.insert(p.strokeID)
            }
        }

        // 16. Alternativas e corte por confiança.
        for i in events.indices where events[i].alternatives.isEmpty {
            events[i].alternatives = Self.alternatives(for: events[i])
        }
        var kept: [ParsedEvent] = []
        var indexMap: [Int: Int] = [:]
        for (i, e) in events.enumerated() {
            if e.confidence >= minimumConfidence {
                indexMap[i] = kept.count
                kept.append(e)
            } else {
                result.uncertain.formUnion(e.strokeIDs)
            }
        }
        var remapped: [ParsedSpan] = []
        for s in result.spans {
            if let a = indexMap[s.from], let b = indexMap[s.to] {
                var c = s; c.from = a; c.to = b; remapped.append(c)
            } else {
                result.uncertain.formUnion(s.strokeIDs)
            }
        }
        result.spans = remapped
        // Uma ligadura de valor cujo destino caiu fora vira incerta.
        for i in kept.indices where kept[i].tieToNext && i == kept.count - 1 { kept[i].tieToNext = false }
        result.events = kept
        // Um traço usado por um evento aceito nunca fica destacado.
        let accepted = kept.reduce(into: Set<UUID>()) { $0.formUnion($1.strokeIDs) }
        result.uncertain.subtract(accepted)
        return result
    }

    private func eventNear(_ p: CGPoint, events: [ParsedEvent]) -> Int? {
        var best: Int?, bestD = CGFloat.greatestFiniteMagnitude
        for (i, e) in events.enumerated() where !e.isRest {
            for h in e.heads {
                let d = abs(h.center.x - p.x) + abs(h.center.y - p.y) * 0.5
                if d < bestD { bestD = d; best = i }
            }
        }
        return bestD < 2.6 ? best : nil
    }

    static func alternatives(for e: ParsedEvent) -> [EventAlternative] {
        func alt(_ c: Int, _ d: Int) -> EventAlternative {
            EventAlternative(label: ParsedEvent.label(code: c, dots: d, rest: e.isRest), durationCode: c, dots: d, isRest: e.isRest)
        }
        let c = e.durationCode, d = e.dots
        var list: [EventAlternative]
        switch c {
        case 1: list = [alt(2, 0), alt(2, 1), alt(4, 0)]
        case 2: list = [alt(4, 0), alt(1, 0), alt(2, d == 0 ? 1 : 0)]
        case 4: list = [alt(8, 0), alt(2, 0), alt(4, d == 0 ? 1 : 0)]
        case 8: list = [alt(16, 0), alt(4, 0), alt(8, d == 0 ? 1 : 0)]
        default: list = [alt(8, 0), alt(32, 0), alt(16, d == 0 ? 1 : 0)]
        }
        return list.filter { !($0.durationCode == c && $0.dots == d) }.prefix(3).map { $0 }
    }
}
