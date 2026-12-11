import Foundation
import CoreGraphics

/// Reconhecedor "$P" (Vatavu, Anthony e Wobbrock, 2012): compara nuvens de pontos e
/// aprende com poucos exemplos, o que permite treinar com a letra do próprio usuário.
/// Implementação própria a partir da descrição publicada do algoritmo.
struct PDollar {
    static let sampleCount = 32

    struct Cloud: Codable {
        var name: String
        var points: [CloudPoint]
        /// Proporção largura/altura original (o $P normaliza a escala; guardamos para desempatar).
        var aspect: CGFloat
        var strokeCount: Int
    }

    struct CloudPoint: Codable {
        var x: CGFloat
        var y: CGFloat
        var stroke: Int
    }

    struct Match {
        var name: String
        var distance: CGFloat
        /// 0…1, quanto maior mais parecido.
        var score: CGFloat
    }

    private(set) var templates: [Cloud] = []

    mutating func add(name: String, strokes: [[CGPoint]]) {
        if let c = Self.makeCloud(name: name, strokes: strokes) { templates.append(c) }
    }

    mutating func add(_ cloud: Cloud) { templates.append(cloud) }

    mutating func removeAll(named name: String) { templates.removeAll { $0.name == name } }

    var names: Set<String> { Set(templates.map(\.name)) }

    static func makeCloud(name: String, strokes: [[CGPoint]]) -> Cloud? {
        var pts: [CloudPoint] = []
        for (i, s) in strokes.enumerated() where !s.isEmpty {
            for p in s { pts.append(CloudPoint(x: p.x, y: p.y, stroke: i)) }
        }
        guard pts.count >= 1 else { return nil }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let w = (xs.max()! - xs.min()!), h = (ys.max()! - ys.min()!)
        var resampled = resample(pts, n: sampleCount)
        resampled = scale(resampled)
        resampled = translateToOrigin(resampled)
        return Cloud(name: name, points: resampled, aspect: (w + 0.001) / (h + 0.001), strokeCount: strokes.count)
    }

    /// Melhores resultados, do mais parecido ao menos parecido (um por nome).
    func rank(strokes: [[CGPoint]], allowed: Set<String>? = nil) -> [Match] {
        guard let candidate = Self.makeCloud(name: "", strokes: strokes) else { return [] }
        var best: [String: CGFloat] = [:]
        for t in templates {
            if let allowed, !allowed.contains(t.name) { continue }
            var d = Self.greedyCloudMatch(candidate.points, t.points)
            // Penaliza formas muito mais altas/largas que o modelo (o $P sozinho não vê isso).
            let ar = log(max(candidate.aspect, 0.05) / max(t.aspect, 0.05))
            d *= 1 + min(abs(ar), 2.5) * 0.18
            if d < (best[t.name] ?? .greatestFiniteMagnitude) { best[t.name] = d }
        }
        return best.map { Match(name: $0.key, distance: $0.value, score: max(0, 1 - $0.value / 3.0)) }
            .sorted { $0.distance < $1.distance }
    }

    // MARK: Algoritmo

    private static func greedyCloudMatch(_ points: [CloudPoint], _ template: [CloudPoint]) -> CGFloat {
        let n = points.count
        guard n > 0, template.count == n else { return .greatestFiniteMagnitude }
        let e: CGFloat = 0.5
        let step = max(1, Int(floor(pow(CGFloat(n), 1 - e))))
        var minimum = CGFloat.greatestFiniteMagnitude
        var i = 0
        while i < n {
            let d1 = cloudDistance(points, template, start: i)
            let d2 = cloudDistance(template, points, start: i)
            minimum = min(minimum, d1, d2)
            i += step
        }
        return minimum
    }

    private static func cloudDistance(_ pts1: [CloudPoint], _ pts2: [CloudPoint], start: Int) -> CGFloat {
        let n = pts1.count
        var matched = [Bool](repeating: false, count: n)
        var sum: CGFloat = 0
        var i = start
        repeat {
            var index = -1
            var minD = CGFloat.greatestFiniteMagnitude
            for j in 0..<n where !matched[j] {
                let dx = pts1[i].x - pts2[j].x, dy = pts1[i].y - pts2[j].y
                let d = dx * dx + dy * dy
                if d < minD { minD = d; index = j }
            }
            if index >= 0 { matched[index] = true }
            let weight = 1 - CGFloat((i - start + n) % n) / CGFloat(n)
            sum += weight * sqrt(minD)
            i = (i + 1) % n
        } while i != start
        return sum
    }

    private static func resample(_ points: [CloudPoint], n: Int) -> [CloudPoint] {
        guard points.count > 1 else {
            return [CloudPoint](repeating: points[0], count: n)
        }
        var length: CGFloat = 0
        for i in 1..<points.count where points[i].stroke == points[i - 1].stroke {
            length += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        if length <= 0.0001 {
            return [CloudPoint](repeating: points[0], count: n)
        }
        let interval = length / CGFloat(n - 1)
        var d: CGFloat = 0
        var src = points
        var out: [CloudPoint] = [src[0]]
        var i = 1
        while i < src.count {
            if src[i].stroke == src[i - 1].stroke {
                let seg = hypot(src[i].x - src[i - 1].x, src[i].y - src[i - 1].y)
                if d + seg >= interval, seg > 0 {
                    let t = (interval - d) / seg
                    let q = CloudPoint(x: src[i - 1].x + t * (src[i].x - src[i - 1].x),
                                       y: src[i - 1].y + t * (src[i].y - src[i - 1].y),
                                       stroke: src[i].stroke)
                    out.append(q)
                    src.insert(q, at: i)
                    d = 0
                } else {
                    d += seg
                }
            }
            i += 1
        }
        while out.count < n { out.append(src[src.count - 1]) }
        if out.count > n { out = Array(out.prefix(n)) }
        return out
    }

    private static func scale(_ points: [CloudPoint]) -> [CloudPoint] {
        var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let size = max(maxX - minX, maxY - minY, 0.0001)
        return points.map { CloudPoint(x: ($0.x - minX) / size, y: ($0.y - minY) / size, stroke: $0.stroke) }
    }

    private static func translateToOrigin(_ points: [CloudPoint]) -> [CloudPoint] {
        var cx: CGFloat = 0, cy: CGFloat = 0
        for p in points { cx += p.x; cy += p.y }
        cx /= CGFloat(points.count); cy /= CGFloat(points.count)
        return points.map { CloudPoint(x: $0.x - cx, y: $0.y - cy, stroke: $0.stroke) }
    }
}
