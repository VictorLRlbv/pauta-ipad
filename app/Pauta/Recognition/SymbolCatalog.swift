import Foundation
import CoreGraphics

/// Os símbolos que o reconhecimento por modelo ($P) conhece. Notas, hastes, colchetes,
/// barras de ligação, pontos e ligaduras são reconhecidos pela geometria (NotationParser).
enum SymbolClass: String, CaseIterable, Codable, Identifiable {
    case sharp, flat, natural
    case rest4, rest8, rest16
    case dynP = "dyn_p", dynF = "dyn_f", dynM = "dyn_m", dynS = "dyn_s", dynZ = "dyn_z"
    case accent, marcato, fermata
    case tuplet3

    var id: String { rawValue }

    var group: RecognitionGroup {
        switch self {
        case .sharp, .flat, .natural: return .accidentals
        case .rest4, .rest8, .rest16: return .rests
        case .dynP, .dynF, .dynM, .dynS, .dynZ: return .dynamics
        case .accent, .marcato, .fermata: return .articulations
        case .tuplet3: return .tuplets
        }
    }

    var displayName: String {
        switch self {
        case .sharp: return "Sustenido ♯"
        case .flat: return "Bemol ♭"
        case .natural: return "Bequadro ♮"
        case .rest4: return "Pausa de semínima"
        case .rest8: return "Pausa de colcheia"
        case .rest16: return "Pausa de semicolcheia"
        case .dynP: return "Letra p (piano)"
        case .dynF: return "Letra f (forte)"
        case .dynM: return "Letra m (mezzo)"
        case .dynS: return "Letra s (sforzando)"
        case .dynZ: return "Letra z (sforzando)"
        case .accent: return "Acento >"
        case .marcato: return "Marcato ^"
        case .fermata: return "Fermata 𝄐"
        case .tuplet3: return "Número 3 (tercina)"
        }
    }

    /// Letra que esta classe vira numa dinâmica.
    var dynamicLetter: Character? {
        switch self {
        case .dynP: return "p"
        case .dynF: return "f"
        case .dynM: return "m"
        case .dynS: return "s"
        case .dynZ: return "z"
        default: return nil
        }
    }
}

/// Grupos usados para medir o acerto na letra do usuário.
enum RecognitionGroup: String, CaseIterable, Codable, Identifiable {
    case notes, accidentals, ties, tuplets, rests, dynamics, articulations
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .notes: return "Notas, figuras, pontos e barras"
        case .accidentals: return "Sustenido, bemol, bequadro"
        case .ties: return "Ligaduras"
        case .tuplets: return "Quiálteras"
        case .rests: return "Pausas"
        case .dynamics: return "Dinâmicas"
        case .articulations: return "Articulações"
        }
    }
}

/// Modelos de fábrica, desenhados por código, para o app funcionar antes do treino.
/// Coordenadas num quadrado 0…1 com y para baixo; o $P normaliza escala e posição.
enum BuiltinTemplates {
    static func all() -> [(SymbolClass, [[CGPoint]])] {
        var out: [(SymbolClass, [[CGPoint]])] = []
        func add(_ c: SymbolClass, _ strokes: [[CGPoint]]) { out.append((c, strokes)) }

        // Sustenido: duas verticais e duas transversais, em duas ordens comuns.
        let sv1 = line(0.35, 0.0, 0.32, 1.0), sv2 = line(0.68, -0.05, 0.65, 0.95)
        let sh1 = line(0.1, 0.42, 0.9, 0.32), sh2 = line(0.1, 0.72, 0.9, 0.62)
        add(.sharp, [sv1, sv2, sh1, sh2])
        add(.sharp, [sh1, sh2, sv1, sv2])
        add(.sharp, [sv1, sh1, sv2, sh2])
        // Sustenido estreito (o jeito mais comum à mão: bem mais alto que largo).
        let nv1 = line(0.4, 0.0, 0.38, 1.0), nv2 = line(0.6, -0.05, 0.58, 0.95)
        let nh1 = line(0.22, 0.4, 0.78, 0.32), nh2 = line(0.22, 0.68, 0.78, 0.6)
        add(.sharp, [nv1, nv2, nh1, nh2])
        add(.sharp, [nh1, nh2, nv1, nv2])

        // Bemol: haste e barriga; num traço só ou em dois.
        let fStem = line(0.2, 0.0, 0.2, 1.0)
        let fBelly = polyline([(0.2, 0.62), (0.45, 0.52), (0.68, 0.56), (0.72, 0.68), (0.55, 0.85), (0.2, 1.0)])
        add(.flat, [fStem, fBelly])
        add(.flat, [fStem + fBelly])
        // Bemol estreito.
        let nStem = line(0.35, 0.0, 0.35, 1.0)
        let nBelly = polyline([(0.35, 0.65), (0.5, 0.58), (0.64, 0.62), (0.66, 0.72), (0.55, 0.87), (0.35, 1.0)])
        add(.flat, [nStem, nBelly])
        add(.flat, [nStem + nBelly])

        // Bequadro: dois "L" (ou num traço só).
        let n1 = polyline([(0.25, 0.0), (0.25, 0.72), (0.78, 0.6)])
        let n2 = polyline([(0.25, 0.32), (0.78, 0.22), (0.78, 1.0)])
        add(.natural, [n1, n2])
        add(.natural, [n1 + n2])

        // Pausa de semínima: zigue-zague.
        add(.rest4, [polyline([(0.3, 0.0), (0.7, 0.3), (0.35, 0.55), (0.7, 0.75), (0.4, 0.78), (0.55, 1.0)])])
        add(.rest4, [polyline([(0.35, 0.0), (0.72, 0.32), (0.3, 0.58), (0.68, 0.8), (0.45, 0.82), (0.6, 1.0)])])
        // Pausa de colcheia: bolinha e diagonal.
        let r8 = polyline([(0.25, 0.12), (0.18, 0.22), (0.3, 0.3), (0.55, 0.25), (0.8, 0.08), (0.45, 1.0)])
        add(.rest8, [r8])
        add(.rest8, [circle(cx: 0.25, cy: 0.18, r: 0.08, n: 8), line(0.25, 0.28, 0.8, 0.08) + line(0.8, 0.08, 0.45, 1.0)])
        // Pausa de semicolcheia: duas bolinhas.
        add(.rest16, [polyline([(0.3, 0.05), (0.22, 0.12), (0.35, 0.2), (0.62, 0.12), (0.82, 0.0), (0.45, 1.0)]),
                      polyline([(0.22, 0.4), (0.15, 0.47), (0.27, 0.55), (0.55, 0.47), (0.7, 0.4)])])
        add(.rest16, [polyline([(0.3, 0.05), (0.22, 0.12), (0.35, 0.2), (0.62, 0.12), (0.82, 0.0), (0.68, 0.42), (0.27, 0.55), (0.15, 0.47), (0.22, 0.4)]),
                      line(0.68, 0.42, 0.45, 1.0)])

        // Dinâmicas, letras cursivas típicas.
        add(.dynP, [polyline([(0.3, 0.2), (0.15, 1.0)]) + polyline([(0.15, 1.0), (0.28, 0.45), (0.55, 0.2), (0.85, 0.3), (0.75, 0.55), (0.35, 0.6)])])
        add(.dynP, [line(0.3, 0.2, 0.12, 1.0), polyline([(0.27, 0.45), (0.55, 0.2), (0.85, 0.3), (0.75, 0.55), (0.3, 0.6)])])
        add(.dynF, [polyline([(0.9, 0.05), (0.7, 0.0), (0.55, 0.15), (0.4, 0.85), (0.25, 1.0), (0.1, 0.95)]), line(0.25, 0.4, 0.8, 0.4)])
        add(.dynF, [polyline([(0.9, 0.05), (0.7, 0.0), (0.55, 0.15), (0.4, 0.85), (0.25, 1.0), (0.1, 0.95), (0.25, 0.4), (0.8, 0.4)])])
        add(.dynM, [polyline([(0.0, 1.0), (0.12, 0.2), (0.22, 0.15), (0.3, 1.0), (0.42, 0.2), (0.55, 0.15), (0.62, 1.0), (0.75, 0.2), (0.88, 0.15), (1.0, 1.0)])])
        add(.dynS, [polyline([(0.8, 0.1), (0.5, 0.0), (0.2, 0.15), (0.35, 0.45), (0.7, 0.6), (0.75, 0.85), (0.45, 1.0), (0.15, 0.9)])])
        add(.dynZ, [polyline([(0.1, 0.05), (0.9, 0.05), (0.1, 0.95), (0.9, 0.95)])])

        // Articulações.
        add(.accent, [polyline([(0.0, 0.0), (1.0, 0.5), (0.0, 1.0)])])
        add(.marcato, [polyline([(0.0, 1.0), (0.5, 0.0), (1.0, 1.0)])])
        let arc = (0...12).map { i -> CGPoint in
            let a = CGFloat.pi * (1 - CGFloat(i) / 12)
            return CGPoint(x: 0.5 + 0.5 * cos(a), y: 0.75 - 0.75 * sin(a))
        }
        add(.fermata, [arc, circle(cx: 0.5, cy: 0.62, r: 0.05, n: 6)])

        // Número 3.
        add(.tuplet3, [polyline([(0.15, 0.12), (0.45, 0.0), (0.8, 0.12), (0.75, 0.35), (0.4, 0.48), (0.8, 0.6), (0.85, 0.85), (0.5, 1.0), (0.12, 0.88)])])
        add(.tuplet3, [polyline([(0.15, 0.05), (0.8, 0.05), (0.4, 0.45), (0.8, 0.6), (0.85, 0.85), (0.5, 1.0), (0.12, 0.88)])])
        return out
    }

    // MARK: Ajudantes de desenho

    static func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, n: Int = 8) -> [CGPoint] {
        (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n)
            return CGPoint(x: x0 + (x1 - x0) * t, y: y0 + (y1 - y0) * t)
        }
    }

    static func polyline(_ pts: [(CGFloat, CGFloat)], perSegment: Int = 6) -> [CGPoint] {
        guard pts.count > 1 else { return pts.map { CGPoint(x: $0.0, y: $0.1) } }
        var out: [CGPoint] = []
        for i in 1..<pts.count {
            let seg = line(pts[i - 1].0, pts[i - 1].1, pts[i].0, pts[i].1, n: perSegment)
            out.append(contentsOf: i == 1 ? seg : Array(seg.dropFirst()))
        }
        return out
    }

    static func circle(cx: CGFloat, cy: CGFloat, r: CGFloat, n: Int) -> [CGPoint] {
        (0...n).map { i in
            let a = 2 * CGFloat.pi * CGFloat(i) / CGFloat(n)
            return CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
        }
    }

    static func ellipse(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, tilt: CGFloat = -0.35, n: Int = 16) -> [CGPoint] {
        (0...n).map { i in
            let a = 2 * CGFloat.pi * CGFloat(i) / CGFloat(n)
            let x = rx * cos(a), y = ry * sin(a)
            return CGPoint(x: cx + x * cos(tilt) - y * sin(tilt), y: cy + x * sin(tilt) + y * cos(tilt))
        }
    }
}
