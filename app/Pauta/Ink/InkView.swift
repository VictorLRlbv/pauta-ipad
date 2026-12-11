import UIKit

/// Camada de tinta. Só aceita a Apple Pencil (a mão apoiada na tela é ignorada); com
/// "dedo escreve" ligado, aceita também o dedo. Guarda cada ponto com tempo e pressão.
final class InkView: UIView {
    enum Mode { case pen, eraser, select }

    var strokes: [InkStroke] = [] { didSet { setNeedsDisplay() } }
    var mode: Mode = .pen
    var fingerDraws = false
    /// Converte entre coordenadas da tela (desta view) e do modelo (página 0…1 ou espaços de pauta).
    var toModel: (CGPoint) -> CGPoint = { $0 }
    var toView: (CGPoint) -> CGPoint = { $0 }
    var lineWidth: CGFloat = 1.8
    var inkColor: UIColor = UIColor(red: 0.12, green: 0.2, blue: 0.55, alpha: 1)

    var onStroke: ((InkStroke) -> Void)?
    /// Borracha: (área, gesto terminou?, já apagou tinta neste gesto?) → apagou algo?
    var onErase: ((CGRect, Bool, Bool) -> Bool)?
    private var erasedInGesture = false
    var onSelect: ((CGPoint, CGPoint) -> Void)?
    var onTap: ((CGPoint) -> Void)?

    private var activeTouch: UITouch?
    private var current: [InkPoint] = []
    private var startDate = Date()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    private func accepts(_ touch: UITouch) -> Bool {
        touch.type == .pencil || (fingerDraws && touch.type == .direct)
    }

    // A view só "pega" toques que vai usar; o resto (dedo navegando) segue para a rolagem.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        guard let touches = event?.allTouches, !touches.isEmpty else { return true }
        return touches.contains { accepts($0) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let t = touches.first(where: accepts) else { return }
        activeTouch = t
        startDate = Date()
        current = []
        erasedInGesture = false
        append(t, event: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        append(t, event: event)
        if mode == .eraser, let last = current.last {
            let p = CGPoint(x: last.x, y: last.y)
            if onErase?(CGRect(x: p.x, y: p.y, width: 0, height: 0), false, erasedInGesture) == true { erasedInGesture = true }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        append(t, event: event)
        finish()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        activeTouch = nil
        current = []
        setNeedsDisplay()
    }

    private func append(_ touch: UITouch, event: UIEvent?) {
        let samples = event?.coalescedTouches(for: touch) ?? [touch]
        for s in samples {
            let v = s.preciseLocation(in: self)
            let m = toModel(v)
            let force = s.type == .pencil ? s.force / max(s.maximumPossibleForce, 0.001) : 0.5
            current.append(InkPoint(x: m.x, y: m.y, t: s.timestamp, force: force))
        }
        setNeedsDisplay()
    }

    private func finish() {
        activeTouch = nil
        defer { current = []; setNeedsDisplay() }
        guard !current.isEmpty else { return }
        // Tempo relativo ao primeiro ponto do traço, mas com a hora real somada (ordem entre traços).
        let t0 = current[0].t
        let base = Date().timeIntervalSinceReferenceDate - (current.last!.t - t0)
        let pts = current.map { InkPoint(x: $0.x, y: $0.y, t: base + ($0.t - t0), force: $0.force) }
        let stroke = InkStroke(points: pts)
        switch mode {
        case .pen:
            onStroke?(stroke)
        case .eraser:
            _ = onErase?(stroke.bounds, true, erasedInGesture)
        case .select:
            let b = stroke.bounds
            let a = pts.first!.cg, z = pts.last!.cg
            let vb = CGRect(origin: toView(CGPoint(x: b.minX, y: b.minY)), size: .zero)
                .union(CGRect(origin: toView(CGPoint(x: b.maxX, y: b.maxY)), size: .zero))
            if vb.width < 8 && vb.height < 8 { onTap?(b.center) } else { onSelect?(a, z) }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for s in strokes {
            if s.flagged {
                // Destaque: fundo amarelo e traço laranja.
                let b = s.points.map { toView($0.cg) }
                if let first = b.first {
                    var r = CGRect(origin: first, size: .zero)
                    for p in b { r = r.union(CGRect(origin: p, size: .zero)) }
                    ctx.setFillColor(UIColor.systemYellow.withAlphaComponent(0.28).cgColor)
                    ctx.fill(r.insetBy(dx: -4, dy: -4))
                }
                draw(points: s.points, color: UIColor.systemOrange, in: ctx)
            } else {
                draw(points: s.points, color: s.held ? inkColor.withAlphaComponent(0.55) : inkColor, in: ctx)
            }
        }
        if !current.isEmpty {
            let color: UIColor = mode == .eraser ? UIColor.systemPink.withAlphaComponent(0.6)
                : mode == .select ? UIColor.systemBlue.withAlphaComponent(0.7) : inkColor
            draw(points: current, color: color, in: ctx)
        }
    }

    private func draw(points: [InkPoint], color: UIColor, in ctx: CGContext) {
        guard let first = points.first else { return }
        ctx.setStrokeColor(color.cgColor)
        if points.count == 1 {
            let p = toView(first.cg)
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - lineWidth, y: p.y - lineWidth, width: lineWidth * 2, height: lineWidth * 2))
            return
        }
        // Espessura acompanha a pressão da caneta.
        var prev = toView(first.cg)
        for p in points.dropFirst() {
            let q = toView(p.cg)
            ctx.setLineWidth(lineWidth * (0.7 + 0.6 * min(max(p.force, 0), 1)))
            ctx.move(to: prev)
            ctx.addLine(to: q)
            ctx.strokePath()
            prev = q
        }
    }
}

/// Página da partitura desenhada em vetor por blocos: nítida em qualquer zoom.
final class PDFPageView: UIView {
    override class var layerClass: AnyClass { CATiledLayer.self }

    private var document: CGPDFDocument?
    private var image: UIImage?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        let tiled = layer as! CATiledLayer
        tiled.levelsOfDetail = 4
        tiled.levelsOfDetailBias = 3
        tiled.tileSize = CGSize(width: 512, height: 512)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    func set(pdf: Data?, image: UIImage?) {
        if let pdf, let provider = CGDataProvider(data: pdf as CFData) {
            document = CGPDFDocument(provider)
        } else {
            document = nil
        }
        self.image = image
        layer.contents = nil
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(rect)
        if let page = document?.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 0, box.height > 0 else { return }
            ctx.saveGState()
            ctx.translateBy(x: 0, y: bounds.height)
            ctx.scaleBy(x: bounds.width / box.width, y: -bounds.height / box.height)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.drawPDFPage(page)
            ctx.restoreGState()
        } else if let image {
            image.draw(in: bounds)
        }
    }
}

/// Destaques por cima da página: seleção, compasso sendo escrito e compasso da prancheta.
final class PageOverlayView: UIView {
    var selection: [CGRect] = [] { didSet { setNeedsDisplay() } }
    var pending: CGRect? { didSet { setNeedsDisplay() } }
    var target: CGRect? { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    private func viewRect(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * bounds.width, y: r.minY * bounds.height, width: r.width * bounds.width, height: r.height * bounds.height)
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        if let t = target {
            ctx.setStrokeColor(UIColor.systemGreen.withAlphaComponent(0.7).cgColor)
            ctx.setLineWidth(2)
            ctx.setLineDash(phase: 0, lengths: [6, 4])
            ctx.stroke(viewRect(t).insetBy(dx: -3, dy: -6))
            ctx.setLineDash(phase: 0, lengths: [])
        }
        if let p = pending {
            ctx.setFillColor(UIColor.systemBlue.withAlphaComponent(0.06).cgColor)
            ctx.fill(viewRect(p).insetBy(dx: -2, dy: -10))
        }
        ctx.setFillColor(UIColor.systemBlue.withAlphaComponent(0.22).cgColor)
        for r in selection { ctx.fill(viewRect(r).insetBy(dx: -2, dy: -2)) }
    }
}
