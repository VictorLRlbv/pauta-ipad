import SwiftUI
import UIKit

/// A partitura: páginas em vetor, rolagem e zoom com o dedo, tinta da caneta por cima.
struct ScoreCanvas: UIViewRepresentable {
    @ObservedObject var store: ScoreStore
    var topInset: CGFloat
    var leftInset: CGFloat
    var bottomInset: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeUIView(context: Context) -> ScoreScrollView {
        let v = ScoreScrollView()
        v.coordinator = context.coordinator
        context.coordinator.scroll = v
        return v
    }

    func updateUIView(_ v: ScoreScrollView, context: Context) {
        let c = context.coordinator
        c.store = store
        v.extraInsets = UIEdgeInsets(top: topInset, left: leftInset, bottom: bottomInset, right: 0)
        v.setFingerDraws(store.fingerDraws)
        v.sync(pages: store.pages, generation: store.pagesGeneration)
        for (i, pv) in v.pageViews.enumerated() {
            pv.ink.strokes = store.pageInk[i] ?? []
            pv.ink.fingerDraws = store.fingerDraws
            pv.ink.mode = store.tool == .pen ? .pen : store.tool == .eraser ? .eraser : .select
            pv.overlay.selection = store.selectionRects.filter { $0.page == i }.map(\.rect)
            pv.overlay.pending = store.pendingMeasure.flatMap { $0.page == i ? $0.rect : nil }
            pv.overlay.target = store.pranchetaOpen ? store.currentMeasure.flatMap { $0.page == i ? $0.rect : nil } : nil
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var store: ScoreStore
        weak var scroll: ScoreScrollView?
        init(store: ScoreStore) { self.store = store }

        func stroke(_ s: InkStroke, page: Int) { store.addStroke(s, page: page) }
        func erase(_ r: CGRect, page: Int, finished: Bool, already: Bool) -> Bool {
            store.erase(touching: r, surface: .page(page), finished: finished, erasedAlready: already)
        }
        func select(_ a: CGPoint, _ b: CGPoint, page: Int) { store.selectRange(page: page, from: a, to: b) }
        func tap(_ p: CGPoint, page: Int) { store.tap(page: page, normalized: p) }
    }
}

/// Uma página: desenho da partitura + destaques + tinta.
final class PageContainer: UIView {
    let pdf = PDFPageView()
    let overlay = PageOverlayView()
    let ink = InkView()
    var index = 0
    var pageSize = CGSize(width: 595, height: 842)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(pdf); addSubview(overlay); addSubview(ink)
        ink.toModel = { [weak self] p in
            guard let self, self.bounds.width > 0, self.bounds.height > 0 else { return p }
            return CGPoint(x: p.x / self.bounds.width, y: p.y / self.bounds.height)
        }
        ink.toView = { [weak self] p in
            guard let self else { return p }
            return CGPoint(x: p.x * self.bounds.width, y: p.y * self.bounds.height)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    override func layoutSubviews() {
        super.layoutSubviews()
        pdf.frame = bounds; overlay.frame = bounds; ink.frame = bounds
        ink.setNeedsDisplay(); overlay.setNeedsDisplay()
    }
}

final class ScoreScrollView: UIScrollView, UIScrollViewDelegate {
    weak var coordinator: ScoreCanvas.Coordinator?
    let content = UIView()
    private(set) var pageViews: [PageContainer] = []
    private var pageIDs: [Int] = []
    private var lastWidth: CGFloat = 0
    var extraInsets: UIEdgeInsets = .zero {
        didSet { if extraInsets != oldValue { lastWidth = 0; setNeedsLayout() } }
    }
    private let spacing: CGFloat = 24

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        delegate = self
        minimumZoomScale = 0.5
        maximumZoomScale = 5
        delaysContentTouches = false
        bouncesZoom = true
        addSubview(content)
        // Rolagem e zoom só com o dedo: a caneta escreve.
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGestureRecognizer?.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        let tap = UITapGestureRecognizer(target: self, action: #selector(fingerTap(_:)))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(tap)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(fingerDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(doubleTap)
        tap.require(toFail: doubleTap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    func setFingerDraws(_ on: Bool) {
        // Com o dedo escrevendo, rolar pede dois dedos.
        panGestureRecognizer.minimumNumberOfTouches = on ? 2 : 1
    }

    private var generation = -1

    func sync(pages: [EngineSession.RenderedPage], generation newGeneration: Int) {
        guard newGeneration != generation else { return }
        generation = newGeneration
        let ids = pages.map(\.id)
        if ids.count != pageViews.count {
            pageViews.forEach { $0.removeFromSuperview() }
            pageViews = pages.map { _ in PageContainer() }
            pageViews.forEach { content.addSubview($0) }
            for (i, pv) in pageViews.enumerated() { wire(pv, index: i) }
        }
        for (i, p) in pages.enumerated() {
            let pv = pageViews[i]
            pv.index = i
            pv.pageSize = p.size
            pv.pdf.set(pdf: p.pdf, image: p.image)
        }
        pageIDs = ids
        layoutPages()
    }

    private func wire(_ pv: PageContainer, index: Int) {
        pv.ink.onStroke = { [weak self, weak pv] s in
            guard let pv else { return }
            Task { @MainActor in self?.coordinator?.stroke(s, page: pv.index) }
        }
        pv.ink.onErase = { [weak self, weak pv] r, finished, already in
            guard let pv, let c = self?.coordinator else { return false }
            return MainActor.assumeIsolated { c.erase(r, page: pv.index, finished: finished, already: already) }
        }
        pv.ink.onSelect = { [weak self, weak pv] a, b in
            guard let pv else { return }
            Task { @MainActor in self?.coordinator?.select(a, b, page: pv.index) }
        }
        pv.ink.onTap = { [weak self, weak pv] p in
            guard let pv else { return }
            Task { @MainActor in self?.coordinator?.tap(p, page: pv.index) }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if abs(bounds.width - lastWidth) > 0.5 {
            lastWidth = bounds.width
            layoutPages()
        }
    }

    /// Página ocupa a largura disponível (papel em primeiro lugar); zoom por cima disso.
    private func layoutPages() {
        let available = max(200, bounds.width - extraInsets.left - 24)
        let width = min(available, 1100)
        var y: CGFloat = 0
        for pv in pageViews {
            let h = width * pv.pageSize.height / max(pv.pageSize.width, 1)
            pv.frame = CGRect(x: 0, y: y, width: width, height: h)
            y += h + spacing
        }
        let total = CGSize(width: width, height: max(0, y - spacing))
        let scale = zoomScale
        content.bounds = CGRect(origin: .zero, size: total)
        content.center = CGPoint(x: total.width * scale / 2, y: total.height * scale / 2)
        contentSize = CGSize(width: total.width * scale, height: total.height * scale)
        updateInsets()
    }

    private func updateInsets() {
        let w = content.frame.width
        let sideSpace = max(0, (bounds.width - extraInsets.left - w) / 2)
        contentInset = UIEdgeInsets(top: extraInsets.top + 12, left: extraInsets.left + sideSpace,
                                    bottom: extraInsets.bottom + 24, right: sideSpace)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { updateInsets() }

    /// Altura útil visível (para conferir se cabe pelo menos um sistema inteiro).
    var visibleHeight: CGFloat { bounds.height - contentInset.top - contentInset.bottom + 36 }
    var pageDisplayWidth: CGFloat { (pageViews.first?.frame.width ?? 0) * zoomScale }

    @objc private func fingerTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: content)
        for pv in pageViews where pv.frame.contains(p) {
            let local = CGPoint(x: (p.x - pv.frame.minX) / pv.frame.width, y: (p.y - pv.frame.minY) / pv.frame.height)
            let index = pv.index
            Task { @MainActor in self.coordinator?.tap(local, page: index) }
            return
        }
    }

    @objc private func fingerDoubleTap(_ g: UITapGestureRecognizer) {
        if zoomScale > 1.05 {
            setZoomScale(1, animated: true)
        } else {
            let p = g.location(in: content)
            zoom(to: CGRect(x: p.x - 150, y: p.y - 100, width: 300, height: 200), animated: true)
        }
    }
}
