import SwiftUI
import UIKit

/// Geometria da prancheta: pauta(s) grandes para escrever com folga.
struct PranchetaGeometry {
    var staves: Int
    var size: CGSize
    /// Altura total em espaços: 4 de folga acima, 4 de pauta, 4 abaixo (e 10 por pauta extra).
    var totalSpaces: CGFloat { CGFloat(2 + 10 * max(1, staves)) }
    var pxPerSpace: CGFloat { min(size.height / totalSpaces, 30) }
    var offsetY: CGFloat { max(0, (size.height - totalSpaces * pxPerSpace) / 2) }
    var widthSpaces: CGFloat { size.width / max(pxPerSpace, 1) }
    /// Onde termina o compasso atual; à direita fica a área do "próximo compasso".
    var measureWidth: CGFloat { widthSpaces * 0.8 }

    func toModel(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / pxPerSpace, y: (p.y - offsetY) / pxPerSpace) }
    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * pxPerSpace, y: p.y * pxPerSpace + offsetY) }
}

final class StaffBackgroundView: UIView {
    var geometry = PranchetaGeometry(staves: 1, size: .zero) { didSet { setNeedsDisplay() } }
    var clefs: [Clef] = [.treble] { didSet { setNeedsDisplay() } }
    var topLines: [CGFloat] = [4] { didSet { setNeedsDisplay() } }
    var showNextZone = true { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let g = geometry
        let barX = showNextZone ? g.toView(CGPoint(x: g.measureWidth, y: 0)).x : bounds.width - 10
        if showNextZone {
            // Área do próximo compasso.
            ctx.setFillColor(UIColor.systemGray6.cgColor)
            ctx.fill(CGRect(x: barX, y: 0, width: bounds.width - barX, height: bounds.height))
            let label = (bounds.width - barX > 150 ? "próximo compasso →" : "próximo →") as NSString
            label.draw(at: CGPoint(x: barX + 8, y: 6), withAttributes: [
                .font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.secondaryLabel])
        }

        ctx.setStrokeColor(UIColor(white: 0.25, alpha: 1).cgColor)
        ctx.setLineWidth(1.2)
        for (i, top) in topLines.enumerated() {
            for line in 0..<5 {
                let y = g.toView(CGPoint(x: 0, y: top + CGFloat(line))).y
                ctx.move(to: CGPoint(x: 8, y: y)); ctx.addLine(to: CGPoint(x: bounds.width - 8, y: y))
            }
            ctx.strokePath()
            // Barra de compasso no fim do compasso atual.
            let y0 = g.toView(CGPoint(x: 0, y: top)).y, y4 = g.toView(CGPoint(x: 0, y: top + 4)).y
            ctx.setLineWidth(2)
            ctx.move(to: CGPoint(x: barX, y: y0)); ctx.addLine(to: CGPoint(x: barX, y: y4))
            ctx.strokePath()
            ctx.setLineWidth(1.2)
            // Clave.
            let clef = i < clefs.count ? clefs[i] : .treble
            let symbol = (clef == .treble ? "\u{1D11E}" : "\u{1D122}") as NSString
            let size = g.pxPerSpace * (clef == .treble ? 6.5 : 3.6)
            let font = UIFont(name: "Apple Symbols", size: size) ?? UIFont.systemFont(ofSize: size)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 0.35, alpha: 1)]
            let s = symbol.size(withAttributes: attrs)
            let cy = clef == .treble ? g.toView(CGPoint(x: 0, y: top + 3)).y : g.toView(CGPoint(x: 0, y: top + 1)).y
            symbol.draw(at: CGPoint(x: 14, y: cy - s.height * 0.62), withAttributes: attrs)
        }
    }
}

final class PranchetaUIView: UIView {
    let background = StaffBackgroundView()
    let ink = InkView()
    var geometry = PranchetaGeometry(staves: 1, size: .zero)
    var onStroke: ((InkStroke, CGFloat) -> Void)?
    var onErase: ((CGRect, Bool, Bool) -> Bool)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(background); addSubview(ink)
        ink.lineWidth = 2.4
        ink.toModel = { [weak self] p in self?.geometry.toModel(p) ?? p }
        ink.toView = { [weak self] p in self?.geometry.toView(p) ?? p }
        ink.onStroke = { [weak self] s in
            guard let self else { return }
            self.onStroke?(s, self.geometry.measureWidth)
        }
        ink.onErase = { [weak self] r, f, a in self?.onErase?(r, f, a) ?? false }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    override func layoutSubviews() {
        super.layoutSubviews()
        background.frame = bounds; ink.frame = bounds
        geometry.size = bounds.size
        background.geometry = geometry
        ink.setNeedsDisplay()
    }
}

struct PranchetaCanvas: UIViewRepresentable {
    @ObservedObject var store: ScoreStore

    func makeUIView(context: Context) -> PranchetaUIView {
        let v = PranchetaUIView()
        let s = store
        v.onStroke = { stroke, width in s.addPranchetaStroke(stroke, measureWidth: width) }
        v.onErase = { r, finished, already in
            s.erase(touching: r, surface: .prancheta, finished: finished, erasedAlready: already)
        }
        return v
    }

    func updateUIView(_ v: PranchetaUIView, context: Context) {
        if v.geometry.staves != store.pranchetaStaves {
            v.geometry.staves = store.pranchetaStaves
            v.setNeedsLayout()
        }
        v.background.clefs = store.pranchetaClefs
        v.background.topLines = store.pranchetaFrame.topLines
        v.ink.strokes = store.pranchetaInk
        v.ink.fingerDraws = store.fingerDraws
        v.ink.mode = store.tool == .eraser ? .eraser : .pen
    }
}

/// Painel da prancheta: alça para arrastar (1/4 a 1/2 da tela), compasso de destino e ações.
struct PranchetaPanel: View {
    @ObservedObject var store: ScoreStore
    @Binding var fraction: Double
    var containerHeight: CGFloat
    var compact: Bool
    @State private var dragStart: Double?

    var body: some View {
        VStack(spacing: 0) {
            handle
            header
            PranchetaCanvas(store: store)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .accessibilityIdentifier("pranchetaCanvas")
        }
        .background(.regularMaterial)
    }

    private var handle: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.6))
            .frame(width: 44, height: 5)
            .frame(maxWidth: .infinity, minHeight: 22)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { v in
                    let start = dragStart ?? fraction
                    if dragStart == nil { dragStart = fraction }
                    let f = start - Double(v.translation.height / max(containerHeight, 1))
                    fraction = min(max(f, 0.25), 0.5)
                }
                .onEnded { _ in dragStart = nil })
            .accessibilityLabel("Altura da prancheta")
            .accessibilityAdjustableAction { dir in
                fraction = min(max(fraction + (dir == .increment ? 0.05 : -0.05), 0.25), 0.5)
            }
    }

    private var measureLabel: String {
        guard let m = store.currentMeasure else { return "Sem partitura" }
        let part = store.partName.isEmpty ? "" : " · \(store.partName)"
        return "Compasso \(m.index + 1)\(part)"
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button {
                if let c = store.currentMeasure, let p = store.previousRegion(before: c) { store.currentMeasure = p }
            } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("Compasso anterior")
            Text(measureLabel)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Button {
                if let c = store.currentMeasure, let n = store.nextRegion(after: c) { store.currentMeasure = n }
            } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .accessibilityLabel("Próximo compasso")
            Spacer(minLength: 4)
            Button { store.clearInk(surface: .prancheta) } label: {
                if compact { Image(systemName: "trash").frame(width: 44, height: 44) }
                else { Label("Limpar", systemImage: "trash").frame(minHeight: 44) }
            }
            .accessibilityLabel("Limpar prancheta")
            Button { store.convertNow() } label: {
                if compact { Image(systemName: "wand.and.stars").frame(width: 44, height: 44) }
                else { Label("Converter agora", systemImage: "wand.and.stars").frame(minHeight: 44) }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("convertNow")
        }
        .padding(.horizontal, 8)
    }
}
