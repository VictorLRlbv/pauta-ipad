import Foundation
import CoreGraphics

/// Um ponto da caneta: posição, instante e pressão. Guardamos a ordem e o tempo dos traços,
/// não só a imagem, porque o reconhecimento usa isso.
struct InkPoint: Codable, Hashable {
    var x: CGFloat
    var y: CGFloat
    var t: TimeInterval
    var force: CGFloat

    var cg: CGPoint { CGPoint(x: x, y: y) }
}

/// Um traço contínuo (da caneta encostar até levantar).
struct InkStroke: Codable, Identifiable, Hashable {
    var id = UUID()
    var points: [InkPoint]
    /// Destaque: tinta que o reconhecimento não teve certeza e deixou para o usuário conferir.
    var flagged = false
    /// Tinta que voltou de um "desfazer conversão": só é reconvertida a pedido ou ao escrever mais.
    var held = false

    var bounds: CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    var startTime: TimeInterval { points.first?.t ?? 0 }
    var endTime: TimeInterval { points.last?.t ?? 0 }

    func mapped(_ f: (CGPoint) -> CGPoint) -> InkStroke {
        var copy = self
        copy.points = points.map { p in
            let q = f(p.cg)
            return InkPoint(x: q.x, y: q.y, t: p.t, force: p.force)
        }
        return copy
    }
}

/// Onde a tinta foi escrita.
enum InkSurface: Hashable, Codable {
    case page(Int)      // direto na partitura (coordenadas normalizadas da página, 0…1)
    case prancheta      // na prancheta (coordenadas em espaços de pauta)
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
    func inflated(_ d: CGFloat) -> CGRect { insetBy(dx: -d, dy: -d) }
}

extension CGPoint {
    func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
}
